module main

import math
import ui

struct SlashMenu {
	position int
mut:
	end   int
	query string
	group int = -1
	row   int
}

fn (menu SlashMenu) length() int {
	if menu.query != '' {
		return slash_matches(menu.query).len
	}
	return if menu.group < 0 { slash_groups.len } else { slash_groups[menu.group].entries.len }
}

fn (mut app Desktop) update_slash_edit(before string, open_menu bool) {
	if before == app.source {
		return
	}
	if mut snippet := app.snippet {
		app.snippet = if snippet.rebase(before, app.source) {
			?MarkdownSnippet(snippet)
		} else {
			none
		}
	}
	if !open_menu || app.review.tracking || app.mode != .edit {
		app.slash_menu = none
		return
	}
	text := app.visual_text()
	if mut menu := app.slash_menu {
		app.slash_menu = none
		if !text.starts_with('/') || text.contains('\n') || menu.position >= app.source.len
			|| menu.end > before.len || app.source[menu.position] != `/` {
			return
		}
		end := visual_paragraph_end(app.source, menu.position, .paragraph)
		if app.source[..menu.position] != before[..menu.position] || app.source[end..] != before[menu.end..] {
			return
		}
		query := text[1..].trim_space()
		if menu.query != query {
			menu.query = query
			menu.group = -1
			menu.row = 0
		}
		menu.end = end
		app.slash_menu = menu
		return
	}
	if text != '/' {
		return
	}
	at := app.source_caret() - 1
	if at < 0 || app.source[at] != `/` || markdown_line_start(app.source, at) != at
		|| app.source[..at] + app.source[at + 1..] != before {
		return
	}
	app.slash_menu = SlashMenu{ position: at, end: at + 1 }
}

fn handle_slash_key(code ui.KeyCode, shift bool) bool {
	mut window := unsafe { desktop }
	mut app := window.current()
	if code==.escape && app.paint_design!=none {app.paint_design=none ui.refresh() return true}
	if menu := app.table_menu {
		if step := ui.dropdown_menu_key(menu.cell.menu_items(), menu.state, ui.KeyEvent{ code: code, shift: shift }) {
			window.update_table_menu(menu, step)
			return true
		}
	}
	if app.mode == .edit && ui.focused_text_area_id() == app.visual_id() {
		if mut menu := app.slash_menu {
			if shift {
				app.slash_menu = none
				ui.refresh()
				return false
			}
			match code {
				.escape {
					app.slash_menu = none
				}
				.up, .down {
					count := menu.length()
					if count == 0 {
						return true
					}
					direction := if code == .up { -1 } else { 1 }
					menu.row = (menu.row + direction + count) % count
					app.slash_menu = menu
				}
				.left {
					if menu.query != '' {
						return false
					}
					app.return_from_slash_group(menu)
				}
				.right, .enter, .kp_enter {
					if code == .right && menu.query != '' {
						return false
					}
					if menu.length() == 0 {
						app.slash_menu = none
						ui.refresh()
						return false
					}
					if code != .right || menu.group < 0 {
						app.choose_slash_entry(menu, menu.row)
					}
					return true
				}
				.tab { return true }
				else { return false }
			}
			ui.refresh()
			return true
		}
	}
	$if macos {
		if shift && window.shift_table_range(code) { return true }
	}
	if code == .tab && app.snippet != none {
		return app.advance_slash_field(shift)
	}
	if code == .tab {
		if window.table_input(shift,'') { return true }
		if shift_visual_list_item(shift) {
			return true
		}
		// A literal leading tab would start an indented Markdown code block.
		if app.mode == .edit && ui.focused_text_area_id() == app.visual_id()
			&& !visual_has_marked_text() {
			if blank := app.current_blank() {
				return blank.kind != .code_block
			}
			if block := app.preview.visual_blocks[app.visual.active] {
				$if macos {if !shift && block.kind==.paragraph && app.insert_design_tab() {return true}}
				return block.kind != .code_block
			}
			return true
		}
		return false
	}
	if code == .escape && !shift && app.snippet != none && app.mode != .preview {
		id := if app.mode == .source { app.editor_text_id() } else { app.visual_id() }
		if ui.focused_text_area_id() == id {
			app.capture_view()
			app.finish_slash_snippet(app.source_caret())
			return true
		}
	}
	return false
}

fn (mut app Desktop) return_from_slash_group(menu SlashMenu) {
	app.slash_menu = if menu.group < 0 {
		none
	} else {
		?SlashMenu(SlashMenu{ ...menu, row: menu.group, group: -1 })
	}
}

fn (mut app Desktop) choose_slash_entry(menu SlashMenu, row int) {
	if row < 0 || row >= menu.length() {
		return
	}
	if menu.query == '' && menu.group < 0 {
		app.slash_menu = SlashMenu{ ...menu, group: row, row: 0 }
		ui.refresh()
		return
	}
	app.slash_menu = none
	position := menu.position
	if position >= app.source.len || menu.end <= position || menu.end > app.source.len
		|| app.source[position] != `/` || app.review.tracking {
		ui.refresh()
		return
	}
	chinese := unsafe { desktop }.preferences.chinese()
	line_break := if app.source.contains('\r\n') { '\r\n' } else { '\n' }
	entry := if menu.query != '' {
		slash_matches(menu.query)[row]
	} else {
		slash_groups[menu.group].entries[row]
	}
	template, snippet := expand_slash_template(entry.pattern, position, line_break, chinese)
	head := app.source[..position] + template
	tail := app.source[menu.end..]
	if snippet.fields.len == 0 {
		separator := line_break.repeat(2)
		if app.open_visual_blank(head + separator + tail, head.len + separator.len, -1) {
			app.snippet = none
			ui.refresh()
			app.restore_visual_selection()
			app.reveal_visual_caret()
			return
		}
	}
	source := head + tail
	preview := build_preview(source) or {
		ui.refresh()
		return
	}
	app.accept_visual_source(source, preview, position)
	app.snippet = if snippet.fields.len > 0 { ?MarkdownSnippet(snippet) } else { none }
	if field := snippet.fields[0] {
		app.focus_slash_field(field)
	} else {
		app.focus_slash_field(ui.TextViewRange{ start: head.len, end: head.len })
	}
}

fn (mut app Desktop) advance_slash_field(backwards bool) bool {
	id := if app.mode == .source { app.editor_text_id() } else { app.visual_id() }
	if app.mode == .preview || ui.focused_text_area_id() != id {
		return false
	}
	before := app.source
	app.capture_view()
	app.update_slash_edit(before, false)
	mut snippet := app.snippet or { return false }
	current := snippet.fields[snippet.active]
	start, end := app.editor_selection.ordered()
	if byte_offset(app.source, start) < current.start || byte_offset(app.source, end) > current.end {
		app.snippet = none
		return false
	}
	next := if backwards { math.max(0, snippet.active - 1) } else { snippet.active + 1 }
	if field := snippet.fields[next] {
		snippet.active = next
		app.snippet = snippet
		app.focus_slash_field(field)
	} else {
		app.finish_slash_snippet(current.end)
	}
	return true
}

fn (mut app Desktop) finish_slash_snippet(position int) {
	app.snippet = none
	if app.mode == .source {
		if app.source != app.preview_source {
			app.update_preview() or { return }
		}
		app.set_source_caret(position)
		app.restore_document_mode(.edit)
	} else {
		app.focus_slash_field(ui.TextViewRange{ start: position, end: position })
	}
}

fn (mut app Desktop) focus_slash_field(field ui.TextViewRange) {
	if app.source != app.preview_source {
		app.update_preview() or { return }
	}
	app.set_source_selection(field.start, field.end)
	layout := app.preview_layout(app.content_frame(ui.bounds()).width)
	mode := if app.slash_field_is_visual(field, layout) { DesktopMode.edit } else { .source }
	if mode != app.mode {
		app.restore_document_mode(mode)
	} else if mode == .edit {
		app.visual.active = app.block_for_source() or { -1 }
		ui.refresh()
		app.restore_visual_selection()
		app.reveal_visual_caret()
	} else {
		ui.refresh()
		app.apply_editor_selection()
		app.reveal_editor_caret()
	}
}

fn (app &Desktop) slash_field_is_visual(field ui.TextViewRange, layout ui.TextViewLayout) bool {
	index := app.block_for_source() or { return false }
	block := app.preview.visual_blocks[index]
	if field.start < block.spans[0].source_start || field.end > block.spans.last().source_end {
		return false
	}
	start := block.rendered_position(field.start)
	end := block.rendered_position(field.end)
	return end - start == field.end - field.start && block_has_field(block, layout)
}

fn (mut app Desktop) slash_overlay(frame ui.Rect, theme ui.ComponentTheme) ?ui.Element {
	menu := app.slash_menu?
	if app.mode != .edit {
		return none
	}
	block := app.preview.visual_blocks[app.visual.active] or { return none }
	slash := block.rendered_position(menu.position)
	if slash >= block.range.end || app.preview.doc.text[slash] != `/` {
		return none
	}
	layout := app.preview_layout(frame.width)
	line := layout.range_rect(slash, slash + 1)?
	inset := reader_inset(frame.width)-app.horizontal_offset()
	top := frame.y + line.y - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	bottom := top + line.height
	if bottom < frame.y || top > frame.y + frame.height {
		return none
	}
	chinese := unsafe { desktop }.preferences.chinese()
	labels := menu.labels(chinese)
	empty_label := Translation{'No matches', '没有匹配项'}.slash_text(chinese)
	measure := if labels.len == 0 { [empty_label] } else { labels }
	branch := menu.query == '' && menu.group < 0
	back := if menu.group >= 0 {
		'‹  ' + slash_groups[menu.group].name.slash_text(chinese)
	} else {
		''
	}
	width := math.min(slash_menu_width(measure, back), frame.width - 16)
	row_height := 27.0
	header := if back != '' { 28.0 } else { 0.0 }
	visible_rows := math.max(1, math.min(7, int((frame.height - header - 18) / row_height)))
	first_row := math.max(0, menu.row - visible_rows + 1)
	end_row := math.min(first_row + visible_rows, labels.len)
	height := header + f64(math.max(1, end_row - first_row)) * row_height + 10
	x := math.max(frame.x + 8, math.min(frame.x + inset + line.x, frame.x + frame.width - width - 8))
	y := if bottom + height + 4 <= frame.y + frame.height {
		bottom + 4
	} else {
		math.max(frame.y + 4, top - height - 4)
	}
	mut rows := [
		ui.view('slash-menu-glass', ui.rect(0, 0, width, height), slash_menu_material(theme), []),
	]
	if back != '' {
		rows << slash_menu_row('slash-back', back, ui.rect(5, 5, width - 10, 25), false, false, theme)
	}
	if labels.len == 0 {
		rows << ui.label('', empty_label, ui.rect(14, 5, width - 28, row_height),
			ui.TextStyle{ size: 13, color: theme.muted_foreground })
	}
	for index in first_row .. end_row {
		row := ui.rect(5, header + 5 + f64(index - first_row) * row_height, width - 10, row_height - 2)
		rows << slash_menu_row('slash-row:${index}', labels[index], row, index == menu.row, branch, theme)
	}
	return ui.view('slash-menu', ui.rect(x, y, width, height), ui.BoxStyle{ transparent: true }, rows)
}

fn (menu SlashMenu) labels(chinese bool) []string {
	if menu.query != '' {
		return slash_matches(menu.query).map(it.name.slash_text(chinese))
	}
	if menu.group < 0 {
		return slash_groups.map(it.name.slash_text(chinese))
	}
	return slash_groups[menu.group].entries.map(it.name.slash_text(chinese))
}

fn slash_menu_width(labels []string, back string) f64 {
	style := ui.TextStyle{ size: 13 }
	mut width := math.max(112, ui.measure_text_width(back, style) + 30)
	gutter := if back == '' { 44.0 } else { 28.0 }
	for label in labels {
		width = math.max(width, ui.measure_text_width(label, style) + gutter)
	}
	return math.ceil(width)
}

fn slash_menu_material(theme ui.ComponentTheme) ui.BoxStyle {
	$if macos {
		return ui.BoxStyle{ transparent: true }
	}
	return ui.BoxStyle{
		bg:            theme.background
		gradient:      ui.linear_gradient(90, ui.gradient_stop(theme.background, 0),
			ui.gradient_stop(theme.muted, 1))
		border_color:  theme.border
		border_top:    1
		border_left:   1
		border_right:  1
		border_bottom: 1
		radius:        14
	}
}

fn slash_menu_row(id string, label string, frame ui.Rect, selected bool, branch bool, theme ui.ComponentTheme) ui.Element {
	gutter := if branch { 24.0 } else { 8.0 }
	mut content := [
		ui.label('', label, ui.rect(9, 0, frame.width - 9 - gutter, frame.height),
			ui.TextStyle{ size: 13, color: theme.foreground, align: .left }),
	]
	if branch {
		content << ui.label('', '›', ui.rect(frame.width - 21, 0, 14, frame.height),
			ui.TextStyle{ color: theme.muted_foreground, size: 15, align: .center })
	}
	return ui.Element{
		...ui.button_view(id, frame, ui.BoxStyle{
			transparent: !selected
			bg:          theme.foreground
			opacity:     0.12
			radius:      8
		}, content)
		accessibility_label: label
	}
}
