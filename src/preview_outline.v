module vmarkdown

import term.ui as tui

struct PreviewOutlineEntry {
	label       string
	source_line int
	column      int
}

fn (mut app PreviewApp) open_outline() {
	if app.raw_terminal.len > 0 {
		app.search_status = 'no Markdown outline for this buffer'
		return
	}
	if app.tui.window_width < 10 || app.tui.window_height < 6 {
		app.search_status = 'enlarge the terminal to open the outline'
		return
	}
	index := new_source_index(app.markdown) or { return }
	renderer := TerminalRenderer{
		sanitize_control_sequences: true
		reveal_spoilers:            app.reveal_spoilers
	}
	app.sync_source_cursor_from_view()
	app.outline_selected = 0
	for node in app.doc.children {
		if node is HeadingNode && node.span.is_valid() {
			position := index.position(node.span.start) or { continue }
			label := renderer.render_inline_plain(node.children).fields().join(' ')
			if label.len == 0 {
				continue
			}
			if position.line - 1 <= app.source_cursor_line {
				app.outline_selected = app.outline.len
			}
			app.outline << PreviewOutlineEntry{
				label:       '  '.repeat(node.level - 1) + label
				source_line: position.line - 1
				column:      position.column - 1
			}
		}
	}
	if app.outline.len == 0 {
		app.search_status = 'no headings in this document'
	}
}

fn (mut app PreviewApp) handle_outline_input(event &tui.Event) {
	match event.code {
		.escape, .o { app.outline.clear() }
		.enter { app.jump_to_outline_selection() }
		.up, .k { app.move_outline_selection(-1) }
		.down, .j { app.move_outline_selection(1) }
		else {}
	}
}

fn (mut app PreviewApp) move_outline_selection(delta int) {
	app.outline_selected = min_int(max_int(app.outline_selected + delta, 0), app.outline.len - 1)
}

fn (mut app PreviewApp) jump_to_outline_selection() {
	entry := app.outline[app.outline_selected]
	app.outline.clear()
	app.source_cursor_line = entry.source_line
	app.source_cursor_x = entry.column
	app.desired_cursor_row = 0
	app.current_match = -1
	app.search_status = ''
	app.reposition_from_source()
}

fn (app &PreviewApp) outline_geometry() (int, int, int, int, int) {
	width := min_int(app.tui.window_width - 2, 64)
	rows := max_int(min_int(app.tui.window_height - 5, app.outline.len), 0)
	start := min_int(max_int(app.outline_selected - rows / 2, 0), app.outline.len - rows)
	return (app.tui.window_width - width) / 2, (app.tui.window_height - rows - 4) / 2, width, rows, start
}

fn (mut app PreviewApp) handle_outline_click(x int, y int) {
	left, top, width, rows, start := app.outline_geometry()
	row := y - top - 2
	if width >= 8 && x > left && x < left + width - 1 && row >= 0 && row < rows {
		app.outline_selected = start + row
		app.jump_to_outline_selection()
	} else if x < left || x >= left + width || y < top || y >= top + rows + 4 {
		app.outline.clear()
	}
}

fn (mut app PreviewApp) draw_outline() {
	x, y, width, rows, start := app.outline_geometry()
	if width < 8 || rows == 0 {
		return
	}
	rule := '─'.repeat(width - 2)
	app.tui.draw_text(x, y, style_preview_overlay_border('╭${rule}╮'))
	app.tui.draw_text(x, y + 1, format_outline_row(' Outline ', width, true))
	for row in 0 .. rows {
		index := start + row
		selected := index == app.outline_selected
		marker := if selected { ' › ' } else { '   ' }
		app.tui.draw_text(x, y + row + 2, format_outline_row(marker + app.outline[index].label, width,
			selected))
	}
	app.tui.draw_text(x, y + rows + 2, format_outline_row(' ${app.outline_selected + 1}/${app.outline.len}  ↑↓  Enter  Esc',
		width, false))
	app.tui.draw_text(x, y + rows + 3, style_preview_overlay_border('╰${rule}╯'))
}

fn format_outline_row(label string, width int, accented bool) string {
	inner := width - 2
	text_width := editor_display_width(label)
	text := if text_width > inner { fit_editor_display(label, inner - 1) + '…' } else { label }
	return style_preview_overlay_row(text, ' '.repeat(inner - editor_display_width(text)), accented)
}
