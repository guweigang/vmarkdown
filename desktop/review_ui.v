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
	proposals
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
	decisions     DecisionHistory
	simple        bool
	filter        ReviewFilter
	author_filter string
	ai_only       bool
	expanded      string
	section       ReviewSection
	selected_id   string
	hovered_card  string
	loaded        bool
	entries       []ReviewEntry
	target        ?ui.TextViewRange
	tracking      bool
	author        string
	projection    ?ReviewProjection
	edit_history  ReviewEditHistory
	draft         ?ReviewDraft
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
	$if macos {
		account := account_display_name()
		if account != '' { return account }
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
	if window.current().read_only && !review_view_action(action) { return true }
	if action == 'review:author' {
		$if macos {
			if name := review_prompt(tr(.review_author), '', window.author_name()) {
				window.review_author = name.trim_space()
			}
		}
		return true
	}
	mut app := window.current()
	$if macos {
  if action.starts_with('review:ai:') {
   window.proposal_action(action) or {ui.alert(tr(.review_title),err.msg())}
   return true
  }
 }
 if action == 'review:show' {
		window.show_review_tab(mut app)
		return true
	}
	if action.starts_with('review:section:') {
		section := match action.all_after('review:section:') {
			'comments' { ReviewSection.comments }
			'marks' { ReviewSection.marks }
   'proposals' { ReviewSection.proposals }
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
		ui.alert(tr(.review_title), tr(.review_save_first))
		return true
	}
	if action in ['review:next', 'review:previous'] {
		if id := next_review(app.review_rows(), app.review.selected_id, action == 'review:previous') {
			window.perform_review_action(mut app, 'review:locate:' + id) or {
				ui.alert(tr(.review_title), err.msg())
				return true
			}
			app.select_review_section(app.review.section)
			reveal_review_view('review-card:' + id)
		}
		return true
	}
	if action == 'review:reset-filter' {
		app.review.clear_filters()
		ui.scroll_to_offset(review_scroll_id, 0)
		ui.refresh()
		return true
	}
	if action.starts_with('review:expand:') {
		id := action.all_after('review:expand:')
		app.review.expanded = if app.review.expanded == id { '' } else { id }
		ui.refresh()
		return true
	}
	$if macos {
		if action in ['review:display', 'review:filter', 'review:original', 'review:final', 'review:all',
			'review:simple'] {
			window.review_options(mut app, action) or { ui.alert(tr(.review_title), err.msg()) }
			return true
		}
	}
	if action == 'review:track' {
		if visual_has_marked_text() { return true }
		app.capture_view()
		if !app.review.tracking && app.dirty() {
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
		$if desktop_ui_test ? {
			eprintln('Review action ${action} failed: ${err.msg()}')
		}
		ui.alert(tr(.review_title), err.msg())
	}
	ui.refresh()
	return true
}

fn (mut app Desktop) select_review_section(section ReviewSection) {
	if app.review.section != section {
		app.review.ai_only = false
		app.review.section = section
		app.review.hovered_card = ''
		app.sidebar_offsets[int(SidebarTab.review)] = 0
		ui.scroll_to_offset(review_scroll_id, 0)
	}
	app.select_sidebar_tab(.review)
}

fn (mut window DesktopWindow) perform_review_action(mut app Desktop, action string) ! {
	if app.read_only && !review_view_action(action) { return error(tr(.read_only_mode)) }
	$if macos {
		if action in ['review:batch', 'review:undo-decision', 'review:redo-decision'] || action.starts_with('review:accept:') || action.starts_with('review:reject:') || action.starts_with('review:reanchor:') {
			window.manage_decision(mut app, action)!
			return
		}
	}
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
			original := read_desktop_document(app.path)!
			if original.text != app.original.text {
				accepted = original
			}
		}
	} else if action.starts_with('review:resolve:') || action.starts_with('review:reopen:') {
		id := action.all_after_last(':')
		if draft := app.review.draft {
			if draft.entry_id == id { return error(tr(.review_draft_pending)) }
		}
		entry := app.review.entries[review_index(app.review.entries, id)!]
		author := if action.starts_with('review:resolve:') { window.author_name() } else { '' }
		$if macos {
            if id.starts_with('online-') {
                online_send(id,'','',if action.starts_with('review:reopen:') { 2 } else { 1 })!
                return
            }
        }
        resolve_thread(store, app.path, entry, author)!
		app.review.expanded = ''
		if app.review.selected_id == id {
			app.review.target = none
			app.review.selected_id = ''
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
		original := read_desktop_document(app.path)!
		accept_review(store, app.path, original, action.all_after('review:accept:')) or {
			// The document may have been written even if updating the store failed.
			if written := read_desktop_document(app.path) {
				if written.text != app.original.text {
					window.load_review_entries(mut app) or {}
					app.update_review_document(written) or {}
					app.refresh_revision_projection()
				}
			}
			return err
		}
		accepted = read_desktop_document(app.path)!
	} else if action.starts_with('review:locate:') {
		id := action.all_after('review:locate:')
		if app.dirty() && !app.read_only {
			return error(tr(.review_save_first))
		}
		snapshot := store.load(app.path)!
		entry := snapshot.entries[review_index(snapshot.entries, id)!]
		range := app.review_entry_range(entry) or { return error(tr(.review_unlocated)) }
		app.review.selected_id = id
		app.show_review_target(range)
		ui.refresh()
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
	if snapshot.staged {
		window.review_store.save(app.path, snapshot)!
		snapshot = window.review_store.load(app.path)!
	}
	if snapshot.entries.any(it.state == .applying) {
		snapshot = recover_review(window.review_store, app.path, read_desktop_document(app.path)!.text)!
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

fn review_card_actions(entry ReviewEntry, voting bool, can_accept bool, width f64, y f64, theme ui.ComponentTheme) []ui.Element {
	mut actions := []ui.Element{}
	gap := 4.0
	button_width := if can_accept || entry.kind == .comment {
		math.min(58.0, math.max(0, (width - 24 - 2 * gap) / 3))
	} else {
		58.0
	}
	size := if button_width < 45 { 11.0 } else { 12.0 }
	if !entry.kind.is_mark() && entry.resolved_by == '' {
		actions << ui.button('review:reply:${entry.id}', tr(.review_reply),
			ui.rect(8, y, button_width, 26), ui.BoxStyle{ transparent: true },
			ui.TextStyle{ size: size, color: theme.muted_foreground })
	}
	if entry.kind == .comment {
		done := entry.resolved_by != ''
		cmd := if done { 'reopen' } else { 'resolve' }
		title := tr(if done { .review_reopen } else { .review_resolve })
		caption := if button_width < 48 {
			if done { '↺' } else { '✓' }
		} else {
			title
		}
		if done {
			actions << review_tool('review:expand:' + entry.id, '… ' + entry.replies.len.str(), tr(.review_reply),
				ui.rect(8, y, button_width, 26), theme, false)
		}
		actions << review_tool('review:' + cmd + ':' + entry.id, caption, title,
			ui.rect((width - button_width) / 2, y, button_width, 26), theme, true)
	}
	if entry.state != .applying && !entry.id.starts_with('online-') {
		reject := entry.kind == .replacement && entry.state == .pending
		action := if reject { 'reject' } else { 'delete' }
		label := if voting && reject {if (unsafe { desktop }).preferences.chinese() {'反对'}else{'No'}}else{tr(if reject { .review_reject } else { .review_delete })}
		x := width - 12 - button_width - if can_accept { button_width + gap } else { 0.0 }
		actions << ui.button('review:${action}:${entry.id}', label, ui.rect(x, y, button_width, 26),
			ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: size, color: theme.muted_foreground })
	}
	if can_accept {
		button := ui.button('review:accept:${entry.id}', if voting {if (unsafe { desktop }).preferences.chinese() {'赞成'}else{'Yes'}}else{tr(.review_accept)},
			ui.rect(width - 12 - button_width, y, button_width, 26),
			ui.BoxStyle{ bg: theme.background, radius: 5 },
			ui.TextStyle{ size: size, color: theme.foreground, bold: true })
		$if windows {
			palette := windows_review_palette(desktop_is_dark())
			actions << windows_surface_button(button,
				windows_panel_box(theme.primary, theme.primary, 4), palette.accent_fg, true)
		} $else $if macos {
			actions << primary_action_button(button, theme)
		} $else {
			actions << if button_width >= 48 { ui.with_native_style(button) } else { button }
		}
	}
	return actions
}

// A CJK sentence can be a single word to the space-based wrapper. Fit
// oversized runs to the card instead of letting AppKit ellipsize the edit.
fn review_card_lines(text string, style ui.TextStyle, width f64) []string {
	mut result := []string{}
	limit := math.max(1, width - 4)
	for line in ui.wrap_text_to_width(text, style, limit) {
		if ui.measure_text_width(line, style) <= limit {
			result << line
			continue
		}
		runes := line.runes()
		mut start := 0
		for start < runes.len {
			mut lo := start + 1
			mut hi := runes.len
			for lo < hi {
				mid := (lo + hi + 1) / 2
				if ui.measure_text_width(runes[start..mid].string(), style) <= limit {
					lo = mid
				} else {
					hi = mid - 1
				}
			}
			result << runes[start..lo].string()
			start = lo
		}
	}
	return result
}

fn review_card_text(text string, x f64, y f64, width f64, style ui.TextStyle) ui.Element {
	lines := review_card_lines(text, style, width)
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

fn review_card_diff(before string, after string, frame ui.Rect, theme ui.ComponentTheme, dark bool, wrap ...bool) ui.Element {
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
		if wrap.len > 0 && wrap[0] {
			text := review_card_text(passage, 24, y, frame.width - 31, ui.TextStyle{ size: 12, color: color })
			children << text
			y += text.frame.height + 3
			continue
		}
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
	visible := app.review_rows()
 $if macos { if app.review.section == .proposals { rows << app.proposal_cards(width,theme) } }
	for row in visible {
		entry := row.entry
		located := row.position != max_int
		can_locate := located && entry.state == .pending
		state := match entry.state {
			.accepted { tr(.review_accepted) }
			.rejected { tr(.review_rejected) }
			.applying { tr(.review_conflict) }
			.pending {
				if entry.resolved_by != '' {
					tr(.review_resolved) + ' · ' + entry.resolved_by
				} else if row.overlap {
					tr(.revision_overlap)
				} else if located {
					''
				} else {
					tr(.review_unlocated)
				}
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
		metadata := if entry.ai_suggestion() && entry.message.contains(' · ') {
			entry.message.all_before(' · ') + if state == '' { '' } else { ' · ' + state }
		} else if state == '' {
			title
		} else {
			'${title} · ${state}'
		}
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
			diff := review_card_diff(before, after, ui.rect(12, content_y, content_width, 0), theme, dark, entry.ai_suggestion())
			children << diff
			content_y += diff.frame.height
			if entry.ai_suggestion() && entry.message != '' {
				reason := if entry.message.contains(' · ') {
					entry.message.all_after(' · ')
				} else {
					entry.message
				}
				mut details:=[reason]
    if entry.ai_group!='' {
     if app.native_round!='' {details<<if (unsafe { desktop }).preferences.chinese() {'副本 · 仅记录意见'}else{'Copy · Vote only'}}
     if entry.ai_votes.len>0 || entry.ai_decider!='' {details<<entry.opinions((unsafe { desktop }).preferences.chinese())}
    }
    explanation := review_card_text(details.join(' · '), 12, content_y + 4, content_width, ui.TextStyle{ size: 11, color: theme.muted_foreground })
				children << explanation
				content_y += explanation.frame.height + 6
			}
		} else {
			children << ui.view('', ui.rect(13, content_y + 2, 2, 13),
				ui.BoxStyle{ bg: review_accent(entry.kind, dark), opacity: 0.55, radius: 1 }, [])
			children << ui.with_tooltip(ui.label('', entry.anchor.exact, ui.rect(19, content_y, content_width - 7, quote_height),
				ui.TextStyle{ size: 11, color: theme.muted_foreground }), entry.anchor.exact)
			content_y += quote_height + 3
			if entry.kind == .comment && entry.message != '' {
				body := review_card_text(entry.message, 12, content_y + 2, content_width,
					ui.TextStyle{ size: 13, color: theme.foreground })
				children << body
				content_y += body.frame.height + 2
			}
		}
		collapsed := entry.resolved_by != '' && app.review.expanded != entry.id
		for reply in entry.replies {
			if collapsed { break }
			content_y += 9
			children << ui.label('', reply.author, ui.rect(23, content_y, row_width - 61, reply_height),
				ui.TextStyle{ size: 11, bold: true, color: theme.muted_foreground })
			body := review_card_text(reply.text, 23, content_y + reply_height, content_width - 11,
				ui.TextStyle{ size: 12, color: theme.foreground })
			children << body
			children << ui.view('', ui.rect(13, content_y + 2, 1, body.frame.height + 11),
				ui.BoxStyle{ bg: theme.border }, [])
			if !entry.id.starts_with('online-') || reply.id.len != 64 {
				children << ui.with_tooltip(ui.Element{
					...ui.button('review:delete-reply:${entry.id}:${reply.id}', '×',
						ui.rect(row_width - 28, content_y - 1, 20, 18), ui.BoxStyle{ transparent: true },
						ui.TextStyle{ size: 12, color: theme.muted_foreground })
					accessibility_label: tr(.review_delete_reply)
				}, tr(.review_delete_reply))
			}
			content_y += reply_height + body.frame.height
		}
		$if macos {
			if entry.kind == .replacement && entry.state == .pending && (!located || row.overlap) {
				children << review_tool('review:reanchor:' + entry.id, tr(.revision_reanchor), tr(.revision_reanchor), ui.rect(10, content_y + 5, row_width - 20, 25), theme, true)
				content_y += 30
			}
		}
		children << review_card_actions(entry, app.native_round!="" && entry.ai_group!="", can_locate && entry.kind == .replacement, row_width,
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
		if app.review.ai_only || app.review.filter != .all || app.review.author_filter != '' {
			rows << review_tool('review:reset-filter', tr(.review_reset_filter), tr(.review_reset_filter), ui.rect(8, 40, width - 16, 26), theme, true)
		}
		empty := match app.review.section {
			.revisions { UiText.review_empty_revisions }
			.comments { UiText.review_empty_comments }
			.marks, .proposals { UiText.review_empty_marks }
		}
		rows << ui.label('', if rows.len > 0 { tr(.review_no_match) } else { tr(empty) }, ui.rect(12, 10, width - 24, 22),
			ui.TextStyle{ size: 12, color: theme.muted_foreground })
	}
	window := unsafe { desktop }
	config := review_section_tabs(width, app.review.section, theme, window.preferences.chinese(), app.agent.turns.any(it.changes.len > 0))
	mut controls := []ui.Element{cap: config.items.len + 1}
	$if macos {
		// Keep the review modes within the pane's own segmented track.
		track := ui.rect(config.frame.x - 2, config.frame.y - 2, config.frame.width + 4,
			config.frame.height + 4)
		controls << ui.view('review-section-track', track, ui.BoxStyle{
			bg:     theme.background
			radius: track.height / 2
		}, [])
	}
	if layout := ui.tab_bar_layout(config) {
		for i, tab in layout.tabs {
			item := config.items[i]
			selected := item.id == config.state.selected
			frame := ui.rect(config.frame.x + layout.strip.x + tab.x,
				config.frame.y + layout.strip.y + tab.y, tab.width, tab.height)
			button := ui.Element{
				...ui.button(item.action_id, item.label, frame, ui.BoxStyle{
					bg:          config.theme.primary
					radius:      frame.height / 2
					transparent: !selected
				}, ui.TextStyle{
					size:  ui.component_metrics(config.size).font_size
					align: .center
					color: if selected {
						config.theme.primary_foreground
					} else {
						config.theme.muted_foreground
					}
				})
				image_path:          if item.icon != '' { 'symbol:${item.icon}' } else { '' }
				button_image_size:   14
				tooltip:             item.tooltip
				accessibility_label: item.accessibility_label
				accessibility_value: if selected { 'selected' } else { '' }
			}
			$if windows {
				controls << windows_review_section(button, selected, theme)
			} $else {
				controls << button
			}
		}
	}
	mut list_y := config.frame.y + config.frame.height + 5
	$if macos {
		if app.review.section != .proposals {
		controls << app.review_tools(visible, width, list_y, theme, window.preferences.chinese())
		list_y += review_tools_height
  }
		if app.review.section == .revisions {
			controls << app.decision_tools(width, list_y, theme)
			list_y += 38
		}
	}
	controls << ui.scroll(review_scroll_id, ui.rect(0, list_y, width, math.max(0, height - list_y)),
		theme.muted, rows)
	return ui.view('review-content', ui.rect(0, 0, width, height), ui.BoxStyle{ transparent: true }, controls)
}

fn review_section_tabs(width f64, selected ReviewSection, theme ui.ComponentTheme, chinese bool, proposals ...bool) ui.TabBarConfig {
	mut items := []ui.TabBarItem{cap: 3}
	mut sections := [ReviewSection.revisions, .comments, .marks]
 $if macos {if selected == .proposals || (proposals.len>0 && proposals[0]) {sections << ReviewSection.proposals}}
 for section in sections {
		key := match section {
			.revisions { UiText.review_section_revisions }
			.comments { UiText.review_section_comments }
			.marks, .proposals { UiText.review_section_marks }
		}
		caption := if section == .proposals { "AI" } else { translated(key, chinese) }
		items << ui.TabBarItem{
			id:                  section.str()
			label:               caption
			action_id:           'review:section:${section}'
			accessibility_label: caption
		}
	}
	config := ui.TabBarConfig{
		id:                  'review-sections'
		frame:               ui.rect(10, $if macos { 6.0 } $else { 2.0 },
			math.max(0, width - 20), ui.tab_bar_height(.pill, .small))
		state:               ui.TabBarState{ selected: selected.str() }
		items:               items
		variant:             .pill
		size:                .small
		fill:                true
		animate:             false
		theme:               sidebar_tab_theme(theme)
		accessibility_label: translated(.review_title, chinese)
	}
	return fit_sidebar_tabs(config, ['arrow.2.squarepath', 'text.bubble', 'bookmark', 'sparkles'])
}
