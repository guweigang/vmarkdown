module vmarkdown

import term

// Interactive preview drawing, chrome formatting, and overlays.

const preview_outline_hint = '[o] outline'
const preview_footer_actions = '[?] help  [q] quit'
const preview_footer_hints = '[h/j/k/l] move  [w/b] word  [x/dd] delete  [u/Ctrl+r] undo/redo  [/] search  [i] insert'

fn (app &PreviewApp) preview_header_row() string {
	line_number := if app.editing { app.editor.cursor_y + 1 } else { app.current_line_index() + 1 }
	encoding := if app.source_path.len > 0 { ' [${app.source_encoding.label()}]' } else { '' }
	label := if app.editor.dirty {
		app.source_label + encoding + ' [+]'
	} else {
		app.source_label + encoding
	}
	return build_preview_header_line(label, app.mode, line_number, app.tui.window_width)
}

fn (mut app PreviewApp) draw_preview_frame() {
	width := app.tui.window_width
	rows := app.preview_frame_rows()
	overlay := app.show_help || app.show_quit_confirm || app.outline.len > 0
	full := width < 36 || app.frame_width != width || app.frame_rows.len != rows.len
		|| app.frame_overlay || overlay
	if full {
		// The capability probe or an overlay may leave colors active on the screen.
		app.tui.reset()
		app.tui.clear()
	}
	for index, row in rows {
		if full || row != app.frame_rows[index] {
			app.tui.draw_text(1, index + 1, '\x1b[0m\x1b[2K' + row)
		}
	}
	app.frame_width = width
	app.frame_overlay = overlay
	app.frame_rows = rows
}

fn (mut app PreviewApp) preview_frame_rows() []string {
	if app.editing {
		app.sync_editor_viewport()
	}
	height := max_int(app.tui.window_height, 1)
	mut rows := []string{len: height}
	gutter := app.line_number_gutter_width()
	width := max_int(app.tui.window_width - gutter - 1, 1)
	count := app.display_line_count()
	current := if app.editing { app.editor.cursor_y } else { app.current_line_index() }
	match_line := if app.editing { -1 } else { app.current_match_line_index() }
	for i in 0 .. min_int(app.viewport_height(), height - 1) {
		index := app.scroll + i
		if index >= count {
			break
		}
		line_no := format_preview_line_number(index + 1, gutter, index == current)
		text := if app.editing {
			app.editor_content_row(index, width)
		} else {
			line := highlight_preview_line(app.lines[index], app.search_query, index == match_line)
			clip_preview_content_line(line, width)
		}
		rows[i + 1] = line_no + '\x1b[${gutter}G' + text
	}
	rows[0] = app.preview_header_row()
	mode := if app.editing { PreviewMode.markdown } else { app.mode }
	rows[max_int(height - 2, 0)] = build_preview_footer_line(mode, app.scroll, app.viewport_height(),
		count, app.tui.window_width)
	command := if app.editing {
		build_editor_command_line(app.editor)
	} else {
		build_preview_command_line(app.search_query, app.search_active, app.search_status, app.current_match, app.lines)
	}
	rows[height - 1] = pad_preview_line(command, app.tui.window_width)
	return rows
}

fn (mut app PreviewApp) draw_help_overlay() {
	lines := preview_help_lines()
	width := min_int(preview_help_width(lines), max_int(app.tui.window_width, 4))
	height := lines.len + 2
	x := max_int((app.tui.window_width - width) / 2, 0)
	y := max_int((app.tui.window_height - height) / 2, 0)
	app.tui.draw_text(x, y, style_preview_overlay_border('╭' + '─'.repeat(max_int(width - 2, 0)) + '╮'))
	for i, line in lines {
		plain := fit_preview_plain(line, max_int(width - 2, 1))
		padding := ' '.repeat(max_int(width - 2 - plain.runes().len, 0))
		styled := style_preview_overlay_row(plain, padding, i == 0)
		app.tui.draw_text(x, y + i + 1, styled)
	}
	app.tui.draw_text(x, y + height - 1, style_preview_overlay_border('╰' + '─'.repeat(max_int(width - 2, 0)) + '╯'))
}

fn (mut app PreviewApp) draw_quit_confirm_overlay() {
	lines := app.quit_confirm_lines()
	width := min_int(preview_help_width(lines), max_int(app.tui.window_width, 4))
	height := lines.len + 2
	x := max_int((app.tui.window_width - width) / 2, 0)
	y := max_int((app.tui.window_height - height) / 2, 0)
	app.tui.draw_text(x, y, style_preview_overlay_border('╭' + '─'.repeat(max_int(width - 2, 0)) + '╮'))
	for i, line in lines {
		plain := fit_preview_plain(line, max_int(width - 2, 1))
		padding := ' '.repeat(max_int(width - 2 - plain.runes().len, 0))
		styled := style_preview_overlay_row(plain, padding, i == 0)
		app.tui.draw_text(x, y + i + 1, styled)
	}
	app.tui.draw_text(x, y + height - 1, style_preview_overlay_border('╰' + '─'.repeat(max_int(width - 2, 0)) + '╯'))
}

fn style_preview_overlay_border(text string) string {
	return term.format_esc('49') + term.bright_black(text)
}

fn style_preview_overlay_row(plain string, padding string, is_title bool) string {
	border := term.bright_black('│')
	content := if is_title { term.bold(plain) } else { plain }
	return term.format_esc('39;49') + border + content + padding + border
}

fn (app &PreviewApp) quit_confirm_lines() []string {
	mut lines := [
		' Unsaved changes ',
		'The Markdown buffer has changes that have not been saved.',
	]
	if app.editor.status.contains('changed on disk') {
		lines << 'The file changed on disk; use :w! to overwrite it.'
	}
	if app.source_path.len == 0 {
		lines << 'This preview has no writable file.'
		lines << '[q] Quit without saving    [Esc] Cancel'
	} else {
		lines << '[s] Save and quit    [q] Quit without saving    [Esc] Cancel'
	}
	return lines
}

fn (app &PreviewApp) line_number_gutter_width() int {
	digits := max_int('${max_int(app.display_line_count(), 1)}'.len, 2)
	return digits + 4
}

fn preview_mode_label(mode PreviewMode) string {
	return match mode {
		.terminal { 'Terminal' }
		.markdown { 'Markdown' }
		.html { 'HTML' }
		.ast { 'AST' }
	}
}

fn build_preview_header_line(source_label string, mode PreviewMode, current_line int, width int) string {
	safe_width := max_int(width - 2, 24)
	left_plain := if safe_width >= 36 { ' vmarkdown preview ' } else { ' vmd ' }
	mode_plain := ' ${preview_mode_label(mode)} '
	line_plain := ' Ln ${max_int(current_line, 1)} '
	available := safe_width - left_plain.len - mode_plain.len - line_plain.len
	source_plain := if available > 0 {
		fit_preview_plain(' ${compact_preview_source_label(source_label)} ', available)
	} else {
		''
	}
	filler_plain := ' '.repeat(max_int(safe_width - left_plain.len - mode_plain.len - line_plain.len - source_plain.len, 0))
	left := term.bold(term.yellow(left_plain))
	source := term.bright_black(source_plain)
	line_text := term.yellow(term.bold(line_plain))
	return term.format_esc('39;49') + left + filler_plain + source + line_text + term.bold(mode_plain)
}

fn build_preview_footer_line(mode PreviewMode, scroll int, viewport_height int, total_lines int, width int) string {
	left_plain, position := preview_footer_layout(mode, scroll, viewport_height, total_lines, width)
	left := style_preview_footer_left(left_plain, mode)
	filler := ' '.repeat(max_int(width - 2 - left_plain.runes().len - position.len, 0))
	return term.format_esc('39;49') + left + filler + term.bright_black(position)
}

fn preview_footer_layout(mode PreviewMode, scroll int, viewport_height int, total_lines int, width int) (string, string) {
	position := if width >= 40 {
		' ${preview_position_label(scroll, viewport_height, total_lines)} '
	} else {
		''
	}
	budget := max_int(width - 2 - position.len, 1)
	modes := preview_mode_items()
	mode_labels := modes.map('[${it.key}] ${it.label}').join('  ')
	active := modes.filter(it.mode == mode)[0]
	compact := '[${active.key}] ${active.label}  ' + preview_footer_actions
	plain := if mode_labels.len + 2 + preview_footer_actions.len <= budget {
		mode_labels + '  ' + preview_footer_actions + '  ' + preview_outline_hint + '  ' +
			preview_footer_hints
	} else if compact.len <= budget {
		compact
	} else {
		'[${active.key}]  [?]  [q]'
	}
	return fit_preview_plain(plain, budget), position
}

fn style_preview_footer_left(input string, mode PreviewMode) string {
	mut out := input
	for item in preview_mode_items() {
		marker := '[${item.key}] ${item.label}'
		replacement := if item.mode == mode {
			term.bold(term.underline(marker))
		} else {
			term.dim(marker)
		}
		if out.contains(marker) {
			out = out.replace_once(marker, replacement)
		} else if item.mode == mode {
			key := '[${item.key}]'
			out = out.replace_once(key, term.bold(term.underline(key)))
		}
	}
	return out.replace_once(preview_outline_hint, term.dim(preview_outline_hint))
}

fn preview_position_label(scroll int, viewport_height int, total_lines int) string {
	if total_lines <= 0 {
		return '0/0 0%'
	}
	start := min_int(max_int(scroll, 0) + 1, total_lines)
	end := min_int(max_int(scroll, 0) + max_int(viewport_height, 1), total_lines)
	percent := if total_lines <= max_int(viewport_height, 1) {
		100
	} else {
		min_int((end * 100 + total_lines - 1) / total_lines, 100)
	}
	return '${start}-${end}/${total_lines} ${percent}%'
}

struct PreviewModeItem {
	key   string
	label string
	mode  PreviewMode
}

fn preview_mode_items() []PreviewModeItem {
	return [
		PreviewModeItem{
			key:   '1'
			label: 'terminal'
			mode:  .terminal
		},
		PreviewModeItem{
			key:   '2'
			label: 'markdown'
			mode:  .markdown
		},
		PreviewModeItem{
			key:   '3'
			label: 'html'
			mode:  .html
		},
		PreviewModeItem{
			key:   '4'
			label: 'ast'
			mode:  .ast
		},
	]
}

fn pad_preview_line(line string, width int) string {
	safe_width := max_int(width - 2, 1)
	plain := fit_editor_display(term.strip_ansi(line), safe_width)
	padding := ' '.repeat(max_int(safe_width - editor_display_width(plain), 0))
	return term.format_esc('39;49') + term.cyan(plain) + padding
}

fn clip_preview_content_line(line string, width int) string {
	safe_width := max_int(width - 2, 1)
	printable := line.replace('\t', '    ')
	plain := term.strip_ansi(printable)
	if editor_display_width(plain) <= safe_width {
		return printable
	}
	return fit_editor_display(plain, safe_width - 1) + '…'
}

fn format_preview_line_number(line_number int, width int, is_current bool) string {
	text := '${line_number}'
	padding := ' '.repeat(max_int(width - text.len - 2, 0))
	plain := padding + text + '  '
	return if is_current {
		term.yellow(term.bold(plain))
	} else {
		term.bright_black(plain)
	}
}

fn compact_preview_source_label(path string) string {
	if path.len == 0 {
		return 'buffer'
	}
	if path.len <= 28 {
		return path
	}
	return '...' + path[path.len - 25..]
}

fn fit_preview_plain(input string, width int) string {
	safe_width := max_int(width, 1)
	runes := input.runes()
	if runes.len <= safe_width {
		return input
	}
	if safe_width <= 1 {
		return runes[..1].string()
	}
	return runes[..safe_width - 1].string() + '…'
}

fn preview_help_lines() []string {
	return [
		' vmarkdown preview help ',
		'1/2/3/4 switch Terminal, Markdown, HTML, AST views',
		'h/j/k/l or arrows move left/down/up/right',
		'w/b move by word; x deletes a character; dd deletes a line',
		'Ctrl+d / Ctrl+u scroll half a page down or up',
		'g goes to the top, G goes to the bottom',
		'/ starts search, Enter confirms, n/N jump matches',
		'o opens the heading outline; Enter jumps, Esc closes',
		'mouse wheel scrolls; left click moves the cursor or activates controls',
		'i enters Insert mode for the original Markdown source',
		'in the editor, Esc returns to Normal; 1/2/3/4 open rendered views',
		'Esc leaves search input and clears search on the next press',
		'z reveals or hides spoilers in Terminal view',
		'Enter or click on a footnote number follows it',
		'Shift+Enter or Backspace returns from a footnote',
		'? toggles this help window',
		'q quits the preview',
	]
}

fn preview_help_width(lines []string) int {
	mut width := 24
	for line in lines {
		width = max_int(width, line.runes().len + 2)
	}
	return width
}
