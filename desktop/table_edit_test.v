module main

import ui

fn test_table_menu_edits_body_rows_and_keeps_nearby_text() {
	source := '# Before\n\n| A | B |\n| :--- | ---: |\n| Alpha | Beta |\n| Gamma | Delta |\n\nAfter.'
	position := source.index('Beta')?
	cell := visual_table_cell(source, position)?
	assert cell.menu_items().all(it.enabled)
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	assert app.apply_table_edit(position, cell, .row_above)
	assert app.source == source.replace('| Alpha | Beta |', '|  |  |\n| Alpha | Beta |')
	blank := app.current_blank()?
	assert app.blank_table_cell(blank)?.column == 1
	assert app.apply_table_edit(blank.offset, app.blank_table_cell(blank)?, .delete_row)
	assert app.source == source
	assert app.visual_text() == 'Beta'

	header := visual_table_cell(source, source.index('A |')?)?
	assert !header.permits(.delete_row)
	assert !header.permits(.row_above)
	assert header.permits(.row_below)
}

fn test_table_menu_column_edits_preserve_alignment_markup_and_crlf() {
	source := ['| Head | Other |', '| :--- | ---: |', '| `a\\|b` | **value** |', '| short |', '',
		'After.'].join('\r\n')
	position := source.index('value')?
	cell := visual_table_cell(source, position)?
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	assert app.apply_table_edit(position, cell, .column_left)
	expected := ['| Head |  | Other |', '| :--- | --- | ---: |', '| `a\\|b` |  | **value** |',
		'| short |  |  |', '', 'After.'].join('\r\n')
	assert app.source == expected
	blank := app.current_blank()?
	assert app.blank_table_cell(blank)?.column == 1
	assert app.apply_table_edit(blank.offset, app.blank_table_cell(blank)?, .delete_column)
	assert app.source == source.replace('| short |', '| short |  |')
	assert app.visual_text() == 'value'
}

fn test_table_menu_inserts_after_a_header_and_preserves_quote_prefixes() {
	source := '> | A | B |\n> | --- | --- |\n\nAfter.'
	position := source.index('B |')?
	cell := visual_table_cell(source, position)?
	result := table_edit_source(source, position, cell, .row_below)?
	assert result.source == '> | A | B |\n> | --- | --- |\n> |  |  |\n\nAfter.'
	assert result.blank
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	assert app.apply_table_edit(position, cell, .row_below)
	assert app.current_blank()?.kind == .table_cell

	one := '| A |\n| --- |\n| B |'
	single := visual_table_cell(one, one.last_index('B')?)?
	assert !single.permits(.delete_column)
	assert table_edit_source(one, one.last_index('B')?, single, .delete_column) == none
}

fn test_table_menu_regions_follow_individual_tables_and_include_empty_rows() {
	source := '# Heading\n\n| A | B |\n| --- | --- |\n| one | two |\n|  |  |\n\nAfter.\n\n| X | Y |\n| --- | --- |\n| three | four |'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	layout := app.preview_layout(800)
	regions := table_menu_regions(layout, app.preview.visual_blocks, none)
	assert regions.len == 2
	first := regions[0]
	other := regions[1]
	assert first.position == source.index('A |')?
	assert other.position == source.index('X |')?
	assert first.frame.y + first.frame.height < other.frame.y
	viewport := ui.rect(0, 0, 800, 700)
	button := table_menu_anchor(first.frame, viewport, 68)
	assert button.x + button.width == first.frame.x + first.frame.width
	assert button.y < first.frame.y
	assert table_menu_contains(first.frame, TableMenuPointer{
		x: first.frame.x + first.frame.width - 2
		y: first.frame.y + first.frame.height - 2
	})
	assert !table_menu_contains(first.frame, TableMenuPointer{
		x: first.frame.x + first.frame.width + 10
		y: first.frame.y + 2
	})
}

fn test_new_last_column_can_be_filled_in_the_last_body_row() {
	initial := '| 列一 | 列二 |\n| --- | --- |\n| 单元格一 | 单元格二 |'
	for route in ['pointer', 'down', 'right', 'return'] {
		mut app := Desktop{ source: initial, mode: .edit }
		app.update_preview()!
		header_position := initial.index('列二')?
		cell := visual_table_cell(initial, header_position)?
		assert app.apply_table_edit(header_position, cell, .column_right)
		app.type_in_visual_blank(app.current_blank()?, '三', 1)
		assert app.visual_text() == '三'
		before := app.source
		blocks := app.preview.visual_blocks
		layout := app.preview_layout(720)
		markers := layout.items.filter(it.alt.starts_with(empty_table_hit_prefix))
		assert markers.len == 1
		marker := markers[0]
		line := layout.lines[marker.line].frame
		offset := before.len - 1
		assert empty_edit_target(marker)?.offset == offset
		colors := ui.text_view_colors(desktop_theme())
		match route {
			'pointer' {
				// The pointer can land in the cell padding as well as on its line.
				target := selection_targets(layout, 0, true).filter(it.id.starts_with(selection_hit_id +
					':' + empty_table_hit_prefix))[0]
				assert target.id.all_after(empty_table_hit_prefix).int() == offset
				assert target.frame.x < line.x && target.frame.y < line.y - 2
				assert target.frame.width > line.width && target.frame.height > line.height
				assert app.focus_empty_table_cell(offset)
			}
			'down' {
				active := app.visual.active
				target := visual_vertical_target(layout, blocks, active, blocks[active].range.end,
					1, none, colors)?
				assert target.block == -1 && target.kind == .table_cell && target.offset == offset
				assert app.focus_empty_edit_item(EmptyEditTarget{ offset: target.offset, kind: target.kind })
			}
			'right' {
				active := blocks.len - 1
				target := visual_horizontal_target(layout, blocks, active,
					blocks[active].spans.last().source_end, 1)?
				assert target.block == -1 && target.kind == .table_cell && target.offset == offset
				assert app.focus_empty_edit_item(EmptyEditTarget{ offset: target.offset, kind: target.kind })
				placed := app.preview_layout(720)
				back := visual_horizontal_target(placed, blocks, -1, app.visual_horizontal_edge(-1, -1)?, -1)?
				assert back.block == active
			}
			else {
				assert app.enter_visual_table(blocks[app.visual.active])
			}
		}
		assert app.source == before
		blank := app.current_blank()?
		assert blank.kind == .table_cell && blank.offset == offset
		placed := app.preview_layout(720)
		field := app.blank_field(placed, 0, colors)?
		assert field.frame.y == line.y
		app.type_in_visual_blank(blank, '最后一格', 4)
		assert app.source == before[..offset] + '最后一格' + before[offset..]
		assert app.visual_text() == '最后一格'
		assert app.source_caret() == app.source.len - 1
	}
}

fn test_table_menu_glass_stays_behind_rows_when_hover_changes() ! {
	source := '| A | B |\n| --- | --- |\n| one | two |'
	position := source.index('two')?
	cell := visual_table_cell(source, position)?
	mut state := ui.DropdownMenuState{ open: true }
	anchor := ui.rect(200, 50, 68, 28)
	window := ui.rect(0, 0, 600, 400)
	theme := desktop_theme()
	for index in [0, 3, 5] {
		action := ui.dropdown_menu_item_action(table_menu_id, [index])
		step := ui.dropdown_menu_update(table_menu_id, cell.menu_items(), state,
			'pointer:enter:' + action + ':200:100')?
		state = step.state
		popup := table_menu_popup(VisualTableMenu{ cell: cell, state: state }, anchor, window, theme)!
		surface := popup.children.filter(it.accessibility_role == 'menu')[0]
		assert surface.children.len == cell.menu_items().len+1
		assert surface.children[0].id == 'table-menu-glass'
		assert surface.children[0].action_id == ''
		assert surface.children[index + 1].id == action
		assert surface.children[index + 1].box.bg == theme.muted
		assert !surface.children[index + 1].box.transparent
	}
}
