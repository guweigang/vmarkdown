module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_block_drag_event(voidptr, int, f64, f64, bool)

	fn check_native_block_drag() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_block_drag)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		paged := os.getenv('VMD_TEST_TABLE_BLOCK_PAGED') == '1'
		mut grid := quote_edge_grid(app.source)
		grid = Grid{...grid, delim: '| --- | ---: | ---: | --- | ---: |'}
		grid.cells[0] << ['核对金额', '复算']
		grid.cells[1] << ['', '']
		grid.cells[2] << ['', '']
		grid.cells[1][2] = if paged { '96' } else { '120' }
		grid.cells[2][2] = if paged { '24' } else { '60' }
		grid.cells << ['合计', if paged { '1296' } else { '1320' }, '', '', '']
		grid.spec.formulas = {
			'C2': if paged { '=TIERED_DISCOUNT(B2)' } else { '=B2/10' }
			'C3': if paged { '=TIERED_DISCOUNT(B3)' } else { '=B3/10' }
			'B4': '=B2+C2'
		}
		if paged {
			install_desktop_plugin_code(studio_formula_template.to_string(), '.ts') or { panic(err) }
			grid.spec.repeat_head = true
			for i in 1 .. 44 { grid.cells << ['耗材 ${i:02}', '', '', '', ''] }
		}
		grid.spec.cols = 5
		grid.spec.rows = grid.cells.len
		baseline, _ := grid.store(app.source, 1, 0) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_size(handle, if paged { 620 } else { 1100 }, if paged { 505 } else { 720 })
		if paged { window.page_action('paper:toggle') or { panic(err) } }
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, paged] () { check_quote_block_protection(baseline, paged) })
	}

	fn block_test_point(row int, col int, edge bool) TableMenuPointer {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote axes') }
		at := TableCoordinate{row, col}
		regions := app.table_block_regions(layout, focus.axes, TableCellRange{at, at}, reader_inset(frame.width), 5000)
		part := regions[0] or { panic('Missing cell rectangle ${row}:${col}') }
		return TableMenuPointer{
			x: frame.x + part.frame.x + part.frame.width / 2 - app.horizontal_offset()
			y: frame.y + part.frame.y + if edge { 2.5 } else { part.frame.height / 2 }
				- ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		}
	}

	fn select_quote_block() {
		handle := ui.native_window_handle()
		first := block_test_point(1, 1, false)
		last := block_test_point(2, 2, false)
		C.vmd_test_click_document_point(handle, first.x, first.y)
		C.vmd_test_shift_click_document_point(handle, last.x, last.y)
		assert quote_selected_range((unsafe { desktop }).current()) == TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
	}

	fn fire_quote_block(phase int, p TableMenuPointer, option bool) {
		C.vmd_test_block_drag_event(ui.native_window_handle(), phase, p.x, p.y, option)
	}

	fn quote_block_drop() TableBlockDrop {
		app := (unsafe { desktop }).current()
		drag := app.table_block_drag or { panic('Missing block drag') }
		return drag.drop or { panic('Missing block preview') }
	}

	fn check_quote_block_protection(baseline string, paged bool) {
		select_quote_block()
		start := block_test_point(1, 1, true)
		target := block_test_point(2, 0, false)
		fire_quote_block(0, start, false)
		fire_quote_block(1, target, true)
		assert quote_block_drop().error == tr(.table_transfer_overlap)
		fire_quote_block(1, target, false)
		drop := quote_block_drop()
		assert drop.error == tr(.table_transfer_occupied)
		assert C.vmd_test_has_view(ui.native_window_handle(), c'table-block-preview:0:0')
		fire_quote_block(2, target, false)
		app := (unsafe { desktop }).current()
		assert app.source == baseline && app.visual.history.undo.len == 0
		assert app.table_block_drag == none
		copy_quote_block(baseline, paged)
	}

	fn copy_quote_block(baseline string, paged bool) {
		start := block_test_point(1, 1, true)
		target := block_test_point(1, 3, false)
		fire_quote_block(0, start, false)
		fire_quote_block(1, target, false)
		assert !quote_block_drop().transfer.copy
		fire_quote_block(1, target, true)
		assert quote_block_drop().transfer.copy
		assert C.vmd_test_has_view(ui.native_window_handle(), c'table-block-copy:0')
		assert (unsafe { desktop }).current().source == baseline
		fire_quote_block(2, target, true)
		wait_quote_copy(baseline, paged, 45)
	}

	fn wait_quote_copy(baseline string, paged bool, tries int) {
		window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, paged, tries] () { wait_quote_copy(baseline, paged, tries - 1) })
			return
		}
		mut app := window.current()
		grid := quote_edge_grid(app.source)
		assert grid.cells[1][1] == '1200' && grid.cells[1][3] == '1200', app.status_text()
		assert grid.cells[1][2] == grid.cells[1][4]
		assert grid.spec.formulas['E2'] == if paged { '=TIERED_DISCOUNT(D2)' } else { '=D2/10' }
		assert grid.spec.formulas['B4'] == '=B2+C2'
		verify_block_history(baseline, TableCellRange{TableCoordinate{1, 3}, TableCoordinate{2, 4}})
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
		if paged {
			prepare_quote_block_scroll(baseline, false)
		} else {
			start := block_test_point(1, 1, true)
			target := block_test_point(1, 3, false)
			fire_quote_block(0, start, false)
			fire_quote_block(1, target, false)
			assert quote_block_drop().error == ''
			fire_quote_block(2, target, false)
			verify_quote_move(baseline, 1, false, 45)
		}
	}

	fn prepare_quote_block_scroll(baseline string, copy bool) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing source quote axes') }
		parts := app.table_axis_fragments(focus.axes, 0, layout.height)
		assert parts.len >= 2
		item := layout.items.filter(it.kind == .text && it.rendered_start >= 0 && it.text.starts_with('耗材 ')
			&& it.frame.y > parts[1].top + 30 && it.frame.y < parts[1].bottom - 60)[0] or { panic('Missing continued data rows') }
		at := table_axis_focus_for_item(layout, item, 0) or { panic('Missing continued row') }
		start_region := app.table_block_regions(layout, focus.axes,
			TableCellRange{TableCoordinate{1, 1}, TableCoordinate{1, 1}}, reader_inset(frame.width), layout.height)[0] or {
			panic('Missing source cell')
		}
		source_offset := math.max(0, start_region.frame.y - 65)
		app.preview_y = source_offset
		ui.refresh()
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), source_offset)
		after_native_test(fn [baseline, at, copy] () {
			app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			start := block_test_point(1, 1, true)
			target := block_test_point(at.row, 3, false)
			assert target.y >= frame.y + frame.height
			offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			fire_quote_block(0, start, copy)
			assert app.table_block_drag != none, 'No native block drag at the source edge. Option ${copy}, point ${start}'
			fire_quote_block(1, TableMenuPointer{target.x, frame.y + frame.height - 18}, copy)
			wait_quote_block_scroll(baseline, at.row, offset, copy, 55)
		})
	}

	fn wait_quote_block_scroll(baseline string, row int, offset f64, copy bool, tries int) {
		// Observe each completed drag step. Wall-clock polling can miss a whole page.
		mut observer := unsafe { long_drag_observer }
		observer.callback = fn [baseline, row, offset, copy, tries] () {
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			mut target_row := row
			mut target := block_test_point(target_row, 3, false)
			travel := ui.scroll_offset(ui.text_view_scroll_id(preview_id)) - offset
			// A busy run loop may advance past the first continued row
			// before this test callback. Choose another visible data row.
			page_offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			if target.y < frame.y + 25 {
				layout := app.reader_display_layout(frame)
				for item in layout.items {
					y := frame.y + item.frame.y - page_offset
					if item.kind != .text || item.rendered_start < 0 || !item.text.starts_with('耗材 ')
						|| y < frame.y + 35 || y > frame.y + frame.height - 50 {
						continue
					}
					focus := table_axis_focus_for_item(layout, item, 0) or { continue }
					if focus.row < row { continue }
					target_row = focus.row
					target = block_test_point(target_row, 3, false)
					break
				}
			}
			if target.y < frame.y + 25 || target.y > frame.y + frame.height - 35 || travel < 40 {
				assert tries > 0, 'Block autoscroll did not arrive. Copy ${copy}, travel ${travel}, y ${target.y}'
				wait_quote_block_scroll(baseline, row, offset, copy, tries - 1)
				return
			}
			fire_quote_block(1, target, copy)
			assert quote_block_drop().transfer.target == TableCoordinate{target_row, 3}
			assert quote_block_drop().transfer.copy == copy
			assert C.vmd_test_has_view(ui.native_window_handle(), c'table-block-preview:1:0')
			assert app.source == baseline
			fire_quote_block(2, target, copy)
			if copy {
				verify_quote_cross_copy(baseline, target_row, 45)
			} else {
				verify_quote_move(baseline, target_row, true, 45)
			}
		}
	}

	fn verify_quote_move(baseline string, row int, paged bool, tries int) {
		window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, row, paged, tries] () { verify_quote_move(baseline, row, paged, tries - 1) })
			return
		}
		app := window.current()
		grid := quote_edge_grid(app.source)
		assert grid.cells[1][1] == '' && grid.cells[1][2] == '' && grid.cells[row][3] == '1200', app.status_text()
		address := 'D${row + 1}'
		assert grid.spec.formulas['E${row + 1}'] == if paged { '=TIERED_DISCOUNT(${address})' } else { '=${address}/10' }
		assert grid.spec.formulas['B4'] == '=${address}+E${row + 1}'
		assert grid.cells[3][1] == if paged { '1296' } else { '1320' }
		verify_block_history(baseline, TableCellRange{TableCoordinate{row, 3}, TableCoordinate{row + 1, 4}})
		if !paged { finish_quote_block_test() }
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
		prepare_quote_block_scroll(baseline, true)
	}

	fn verify_quote_cross_copy(baseline string, row int, tries int) {
		window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, row, tries] () { verify_quote_cross_copy(baseline, row, tries - 1) })
			return
		}
		app := window.current()
		grid := quote_edge_grid(app.source)
		assert grid.cells[1][1] == '1200' && grid.cells[1][2] == '96'
		assert grid.cells[row][3] == '1200' && grid.cells[row][4] == '96'
		assert grid.spec.formulas['C2'] == '=TIERED_DISCOUNT(B2)'
		assert grid.spec.formulas['E${row + 1}'] == '=TIERED_DISCOUNT(D${row + 1})'
		assert grid.spec.formulas['B4'] == '=B2+C2'
		verify_block_history(baseline, TableCellRange{TableCoordinate{row, 3}, TableCoordinate{row + 1, 4}})
		finish_quote_block_test()
	}

	fn finish_quote_block_test() {
		println('PASS: Native quote block border, protected preview, live Option copy, move references, paged transfer and undo/redo.')
		exit(0)
	}

	fn verify_block_history(baseline string, destination TableCellRange) {
		app := (unsafe { desktop }).current()
		assert quote_selected_range(app) == destination
		assert app.visual.history.undo.len == 1
		next := app.source
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline
		assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
		C.vmd_test_press_command_key(handle, c'z', 6, true)
		assert app.source == next && quote_selected_range(app) == destination
	}
}
