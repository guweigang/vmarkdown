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
	source := 'A plain paragraph.\n\n- [ ] A list.\n\nA paragraph with **bold**.'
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

fn test_incremental_heading_quote_and_list_match_full_preview_and_layout() {
	for example in [
		['# Title #\n\nAfter the title.', 'Title'],
		['Title\n=====\n\nAfter the title.', 'Title'],
		['First.\n\n1. Outer item.\n   - Child item.\n2. Last item.\n\nEnd.', 'Child item.'],
		['Before the quote.\n\n> Outer\n>\n> > Inner paragraph.\n>\n> Final quote paragraph.\n\nAfter the quote.',
			'Inner paragraph.'],
	] {
		source := example[0]
		previous := example[1]
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		app.set_source_caret(source.index(previous)?)
		app.visual.active = app.block_for_source()?
		app.preview_layout(335)
		block := app.preview.visual_blocks[app.visual.active]
		text := '中文🙂 mixed prose '.repeat(10).trim_space()
		next := source.replace(previous, text)
		assert app.try_paragraph_update(next, block.range, text, source.index(previous)? + text.len), source

		mut full := Desktop{ source: next, mode: .edit }
		full.update_preview()!
		expected := full.preview_layout(335)
		actual := app.reader_layout?.layout
		assert app.preview.doc.source == full.preview.doc.source, source
		assert app.preview.doc.text == full.preview.doc.text, source
		assert app.preview.doc.spans == full.preview.doc.spans, source
		assert edit_render_ranges(app.preview.doc.root) == edit_render_ranges(full.preview.doc.root), source
		assert app.preview.visual_blocks == full.preview.visual_blocks
		assert app.preview.structure == full.preview.structure
		assert app.preview.headings == full.preview.headings
		assert app.preview.source_outline == full.preview.source_outline
		assert math.abs(actual.height - expected.height) < 0.000001
		assert actual.items.len == expected.items.len
		for i, item in actual.items {
			full_item := expected.items[i]
			assert math.abs(item.frame.y - full_item.frame.y) < 0.000001
			assert ui.TextViewItem{ ...item, frame: ui.Rect{ ...item.frame, y: full_item.frame.y } } == full_item
		}
	}
}

fn test_local_edit_invalidates_only_its_reader_page() {
	mut source := ''
	for index in 0 .. 36 {
		source += 'Paragraph ${index} with a few words.\n\n'
	}
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.prepare_reader_pages(690)
	for index in 0 .. app.reader_pages.pages.len {
		app.measure_reader_page(index)
	}
	before_cache := app.reader_pages.cache.len
	before_clock := app.reader_pages.cache[3].last_used
	before_item := app.reader_pages.cache[3].layout.items[0]
	app.preview_layout(690)
	app.visual.active = reader_page_blocks + 1
	block := app.preview.visual_blocks[app.visual.active]
	start := block.spans[0].source_start
	end := block.spans[0].source_end
	text := 'A much longer text for page two.'
	delta := text.len - (end - start)
	assert app.try_paragraph_update(source[..start] + text + source[end..], block.range, text,
		start + text.len)
	assert app.reader_pages.cache.len == before_cache - 1
	assert 0 in app.reader_pages.cache
	assert 1 !in app.reader_pages.cache
	assert app.reader_pages.cache[3].last_used == before_clock
	assert app.reader_pages.cache[3].layout.items[0].rendered_start == before_item.rendered_start
	assert app.join_reader_pages(3, 3).items[0].rendered_start == before_item.rendered_start + delta
	assert app.reader_pages.cache[3].layout.items[0].frame == before_item.frame
}

fn edit_render_ranges(node ui.TextViewNode) []int {
	mut ranges := [int(node.kind), node.source_start, node.source_end, node.rendered_start,
		node.rendered_end]
	for child in node.children {
		ranges << edit_render_ranges(child)
	}
	return ranges
}

fn test_inline_paragraph_tail_edit_reuses_resolved_links_and_layout() {
	check_inline_paragraph_edit('reference', ' with suffix.')!
}

fn test_explicit_reference_label_edit_reuses_resolved_links_and_layout() {
	check_inline_paragraph_edit('reference.', 'reference.')!
}

fn check_inline_paragraph_edit(label string, editable string) ! {
	source := 'An [earlier link](first.md).\n\n' +
		'Complex [${label}][ref] with **bold** and `code` with suffix.\n\n' +
		'## Next\n\nA [later link](last.md) and footnote[^a].\n\n- [ ] Task.\n\n' +
		'[ref]: https://example.com/resolved\n\n[^a]: Detail.\n'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.visual.active = 1
	app.preview_layout(340)
	from := (source.index(editable) or { panic('Missing editable text') }) + editable.len
	mut previous := ''
	for word in ['abcdefghijklmnop'.repeat(4), '中文追加', 'short', ''] {
		block := app.preview.visual_blocks[app.visual.active]
		to := from + previous.len
		previous = word
		change := VisualChange{ start: block.rendered_position(from) - block.range.start, end: block.rendered_position(to) - block.range.start, text: word }
		patch := VisualChange{ start: from, end: to, text: word }
		next := app.source[..patch.start] + word + app.source[patch.end..]
		assert app.preview.replace_inline_paragraph_text(app.source, app.visual.active, block,
			patch, change) != none
		app.apply_visual_change(patch, change, block.range, .paragraph, 0, true)
		assert app.source_caret() == from + word.len
		assert app.source == next
		assert app.preview.layout_patch == none

		mut full := Desktop{ source: next, mode: .edit }
		full.update_preview()!
		expected := full.preview_layout(340)
		actual := (app.reader_layout or { panic('Expected a retained layout') }).layout
		assert app.preview.doc.source == full.preview.doc.source
		assert app.preview.doc.text == full.preview.doc.text
		assert app.preview.doc.spans == full.preview.doc.spans
		assert edit_render_ranges(app.preview.doc.root) == edit_render_ranges(full.preview.doc.root)
		assert app.preview.doc.links == ['first.md', 'https://example.com/resolved', 'last.md',
			'#fn-1', '#fnref-1-1']
		assert app.preview.doc.links == full.preview.doc.links
		assert app.preview.visual_blocks == full.preview.visual_blocks
		assert app.preview.structure == full.preview.structure
		assert app.preview.headings == full.preview.headings
		assert app.preview.anchor_source == full.preview.anchor_source
		assert app.preview.task_marks == full.preview.task_marks
		assert math.abs(actual.height - expected.height) < 0.000001
		assert actual.items.len == expected.items.len
		for i, item in actual.items {
			full_item := expected.items[i]
			assert math.abs(item.frame.y - full_item.frame.y) < 0.000001
			assert ui.TextViewItem{ ...item, frame: ui.Rect{ ...item.frame, y: full_item.frame.y } } == full_item
		}
	}
}

fn test_inline_paragraph_defers_changes_that_can_affect_markdown() {
	source := 'One [link][] has ww.example.com here.\n\n[link]: target.md\n'
	preview := build_preview(source)!
	block := preview.visual_blocks[0]
	for patch in [
		VisualChange{ start: source.index('link')?, end: source.index('link')? + 1, text: 'L' },
		VisualChange{ start: source.index('ww.')?, end: source.index('ww.')?, text: 'w' },
		VisualChange{ start: source.index('here.')?, end: source.index('here.')? + 1, text: '*' },
	] {
		change := VisualChange{ start: block.rendered_position(patch.start), end: block.rendered_position(patch.end), text: patch.text }
		assert preview.replace_inline_paragraph_text(source, 0, block, patch, change) == none
	}
	assert !inline_edit_stays_text(' has www.example.com here.')
}

fn test_redo_retains_unicode_caret_and_current_paragraph() ! {
	before := '中文🙂\n\n正文内容\n\n下一段'
	mut app := Desktop{ source: before, mode: .edit }
	app.update_preview()!
	at := before.index('内容') or { panic('missing fixture') }
	app.set_source_caret(at)
	next := before[..at] + '新🙂' + before[at..]
	app.accept_visual_source(next, build_preview(next)!, at + '新🙂'.len)
	app.undo_visual_edit(false)!
	assert app.source_caret() == at
	app.undo_visual_edit(true)!
	assert app.source_caret() == at + '新🙂'.len
	assert app.visual_text() == '正文新🙂内容'
}
