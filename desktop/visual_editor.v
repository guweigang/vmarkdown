module main

import encoding.html
import math
import strings
import ui

struct VisualEditor {
mut:
	inspected_image         ?LocalObject
	native_selection_active bool
	native_selection_start u64
	native_selection_length u64
	native_selection_block int = -1
	native_line_stable      bool
	replaying_history       bool
	initialized             bool
	active                  int = -1
	pending_lines           int
	selection               VisualSelection
	metrics                 VisualFieldMetrics
	blank                   ?VisualBlank
	vertical_goal           ?VisualVerticalTarget
	history                 VisualEditHistory
}

fn (app &Desktop) visual_id() string {
	return 'visual-editor:${app.id}'
}

fn (app &Desktop) source_caret() int {
	return byte_offset(app.source, app.editor_selection.caret)
}

fn (mut app Desktop) set_source_caret(offset int) {
	app.set_source_selection(offset, offset)
}

fn (mut app Desktop) set_source_selection(start int, end int) {
	app.table_axis_selection = none
	app.visual.inspected_image = none
	anchor := app.source[..clamp_index(start, app.source.len)].len_utf8()
	app.editor_selection = ui.TextSelection{
		anchor: anchor
		caret:  if end == start { anchor } else { app.source[..clamp_index(end, app.source.len)].len_utf8() }
	}
	app.visual.initialized = true
}

fn (app &Desktop) block_for_source() ?int {
	return app.block_for_offset(app.source_caret())
}

fn (app &Desktop) block_for_offset(source int) ?int {
	for i, block in app.preview.visual_blocks {
		if source <= block.spans.last().source_end {
			return i
		}
	}
	if app.preview.visual_blocks.len > 0 {
		return app.preview.visual_blocks.len - 1
	}
	return none
}

fn (app &Desktop) visual_text() string {
	block := app.preview.visual_blocks[app.visual.active] or { return '' }
	return app.preview.doc.text[block.range.start..block.range.end]
}

fn (app &Desktop) sync_visual_editor_text() {
	// A restored value can equal the last declared value while the native
	// control still has newer text. The view diff alone cannot detect this.
	id := app.visual_id()
	if ui.focused_text_area_id() == id {
		text := app.visual_text()
		if ui.text(id) != text {
			ui.set_text(id, text)
		}
	}
}

fn (mut app Desktop) use_visual_selection(commit_whitespace bool) {
	if app.read_only { return }
	id := app.visual_id()
	before := app.visual_text()
	after := ui.text(id)
	selection := desktop_text_selection(id, after)
	if app.promote_visual_prefix(before, after, selection) {
		return
	}
	if blank := app.current_blank() {
		app.type_in_visual_blank(blank, after, selection.caret)
		return
	}
	block := app.preview.visual_blocks[app.visual.active] or {
		if app.preview.doc.text == '' && before != after {
			app.apply_visual_change(VisualChange{ start: app.source.len, end: app.source.len, text: after },
				VisualChange{ text: after }, ui.TextViewRange{}, .paragraph, selection.caret, commit_whitespace)
		}
		return
	}
	frame := app.content_frame(ui.bounds())
	lay := app.preview_layout(frame.width)
	if !block_has_field(block, lay) {
		return
	}
	if before == after {
		app.visual.pending_lines = 0
		app.sync_visual_selection(block, before, selection)
		return
	}
	if after == '' && before != '' && app.erase_visual_block(block) {
		return
	}
	change := visual_change(before, after, selection.caret)
	patch := block.source_change(change, app.source_caret()) or {
		app.reject_visual_change(before)
		return
	}
	app.apply_visual_change(patch, change, block.range, block.kind, selection.caret, commit_whitespace)
}

fn (mut app Desktop) sync_visual_selection(block VisualBlock, text string, selection ui.TextSelection) {
	start := block.range.start + byte_offset(text, selection.anchor)
	end := block.range.start + byte_offset(text, selection.caret)
	if start == end {
		old := app.source_caret()
		if app.editor_selection.anchor == app.editor_selection.caret
			&& old >= block.spans[0].source_start && old <= block.spans.last().source_end
			&& block.rendered_position(old) == end {
			return
		}
		app.set_source_caret(block.source_position(end))
		return
	}
	app.set_source_selection(block.source_position_after_boundary(start), block.source_position(end))
}

fn (mut app Desktop) apply_visual_change(patch VisualChange, change VisualChange, range ui.TextViewRange, kind ui.TextViewNodeKind, caret int, commit_whitespace bool) {
	rendered := app.preview.doc.text
	before := rendered[range.start..range.end]
	left := before[..change.start]
	right := before[change.end..]
	code := kind == .code_block
	active := app.preview.visual_blocks[app.visual.active] or { VisualBlock{} }
	html_text := active.html_text && active.range == range
	if html_text && change.text.contains('\n') {
		app.reject_visual_change(before)
		return
	}
	splits_paragraph := !code && change.text.contains('\n')
	replacement := if code {
		if patch.text.contains('\n') {
			block := app.preview.visual_blocks[app.visual.active] or { return }
			newline := markdown_newline(app.source, patch.start)
			patch.text.replace('\n', newline + block.code_prefix)
		} else {
			patch.text
		}
	} else if html_text {
		html.escape(patch.text, quote: false)
	} else {
		visual_prose_lines(patch.text)
	}
	prefix := if app.source.len > 0 && rendered == '' { '\n\n' } else { '' }
	mut insert := prefix + replacement
	mut source_end := patch.end
	if splits_paragraph && before != '' && change.start == before.len
		&& patch.start == patch.end && kind in [.heading, .paragraph] {
		// Put a paragraph break after any closing inline or heading markers.
		// Keeping the break inside those markers can reinterpret the heading.
		break_before := replacement.index_u8(`\n`)
		source_end = visual_paragraph_end(app.source, patch.end, kind)
		insert = replacement[..break_before] + app.source[patch.end..source_end] +
			replacement[break_before..]
	}
	mut position := patch.start + insert.len
	suffix := app.source[source_end..]
	// An existing single newline after a heading may be sufficient for that
	// heading, but the inserted paragraph needs a blank line before more prose.
	separator := if splits_paragraph && change.start == before.len
		&& range.end < rendered.len && !insert.ends_with('\n') && suffix.starts_with('\n')
		&& !suffix.starts_with('\n\n') {
		'\n'
	} else {
		''
	}
	mut source := app.source[..patch.start] + insert + separator + suffix
	after := left + change.text + right
	if kind in [.paragraph, .heading] && !html_text && !splits_paragraph
		&& (app.try_paragraph_update(source, range, after, position)
			|| app.try_inline_paragraph_update(source, active, patch, change, position)) {
		return
	}
	mut preview := app.edit_preview(source) or {
		app.reject_visual_change(before)
		return
	}
	document_left := rendered[..range.start]
	document_right := rendered[range.end..]
	mut projected := if splits_paragraph { visual_prose_projection(after) } else { after }
	if !code && !html_text && preview.doc.text != document_left + projected + document_right {
		protected, protected_caret := escape_visual_ordered_periods(source, patch.start,
			position, position)
		if protected != source {
			source = protected
			position = protected_caret
			preview = app.edit_preview(source) or {
				app.reject_visual_change(before)
				return
			}
		}
	}
	if change.text == '' && change.end == before.len && kind in [.paragraph, .heading] {
		// Removing the last word can expose whitespace Markdown keeps in
		// source but omits from the rendered line.
		trimmed := after.trim_right(' \t')
		if preview.doc.text == document_left + trimmed + document_right {
			projected = trimmed
		}
	}
	expected := document_left + projected + document_right
	if preview.doc.text != expected {
		draft := change.text.trim_right(' \t\r\n')
		pending := left + draft + right
		projected_pending := if splits_paragraph {
			visual_prose_projection(pending)
		} else {
			pending
		}
		if draft == change.text || preview.doc.text != document_left + projected_pending + document_right {
			app.reject_visual_change(before)
			return
		}
		// An unfinished paragraph is editable in the native field even though
		// Markdown does not yet render it.
		if !commit_whitespace {
			app.visual.pending_lines = change.text.count('\n') + 1
			return
		}
	}
	if kind==.table_cell && app.source.contains(grid_prefix) {
		if pos,cell:=app.table_menu_target() {
			if !grid_writable(app.source,pos,cell) {app.reject_visual_change(before) return}
			updated,at:=grid_refresh(source, position, cell, position) or {
				app.reject_visual_change(before)
				app.record_grid_refresh_failure(pos, err)
				return
			}
			if updated!=source {
				source,position=updated,at
				preview=app.edit_preview(source) or {app.reject_visual_change(before) return}
			}
		}
	}
	app.accept_visual_source(source, preview, position)
	if block := app.preview.visual_blocks[app.visual.active] {
		through_caret := after[..byte_offset(after, caret)]
		rendered_caret := if splits_paragraph {
			visual_prose_projection(through_caret).len
		} else {
			through_caret.len
		}
		desired := range.start + math.min(rendered_caret, projected.len)
		if desired >= block.range.start && desired <= block.range.end {
			// The committed position can distinguish the two sides of a tag.
			if position != block.source_position_after_boundary(desired) {
				app.set_source_caret(block.source_position(desired))
			}
		}
	}
}

fn visual_paragraph_end(source string, offset int, kind ui.TextViewNodeKind) int {
	mut end := source.index_after('\n', offset) or { source.len }
	if kind == .heading && end < source.len {
		start := (source[..offset].last_index('\n') or { -1 }) + 1
		if !source[start..offset].trim_left(' >\t').starts_with('#') {
			next_end := source.index_after('\n', end + 1) or { source.len }
			underline := source[end + 1..next_end].trim(' >\t\r')
			if underline.len > 0 && (underline.trim('=') == '' || underline.trim('-') == '') {
				end = next_end
			}
		}
	}
	return if end > offset && source[end - 1] == `\r` { end - 1 } else { end }
}

fn visual_prose_source(text string) string {
	source := visual_prose_lines(text)
	protected, _ := escape_visual_ordered_periods(source, 0, source.len, source.len)
	return protected
}

fn visual_prose_lines(text string) string {
	escaped := escape_visual_literal(text, false)
	mut source := strings.new_builder(escaped.len)
	for i, ch in escaped {
		if ch == `\n` && (i == 0 || escaped[i - 1] != `\n`) {
			source.write_u8(`\n`)
		}
		source.write_u8(ch)
	}
	return source.str()
}

// A period can start an ordered item only after leading digits. Inspect whole
// source lines because the digits or the period may already be in the file.
fn escape_visual_ordered_periods(source string, start int, end int, caret int) (string, int) {
	if !source.contains_u8(`.`) {
		return source, caret
	}
	mut out := strings.new_builder(0)
	mut copied := 0
	mut position := caret
	mut line_start := markdown_line_start(source, start)
	for line_start <= end && line_start < source.len {
		line_end := source.index_after('\n', line_start) or { source.len }
		line := source[line_start..line_end].trim_right('\r')
		mut body := 0
		for body < line.len {
			prefix := markdown_line_prefix(line[body..])
			if prefix.marker == '' || prefix.body == 0 {
				break
			}
			if prefix.marker.ends_with('.') {
				if marker := line[body..body + prefix.body].index(prefix.marker) {
					period := line_start + body + marker + prefix.marker.len - 1
					if period + 1 >= start {
						out.write_string(source[copied..period])
						out.write_u8(`\\`)
						copied = period
						if period < caret {
							position++
						}
						break
					}
				}
			}
			body += prefix.body
		}
		line_start = line_end + 1
	}
	if copied == 0 {
		return source, caret
	}
	out.write_string(source[copied..])
	return out.str(), position
}

// TextView represents a paragraph boundary by one newline regardless of how
// many blank source lines separate the paragraphs.
fn visual_prose_projection(text string) string {
	lines := text.split('\n')
	if lines.len == 1 {
		return text
	}
	mut projected := []string{cap: lines.len}
	for i, line in lines {
		if i == 0 {
			projected << line.trim_right(' \t\r')
		} else if i == lines.len - 1 {
			projected << line.trim_left(' \t\r')
		} else {
			trimmed := line.trim(' \t\r')
			if trimmed != '' {
				projected << trimmed
			}
		}
	}
	return projected.join('\n')
}

fn (mut app Desktop) reject_visual_change(before string) {
	app.visual.pending_lines = 0
	app.set_status(.visual_edit_source, '')
	ui.set_text(app.visual_id(), before)
}

fn (app &Desktop) restore_visual_selection() {
	$if windows && desktop_native_document ? {
		if windows_native_reveal(app, true) {
			return
		}
	}
	mut selection := ui.TextSelection{}
	if block := app.preview.visual_blocks[app.visual.active] {
		position := app.preview.doc.text[block.range.start..block.rendered_position(app.source_caret())].runes().len
		anchor := block.rendered_position(byte_offset(app.source, app.editor_selection.anchor))
		selection = ui.TextSelection{
			anchor: app.preview.doc.text[block.range.start..anchor].runes().len
			caret:  position
		}
	}
	location, length := ui.code_editor_selection_to_native(app.visual_text(), selection)
	set_visual_native_selection(app.visual_id(), location, length, app.visual.metrics)
}

fn (app &Desktop) refresh_visual_at_scroll() {
	id := ui.text_view_scroll_id(preview_id)
	offset := ui.scroll_offset(id)
	ui.refresh()
	if offset != ui.scroll_offset(id) {
		ui.scroll_to_offset(id, offset)
	}
}

fn visual_text_style(item ui.TextViewItem, colors ui.TextViewColors) ui.TextStyle {
	base := ui.TextStyle{
		color:         match item.role {
			.link { colors.link }
			.muted { colors.muted }
			.code, .code_block { colors.code }
			else { colors.foreground }
		}
		font_family:   if item.mono { 'monospace' } else { $if macos {item.family} $else {''} }
		size:          item.size
		bold:          item.bold
		italic:        item.italic
		underline:     item.underline
		strikethrough: item.strike
		lines:         0
		valign:        .top
	}
	$if macos { if item.ink != 0 && !item.mono { return ui.TextStyle{...base,color:colors.paper_ink(item.ink)} } }
	return base
}

fn (mut app Desktop) visual_controls(lay ui.TextViewLayout, inset f64, frame ui.Rect, colors ui.TextViewColors, marks []ReviewDecoration) []ui.Element {
	mut controls := []ui.Element{}
	app.visual.metrics = VisualFieldMetrics{}
	if app.active_table_axis_selection() != none { return controls }
	if app.current_blank() != none {
		if field := app.blank_field(lay, inset, colors) {
			return [field]
		}
	}
	if lay.document.text == '' && app.editing_surface() {
		// An image or thematic break can occupy the page without contributing
		// any text. Place the insertion field below the rendered content.
		if app.paged {
			s := app.sheets
			mut top := s.origin(math.max(0, s.count - 1)) + s.top
			for item in lay.items { top = math.max(top, item.frame.y + item.frame.height) }
			controls << ui.text_area_without_scroll(app.visual_id(), '', ui.rect(inset + s.left - 5, top, s.body_width + 10, 32), ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: lay.style.font_size, color: colors.foreground, valign: .top, lines: 0 })
			return controls
		}
		y := if lay.items.len > 0 { math.max(reader_padding, lay.height) } else { reader_padding }
		controls << ui.Element{
			...ui.text_area_without_scroll(app.visual_id(), '',
				ui.rect(inset + reader_padding - 5, y, lay.width - 2 * reader_padding,
					math.max(32, frame.height - y)), ui.BoxStyle{ bg: colors.background },
				ui.TextStyle{ size: 16, color: colors.foreground, valign: .top, lines: 0 })
			accessibility_label: tr(.rendered_editor)
		}
		return controls
	}
	if app.reading_surface() && app.search_highlight == none && app.visual.selection.range() == none
		&& !app.visual.selection.pressed {
		if caret := app.rendered_caret() {
			for item in lay.items {
				if item.kind == .text && item.container == -1 && item.rendered_start >= 0
					&& caret >= item.rendered_start && caret <= item.rendered_end {
					dx := ui.measure_text_width(lay.document.text[item.rendered_start..caret],
						visual_text_style(item, colors))
					controls << ui.view('', ui.rect(inset + item.text_x + dx, item.frame.y + 2,
						1.5, item.frame.height - 4), ui.BoxStyle{ bg: colors.link }, [])
					break
				}
			}
		}
	}
	blocks := app.preview.visual_blocks
	$if macos {
		if app.passage_input_available() {
			controls << app.passage_input(lay, inset, frame, colors)
		}
	}
	if app.editing_surface() && app.visual.selection.range() == none && !app.visual.selection.dragged {
		if block := blocks[app.visual.active] {
			if field := app.visual_field(block, lay, inset, colors, marks, frame.height) {
				controls << field
			}
		}
	}
	return controls
}

fn (mut app Desktop) visual_field(block VisualBlock, lay ui.TextViewLayout, inset f64, colors ui.TextViewColors, marks []ReviewDecoration, viewport_height ...f64) ?ui.Element {
	mut runs := []ui.TextRun{}
	mut underlines := app.preview.underlines.clone()
	for mark in marks {
		if mark.kind == .underline {
			underlines << mark.range
		}
	}
	mut first := ui.TextViewItem{}
	mut last := ui.TextViewItem{}
	mut found := false
	mut end := block.range.start
	mut gaps := []VisualRunGap{}
	mut geometry_items := []ui.TextViewItem{}
	viewport := viewport_height[0] or { lay.height }
	geometry_top := app.preview_mount_y - viewport
	geometry_bottom := app.preview_mount_y + 2 * viewport
	mut wrap_start := 0
	mut wrap_width := 0.0
	mut syntax := CodeSyntax{}
	syntax_theme := ui.code_editor_theme(desktop_is_dark())
	if block.kind == .code_block {
		for entry in app.preview.code_syntax.values() {
			if entry.start == block.range.start && entry.end == block.range.end {
				syntax = entry
				break
			}
		}
	}
	for item in lay.items {
		empty_code_line := block.kind == .code_block && item.role == .code_block
			&& item.rendered_end == item.rendered_start && item.text == ''
		if item.kind != .text || item.container != -1 || item.rendered_start < end
			|| item.rendered_end > block.range.end
			|| (!empty_code_line && item.rendered_end <= item.rendered_start) {
			continue
		}
		if !found {
			first = item
			found = true
		} else if last.line == item.line && last.rendered_end == item.rendered_start {
			gap := item.text_x - last.text_x - last.advance
			if gap > 0.5 {
				gaps << VisualRunGap{ offset: last.rendered_end - block.range.start, points: gap }
			}
		} else if last.line != item.line {
			if wrap_start == 0 {
				wrap_start = item.rendered_start - block.range.start
			}
			last_line := lay.lines[last.line]
			wrap_width = math.max(wrap_width, last.text_x + last.advance - last_line.frame.x)
		}
		style := visual_text_style(item, colors)
		$if macos {
			if item.frame.y < geometry_bottom && item.frame.y + item.frame.height > geometry_top {
				geometry_items << item
			}
		}
		runs << underlined_text_runs(lay.document.text, end, item.rendered_end, style, underlines)
		end = item.rendered_end
		last = item
	}
	if !found {
		return none
	}
	line := lay.lines[first.line] or { return none }
	text := lay.document.text[block.range.start..block.range.end]
	mut field_left:=line.frame.x
	mut field_right:=field_left+line.frame.width
	if block.kind==.paragraph && app.source.contains(format_prefix) {
		for row in lay.lines[first.line..last.line+1] {
			field_left=math.min(field_left,row.frame.x)
			field_right=math.max(field_right,row.frame.x+row.frame.width)
		}
	}
	// A right-aligned number can end exactly at a fractional column edge.
	// Give TextKit room for glyph rounding without moving the first glyph.
	if block.kind == .table_cell && first.line == last.line {
		field_right = math.max(field_right, math.ceil(last.text_x + last.advance) + 2)
	}
	indent := math.max(0, first.text_x - field_left)
	// The AppKit overlay and the rendered labels share the document's
	// pixel-snapped baseline. Start the overlay on the same point grid.
	field_y := $if macos { math.round(first.frame.y) } $else { first.frame.y }
	mut caret_rows := []VisualCaretRow{}
	for row in lay.lines[first.line..last.line + 1] {
		if row.container == -1 && row.frame.height > 0 {
			caret_rows << VisualCaretRow{
				top:      row.frame.y - field_y
				height:   row.frame.height
				baseline: row.baseline - field_y
			}
		}
	}
	app.visual.metrics = VisualFieldMetrics{
		caret_rows:   caret_rows
		glyphs:       visual_native_glyphs(geometry_items, colors, text, block.range.start,
			first.line, field_left - 5)
		line_height:  line.frame.height
		tab_interval: if block.kind == .code_block {
			4 * code_layout_space_width(first.size, lay.style.code_family)
		} else {
			0.0
		}
		baseline:     line.baseline
		indent:       indent
		wrap_start:   wrap_start
		wrap_width:   wrap_width
		gaps:         gaps
	}
	style := visual_text_style(first, colors)
	deleted := marks.any(it.deletion && it.range.start < block.range.end
		&& it.range.end > block.range.start)
	if block.kind == .paragraph && first.role == .foreground && !style.bold && !style.italic
		&& !style.underline && !style.strikethrough && !first.mono && !deleted && runs.all(it.style == style) {
		// The native field already has the right base style. Declaring its
		// live text again as rich runs would replace storage on every edit and
		// interfere with the native undo history.
		runs.clear()
	} else if syntax.source_spans.len > 0 {
		// Highlight the original code bytes, independently of visual soft wraps
		// or the tab expansion TextView applies to its labels.
		runs.clear()
		for span in code_color_slices(syntax.source_spans, 0, text.len) {
			runs << underlined_text_runs(lay.document.text, syntax.start + span.start,
				syntax.start + span.end, ui.TextStyle{
					...style
					color: syntax_theme.token_style(span.kind, style).color
				}, underlines)
		}
	}
	if deleted {
		runs = review_deleted_text_runs(runs, block.range.start, marks, desktop_is_dark())
	}
	editor_id := app.visual_id()
	// Fast typing can advance Markdown without rebuilding this field. If a
	// later draft triggers a rebuild, keep the native text (including trailing
	// whitespace) instead of replacing it with the last committed Markdown.
	field_text := $if macos {
		if app.visual.pending_lines > 0 && native_text_view(editor_id) != none {
			ui.text(editor_id)
		} else {
			text
		}
	} $else {
		text
	}
	return ui.Element{
		...ui.rich_text_area_without_scroll(editor_id, field_text, runs,
			ui.rect(inset + field_left - 5, field_y,
				field_right - field_left + 10, math.max(style.size * 1.5, last.frame.y + last.frame.height - field_y + f64(app.visual.pending_lines) * style.size * 1.5)),
			ui.BoxStyle{ transparent: true }, ui.TextStyle{
				...style
				// vlang/ui reapplies the declared paragraph style on refresh.
				// Keep the leading inline-code padding on the first visual line.
				first_line_indent: if text.contains('\n') { 0.0 } else { indent }
			})
		accessibility_label: tr(.rendered_editor)
	}
}

struct VisualRunGap {
	offset int
	points f64
}

struct VisualCaretRow {
	top      f64
	height   f64
	baseline f64
}

struct VisualFieldMetrics {
	caret_rows   []VisualCaretRow
	glyphs       []VisualGlyph
	line_height  f64
	tab_interval f64
	baseline     f64 // In document coordinates, like the native field's frame.
	indent       f64
	wrap_start   int
	wrap_width   f64
	gaps         []VisualRunGap
}

fn (mut app Desktop) reveal_visual_caret() {
	frame := app.content_frame(ui.bounds())
	if app.uses_reader_pages() {
		if caret := app.rendered_caret() {
			range := ui.TextViewRange{ start: caret, end: caret }
			layout := app.reader_layout_for_range(frame, range)
			scroll := ui.text_view_scroll_id(preview_id)
			if offset := ui.text_view_reveal_offset(layout, caret, caret, 0, frame.height, app.preview_y) {
				app.preview_y = offset
				app.reader_scroll = none
				ui.refresh()
				ui.scroll_to_offset(scroll, app.preview_y)
			}
		}
		return
	}
	lay := app.preview_layout(frame.width)
	scroll := ui.text_view_scroll_id(preview_id)
	if app.current_blank() != none {
		for item in lay.items {
			if item.alt == visual_blank_id {
				ui.scroll_to_rect(scroll, item.frame.x, item.frame.y, item.frame.width,
					item.frame.height)
				return
			}
		}
	}
	caret := app.rendered_caret() or { return }
	app.reveal_sheet_x(lay, caret, frame.width)
	if offset := ui.text_view_reveal_offset(lay, caret, caret, 0, frame.height, ui.scroll_offset(scroll)) {
		ui.scroll_to_offset(scroll, offset)
	}
}

fn (app &Desktop) rendered_caret() ?int {
	if !app.visual.initialized {
		return none
	}
	source := app.source_caret()
	for anchor, offset in app.preview.anchor_source {
		if offset == source {
			if range := app.preview.anchors[anchor] {
				return range.start
			}
		}
	}
	i := app.block_for_offset(source)?
	block := app.preview.visual_blocks[i]
	return block.rendered_position(source)
}

fn block_has_field(block VisualBlock, lay ui.TextViewLayout) bool {
	return lay.items.any(it.kind == .text && it.container == -1
		&& it.rendered_start >= block.range.start && it.rendered_end <= block.range.end
		&& it.rendered_start < it.rendered_end)
}

// Choose a block that can actually host an NSTextView before refreshing the
// screen. A mapped block inside a sideways-scrolling table does not have an
// editor field, and trying to focus its missing field silently does nothing.
fn (mut app Desktop) prepare_visual_editor() {
	blocks := app.preview.visual_blocks
	app.visual.active = -1
	if app.current_blank() != none || blocks.len == 0 {
		return
	}
	desired := app.block_for_source() or { 0 }
	frame := app.content_frame(ui.bounds())
	layout := app.preview_layout(frame.width)
	index := editable_visual_block(blocks, layout, desired) or { return }
	app.visual.active = index
	if index != desired || !app.visual.initialized {
		app.set_source_caret(blocks[index].spans[0].source_start)
	}
}

fn editable_visual_block(blocks []VisualBlock, layout ui.TextViewLayout, desired int) ?int {
	for i in desired .. blocks.len {
		if block_has_field(blocks[i], layout) {
			return i
		}
	}
	for i := desired - 1; i >= 0; i-- {
		if block_has_field(blocks[i], layout) {
			return i
		}
	}
	return none
}
