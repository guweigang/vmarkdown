module main

import ui
import math

fn test_incremental_paragraph_matches_full_preview_and_layout() {
	source := '# Start\n\n' + 'Preceding text. '.repeat(12) +
		'\n\n普通段落 with some text for wrapping.\n\n## Next\n\n' +
		'- [ ] keep task\n-\n\n| A | B |\n| --- | --- |\n| cell | |\n\n' +
		'```v\n    println("ok")\n\n```\n\nA [link](next.md) and note[^a].\n\n[^a]: Detail.\n'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.visual.active = 2
	app.preview_layout(300)
	for text in ['中文🙂'.repeat(30) + ' then some text.', '短一点'] {
		previous := app.preview.visual_blocks[2]
		span := previous.spans[0]
		next := app.source[..span.source_start] + text + app.source[span.source_end..]
		caret := span.source_start + text.len
		assert app.try_paragraph_update(next, previous.range, text, caret)
		assert app.source_caret() == caret
		assert app.visual_text() == text

		mut full := Desktop{ source: next, mode: .edit }
		full.update_preview()!
		cached := app.reader_layout?
		expected := full.preview_layout(300)
		assert app.preview.doc.source == full.preview.doc.source
		assert app.preview.doc.text == full.preview.doc.text
		assert app.preview.doc.spans == full.preview.doc.spans
		assert app.preview.visual_blocks == full.preview.visual_blocks
		assert app.preview.headings == full.preview.headings
		assert app.preview.source_outline == full.preview.source_outline
		assert app.preview.anchors == full.preview.anchors
		assert app.preview.anchor_source == full.preview.anchor_source
		assert app.preview.task_marks == full.preview.task_marks
		assert app.preview.empty_targets == full.preview.empty_targets
		assert app.preview.code_syntax == full.preview.code_syntax
		assert cached.layout.height == expected.height
		assert cached.layout.items.len == expected.items.len
		for i, item in cached.layout.items {
			full_item := expected.items[i]
			assert math.abs(item.frame.y - full_item.frame.y) < 0.000001
			assert ui.TextViewItem{ ...item, frame: ui.Rect{ ...item.frame, y: full_item.frame.y } } == full_item
		}
		assert cached.layout.lines.len == expected.lines.len
		for i, line in cached.layout.lines {
			full_line := expected.lines[i]
			assert math.abs(line.frame.y - full_line.frame.y) < 0.000001
			assert math.abs(line.baseline - full_line.baseline) < 0.000001
			assert ui.TextViewLine{
				...line
				frame:    ui.Rect{ ...line.frame, y: full_line.frame.y }
				baseline: full_line.baseline
			} == full_line
		}
		assert app.preview_layout(420).items == full.preview_layout(420).items
		app.preview_layout(300)
	}
}

fn test_incremental_paragraph_defers_structural_and_cross_line_changes() {
	source := 'A plain paragraph.\n\n- A list.\n\nA paragraph with **bold**.'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.visual.active = 0
	app.preview_layout(400)
	r := app.preview.visual_blocks[0].range
	for text in ['# Heading', '[ref]: https://example.com', 'A\nB', 'dedented ', ''] {
		next := text + source['A plain paragraph.'.len..]
		assert !app.try_paragraph_update(next, r, text, text.len)
		assert app.source == source
	}
	app.visual.active = 1
	list := app.preview.visual_blocks[1]
	assert !app.try_paragraph_update(source.replace('A list.', 'Changed'), list.range, 'Changed',
		24)
	app.visual.active = 2
	mixed := app.preview.visual_blocks[2]
	assert mixed.kind == .paragraph
	assert !app.try_paragraph_update(source.replace('paragraph with', 'block with'), mixed.range,
		'A block with bold.', source.len)
}
