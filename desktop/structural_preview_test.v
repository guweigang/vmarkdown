module main

import math
import ui

fn test_structural_scope_matches_complete_preview_for_list_and_heading_edits() {
	prefix := '## Before\n\n'
	tail := '\n\n## After\n\nA [link](next.md) and note[^a].\n\n[^a]: Detail.\n\n' +
		'- [ ] task\n\n| A | B |\n| --- | --- |\n| cell | |\n\n```v\n    println("ok")\n```\n'
	for example in [
		['- Parent\n- Sibling', '- Parent\n  - Sibling'],
		['- Parent', '- Parent\n- '],
		['- Parent\n- ', '- Parent\n- Child🙂'],
		['- Parent\n- Child🙂', '- Parent'],
		['- [x] Parent', '- [x] Parent\n- [ ] Child🙂'],
		['```v\nx := 1\n```', '```v\nx := 1\n    x += 2\n```'],
		['```text\n<array>[0]\n```', '```text\n<array>[0]\n<array>[1]\n```'],
		['```v\n\n```', '```v\nx := 1\n```'],
		['| First | Other |\n| --- | --- |\n| value | body |',
			'| First | Other | Third |\n| --- | --- | --- |\n| value | body | |'],
		['Simple paragraph.', '```v\nprintln("new")\n```'],
		['> Quote', '> Quote\n>\n> New quote'],
		['# Heading', '# Heading\n\nNew paragraph'],
		['First paragraph.', 'First paragraph.\n\nSecond paragraph.'],
	] {
		before := prefix + example[0] + tail
		after := prefix + example[1] + tail
		preview := build_preview(before)!
		local := preview.structural_preview(before, after) or { panic('local edit declined: ${example}') }
		full := build_preview(after)!
		assert local.doc.source == full.doc.source, example.str()
		assert local.doc.text == full.doc.text, example.str()
		assert local.doc.code_blocks == full.doc.code_blocks, example.str()
		assert local.doc.spans == full.doc.spans, example.str()
		assert structural_render_ranges(local.doc.root) == structural_render_ranges(full.doc.root), example.str()
		assert local.structure == full.structure, example.str()
		assert local.visual_blocks == full.visual_blocks, example.str()
		assert local.anchors == full.anchors, example.str()
		assert local.anchor_source == full.anchor_source, example.str()
		assert local.headings == full.headings, example.str()
		assert local.source_outline == full.source_outline, example.str()
		assert local.task_marks == full.task_marks, example.str()
		assert local.empty_targets == full.empty_targets, example.str()
		assert local.code_syntax == full.code_syntax, example.str()
	}
}

fn test_structural_scope_falls_back_for_link_and_footnote_definitions() {
	for definition in ['[target]: old.md', '[^footnote]: A note.'] {
		source := '# Start\n\nA [link][target] or a footnote[^footnote].\n\n' + definition
		preview := build_preview(source)!
		assert preview.structural_preview(source, source.replace(definition, definition + ' more')) == none
	}
}

fn structural_render_ranges(node ui.TextViewNode) []int {
	mut ranges := [int(node.kind), node.source_start, node.source_end, node.rendered_start,
		node.rendered_end]
	for child in node.children {
		ranges << structural_render_ranges(child)
	}
	return ranges
}

fn test_structural_enter_and_typing_reuse_real_and_temporary_layout() {
	source := '## Before\n\n- Parent\n\n## After\n\nMore text follows.'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.set_source_caret(source.index('Parent')? + 'Parent'.len)
	app.visual.active = app.block_for_source()?
	app.preview_layout(440)
	assert app.apply_visual_enter('Parent', 6)
	assert app.preview.layout_patch != none
	assert app.reader_layout != none
	blank := app.current_blank()?
	assert blank.preview.layout_patch != none
	actual_blank := app.preview_layout(440)

	mut full_blank := Desktop{ source: app.source, mode: .edit }
	full_blank.update_preview()!
	full_blank.set_source_caret(blank.offset)
	full_blank.visual.blank = new_visual_blank(app.source, full_blank.preview.doc, blank.offset, blank.exit_at)
	assert_structural_geometry(actual_blank, full_blank.preview_layout(440))

	body := 'Nested-looking text 中文🙂'
	app.type_in_visual_blank(blank, body, body.runes().len)
	assert app.preview.layout_patch != none
	assert app.reader_layout != none
	mut full := Desktop{ source: app.source, mode: .edit }
	full.update_preview()!
	assert_structural_geometry(app.preview_layout(440), full.preview_layout(440))
}

fn test_structural_fence_changes_keep_later_copy_indexes_and_geometry() {
	source := '## Before\n\nA paragraph.\n\n## After\n\n```v\nprintln("later")\n```'
	next := source.replace('A paragraph.', '```v\nprintln("first")\n```')
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.preview_layout(420)
	updated := app.preview.structural_preview(source, next) or { panic('expected a local code insertion') }
	app.accept_visual_source(next, updated, next.index('first')?)
	assert app.reader_layout != none
	assert app.preview.doc.code_blocks.map(it.index) == [0, 1]
	mut full := Desktop{ source: next, mode: .edit }
	full.update_preview()!
	assert_structural_geometry(app.preview_layout(420), full.preview_layout(420))
}

fn assert_structural_geometry(actual ui.TextViewLayout, expected ui.TextViewLayout) {
	assert math.abs(actual.height - expected.height) < 0.000001
	assert actual.items.len == expected.items.len
	for i, item in actual.items {
		checked := expected.items[i]
		assert math.abs(item.frame.y - checked.frame.y) < 0.000001
		assert ui.TextViewItem{ ...item, frame: ui.Rect{ ...item.frame, y: checked.frame.y } } == checked
	}
	assert actual.lines.len == expected.lines.len
	for i, line in actual.lines {
		checked := expected.lines[i]
		assert math.abs(line.frame.y - checked.frame.y) < 0.000001
		assert math.abs(line.baseline - checked.baseline) < 0.000001
		assert ui.TextViewLine{
			...line
			frame:    ui.Rect{ ...line.frame, y: checked.frame.y }
			baseline: checked.baseline
		} == checked
	}
}

fn test_structural_wide_table_preserves_container_and_following_tables() {
	long := 'unbreakable'.repeat(24)
	source := '## Before\n\n| A | B |\n| --- | --- |\n| ${long} | text |\n\n' +
		'## After\n\n| X | Y |\n| --- | --- |\n| ${long} | last |'
	next := source.replace('| A | B |\n| --- | --- |\n| ${long} | text |',
		'| A | B | C |\n| --- | --- | --- |\n| ${long} | text | |')
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.preview_layout(320)
	updated := app.preview.structural_preview(source, next) or { panic('expected a local table edit') }
	app.accept_visual_source(next, updated, next.index('text')?)
	assert app.reader_layout != none
	mut full := Desktop{ source: next, mode: .edit }
	full.update_preview()!
	assert_structural_geometry(app.preview_layout(320), full.preview_layout(320))
}

fn test_structural_enter_opens_an_empty_fence_then_types_without_a_full_layout() {
	source := '## Before\n\n' + visual_prose_source('```v') + '\n\n## After'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.set_source_caret(source.index('v')? + 1)
	app.visual.active = app.block_for_source()?
	app.preview_layout(540)
	assert app.apply_visual_enter('```v', 4)
	assert app.preview.layout_patch != none
	assert app.reader_layout != none
	blank := app.current_blank()?
	assert blank.kind == .code_block
	assert blank.preview.layout_patch != none
	app.preview_layout(540)
	app.type_in_visual_blank(blank, '    x := 1', 10)
	assert app.preview.layout_patch != none
	assert app.reader_layout != none
	mut full := Desktop{ source: app.source, mode: .edit }
	full.update_preview()!
	assert_structural_geometry(app.preview_layout(540), full.preview_layout(540))
}

fn test_structural_scope_declines_edits_that_can_merge_lists_or_open_a_fence() {
	for example in [
		['1. First\n\n1) Second', '1. First\n\n2. Second'],
		['```text\nBody\n```\n\n# Outside', '```text\nBody\n\n# Outside'],
	] {
		preview := build_preview(example[0])!
		assert preview.structural_preview(example[0], example[1]) == none
	}
}
