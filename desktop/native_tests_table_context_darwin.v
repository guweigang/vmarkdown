module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_table_context_choice(voidptr, f64, f64, &char, &char, &char) bool

	fn check_native_table_context() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_context)
			return
		}
		paged := os.getenv('VMD_TEST_TABLE_CONTEXT_PAGED') == '1'
		mut window := unsafe { desktop }
		mut app := window.current()
		mut quote := quote_edge_grid(app.source)
		quote.cells << ['押金', '0', '1320']
		quote.cells[1][2] = '120'
		quote.cells[2][2] = '60'
		quote.spec.formulas = {'C2': '=B2/10', 'C3': '=B3/10', 'C4': '=B2+C2'}
		quote.spec.heights = [0, 35, 60]
		if paged {
			quote.spec.repeat_head = true
			for i in 1 .. 45 { quote.cells << ['付款批次 ${i:02}', '100', '0'] }
		}
		quote.spec.rows = quote.cells.len
		baseline, _ := quote.store(app.source, 1, 1) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_width(handle, if paged { 620 } else { 1100 })
		if paged { window.page_action('paper:toggle') or { panic(err) } }
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, paged] () { check_quote_context_moves(baseline, paged) })
	}

	fn quote_corner_point(app &Desktop, page int) (f64, f64) {
		button := quote_axis_labels(app).filter(it.id.starts_with('table:axis:all:')
			&& it.id.ends_with(':${page}'))[0] or { panic('Missing corner on page ${page}') }
		frame := app.content_frame(ui.bounds())
		scroll_y := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		return frame.x + button.frame.x + button.frame.width - 2 - app.horizontal_offset(),
			frame.y + button.frame.y + button.frame.height - 2 - scroll_y
	}

	fn quote_native_context(x f64, y f64, action string, disabled string, absent string) bool {
		return C.vmd_test_table_context_choice(ui.native_window_handle(), x, y, action.str, disabled.str, absent.str)
	}

	fn check_quote_context_moves(baseline string, paged bool) {
		mut app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		x, y := quote_corner_point(app, 0)
		frame := app.content_frame(ui.bounds())
		assert math.abs(ui.bounds().width - if paged { 620 } else { 1100 }) <= 2
		assert app.table_insertion_at(frame, TableMenuPointer{x, y}) == ''
		C.vmd_test_click_document_point(handle, x, y)
		all := app.active_table_axis_selection() or { panic('Corner did not select all') }
		assert all.whole && quote_selected_range(app).top() == 0
		assert quote_selected_range(app).bottom() + 1 == quote_edge_grid(app.source).spec.rows
		assert quote_native_context(x, y, '', tr(.table_clear_contents), tr(.table_move_rows_down))
		assert app.source == baseline && app.object_drag == none && app.visual.history.undo.len == 0

		C.vmd_test_press_text_key(handle, c'\xef\x9c\x83', 124, true)
		assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 0}, TableCoordinate{1, 1}}
		click_quote_axis(app, 'row', '2', 0)
		row_x, row_y := quote_range_point(app, '茶叶')
		assert quote_native_context(row_x, row_y, tr(.table_move_rows_down), tr(.table_move_rows_up), tr(.table_move_columns_right))
		after_native_test(fn [baseline, paged] () { check_quote_row_result(baseline, paged) })
	}

	fn check_quote_row_result(baseline string, paged bool) {
		mut app := (unsafe { desktop }).current()
		grid := quote_edge_grid(app.source)
		assert grid.cells[1][0] == '咖啡' && grid.cells[2][0] == '茶叶', app.status_text()
		assert grid.spec.heights[1] == 60 && grid.spec.heights[2] == 35
		assert grid.spec.formulas['C4'] == '=B3+C3'
		assert grid.cells[2][2] == '120' && grid.cells[3][2] == '1320'
		selected := app.active_table_axis_selection() or { panic('Expected moved row selection') }
		assert selected.row && selected.index == 2
		rows_moved := app.source
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline
		assert (app.active_table_axis_selection() or { panic('Expected restored row selection') }).index == 1
		C.vmd_test_press_command_key(handle, c'z', 6, true)
		assert app.source == rows_moved
		assert (app.active_table_axis_selection() or { panic('Expected redone row selection') }).index == 2

		click_quote_axis(app, 'column', 'C', 0)
		col_x, col_y := quote_range_point(app, '120')
		assert quote_native_context(col_x, col_y, tr(.table_move_columns_left), tr(.table_clear_contents), tr(.table_move_rows_down))
		after_native_test(fn [rows_moved, paged] () { check_quote_column_result(rows_moved, paged) })
	}

	fn check_quote_column_result(rows_moved string, paged bool) {
		mut app := (unsafe { desktop }).current()
		mut grid := quote_edge_grid(app.source)
		assert grid.cells[0] == ['商品', '折扣额', '采购金额'], app.status_text()
		assert grid.spec.formulas['B2'] == '=C2/10' && grid.spec.formulas['B3'] == '=C3/10'
		assert grid.spec.formulas['B4'] == '=C3+B3'
		assert grid.cells[2] == ['茶叶', '120', '1200'] && grid.cells[3][1] == '1320'
		grid.calculate() or { panic(err) }
		assert grid.cells[3][1] == '1320'
		next := app.source
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == rows_moved
		assert (app.active_table_axis_selection() or { panic('Expected restored column selection') }).index == 2
		C.vmd_test_press_command_key(handle, c'z', 6, true)
		assert app.source == next
		assert (app.active_table_axis_selection() or { panic('Expected redone column selection') }).index == 1

		x, y := quote_range_point(app, '咖啡')
		assert quote_native_context(x, y, '', tr(.table_move_rows_up), '')
		assert app.active_table_axis_selection() == none && app.visual_text() == '咖啡'
		C.vmd_test_click_document_point(handle, x, y)
		assert app.object_drag == none && app.visual_text() == '咖啡'
		end_x, end_y := quote_range_point(app, '茶叶')
		C.vmd_test_shift_click_document_point(handle, end_x, end_y)
		assert quote_native_context(end_x, end_y, tr(.table_clear_contents), '', tr(.table_move_columns_right))
		after_native_test(fn [next, paged] () {
			mut app := (unsafe { desktop }).current()
			assert !app.source.contains('咖啡 |') && !app.source.contains('茶叶 |')
			assert app.source.contains('|  | 120 | 1200 |')
			assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 0}, TableCoordinate{2, 0}}
			C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
			assert app.source == next
			if !paged { finish_quote_context() }
			delivery_focus(mut app, '茶叶')
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			focus := app.table_axis_focus(layout) or { panic('Missing table') }
			parts := app.table_axis_fragments(focus.axes, 0, layout.height)
			assert parts.len > 1
			app.preview_y = math.max(0, parts[1].top - 40)
			ui.refresh()
			ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
			after_native_test(fn [next, parts] () {
				app := (unsafe { desktop }).current()
				x, y := quote_corner_point(app, parts[1].page)
				assert quote_native_context(x, y, '', tr(.table_clear_contents), tr(.table_move_columns_right))
				assert (app.active_table_axis_selection() or { panic('Missing whole-table selection') }).whole
				assert app.source == next && app.object_drag == none
				assert !C.vmd_test_has_view(ui.native_window_handle(), c'table-insert-preview')
				check_quote_continued_row(next, parts[1])
			})
		})
	}

	fn check_quote_continued_row(before string, part TableAxisFragment) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		item := layout.items.filter(it.kind == .text && it.rendered_start >= 0
			&& it.text.starts_with('付款批次 ') && it.frame.y > part.top + 55
			&& it.frame.y < part.bottom - 35)[0] or { panic('Missing data row on continuation page') }
		focus := table_axis_focus_for_item(layout, item, 0) or { panic('Missing continued row geometry') }
		original := quote_edge_grid(app.source)
		click_quote_axis(app, 'row', (focus.row + 1).str(), part.page)
		x, y := quote_range_point(app, item.text)
		assert quote_native_context(x, y, tr(.table_move_rows_down), '', tr(.table_move_columns_right))
		app = (unsafe { desktop }).current()
		next := quote_edge_grid(app.source)
		assert next.cells[focus.row + 1] == original.cells[focus.row]
		assert next.spec.formulas == original.spec.formulas
		assert (app.active_table_axis_selection() or { panic('Missing moved continued row') }).index == focus.row + 1
		after := app.source
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == before
		assert (app.active_table_axis_selection() or { panic('Missing original continued row') }).index == focus.row
		C.vmd_test_press_command_key(handle, c'z', 6, true)
		assert app.source == after
		finish_quote_context()
	}

	fn finish_quote_context() {
		println('PASS: Native quote table corner and selection-aware menus, row and column movement, formula references, batch clear and undo/redo.')
		exit(0)
	}
}
