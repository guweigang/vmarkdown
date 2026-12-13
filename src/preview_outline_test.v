module vmarkdown

import term
import term.ui as tui

fn test_preview_outline_follows_heading_source_positions() {
	markdown := '# 起点\n\nA paragraph.\n\n## Repeated\n\n```md\n# Not a heading\n```\n\nSetext **标题**\n-------------\n\n## Repeated\n'
	for mode in [PreviewMode.terminal, .markdown, .html, .ast] {
		mut app := PreviewApp{
			markdown: markdown
			doc:      parse(markdown)!
			mode:     mode
			tui:      &tui.Context{ window_width: 49, window_height: 9 }
		}
		app.ensure_lines()
		preview_event(&tui.Event{ typ: .key_down, code: .o }, &app)
		assert app.outline.map(it.label.trim_space()) == ['起点', 'Repeated', 'Setext 标题',
			'Repeated']
		assert app.outline.map(it.source_line) == [0, 4, 10, 13]
		app.move_outline_selection(2)
		preview_event(&tui.Event{ typ: .key_down, code: .enter }, &app)
		assert app.outline.len == 0
		assert term.strip_ansi(app.lines[app.view_cursor]).contains('Setext'), '${mode}: ${app.lines[app.view_cursor]}'
		app.open_outline()
		assert app.outline_selected == 2
		left, top, _, _, start := app.outline_geometry()
		app.handle_outline_click(left + 2, top + 2 + 3 - start)
		assert app.outline.len == 0
		assert app.line_sources[app.view_cursor].source_line == 13
		assert term.strip_ansi(app.lines[app.view_cursor]).contains('Repeated')
	}
}

fn test_preview_outline_respects_spoiler_visibility_and_terminal_width() {
	markdown := '## 中文 ||秘密||\n'
	mut app := PreviewApp{
		markdown: markdown
		doc:      parse_with_options(markdown, ParseOptions{ spoilers: true })!
		tui:      &tui.Context{ window_width: 60, window_height: 12 }
	}
	app.open_outline()
	assert app.outline[0].label.trim_space() == '中文 [spoiler]'
	app.handle_outline_input(&tui.Event{ code: .escape })
	app.reveal_spoilers = true
	app.open_outline()
	assert app.outline[0].label.trim_space() == '中文 秘密'
	row := term.strip_ansi(format_outline_row('中文标题', 7, true))
	assert editor_display_width(row) == 7
}
