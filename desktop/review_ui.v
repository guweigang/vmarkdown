module main

import math
import os
import rand
import ui
import vmarkdown

enum ReviewSection {
	revisions
	comments
	marks
}

fn (kind ReviewKind) section() ReviewSection {
	return match kind {
		.replacement { .revisions }
		.comment { .comments }
		.underline, .block_mark { .marks }
	}
}

struct ReviewPane {
mut:
	section      ReviewSection
	selected_id  string
	hovered_card string
	loaded       bool
	entries      []ReviewEntry
	target       ?ui.TextViewRange
	tracking     bool
	author       string
	projection   ?ReviewProjection
	edit_history ReviewEditHistory
	draft        ?ReviewDraft
}

fn (app &Desktop) review_selection(kind ReviewKind) !ui.TextViewRange {
	if app.mode == .source {
		start, end := app.editor_selection.ordered()
		if kind == .comment {
			return ui.TextViewRange{ start: byte_offset(app.source, start), end: byte_offset(app.source, end) }
		}
		return error(tr(.review_edit_selection))
	}
	rendered := app.rendered_selection() or { return error(tr(.review_select)) }
	blocks := app.preview.visual_blocks
	first := block_at_rendered(blocks, rendered.start, rendered.start + 1) or {
		return error(tr(.visual_edit_source))
	}
	last := block_at_rendered(blocks, rendered.end - 1, rendered.end) or {
		return error(tr(.visual_edit_source))
	}
	if kind == .block_mark {
		// Mark the rendered blocks touched by the selection, including text
		// before and after the selection in those blocks.
		return ui.TextViewRange{
			start: blocks[first].spans[0].source_start
			end:   blocks[last].spans.last().source_end
		}
	}
	if first == last {
		block := blocks[first]
		if change := block.source_change(VisualChange{
			start: rendered.start - block.range.start
			end:   rendered.end - block.range.start
		}) {
			return ui.TextViewRange{ start: change.start, end: change.end }
		}
	}
	if kind in [.comment, .underline] {
		start := blocks[first].source_position(rendered.start)
		end := blocks[last].source_position(rendered.end)
		if ui.text_view_valid_range(app.source, start, end) {
			return ui.TextViewRange{ start: start, end: end }
		}
	}
	return error(tr(.visual_edit_source))
}

fn (window &DesktopWindow) author_name() string {
	if window.review_author != '' {
		return window.review_author
	}
	name := os.getenv('USER')
	return if name == '' { tr(.review_anonymous) } else { name }
}

// The portable renderers supply hover transitions through the element tree.
fn (mut pane ReviewPane) update_card_hover(action string) bool {
	pointer := ui.parse_pointer_event(action) or { return false }
	if !pointer.action.starts_with('review-card:') || pointer.phase !in ['enter', 'leave'] {
		return false
	}
	if pointer.phase == 'enter' && pane.hovered_card != pointer.action {
		pane.hovered_card = pointer.action
		return true
	}
	if pointer.phase == 'leave' && pane.hovered_card == pointer.action {
		pane.hovered_card = ''
		return true
	}
	return false
}

fn (mut window DesktopWindow) review_action(action string) bool {
	$if !macos {
		if action.starts_with('pointer:') {
			mut app := window.current()
			if app.review.update_card_hover(action) {
				ui.request_refresh()
				return true
			}
		}
	}
	if !action.starts_with('review:') {
		return false
	}
	if action == 'review:author' {
		$if macos {
			if name := review_prompt(tr(.review_author), '', window.author_name()) {
				window.review_author = name.trim_space()
			}
		}
		return true
	}
	mut app := window.current()
	if action.starts_with('review:section:') {
		section := match action.all_after('review:section:') {
			'comments' { ReviewSection.comments }
			'marks' { ReviewSection.marks }
			else { ReviewSection.revisions }
		}
		app.select_review_section(section)
		return true
	}
	if action in ['review:comment', 'review:suggest'] || action.starts_with('review:reply:') || action.starts_with('review:draft:') {
		window.handle_review_draft(mut app, action) or {
			app.show_review_draft_error(err.msg())
		}
		return true
	}
	if app.path == '' {
		$if windows {
			if action in ['review:underline', 'review:block-mark'] {
				app.set_status(.review_record_failed, tr(.review_save_first))
				ui.request_refresh()
				return true
			}
		}
		ui.alert(tr(.review_title), tr(.review_save_first))
		return true
	}
	if action == 'review:track' {
		switch_has_focus := $if windows { ui.focused_id() == 'review:track' } $else { false }
		app.capture_view()
		if !app.review.tracking && app.dirty() {
			$if windows {
				ui.set_switch_active('review:track', app.review.tracking)
			}
			ui.alert(tr(.review_title), tr(.review_save_first))
			return true
		}
		app.review.tracking = !app.review.tracking
		app.review.edit_history = ReviewEditHistory{}
		if app.review.tracking {
			app.review.author = window.author_name()
			app.switch_mode(.edit)
		}
		app.refresh_revision_projection()
		window.install_menus()
		ui.refresh()
		if app.mode == .edit {
			app.restore_visual_selection()
		}
		if switch_has_focus {
			ui.focus('review:track')
		}
		return true
	}
	if action.starts_with('review:delete:') || action.starts_with('review:delete-reply:') {
		reply := action.starts_with('review:delete-reply:')
		question := if reply {
			UiText.review_delete_reply_question
		} else {
			.review_delete_question
		}
		detail := if !reply && app.review.entries.any(it.id == action.all_after('review:delete:') && it.replies.len > 0) {
			UiText.review_delete_thread_detail
		} else {
			.review_delete_detail
		}
		if !confirm_destructive(tr(question), tr(detail), tr(.review_delete)) {
			return true
		}
	}
	window.perform_review_action(mut app, action) or {
		$if windows {
			// Keep selection failures visible without a modal blocking the inspector.
			app.set_status(.review_record_failed, err.msg())
			ui.request_refresh()
			return true
		} $else {
			ui.alert(tr(.review_title), err.msg())
		}
	}
	$if windows {
		if action in ['review:underline', 'review:block-mark'] {
			// The inspector and document were invalidated by select_review_section.
			// Paint after the native button dispatch has unwound.
			ui.request_refresh()
			return true
		}
	}
	ui.refresh()
	return true
}

fn (mut app Desktop) select_review_section(section ReviewSection) {
	if app.review.section != section {
		app.review.section = section
		app.review.hovered_card = ''
		app.sidebar_offsets[int(SidebarTab.review)] = 0
		ui.scroll_to_offset(review_scroll_id, 0)
	}
	app.select_sidebar_tab(.review)
}

fn (mut window DesktopWindow) perform_review_action(mut app Desktop, action string) ! {
	store := window.review_store
	mut accepted := ?vmarkdown.MarkdownFile(none)

	if app.mode == .source {
		app.read_editor()
	}
	kind := match action {
		'review:underline' { ?ReviewKind(.underline) }
		'review:block-mark' { ?ReviewKind(.block_mark) }
		else { none }
	}
	if new_kind := kind {
		window.add_review_mark(mut app, new_kind)!
	}
	if action == 'review:reload' {
		if !app.dirty() {
			original := vmarkdown.read_markdown_file(app.path)!
			if original.text != app.original.text {
				accepted = original
			}
		}
	} else if action.starts_with('review:delete-reply:') {
		pair := action.all_after('review:delete-reply:')
		delete_review_reply(store, app.path, pair.all_before(':'), pair.all_after(':'))!
	} else if action.starts_with('review:delete:') {
		delete_review_entry(store, app.path, action.all_after('review:delete:'))!
		app.review.edit_history = ReviewEditHistory{}
		app.review.target = none
	} else if action.starts_with('review:reject:') {
		reject_review(store, app.path, action.all_after('review:reject:'))!
		app.review.edit_history = ReviewEditHistory{}
		app.review.target = none
	} else if action.starts_with('review:accept:') {
		if app.dirty() {
			return error(tr(.review_save_first))
		}
		original := vmarkdown.read_markdown_file(app.path)!
		accept_review(store, app.path, original, action.all_after('review:accept:')) or {
			// The document may have been written even if updating the store failed.
			if written := vmarkdown.read_markdown_file(app.path) {
				if written.text != app.original.text {
					window.load_review_entries(mut app) or {}
					app.update_review_document(written) or {}
					app.refresh_revision_projection()
				}
			}
			return err
		}
		accepted = vmarkdown.read_markdown_file(app.path)!
	} else if action.starts_with('review:locate:') {
		id := action.all_after('review:locate:')
		if app.dirty() {
			return error(tr(.review_save_first))
		}
		snapshot := store.load(app.path)!
		entry := snapshot.entries[review_index(snapshot.entries, id)!]
		range := app.review_entry_range(entry) or { return error(tr(.review_unlocated)) }
		app.review.selected_id = id
		app.show_review_target(range)
		return
	}
	window.load_review_entries(mut app)!
	if original := accepted {
		app.update_review_document(original)!
	}
	app.refresh_revision_projection()
	app.select_review_section(if created := kind { created.section() } else { app.review.section })
	if app.mode == .edit && app.review.tracking {
		app.restore_visual_selection()
	}
}

fn (app &Desktop) anchor_review_selection(range ui.TextViewRange) !ReviewAnchor {
	if range.start == range.end {
		return error(tr(.review_select))
	}
	mut accepted := range
	mut base := app.source
	if projection := app.review.projection {
		for patch in projection.patches {
			if patch.working.start < range.end && patch.working.end > range.start {
				return error(tr(.review_select_accepted))
			}
		}
		base = app.original.text
		accepted = ui.TextViewRange{
			start: projection.map_offset(range.start, true, true)
			end:   projection.map_offset(range.end, true, false)
		}
	}
	return make_review_anchor(base, accepted)
}

fn (window &DesktopWindow) add_review_mark(mut app Desktop, kind ReviewKind) ! {
	if app.dirty() {
		return error(tr(.review_save_first))
	}
	range := app.review_selection(kind)!
	anchor := app.anchor_review_selection(range)!
	base := if app.review.projection != none { app.original.text } else { app.source }
	store := window.review_store
	mut snapshot := store.load(app.path)!
	mut duplicate := false
	for entry in snapshot.entries {
		if entry.kind != kind {
			continue
		}
		existing := entry.anchor.locate(base) or { continue }
		if existing.start == anchor.start && existing.end == anchor.start + anchor.exact.len {
			duplicate = true
			break
		}
	}
	if !duplicate {
		snapshot.entries << ReviewEntry{
			id:     rand.uuid_v4()
			author: window.author_name()
			kind:   kind
			anchor: anchor
		}
		store.save(app.path, snapshot)!
	}
	app.visual.selection = VisualSelection{}
	if app.mode == .edit {
		if ui.text_area_selection_length(app.visual_id()) > 0 {
			ui.text_area_set_caret(app.visual_id(), ui.text_area_caret(app.visual_id()))
		}
	}
}

fn (window &DesktopWindow) load_review_entries(mut app Desktop) ! {
	mut snapshot := window.review_store.load(app.path)!
	if snapshot.entries.any(it.state == .applying) {
		snapshot = recover_review(window.review_store, app.path, vmarkdown.read_markdown_file(app.path)!.text)!
	}
	app.review.entries = snapshot.entries
	app.review.loaded = true
}

fn (mut app Desktop) update_review_document(original vmarkdown.MarkdownFile) ! {
	if original.text != app.original.text {
		app.review.edit_history = ReviewEditHistory{}
		app.visual.history = VisualEditHistory{}
	}
	selection := app.accepted_review_selection()
	if app.mode == .edit && app.review.tracking {
		working := project_review_edits(original.text, app.review.entries, app.review.author, true)
		if working.source == app.source {
			app.original = original
			app.review.projection = working
			app.review.target = none
			return
		}
	}
	preview := build_preview(original.text)!
	app.review.projection = none
	app.original = original
	app.source = original.text
	app.review.target = none
	app.set_source_caret(byte_offset(original.text, selection.caret))
	app.replace_preview(preview)
	if app.mode == .source {
		app.sync_source_outline()
	} else if app.mode == .edit && app.review.tracking {
		app.prepare_visual_editor()
	} else {
		app.visual.active = -1
	}
}

fn (mut app Desktop) show_review_target(initial ui.TextViewRange) {
	mut range := initial
	if app.mode != .source && app.preview.review_rendered_range(range) == none {
		if projection := app.review.projection {
			range = ui.TextViewRange{
				start: projection.map_offset(range.start, true, false)
				end:   projection.map_offset(range.end, true, true)
			}
		}
		app.switch_mode(.source)
	}
	app.visual.selection = VisualSelection{}
	app.review.target = range
	app.editor_selection = ui.TextSelection{
		anchor: app.source[..range.start].runes().len
		caret:  app.source[..range.end].runes().len
	}
	app.visual.initialized = true
	match app.mode {
		.source {
			app.apply_editor_selection()
			app.reveal_editor_caret()
		}
		.edit, .preview {
			if app.mode == .edit {
				app.visual.active = app.block_for_source() or { -1 }
			}
			ui.refresh()
			if app.mode == .edit {
				app.restore_visual_selection()
			}
			if rendered := app.preview.review_rendered_range(range) {
				app.jump(rendered)
			}
		}
	}
}

fn (preview &DesktopPreview) review_rendered_range(range ui.TextViewRange) ?ui.TextViewRange {
	if range.start == range.end {
		mut at := 0
		for block in preview.visual_blocks {
			if range.start <= block.spans.last().source_end {
				at = block.rendered_position(range.start)
				break
			}
			at = block.range.end
		}
		return ui.TextViewRange{ start: at, end: at }
	}
	mut start := -1
	for block in preview.visual_blocks {
		first := block.spans[0].source_start
		last := block.spans.last().source_end
		if range.start >= first && range.start < last {
			start = block.rendered_position(range.start)
		}
		if start >= 0 && range.end > first && range.end <= last {
			end := block.rendered_position(range.end)
			if start < end {
				return ui.TextViewRange{ start: start, end: end }
			}
			return none
		}
	}
	return none
}

fn review_card_icon(kind ReviewKind, dark bool) ui.Element {
	symbol := match kind {
		.underline { 'underline' }
		.block_mark { 'bookmark' }
		.comment { 'text.bubble' }
		.replacement { 'arrow.2.squarepath' }
	}
	return ui.Element{
		...ui.image('', 'symbol:' + symbol, ui.rect(12, 10, 15, 15))
		text_style: ui.TextStyle{ color: review_accent(kind, dark) }
	}
}

// Keep the exact patch narrow for anchoring, but show complete words on cards.
fn review_replacement_caption(entry ReviewEntry) (string, string) {
	before := entry.anchor.exact
	after := entry.replacement
	if before == '' || after == '' {
		return before, after
	}
	prefix := entry.anchor.prefix
	suffix := entry.anchor.suffix
	if before.len == 1 && after.len == 1 && before[0] in [` `, `x`, `X`]
		&& after[0] in [` `, `x`, `X`] && prefix.ends_with('[') && suffix.starts_with(']') {
		return '[${before}]', '[${after}]'
	}
	mut left := prefix.len
	mut right := 0
	if before[0].is_alnum() && after[0].is_alnum() {
		for left > 0 && prefix[left - 1].is_alnum() {
			left--
		}
	}
	if before[before.len - 1].is_alnum() && after[after.len - 1].is_alnum() {
		for right < suffix.len && suffix[right].is_alnum() {
			right++
		}
	}
	return prefix[left..] + before + suffix[..right], prefix[left..] + after + suffix[..right]
}

fn review_card_actions(entry ReviewEntry, can_accept bool, width f64, y f64, theme ui.ComponentTheme) []ui.Element {
	mut actions := []ui.Element{}
	gap := 4.0
	button_width := if can_accept {
		math.min(58.0, math.max(0, (width - 24 - 2 * gap) / 3))
	} else {
		58.0
	}
	size := if button_width < 45 { 11.0 } else { 12.0 }
	if !entry.kind.is_mark() {
		actions << ui.button('review:reply:${entry.id}', tr(.review_reply),
			ui.rect(8, y, button_width, 26), ui.BoxStyle{ transparent: true },
			ui.TextStyle{ size: size, color: theme.muted_foreground })
	}
	if entry.state != .applying {
		reject := entry.kind == .replacement && entry.state == .pending
		action := if reject { 'reject' } else { 'delete' }
		label := tr(if reject { .review_reject } else { .review_delete })
		x := width - 12 - button_width - if can_accept { button_width + gap } else { 0.0 }
		actions << ui.button('review:${action}:${entry.id}', label, ui.rect(x, y, button_width, 26),
			ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: size, color: theme.muted_foreground })
	}
	if can_accept {
		button := ui.button('review:accept:${entry.id}', tr(.review_accept),
			ui.rect(width - 12 - button_width, y, button_width, 26),
			ui.BoxStyle{ bg: theme.background, radius: 5 },
			ui.TextStyle{ size: size, color: theme.foreground, bold: true })
		$if windows {
			palette := windows_review_palette(desktop_is_dark())
			actions << windows_surface_button(button,
				windows_panel_box(theme.primary, theme.primary, 4), palette.accent_fg, true)
		} $else {
			actions << if button_width >= 48 { ui.with_native_style(button) } else { button }
		}
	}
	return actions
}

fn review_card_text(text string, x f64, y f64, width f64, style ui.TextStyle) ui.Element {
	lines := ui.wrap_text_to_width(text, style, math.max(1, width))
	line_height := $if windows { 22.0 } $else { 17.0 }
	mut rows := []ui.Element{cap: lines.len}
	for i, line in lines {
		if line != '' {
			rows << ui.label('', line, ui.rect(0, f64(i) * line_height, width, line_height), style)
		}
	}
	return ui.view('', ui.rect(x, y, width, f64(lines.len) * line_height), ui.BoxStyle{ transparent: true },
		rows)
}

fn review_card_diff(before string, after string, frame ui.Rect, theme ui.ComponentTheme, dark bool) ui.Element {
	mut children := []ui.Element{}
	mut y := 4.0
	line_height := $if windows { 22.0 } $else { 18.0 }
	for i, passage in [before, after] {
		if passage == '' {
			continue
		}
		removed := i == 0
		color := if removed {
			if dark { u32(0xf0a19f) } else { u32(0x9b4c49) }
		} else {
			if dark { u32(0x9cd3ae) } else { u32(0x2d7051) }
		}
		children << ui.label('', if removed { '−' } else { '+' }, ui.rect(6, y, 16, line_height),
			ui.TextStyle{ size: 12, bold: true, color: color, align: .center })
		children << ui.with_tooltip(ui.label('', passage, ui.rect(24, y, frame.width - 31, line_height),
			ui.TextStyle{
				size:  12
				color: if removed {
					theme.muted_foreground
				} else {
					theme.foreground
				}
			}),
			passage)
		y += line_height + 2
	}
	diff_frame := ui.rect(frame.x, frame.y, frame.width, y + 4)
	$if windows {
		palette := windows_review_palette(dark)
		return ui.view('review-diff', diff_frame, windows_panel_box(palette.recess, palette.border, 4), children)
	}
	return ui.view('', diff_frame, ui.BoxStyle{ bg: theme.background, opacity: 0.55, radius: 7 }, children)
}

// A review anchor can cover several large blocks. Keep native single-line labels
// and their tooltips bounded while retaining the full anchor for navigation.
fn review_mark_excerpt(text string) string {
	mut end := math.min(text.len, 240)
	for end < text.len && (text[end] & 0xc0) == 0x80 {
		end--
	}
	excerpt := text[..end].replace('\r\n', '\n').replace('\r', '\n').replace('\n', ' ')
	return if end < text.len { excerpt + '…' } else { excerpt }
}

fn (app &Desktop) review_content(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	if app.path == '' {
		return ui.label('review-save-first', tr(.review_save_first), ui.rect(12, 10, width - 24, 48),
			ui.TextStyle{ size: 12, lines: 0, color: theme.muted_foreground })
	}
	mut rows := []ui.Element{}
	mut y := 4.0
	dark := desktop_is_dark()
	if draft := app.review.draft {
		if draft.section == app.review.section && (draft.entry_id == ''
			|| !app.review.entries.any(it.id == draft.entry_id)) {
			composer := app.review_composer(draft, 8, y, math.max(0, width - 16), theme)
			rows << composer
			y += composer.frame.height + 8
		}
	}
	for entry in app.review.entries {
		if entry.kind.section() != app.review.section {
			continue
		}
		located := app.review_entry_range(entry) != none
		can_locate := located && entry.state == .pending
		state := match entry.state {
			.accepted { tr(.review_accepted) }
			.rejected { tr(.review_rejected) }
			.applying { tr(.review_conflict) }
			.pending {
				if located { '' } else { tr(.review_unlocated) }
			}
		}
		title := tr(match entry.kind {
			.comment { .selection_comment }
			.replacement {
				if entry.anchor.exact == '' {
					.review_insert
				} else if entry.replacement == '' {
					.review_remove
				} else {
					.review_suggest
				}
			}
			else { entry.kind.title() }
		})
		row_width := math.max(0, width - 16)
		selected := entry.id == app.review.selected_id
		locate_width := if can_locate { 49.0 } else { 0.0 }
		name_width := math.max(0, row_width - 43 - locate_width)
		metadata := if state == '' { title } else { '${title} · ${state}' }
		name_x := $if windows { 40.0 } $else { 32.0 }
		name_height := $if windows { 20.0 } $else { 17.0 }
		metadata_y := $if windows { 28.0 } $else { 24.0 }
		metadata_height := $if windows { 18.0 } $else { 14.0 }
		mut children := []ui.Element{}
		$if windows {
			children << ui.view('review-icon-background', ui.rect(8, 6, 23, 23),
				ui.BoxStyle{ bg: review_tint(entry.kind, dark), radius: 5 }, [])
		}
		children << [
			review_card_icon(entry.kind, dark),
			ui.with_tooltip(ui.label('', entry.author, ui.rect(name_x, 7, math.max(0, name_width - (name_x - 32)), name_height),
				ui.TextStyle{ size: 12, bold: true, color: theme.foreground }), entry.author),
			ui.with_tooltip(ui.label('', metadata, ui.rect(name_x, metadata_y, row_width - name_x - 11, metadata_height),
				ui.TextStyle{ size: 10.5, color: theme.muted_foreground }), metadata),
		]
		if can_locate {
			children << ui.button('review:locate:${entry.id}', tr(.review_locate),
				ui.rect(row_width - 8 - locate_width, 5, locate_width, 24),
				ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: 11, color: theme.primary })
		}
		content_width := math.max(0.0, row_width - 24)
		mut content_y := $if windows { 52.0 } $else { 45.0 }
		quote_height := $if windows { 20.0 } $else { 17.0 }
		reply_height := $if windows { 20.0 } $else { 16.0 }
		if entry.kind == .replacement {
			before, after := review_replacement_caption(entry)
			diff := review_card_diff(before, after, ui.rect(12, content_y, content_width, 0), theme, dark)
			children << diff
			content_y += diff.frame.height
		} else {
			children << ui.view('', ui.rect(13, content_y + 2, 2, 13),
				ui.BoxStyle{ bg: review_accent(entry.kind, dark), opacity: 0.55, radius: 1 }, [])
			quote := $if windows {
				review_mark_excerpt(entry.anchor.exact)
			} $else {
				entry.anchor.exact
			}
			children << ui.with_tooltip(ui.label('', quote, ui.rect(19, content_y, content_width - 7, quote_height),
				ui.TextStyle{ size: 11, color: theme.muted_foreground }), quote)
			content_y += quote_height + 3
			if entry.kind == .comment && entry.message != '' {
				body := review_card_text(entry.message, 12, content_y + 2, content_width,
					ui.TextStyle{ size: 13, color: theme.foreground })
				children << body
				content_y += body.frame.height + 2
			}
		}
		for reply in entry.replies {
			content_y += 9
			children << ui.label('', reply.author, ui.rect(23, content_y, row_width - 61, reply_height),
				ui.TextStyle{ size: 11, bold: true, color: theme.muted_foreground })
			body := review_card_text(reply.text, 23, content_y + reply_height, content_width - 11,
				ui.TextStyle{ size: 12, color: theme.foreground })
			children << body
			children << ui.view('', ui.rect(13, content_y + 2, 1, body.frame.height + 11),
				ui.BoxStyle{ bg: theme.border }, [])
			children << ui.with_tooltip(ui.Element{
				...ui.button('review:delete-reply:${entry.id}:${reply.id}', '×',
					ui.rect(row_width - 28, content_y - 1, 20, 18), ui.BoxStyle{ transparent: true },
					ui.TextStyle{ size: 12, color: theme.muted_foreground })
				accessibility_label: tr(.review_delete_reply)
			}, tr(.review_delete_reply))
			content_y += reply_height + body.frame.height
		}
		children << review_card_actions(entry, can_locate && entry.kind == .replacement, row_width,
			content_y + 7, theme)
		mut card_height := content_y + 39.0
		if draft := app.review.draft {
			if draft.entry_id == entry.id {
				composer := app.review_composer(draft, 8, card_height, math.max(0, row_width - 16), theme)
				children << composer
				card_height += composer.frame.height + 8
			}
		}
		if selected {
			children << ui.view('review-selected-rail', ui.rect(2, 10, 2, card_height - 20),
				ui.BoxStyle{ bg: theme.primary, opacity: $if windows { 1.0 } $else { 0.6 }, radius: 1 }, [])
		}
		card_id := 'review-card:' + entry.id
		card_frame := ui.rect(8, y, row_width, card_height)
		$if windows {
			palette := windows_review_palette(dark)
			hovered := app.review.hovered_card == card_id
			bg := if selected {
				palette.selected
			} else if hovered {
				palette.hover
			} else {
				palette.card
			}
			border := if selected { theme.primary } else { palette.border }
			rows << ui.with_hover(ui.Element{
				...ui.view(card_id, card_frame, windows_panel_box(bg, border, 8), children)
				key: card_id
			})
		} $else {
			frame := ui.rect(0, 0, row_width, card_height)
			mut layers := [ui.Element{
				...ui.view('review-card-glass:' + entry.id, frame, glass_material(theme, 12), [])
				key: 'glass'
			}]
			$if !macos {
				if app.review.hovered_card == card_id {
					color := if dark { u32(0xffffff) } else { u32(0x14141a) }
					layers << ui.Element{
						...ui.view('', ui.rect(1, 1, row_width - 2, card_height - 2), ui.BoxStyle{
							gradient: ui.linear_gradient(90,
								ui.GradientStop{
									color:   color
									opacity: if dark {
										0.11
									} else {
										0.045
									}
								},
								ui.GradientStop{
									color:    color
									position: 1
									opacity:  if dark {
										0.04
									} else {
										0.02
									}
								})
							radius:   11
						}, [])
						key: 'hover-light'
					}
				}
			}
			if selected {
				layers << ui.Element{
					...ui.view('', frame, ui.BoxStyle{ bg: theme.primary, opacity: 0.08, radius: 12 }, [])
					key: 'selected-tint'
				}
			}
			layers << children
			card := ui.Element{
				...ui.view(card_id, card_frame, ui.BoxStyle{
					transparent:   true
					radius:        12
					border_top:    0.5
					border_bottom: 0.5
					border_left:   0.5
					border_right:  0.5
					border_color:  theme.border
				}, layers)
				key: card_id
			}
			$if macos {
				rows << card
			} $else {
				rows << ui.with_hover(card)
			}
		}

		y += card_height + 10
	}
	if rows.len == 0 {
		empty := match app.review.section {
			.revisions { UiText.review_empty_revisions }
			.comments { UiText.review_empty_comments }
			.marks { UiText.review_empty_marks }
		}
		rows << ui.label('', tr(empty), ui.rect(12, 10, width - 24, 22),
			ui.TextStyle{ size: 12, color: theme.muted_foreground })
	}
	section_width := math.max(0, (width - 28) / 3)
	section_height := $if windows { 30.0 } $else { ui.tab_bar_height(.pill, .small) }
	section_font := $if windows { 10.5 } $else { 12.0 }
	short_comments := $if windows { width < 214 } $else { width < 190 }
	tab_theme := sidebar_tab_theme(theme)
	mut controls := []ui.Element{cap: 4}
	for i, section in [ReviewSection.revisions, .comments, .marks] {
		caption := match section {
			.revisions { UiText.review_section_revisions }
			.comments {
				if short_comments {
					UiText.review_section_comments_short
				} else {
					UiText.review_section_comments
				}
			}
			.marks { UiText.review_section_marks }
		}
		selected := app.review.section == section
		button := ui.Element{
			...ui.button('review:section:${section}', tr(caption),
				ui.rect(10 + i * (section_width + 4), 2, section_width, section_height),
				ui.BoxStyle{ bg: tab_theme.primary, radius: section_height / 2, transparent: !selected },
				ui.TextStyle{
					size:  section_font
					align: .center
					color: if selected {
						tab_theme.primary_foreground
					} else {
						tab_theme.muted_foreground
					}
				})
			accessibility_value: if selected { 'selected' } else { '' }
		}
		$if windows {
			controls << windows_review_section(button, selected, theme)
		} $else {
			controls << button
		}
	}
	list_y := section_height + 9
	controls << ui.scroll(review_scroll_id, ui.rect(0, list_y, width, math.max(0, height - list_y)),
		theme.muted, rows)
	return ui.view('review-content', ui.rect(0, 0, width, height), ui.BoxStyle{ transparent: true }, controls)
}
