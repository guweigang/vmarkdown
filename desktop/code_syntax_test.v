module main

import ui

fn test_code_syntax_colors_the_visible_fence_without_changing_text_or_layout() {
	source := '```v\n\treturn "中文🙂"\n```\n\n```plain\nreturn plain\n```'
	mut app := Desktop{ source: source }
	app.update_preview()!
	preview := app.preview
	assert preview.code_syntax.len == 1
	lay := app.preview_layout(350)
	theme := ui.code_editor_theme(false)
	colors := ui.text_view_colors(theme.ui)
	view := ui.rich_text_view(
		id:     'test-code'
		frame:  ui.rect(0, 0, lay.width, lay.height)
		layout: lay
		colors: colors
	)!
	paint := highlight_code_view(view, lay, preview.code_syntax, 0, lay.height, theme)
	assert paint.frame == view.frame
	assert paint.children.any(it.kind == .label && it.text == 'return' && it.text_style.color == theme.keyword)
	assert paint.children.any(it.kind == .label && it.text == '"中文🙂"' && it.text_style.color == theme.string)
	assert paint.children.any(it.kind == .label && it.text == 'return plain')
	assert preview.doc.text.contains('return "中文🙂"')
}

fn test_external_code_token_positions_decode_utf16_into_utf8() {
	text := '🙂 PHP <tag>'
	spans := external_code_spans(text, [
		ExternalCodeToken{ start: 3, end: 6, scope: 'keyword' },
		ExternalCodeToken{ start: 7, end: 12, scope: 'string' },
	])
	assert spans.len == 2
	assert text[spans[0].start..spans[0].end] == 'PHP'
	assert text[spans[1].start..spans[1].end] == '<tag>'
}
