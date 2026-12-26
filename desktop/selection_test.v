module main

import ui

fn test_preview_selection_maps_a_bold_unicode_run_without_markers() {
	source := '先确认 **中文🙂重点** 再继续。'
	mut app := Desktop{ source: source, mode: .preview }
	app.update_preview()!
	text := app.preview.doc.text
	start := text.index('中文🙂') or { panic('missing rendered text') }
	end := start + '中文🙂'.len
	app.visual.selection = VisualSelection{ anchor: end, end: start }
	range := app.rendered_selection() or { panic('missing selection') }
	assert text[range.start..range.end] == '中文🙂'
	for kind in [ReviewKind.comment, .replacement] {
		mapped := app.review_selection(kind)!
		assert source[mapped.start..mapped.end] == '中文🙂'
	}
}

fn test_multiline_selection_can_be_anchored_for_review() {
	source := 'First **section**.\n\nSecond paragraph.'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	text := app.preview.doc.text
	a := text.index('section') or { panic('missing first paragraph') }
	b := text.index('paragraph') or { panic('missing second paragraph') }
	app.visual.selection = VisualSelection{ anchor: a, end: b }
	range := app.review_selection(.comment)!
	assert source[range.start..range.end].contains('section**.\n\nSecond ')
	mut refused := false
	app.review_selection(.replacement) or { refused = true }
	assert refused
}

fn test_rendered_hit_testing_chooses_the_nearest_line_and_utf8_boundary() {
	theme := desktop_theme()
	lay := ui.text_view_layout(ui.text_view_html('<p>中文🙂</p><p>Second line.</p>'),
		width: 320
	)
	first := lay.lines[0]
	last := lay.lines.last()
	left := visual_pointer_item(lay, 0, first.frame.y) or { panic('missing first line') }
	right := visual_pointer_item(lay, 319, last.frame.y) or { panic('missing second line') }
	colors := ui.text_view_colors(theme)
	a := visual_pointer_offset(lay, left, 0, colors)
	b := visual_pointer_offset(lay, right, 319, colors)
	assert lay.document.text[a..b] == '中文🙂\nSecond line.'
}

fn test_edit_hit_targets_span_each_wrapped_row_without_changing_read_targets() {
	$if windows {
		return // The Win32 document parent receives bubbled pointer events.
	}
	layout := ui.text_view_layout(ui.text_view_html('<p>First line with <b>formatted text</b> and enough words to wrap.</p>'), width: 180)
	assert layout.lines.len > 1
	edit := selection_targets(layout, 12, true)
	assert edit.len == layout.lines.len
	for i, row in edit {
		line := layout.lines[i]
		assert row.frame == ui.rect(0, line.frame.y, layout.width + 24, line.frame.height)
		item := visual_pointer_item(layout, layout.width, line.frame.y + line.frame.height / 2, true)?
		assert item.line == i
		assert visual_pointer_offset(layout, item, layout.width, ui.text_view_colors(desktop_theme())) == line.rendered_end
	}
	read := selection_targets(layout, 12, false)
	assert read.all(it.frame.width < layout.width)
}

fn test_visual_editor_preserves_the_native_selection_in_source() {
	source := '# Heading\n\nText **中文🙂word** after formatting.'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	block := app.preview.visual_blocks.last()
	text := app.preview.doc.text[block.range.start..block.range.end]
	// The render editor reports UTF-16 offsets, including the emoji's surrogate pair.
	start := 'Text '.len
	range := ui.code_editor_selection_from_native(text, start, 4)
	app.sync_visual_selection(block, text, range)
	first, last := app.editor_selection.ordered()
	assert source[byte_offset(source, first)..byte_offset(source, last)] == '中文🙂'
	assert app.source_caret() == source.index('word')?
}

fn test_caret_at_the_start_of_formatted_text_keeps_its_source_side() {
	source := 'Before **中文🙂** after.'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	block := app.preview.visual_blocks[0]
	text := app.preview.doc.text
	rendered := text.index('中文')?
	offset := block.source_position_after_boundary(rendered)
	assert offset == source.index('中文')?
	app.set_source_caret(offset)
	app.sync_visual_selection(block, text, ui.TextSelection{ anchor: rendered, caret: rendered })
	assert app.source_caret() == offset
}

fn test_selection_actions_stay_in_one_row_and_dismiss_with_the_selection() {
	mut app := Desktop{ source: '围绕调试与可观测性，VMD 的关键位置包括', mode: .preview }
	app.update_preview()!
	app.visual.selection = VisualSelection{ anchor: 0, end: '围绕调试'.len, dragged: true }
	frame := ui.rect(20, 40, 246, 440)
	theme := desktop_theme()
	menu := app.selection_actions(frame, theme)?
	buttons := menu.children.filter(it.kind == .button)
	assert buttons.len == selection_action_keys.len
	assert menu.frame.height == 36
	for i, button in buttons {
		assert button.frame.y == buttons[0].frame.y
		assert button.frame.x + button.frame.width <= menu.frame.width
		if i > 0 {
			assert button.frame.x >= buttons[i - 1].frame.x + buttons[i - 1].frame.width - 0.001
		}
	}
	assert app.dismiss_rendered_selection()
	assert app.source_caret() == '围绕调试'.len
	assert app.rendered_selection() == none
	assert app.selection_actions(frame, theme) == none
}

fn test_selection_toolbar_uses_edit_or_preview_actions() {
	mut app := Desktop{ source: 'Select this text.', mode: .edit }
	app.update_preview()!
	app.visual.selection = VisualSelection{ anchor: 0, end: 'Select'.len }
	frame := ui.rect(20, 40, 590, 440)
	theme := desktop_theme()
	edit_menu := app.selection_actions(frame, theme)?
	assert edit_menu.children.filter(it.kind == .button).map(it.id) == edit_selection_actions.map(it.id)
	assert edit_menu.children.all(it.enabled)
	app.read_only = true
	assert app.rendered_selection() != none
	assert app.selection_actions(frame, theme) == none
	app.read_only = false
	app.mode = .preview
	preview_menu := app.selection_actions(frame, theme)?
	assert preview_menu.children.filter(it.kind == .button).map(it.id) == selection_action_keys.map(it.id)
}

fn test_edit_formats_and_unformats_the_selected_markdown_text() {
	for format, expected in {
		SelectionFormat.bold:      'Read **中文🙂book** today.'
		SelectionFormat.italic:    'Read *中文🙂book* today.'
		SelectionFormat.underline: 'Read <u>中文🙂book</u> today.'
		SelectionFormat.strike:    'Read ~~中文🙂book~~ today.'
		SelectionFormat.code:      'Read `中文🙂book` today.'
	} {
		source := 'Read 中文🙂book today.'
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		range := ui.TextViewRange{ start: 'Read '.len, end: 'Read 中文🙂book'.len }
		app.apply_selection_format(range, format)!
		assert app.source == expected
		assert app.visual_text() == source
		assert app.preview.selection_format_range(range, format) != none
		start, end := app.editor_selection.ordered()
		assert app.source[byte_offset(app.source, start)..byte_offset(app.source, end)] == '中文🙂book'
		app.apply_selection_format(range, format)!
		assert app.source == source
		assert app.source_caret() == range.end
	}
}

fn test_edit_formatting_preserves_html_and_uses_the_existing_code_span_writer() {
	mut html_app := Desktop{ source: '<p>See <cite>Book</cite>.</p>', mode: .edit }
	html_app.update_preview()!
	citation := ui.TextViewRange{ start: 4, end: 8 }
	html_app.apply_selection_format(citation, .bold)!
	assert html_app.source == '<p>See <cite><strong>Book</strong></cite>.</p>'
	assert selection_format_node(html_app.preview.doc.root, citation, .emphasis) != none
	html_app.apply_selection_format(citation, .bold)!
	assert html_app.source == '<p>See <cite>Book</cite>.</p>'

	mut code_app := Desktop{ source: 'Read \\`x\\` today.', mode: .edit }
	code_app.update_preview()!
	code := ui.TextViewRange{ start: 5, end: 8 }
	code_app.apply_selection_format(code, .code)!
	assert code_app.source == 'Read `` `x` `` today.'
	code_app.apply_selection_format(code, .code)!
	assert code_app.source == 'Read \\`x\\` today.'
}

fn test_edit_underline_renders_only_the_selected_text() {
	mut app := Desktop{ source: 'Before 中文🙂 after.', mode: .edit }
	app.update_preview()!
	range := ui.TextViewRange{ start: 'Before '.len, end: 'Before 中文🙂'.len }
	app.apply_selection_format(range, .underline)!
	assert app.source == 'Before <u>中文🙂</u> after.'
	assert app.preview.underlines == [range]
	assert app.review.entries.len == 0
	colors := ui.text_view_colors(desktop_theme())
	layout := app.preview_layout(800)
	block := app.preview.visual_blocks[app.visual.active]
	field := app.visual_field(block, layout, 0, colors, [])?
	assert field.text_runs.filter(it.style.underline).map(it.text).join('') == '中文🙂'

	preview := underline_preview_layout(layout, app.preview.underlines, none, colors)
	fills := preview.items[layout.items.len..]
	assert fills.len > 0
	assert fills.all(it.kind == .fill && it.role == .foreground)
	assert fills.all(it.frame.x >= layout.items[0].frame.x)
	masked := underline_preview_layout(layout, app.preview.underlines, block.range, colors)
	assert masked.items.len == layout.items.len
}

fn test_italic_and_strike_handle_punctuation_and_complete_inline_runs() {
	for format in [SelectionFormat.italic, .strike] {
		for source, phrase in {'甲(乙)丙。': '(乙)', '先核对 `B2` 再保存。': '核对 B2 再'} {
			mut app := Desktop{source: source, mode: .edit}
			app.update_preview()!
			at := app.preview.doc.text.index(phrase)?
			range := ui.TextViewRange{start: at, end: at + phrase.len}
			before := app.preview.doc.text
			app.apply_selection_format(range, format)!
			assert app.preview.doc.text == before
			assert app.preview.selection_format_range(range, format)? == range
			assert app.source.contains('`B2`') == source.contains('`B2`')
			app.apply_selection_format(range, format)!
			assert app.source == source
		}
	}
}

fn test_strikethrough_reader_draws_a_stroke_over_the_selected_run() {
	mut app := Desktop{source: 'Before 中文 after.', mode: .edit}
	app.update_preview()!
	range := ui.TextViewRange{start: 'Before '.len, end: 'Before 中文'.len}
	app.apply_selection_format(range, .strike)!
	layout := app.preview_layout(800)
	item := layout.items.filter(it.kind == .text && it.strike)[0]
	assert item.text.trim_space() == '中文'
	colors := ui.text_view_colors(desktop_theme())
	reader := ui.rich_text_view(ui.TextViewConfig{
		id: 'format-test'
		frame: ui.rect(0, 0, layout.width, layout.height)
		layout: layout
		colors: colors
	})!
	assert reader.children.any(it.kind == .view && it.frame.x == item.text_x
		&& it.frame.width == item.advance && it.frame.height >= 1
		&& it.frame.y < layout.lines[item.line].baseline && it.frame.y > item.frame.y)
}
