module main

fn test_rendered_edit_maps_utf8_and_preserves_delimiters() {
	source := '# 标题 🙂\n\n段落 **加粗** &amp; text.\n'
	preview := build_preview(source)!
	assert preview.visual_blocks.len == 2
	block := preview.visual_blocks[1]
	after_emoji := (source.index('🙂') or { panic('missing fixture emoji') }) + '🙂'.len
	heading := preview.visual_blocks[0]
	assert heading.source_position(heading.rendered_position(after_emoji)) == after_emoji

	before := preview.doc.text[block.range.start..block.range.end]
	after := '段落 加x粗 & text.'
	change := visual_change(before, after, '段落 加x'.runes().len)
	patch := block.source_change(change) or { panic('missing source mapping') }
	assert source[..patch.start] + patch.text + source[patch.end..] == source.replace('加粗',
		'加x粗')
	assert block.rendered_position(patch.start) == block.range.start + '段落 加'.len

	if _ := block.source_change(VisualChange{ start: 0, end: before.len }) {
		assert false, 'Crossing Markdown delimiters requires Source'
	}
}

fn test_visual_edit_keeps_pending_whitespace_and_updates_paragraphs() {
	mut app := Desktop{ source: 'hello', mode: .edit }
	app.update_preview()!
	range := app.preview.visual_blocks[0].range
	space := VisualChange{ start: 5, end: 5, text: ' ' }
	app.apply_visual_change(space, space, range, .paragraph, 6, false)
	assert app.visual.pending_lines > 0
	assert app.dirty()
	assert app.source == 'hello'

	split := VisualChange{ start: 5, end: 5, text: '\nworld' }
	app.apply_visual_change(split, split, range, .paragraph, 11, false)
	assert app.source == 'hello\n\nworld'
	assert app.source_caret() == app.source.len
	assert app.visual.pending_lines == 0
}

fn test_visual_edit_preserves_ordinary_periods_and_escapes_ordered_markers() {
	for example in [
		['# Release', 'Release 0.3.0. Done.', '# Release 0.3.0. Done.'],
		['Draft', 'Draft\n1. Literal 0.3.0.', 'Draft\n\n1\\. Literal 0.3.0.'],
		['1x', '1.', '1\\.'],
		['1.x', '1.', '1\\.'],
		['> Draft', '1. Literal 0.3.0.', '> 1\\. Literal 0.3.0.'],
		['- Draft', '1. Literal 0.3.0.', '- 1\\. Literal 0.3.0.'],
	] {
		source, changed, expected := example[0], example[1], example[2]
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		app.visual.active = 0
		block := app.preview.visual_blocks[0]
		change := visual_change(app.visual_text(), changed, changed.runes().len)
		patch := block.source_change(change)?
		app.apply_visual_change(patch, change, block.range, block.kind, changed.runes().len,
			false)
		assert app.source == expected
		assert app.preview.doc.text == changed
		assert app.source_caret() == expected.len
	}
}

fn test_visual_edit_keeps_body_text_after_two_returns() {
	for title in ['# 晶\n\n## 地板砖地', '# 晶\n\n## **地板砖地** ##',
		'\\# 晶\n\n\\#\\# 地板砖地', '# 晶\n\n地板砖地\n---'] {
		next := if title.ends_with('##') { '\n接下来的段落' } else { '' }
		source := title + next
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		block := app.preview.visual_blocks[1]
		app.visual.active = 1
		length := block.range.end - block.range.start
		tail := app.preview.doc.text[block.range.start..block.range.end]
		for draft in ['\n', '\n\n'] {
			change := VisualChange{ start: length, end: length, text: draft }
			patch := block.source_change(change)?
			app.apply_visual_change(patch, change, block.range, block.kind, tail.runes().len + draft.len, false)
			assert app.source == source
			assert app.visual.pending_lines > 0
		}
		change := VisualChange{ start: length, end: length, text: '\n\n正文🙂' }
		patch := block.source_change(change)?
		app.apply_visual_change(patch, change, block.range, block.kind, tail.runes().len + 5, false)
		assert app.source == title + '\n\n\n正文🙂' + if next != '' { '\n' + next } else { '' }
		assert app.visual_text() == '正文🙂'
		assert app.source_caret() == app.source.index('正文🙂')? + '正文🙂'.len
		assert app.visual.pending_lines == 0
	}
}

fn test_visual_edit_splits_inside_a_paragraph_at_a_space() {
	mut app := Desktop{ source: 'left right', mode: .edit }
	app.update_preview()!
	block := app.preview.visual_blocks[0]
	change := VisualChange{ start: 4, end: 4, text: '\n' }
	patch := block.source_change(change)?
	app.apply_visual_change(patch, change, block.range, block.kind, 5, false)
	assert app.preview.doc.text == 'left\nright'
	assert app.visual_text() == 'right'
	assert app.source_caret() == app.source.index('right')?
}

fn test_code_lines_accept_multiline_edits_and_preserve_fence_and_line_endings() {
	for newline in ['\n', '\r\n'] {
		base := ['```php', '<?php', '```'].join(newline)
		mut app := Desktop{ source: base, mode: .edit }
		app.update_preview()!
		app.visual.active = 0
		for after in ['<?php\n', '<?php\n    echo "中文🙂";', '<?php\n\n    echo "中文🙂";',
			'<?php\n    echo "中文🙂";', '<?php    echo "中文🙂";',
			'\n<?php    echo "中文🙂";'] {
			block := app.preview.visual_blocks[0]
			change := visual_change(app.visual_text(), after, after.runes().len)
			patch := block.source_change(change)?
			app.apply_visual_change(patch, change, block.range, block.kind, after.runes().len, false)
			assert app.status == .none
			assert app.source == '```php' + newline + after.replace('\n', newline) + newline + '```'
			assert app.visual_text() == after
			assert app.source_caret() == app.source.len - newline.len - 3
		}
	}
}

fn test_code_newline_edits_keep_the_surrounding_quote() {
	mut app := Desktop{ source: '> ```\n> first\n> ```\n\n正文', mode: .edit }
	app.update_preview()!
	app.visual.active = 0
	for after in ['first\nsecond', 'firstsecond'] {
		block := app.preview.visual_blocks[0]
		change := visual_change(app.visual_text(), after, after.len)
		patch := block.source_change(change)?
		app.apply_visual_change(patch, change, block.range, block.kind, after.len, false)
		assert app.status == .none
		assert app.source == '> ```\n> ' + after.replace('\n', '\n> ') + '\n> ```\n\n正文'
		assert app.visual_text() == after
	}
}
