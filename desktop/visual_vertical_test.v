module main

import ui

fn test_visual_vertical_movement_preserves_horizontal_target_across_short_paragraph() {
	mut app := Desktop{ source: 'abcdefgh\n\nx\n\nabcdefgh' }
	app.update_preview()!
	blocks := app.preview.visual_blocks
	lay := app.preview_layout(650)
	colors := ui.text_view_colors(desktop_theme())
	start := blocks[0].range.end
	short := visual_vertical_target(lay, blocks, 0, start, 1, none, colors)?
	assert short.block == 1
	assert short.offset == blocks[1].range.end
	long := visual_vertical_target(lay, blocks, short.block, short.offset, 1, short, colors)?
	assert long.block == 2
	assert long.offset == blocks[2].range.end
	back := visual_vertical_target(lay, blocks, long.block, long.offset, -1, long, colors)?
	first := visual_vertical_target(lay, blocks, back.block, back.offset, -1, back, colors)?
	assert first.block == 0
	assert first.offset == start
}

fn test_visual_vertical_navigation_distinguishes_lines_in_one_block() {
	mut app := Desktop{ source: '```text\nfirst line\nsecond line\n```\n\nNext paragraph.' }
	app.update_preview()!
	blocks := app.preview.visual_blocks
	lay := app.preview_layout(650)
	colors := ui.text_view_colors(desktop_theme())
	first := visual_vertical_target(lay, blocks, 0, blocks[0].range.start, 1, none, colors)?
	assert first.block == 0
	next := visual_vertical_target(lay, blocks, first.block, first.offset, 1, first, colors)?
	assert next.block == 1
	assert next.offset >= blocks[1].range.start && next.offset < blocks[1].range.end
	assert visual_vertical_target(lay, blocks, next.block, next.offset, 1, next, colors) == none
}

fn test_source_vertical_navigation_through_consecutive_blank_lines() {
	text := '一二三四\r\n\r\n\nabcdef'
	first := source_vertical_at_blank(text, 3, 1, none)?
	assert first.caret == 6
	second := source_vertical_at_blank(text, first.caret, 1, first)?
	assert second.caret == 8
	third := source_vertical_at_blank(text, second.caret, 1, second)?
	assert third.caret == 12
	reverse := source_vertical_at_blank(text, third.caret, -1, third)?
	assert reverse.caret == second.caret
	assert reverse.column == 3
}

fn test_visual_navigation_enters_empty_list_items_and_preserves_the_source() {
	source := '- \n- f\n- adffasd\n- afd\n-'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	blocks := app.preview.visual_blocks
	layout := app.preview_layout(650)
	colors := ui.text_view_colors(desktop_theme())
	assert layout.items.filter(it.alt.starts_with(empty_list_hit_prefix)).len == 2
	target := visual_vertical_target(layout, blocks, 2, blocks[2].range.end, 1, none, colors)?
	assert target.block == -1
	assert target.offset == source.len - 1
	assert app.focus_empty_list_item(target.offset)
	assert app.source == source
	assert app.source_caret() == source.len
	blank := app.current_blank()?
	placed := app.preview_layout(650)
	assert app.blank_field(placed, 0, colors) != none
	back := visual_vertical_target(placed, blocks, -1, -1, -1, target, colors)?
	assert back.block == 2
	assert back.offset == blocks[2].range.end
	app.type_in_visual_blank(blank, '末行', 2)
	assert app.source == source + ' 末行'
	assert app.visual_text() == '末行'
}

fn test_adjacent_empty_list_items_keep_source_offsets_when_the_first_is_focused() {
	source := '-\n-\n- tail'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	assert app.focus_empty_list_item(0)
	lay := app.preview_layout(650)
	marker := lay.items.filter(it.alt.starts_with(empty_list_hit_prefix))[0]
	assert empty_edit_target(marker)?.offset == 2
	assert app.focus_empty_list_item(2)
	assert app.source_caret() == 3
	assert app.source == source
}

fn test_horizontal_navigation_visits_empty_list_items_in_source_order() {
	source := '- afd\n-\n- \n- next'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.visual.active = 0
	blocks := app.preview.visual_blocks
	layout := app.preview_layout(650)
	assert app.visual_horizontal_edge(blocks[0].range.start, 1) == none
	first := visual_horizontal_target(layout, blocks, 0, app.visual_horizontal_edge(blocks[0].range.end, 1)?, 1)?
	assert first.block == -1
	assert first.offset == 6
	assert app.focus_empty_list_item(first.offset)
	placed := app.preview_layout(650)
	second := visual_horizontal_target(placed, blocks, -1, app.visual_horizontal_edge(-1, 1)?, 1)?
	assert second.block == -1
	assert second.offset == 8
	back := visual_horizontal_target(placed, blocks, -1, app.visual_horizontal_edge(-1, -1)?, -1)?
	assert back.block == 0
	assert back.offset == blocks[0].range.end
	assert app.source == source
}
