module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_shift_click_document_point(voidptr, f64, f64)

	fn check_native_table_range() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_range)
			return
		}
		paged := os.getenv('VMD_TEST_TABLE_RANGE_PAGED') == '1'
		mut window := unsafe { desktop }
		mut app := window.current()
		mut quote := quote_edge_grid(app.source)
		quote.spec.formulas['C2'] = if paged { '=TIERED_DISCOUNT(B2)' } else { '=B2/10' }
		quote.spec.formulas['C3'] = if paged { '=TIERED_DISCOUNT(B3)' } else { '=B3/10' }
		quote.cells[1][2] = if paged { '96' } else { '120' }
		quote.cells[2][2] = if paged { '24' } else { '60' }
		if paged {
			install_desktop_plugin_code(studio_formula_template.to_string(), '.ts') or { panic(err) }
			quote.spec.repeat_head = true
			for i in 1 .. 45 { quote.cells << ['耗材 ${i:02}', '${i * 100}', ''] }
			quote.spec.rows = quote.cells.len
		}
		baseline, _ := quote.store(app.source, 1, 1) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		width := os.getenv('VMD_TEST_RANGE_WIDTH').int()
		if paged && width > 0 {
			C.vmd_test_document_size(handle, width, 620)
		} else {
			C.vmd_test_document_width(handle, if paged { 620 } else { 1100 })
		}
		if paged { window.page_action('paper:toggle') or { panic(err) } }
		if paged && width > 0 {
			window.change_sheet_view('paper:zoom:' + os.getenv('VMD_TEST_RANGE_ZOOM').int().str())
		}
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, paged] () { check_quote_range_gesture(baseline, paged) })
	}

	fn quote_range_point(app &Desktop, needle string) (f64, f64) {
		mut doc := unsafe { desktop }.current()
		frame := app.content_frame(ui.bounds())
		layout := doc.reader_display_layout(frame)
		item := layout.items.filter(it.kind == .text && it.text == needle)[0] or { panic(needle) }
		return frame.x + reader_inset(frame.width) - app.horizontal_offset() + item.text_x + item.advance / 2,
			frame.y + item.frame.y + item.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	}

	fn check_quote_range_gesture(baseline string, paged bool) {
		mut app := (unsafe { desktop }).current()
		if paged && os.getenv('VMD_TEST_RANGE_WIDTH') != '' {
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			focus := app.table_axis_focus(layout) or { panic('Missing table') }
			scroll := ui.text_view_scroll_id(preview_id)
			ui.scroll_to_offset(scroll, math.max(0, focus.axes.frame.y - 42))
			ui.scroll_to_horizontal_offset(scroll, math.max(0, focus.axes.frame.x + reader_inset(frame.width) - 46))
			println('width ${ui.bounds().width} scale ${app.sheets.scale} horizontal ${app.horizontal_offset()}')
		}
		from_amount := os.getenv('VMD_TEST_RANGE_AMOUNT') == '1'
		x, y := quote_range_point(app, if from_amount { '1200' } else { '茶叶' })
		end_x, end_y := quote_range_point(app, if from_amount { '咖啡' } else { '600' })
		handle := ui.native_window_handle()
		C.vmd_test_move_document_pointer(handle, x, y)
		assert_quote_cell_hit(handle, x, y)
		assert_quote_cell_hit(handle, end_x, end_y)
		C.vmd_test_drag_document_text(handle, x, y, end_x, end_y)
		await_quote_range_release(baseline, paged, from_amount, 20)
	}

	fn await_quote_range_release(baseline string, paged bool, from_amount bool, tries int) {
		after_native_test(fn [baseline, paged, from_amount, tries] () {
			mut app := (unsafe { desktop }).current()
			// A timer can run between posted drag events. Never repeat the gesture.
			if app.table_range_drag != none && tries > 0 {
				await_quote_range_release(baseline, paged, from_amount, tries - 1)
				return
			}
			r := quote_selected_range(app)
			col := if from_amount { 1 } else { 0 }
			assert r == TableCellRange{TableCoordinate{1, col}, TableCoordinate{2, 1 - col}}, '${r}'
			assert app.source == baseline && app.object_drag == none && app.table_axis_drag == none
			assert app.table_range_drag == none && app.table_block_drag == none
			assert C.vmd_test_copy_selection(ui.native_window_handle(), c'茶叶\t1200\n咖啡\t600')
			x, y := quote_range_point(app, '1200')
			assert_quote_cell_hit(ui.native_window_handle(), x, y)
			C.vmd_test_click_document_point(ui.native_window_handle(), x, y)
			assert app.active_table_axis_selection() == none && app.visual_text() == '1200', 'Click retained the rectangle or selected ${app.visual_text()}'
			x3, y3 := quote_range_point(app, '600')
			assert_quote_cell_hit(ui.native_window_handle(), x3, y3)
			C.vmd_test_shift_click_document_point(ui.native_window_handle(), x3, y3)
			assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 1}}
			C.vmd_test_press_text_key(ui.native_window_handle(), c'\xef\x9c\x80', 126, true)
			assert quote_selected_range(app).end == TableCoordinate{1, 1}
			C.vmd_test_press_text_key(ui.native_window_handle(), c'\xef\x9c\x81', 125, true)
			assert quote_selected_range(app).end == TableCoordinate{2, 1}
			assert C.vmd_test_paste_selection(ui.native_window_handle(), c'1\t2', false)
			assert app.source == baseline && app.visual.history.undo.len == 0
			assert C.vmd_test_paste_selection(ui.native_window_handle(), c'1500\n900', false)
			verify_quote_batch(baseline, paged, 45)
		})
	}

	fn assert_quote_cell_hit(handle voidptr, x f64, y f64) {
		hit := unsafe { cstring_to_vstring(C.vmd_test_document_hit(handle, x, y)) }
		assert !hit.starts_with('size:') && !hit.starts_with('table:axis:') && !hit.starts_with('table:insert') && !hit.starts_with('table:fill-handle:') && !hit.starts_with('table:block-edge:'), 'Cell (${x}, ${y}) intercepted by ${hit}'
	}

	fn quote_selected_range(app &Desktop) TableCellRange {
		selection := app.active_table_axis_selection() or { panic('No table selection, active ${app.visual_text()}, drag ${app.table_range_drag != none}, resize ${app.object_drag != none}, axis ${app.table_axis_drag != none}') }
		return selection.cells or { panic('No rectangle') }
	}

	fn verify_quote_batch(baseline string, paged bool, tries int) {
		window := unsafe { desktop }
		mut app := window.current()
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, paged, tries] () { verify_quote_batch(baseline, paged, tries - 1) })
			return
		}
		result := app.source
		quote := quote_edge_grid(result)
		assert quote.cells[1][1] == '1500' && quote.cells[2][1] == '900', 'Recalc status ${app.status}: ${app.status_text()}, generation ${app.grid_generation}, range ${app.table_selection_bookmark()}'
		assert quote.cells[1][2] == if paged { '120' } else { '150' }
		assert quote.cells[2][2] == if paged { '36' } else { '90' }
		assert app.visual.history.undo.len == 1
		r := quote_selected_range(app)
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
		assert app.source == baseline && quote_selected_range(app) == r
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, true)
		assert app.source == result && quote_selected_range(app) == r
		C.vmd_test_press_text_key(ui.native_window_handle(), c'\xef\x9c\x83', 124, true)
		assert quote_selected_range(app).end.col == 2
		assert C.vmd_test_paste_selection(ui.native_window_handle(), c'1', false)
		assert app.source == result && app.visual.history.undo.len == 1
		assert !C.vmd_test_has_view(ui.native_window_handle(), c'table-insert-preview')
		C.vmd_test_press_text_key(ui.native_window_handle(), c'\xef\x9c\x82', 123, true)
		assert quote_selected_range(app) == r
		assert C.vmd_test_paste_selection(ui.native_window_handle(), if paged { c'-1\n1000' } else { c'文本\n1000' }, false)
		verify_quote_failed_batch(result, paged, 45)
	}

	fn verify_quote_failed_batch(baseline string, paged bool, tries int) {
		window := unsafe { desktop }
		mut app := window.current()
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, paged, tries] () { verify_quote_failed_batch(baseline, paged, tries - 1) })
			return
		}
		assert app.source == baseline && app.visual.history.undo.len == 1
		assert app.status == .formula_failed && app.active_grid_failure() != none, app.status_text()
		assert C.vmd_test_copy_selection(ui.native_window_handle(), c'1500\n900')
		if !paged {
			println('PASS: Native quote rectangle drag, Shift click and arrows, protected paste, built-in recalculation, failed paste and undo/redo.')
			exit(0)
		}
		delivery_focus(mut app, '茶叶')
		prepare_quote_cross_page(baseline)
	}

	fn prepare_quote_cross_page(baseline string) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote table') }
		parts := app.table_axis_fragments(focus.axes, 0, layout.height)
		assert parts.len >= 2
		first := parts[0]
		next := parts[1]
		mut anchor := ''
		mut destination := ''
		for item in layout.items {
			y := item.frame.y
			if item.kind != .text || item.rendered_start < 0 || !item.text.starts_with('耗材 ') { continue }
			if y < first.bottom - 35 { anchor = item.text }
			if destination == '' && y > next.top + 55 { destination = item.text }
		}
		assert anchor != '' && destination != ''
		delivery_focus(mut app, anchor)
		// Start near the first page's bottom and drag beyond the viewport.
		app.preview_y = math.max(0, first.bottom - frame.height + 18)
		ui.refresh()
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		after_native_test(fn [baseline, anchor, destination] () {
			app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			x, y := quote_range_point(app, anchor)
			assert y > frame.y && y < frame.y + frame.height
			handle := ui.native_window_handle()
			C.vmd_test_move_document_pointer(handle, x, y)
			assert_quote_cell_hit(handle, x, y)
			C.vmd_test_document_drag_event(handle, 0, x, y)
			C.vmd_test_document_drag_event(handle, 1, x + 100, frame.y + frame.height + 4)
			verify_quote_cross_page(baseline, anchor, destination, ui.scroll_offset(ui.text_view_scroll_id(preview_id)), 45)
		})
	}

	fn verify_quote_cross_page(baseline string, anchor string, destination string, start f64, tries int) {
		mut observer := unsafe { long_drag_observer }
		observer.callback = fn [baseline, anchor, destination, start, tries] () {
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			x, y := quote_range_point(app, destination)
			offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			if y > frame.y + frame.height - 45 || offset <= start + 25 {
				assert tries > 0, 'Cross-page edge scroll did not reach next page (offset ${offset}, started ${start}, y ${y})'
				verify_quote_cross_page(baseline, anchor, destination, start, tries - 1)
				return
			}
			handle := ui.native_window_handle()
			// The edge timer may have already scrolled past the target while
			// this test was waiting for its turn. Stop it before aiming mouse-up.
			center := frame.y + frame.height / 2
			C.vmd_test_axis_drag_event(handle, 1, x, center)
			window := unsafe { desktop }
			assert window.drag_scroll.timer == 0 && app.table_range_drag != none
			if y < frame.y + 28 {
				// Keep the live drag and explicitly reveal the intended cell.
				// Autoscroll already crossed the page and reached this row.
				scroll := ui.text_view_scroll_id(preview_id)
				ui.scroll_to_offset(scroll, offset + y - center)
			}
			end_x, end_y := quote_range_point(app, destination)
			assert end_y > frame.y + 28 && end_y < frame.y + frame.height - 28
			C.vmd_test_axis_drag_event(handle, 1, end_x, end_y)
			assert_quote_cell_hit(handle, end_x, end_y)
			C.vmd_test_axis_drag_event(handle, 2, end_x, end_y)
			after_native_test(fn [baseline, anchor, destination] () {
				app := (unsafe { desktop }).current()
				r := quote_selected_range(app)
				first := anchor.all_after(' ').int()
				last := destination.all_after(' ').int()
				assert r == TableCellRange{TableCoordinate{first + 2, 0}, TableCoordinate{last + 2, 0}}, '${r}'
				mut expected := []string{}
				for i in first .. last + 1 { expected << '耗材 ${i:02}' }
				assert C.vmd_test_copy_selection(ui.native_window_handle(), expected.join('\n').str)
				assert app.source == baseline && !C.vmd_test_has_view(ui.native_window_handle(), c'table-insert-preview')
				assert C.vmd_test_paste_selection(ui.native_window_handle(), c'已核', false)
				verify_cross_page_paste(baseline, r, 45)
			})
		}
	}

	fn verify_cross_page_paste(baseline string, range TableCellRange, tries int) {
		window := unsafe { desktop }
		app := window.current()
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, range, tries] () { verify_cross_page_paste(baseline, range, tries - 1) })
			return
		}
		grid := quote_edge_grid(app.source)
		for r in range.top() .. range.bottom() + 1 {
			assert grid.cells[r][0] == '已核' && grid.cells[r][1] == '${(r - 2) * 100}'
			assert grid.cells[r][2] == ''
		}
		assert quote_selected_range(app) == range && app.visual.history.undo.len == 2
		next := app.source
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
		assert app.source == baseline && quote_selected_range(app) == range
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, true)
		assert app.source == next && quote_selected_range(app) == range
		println('PASS: Native narrow quote autoscroll, cross-page fill and undo/redo, empty cells, protected and failed pastes, and custom formula recalculation.')
		exit(0)
	}
}
