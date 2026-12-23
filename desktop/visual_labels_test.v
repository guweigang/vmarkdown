module main

import ui

fn test_edit_hides_the_replaced_glyphs_and_preserves_inline_code_backgrounds() {
	mut app := Desktop{ source: '- `php` is the current **runtime**\n- `vjsx` is embedded', mode: .edit }
	app.update_preview()!
	layout := app.preview_layout(800)
	theme := desktop_theme()
	colors := ui.text_view_colors(theme)
	block := app.preview.visual_blocks[0]
	field := app.visual_field(block, layout, 0, colors, [])?
	assert field.box.transparent
	assert field.text_runs.any(it.text == 'php' && it.style.font_family == 'monospace')
	assert app.visual.metrics.caret_rows.len == 1
	assert app.visual.metrics.caret_rows[0].height > 0
	content := ui.rich_text_view(
		id:     'test-edit-pill'
		frame:  ui.rect(0, 0, layout.width, layout.height)
		layout: layout
		colors: colors
	)!
	masked := hide_visual_glyphs(content, layout, block.range, false)
	assert !masked.children.any(it.kind == .label && it.text == 'php' && !it.hidden)
	assert !masked.children.any(it.kind == .label && it.text == 'runtime' && !it.hidden)
	assert masked.children.any(it.kind == .label && it.text == 'vjsx' && !it.hidden)
	$if macos {
		assert masked.children.len == content.children.len
	}
	assert masked.children.filter(it.box.bg == colors.code_background && it.box.radius > 0).len == 2
}

fn test_caret_rows_follow_wrapped_lines() {
	mut app := Desktop{ source: 'This paragraph has enough words to wrap around its inline `php` monospace text, then wrap again.', mode: .edit }
	app.update_preview()!
	layout := app.preview_layout(320)
	field := app.visual_field(app.preview.visual_blocks[0], layout, 0, ui.text_view_colors(desktop_theme()), [])?
	rows := app.visual.metrics.caret_rows
	assert rows.len == layout.lines.len
	assert rows.len > 1
	for i, row in rows {
		assert row.top == layout.lines[i].frame.y - field.frame.y
		assert row.height == layout.lines[i].frame.height
	}
}

fn test_edit_declares_the_reader_indent_for_leading_inline_code() {
	mut app := Desktop{
		source: '- `veb` is the HTTP source of truth.\n- The server reuses `veb`.'
		mode:   .edit
	}
	app.update_preview()!
	layout := app.preview_layout(800)
	colors := ui.text_view_colors(desktop_theme())
	first := app.preview.visual_blocks[0]
	field := app.visual_field(first, layout, 0, colors, [])?
	code := layout.items.filter(it.kind == .text && it.text == 'veb')[0]
	assert field.text_style.first_line_indent > 0
	assert field.frame.x + 5 + field.text_style.first_line_indent == code.text_x

	prose := app.visual_field(app.preview.visual_blocks[1], layout, 0, colors, [])?
	assert prose.text_style.first_line_indent == 0
}
