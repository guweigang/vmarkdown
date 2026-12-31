module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn check_native_table_fill() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_fill)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		paged := os.getenv('VMD_TEST_TABLE_FILL_PAGED') == '1'
		mut grid := quote_edge_grid(app.source)
		grid = Grid{...grid, delim: '| --- | ---: | ---: | --- |'}
		grid.cells[0] << '核对'
		grid.cells[1] << '35'
		grid.cells[2] << ''
		grid.cells[2][1] = '1600'
		grid.cells[1][2] = if paged { '96' } else { '120' }
		grid.cells[2][2] = if paged { '128' } else { '160' }
		grid.cells << ['补充报价', '', '', '']
		grid.cells << ['待采购', '', '', '']
		grid.spec.formulas = {
			'C2': if paged { '=TIERED_DISCOUNT(B2)' } else { '=B2/10' }
			'C3': if paged { '=TIERED_DISCOUNT(B3)' } else { '=B3/10' }
		}
		if paged {
			install_desktop_plugin_code(studio_formula_template.to_string(), '.ts') or { panic(err) }
			grid.spec.repeat_head = true
			for i in 1 .. 44 { grid.cells << ['耗材 ${i:02}', '', '', ''] }
		}
		grid.spec.cols = 4
		grid.spec.rows = grid.cells.len
		baseline, _ := grid.store(app.source, 1, 0) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_size(handle, if paged { 620 } else { 1100 }, if paged { 505 } else { 720 })
		if paged { window.page_action('paper:toggle') or { panic(err) } }
		delivery_focus(mut app, '1200 |')
		after_native_test(fn [baseline, paged] () { check_quote_fill_protection(baseline, paged) })
	}

	fn fill_handle_point() TableMenuPointer {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		handles := app.table_fill_handle(layout, reader_inset(frame.width), frame.height, desktop_theme())
		handle := handles[0] or { panic('Missing active fill handle, cell text ${app.visual_text()}') }
		assert C.vmd_test_has_view(ui.native_window_handle(), handle.id.str)
		return TableMenuPointer{
			x: frame.x + handle.frame.x + handle.frame.width / 2 - app.horizontal_offset()
			y: frame.y + handle.frame.y + handle.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		}
	}

	fn check_quote_fill_protection(baseline string, paged bool) {
		mut app := (unsafe { desktop }).current()
		start := fill_handle_point()
		target := block_test_point(1, 2, false)
		fire_quote_block(0, start, false)
		assert (app.table_block_drag or { panic('Missing fill gesture') }).fill
		fire_quote_block(1, target, false)
		assert quote_block_drop().error == tr(.table_transfer_occupied)
		assert C.vmd_test_has_view(ui.native_window_handle(), c'table-fill-preview:0')
		fire_quote_block(2, target, false)
		assert app.source == baseline && app.visual.history.undo.len == 0
		delivery_focus(mut app, '35 |')
		after_native_test(fn [baseline, paged] () { quote_fill_single_value(baseline, paged) })
	}

	fn quote_fill_single_value(baseline string, paged bool) {
		start := fill_handle_point()
		target := block_test_point(3, 3, false)
		fire_quote_block(0, start, false)
		fire_quote_block(1, target, false)
		drop := quote_block_drop()
		assert drop.error == '' && drop.fill != none
		assert C.vmd_test_has_view(ui.native_window_handle(), c'table-fill-preview:0')
		fire_quote_block(2, target, false)
		check_fill_single_value(baseline, paged, 60)
	}

	fn check_fill_single_value(baseline string, paged bool, tries int) {
		window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, paged, tries] () { check_fill_single_value(baseline, paged, tries - 1) })
			return
		}
		mut app := window.current()
		grid := quote_edge_grid(app.source)
		assert [grid.cells[1][3], grid.cells[2][3], grid.cells[3][3]] == ['35', '35', '35'], app.status_text()
		after := app.source
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline && app.active_table_axis_selection() == none
		C.vmd_test_press_command_key(handle, c'z', 6, true)
		assert app.source == after && quote_selected_range(app).bottom() == 3
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, paged] () { start_quote_series(baseline, paged) })
	}

	fn start_quote_series(baseline string, paged bool) {
		select_quote_block()
		start := fill_handle_point()
		if !paged {
			target := block_test_point(4, 2, false)
			fire_quote_block(0, start, false)
			fire_quote_block(1, target, false)
			assert quote_block_drop().error == ''
			assert (unsafe { desktop }).current().source == baseline
			fire_quote_block(2, target, false)
			check_quote_series(baseline, 4, false, 60)
			return
		}
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote grid') }
		parts := app.table_axis_fragments(focus.axes, 0, layout.height)
		assert parts.len >= 2
		item := layout.items.filter(it.kind == .text && it.rendered_start >= 0 && it.text.starts_with('耗材 ')
			&& it.frame.y > parts[1].top + 35 && it.frame.y < parts[1].bottom - 70)[0] or { panic('Missing second page') }
		row := (table_axis_focus_for_item(layout, item, 0) or { panic('Missing continued row') }).row
		target := block_test_point(row, 2, false)
		assert target.y > frame.y + frame.height
		before := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		fire_quote_block(0, start, false)
		fire_quote_block(1, TableMenuPointer{target.x, frame.y + frame.height - 17}, false)
		await_quote_fill_scroll(baseline, row, before, 55)
	}

	fn await_quote_fill_scroll(baseline string, row int, offset f64, tries int) {
		// Observe each completed drag step. Wall-clock polling can miss a whole page.
		mut observer := unsafe { long_drag_observer }
		observer.callback = fn [baseline, row, offset, tries] () {
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			mut target_row := row
			mut target := block_test_point(target_row, 2, false)
			if target.y < frame.y + 25 {
				layout := app.reader_display_layout(frame)
				for item in layout.items {
					y := frame.y + item.frame.y - scroll
					if item.kind != .text || item.rendered_start < 0 || !item.text.starts_with('耗材 ')
						|| y < frame.y + 35 || y > frame.y + frame.height - 50 { continue }
					focus := table_axis_focus_for_item(layout, item, 0) or { continue }
					if focus.row < row { continue }
					target_row = focus.row
					target = block_test_point(target_row, 2, false)
					break
				}
			}
			if target.y < frame.y + 25 || target.y >= frame.y + frame.height - 38 || math.abs(scroll - offset) < 40 {
				assert tries > 0, 'Fill scroll did not arrive at a continued row, target ${target_row}, y ${target.y}, travel ${scroll-offset}'
				await_quote_fill_scroll(baseline, row, offset, tries - 1)
				return
			}
			fire_quote_block(1, target, false)
			assert quote_block_drop().error == ''
			assert C.vmd_test_has_view(ui.native_window_handle(), c'table-fill-preview:1')
			assert app.source == baseline
			fire_quote_block(2, target, false)
			check_quote_series(baseline, target_row, true, 60)
		}
	}

	fn check_quote_series(baseline string, row int, paged bool, tries int) {
		window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, row, paged, tries] () { check_quote_series(baseline, row, paged, tries - 1) })
			return
		}
		app := window.current()
		grid := quote_edge_grid(app.source)
		amount := 1200 + (row - 1) * 400
		address := 'B${row + 1}'
		assert grid.cells[row][1] == amount.str(), app.status_text()
		assert grid.cells[row][2] == if paged { (amount * 8 / 100).str() } else { (amount / 10).str() }
		assert grid.spec.formulas['C${row + 1}'] == if paged { '=TIERED_DISCOUNT(${address})' } else { '=${address}/10' }
		assert grid.cells[1][1] == '1200' && grid.cells[2][1] == '1600'
		assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 1}, TableCoordinate{row, 2}}
		assert app.visual.history.undo.len == 1
		after := app.source
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline
		assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
		C.vmd_test_press_command_key(handle, c'z', 6, true)
		assert app.source == after && quote_selected_range(app).bottom() == row
		if !paged {
			C.vmd_test_press_command_key(handle, c'z', 6, false)
			mut doc := window.current()
			delivery_focus(mut doc, '补充报价')
			after_native_test(fn [baseline] () { quote_fill_right(baseline) })
			return
		}
		finish_quote_fill()
	}

	fn quote_fill_right(baseline string) {
		start := fill_handle_point()
		target := block_test_point(3, 3, false)
		fire_quote_block(0, start, false)
		fire_quote_block(1, target, false)
		assert quote_block_drop().error == ''
		assert (quote_block_drop().fill or { panic('Missing horizontal fill') }).rows == false
		fire_quote_block(2, target, false)
		app := (unsafe { desktop }).current()
		grid := quote_edge_grid(app.source)
		assert grid.cells[3] == ['补充报价', '补充报价', '补充报价', '补充报价']
		assert quote_selected_range(app) == TableCellRange{TableCoordinate{3, 0}, TableCoordinate{3, 3}}
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
		assert app.source == baseline
		finish_quote_fill()
	}

	fn finish_quote_fill() {
		println('PASS: Native quote fill handle, overwrite protection, repeated value, sequence, formula translation and undo/redo.')
		exit(0)
	}
}
