module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_insert_symbol_visible(voidptr) bool

	fn check_native_table_plus() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_plus)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		baseline := app.source.trim_right('\r\n') + '\n\n' + page_break_marker + '\n\n交付说明。\n'
		app.source = baseline
		app.update_preview() or { panic(err) }
		zoom := os.getenv('VMD_TEST_PLUS_ZOOM').int()
		C.vmd_test_document_size(handle, 620, 510)
		window.page_action('paper:toggle') or { panic(err) }
		window.change_sheet_view('paper:zoom:${zoom}')
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, zoom] () { check_quote_plus_edge(baseline, zoom, 0) })
	}

	fn check_quote_plus_edge(baseline string, zoom int, edge int) {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [baseline, zoom, edge] () { check_quote_plus_edge(baseline, zoom, edge) })
			return
		}
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		assert ui.bounds().width == 620 && app.sheets.zoom == zoom
		inset := reader_inset(frame.width)
		layout := app.reader_display_layout(frame)
		grid := quote_edge_grid(baseline)
		row := edge == 2
		index := if row {
			grid.spec.rows
		} else if edge == 0 {
			0
		} else {
			grid.spec.cols
		}
		target := app.table_insertions.filter(it.row == row && it.index == index)[0] or { panic('Missing edge ${edge}') }
		center := rail_view_point(app, target.marker)
		C.vmd_test_hover_document_point(handle, center.x, center.y)
		ui.refresh()
		assert app.table_insert_hover == target.id && C.vmd_test_insert_symbol_visible(handle)
		symbol := table_insertion_symbol(layout, inset, target, true, desktop_theme()).frame
		assert symbol.width >= 8, 'Insert circle was too small at edge ${edge}: ${symbol.width}'
		outside := if row {
			TableMenuPointer{center.x + symbol.width / 2 - 1, center.y - 1}
		} else {
			TableMenuPointer{center.x, center.y - symbol.height / 2 + 1}
		}
		assert app.table_insertion_at(frame, outside) == ''
		for point in [outside, center, outside, center, outside] {
			C.vmd_test_hover_document_point(handle, point.x, point.y)
			ui.refresh()
			assert app.table_insert_hover == target.id && C.vmd_test_insert_symbol_visible(handle), 'Insert circle flickered at edge ${edge}, zoom ${zoom}, pointer ${point}'
		}
		fire_quote_block(0, outside, false)
		fire_quote_block(2, outside, false)
		assert app.active_table_axis_selection() == none && app.table_axis_drag == none
		assert app.object_drag == none && app.source == baseline
		fire_quote_block(0, center, false)
		fire_quote_block(2, outside, false)
		assert app.source == baseline && app.active_table_axis_selection() == none
		fire_quote_block(0, center, false)
		fire_quote_block(2, center, false)
		changed := quote_edge_grid(app.source)
		assert changed.spec.rows == grid.spec.rows + if row { 1 } else { 0 }
		assert changed.spec.cols == grid.spec.cols + if row { 0 } else { 1 }
		assert run_desktop_edit_history(false) && app.source == baseline
		delivery_focus(mut app, '茶叶')
		if edge == 2 {
			after_native_test(fn [baseline, zoom] () {
				check_quote_plus_at_viewport_rim(baseline, zoom)
			})
			return
		}
		after_native_test(fn [baseline, zoom, edge] () {
			check_quote_plus_edge(baseline, zoom, edge + 1)
		})
	}
	fn check_quote_plus_at_viewport_rim(baseline string, zoom int) {
		mut app := (unsafe { desktop }).current()
		count := quote_edge_grid(baseline).spec.rows
		target := app.table_insertions.filter(it.row && it.index == count)[0] or { panic('Missing final row dot') }
		app.preview_y = target.marker.y + target.marker.height / 2 - 2.5
		ui.refresh()
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		after_native_test(fn [baseline, zoom, target, count] () {
			click_quote_plus_at_viewport_rim(baseline, zoom, target, count)
		})
	}

	fn click_quote_plus_at_viewport_rim(baseline string, zoom int, target TableInsertionTarget, count int) {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [baseline, zoom, target, count] () {
				click_quote_plus_at_viewport_rim(baseline, zoom, target, count)
			})
			return
		}
		window := unsafe { desktop }
		app := window.current()
		point := rail_view_point(app, target.marker)
		C.vmd_test_hover_document_point(handle, point.x, point.y)
		ui.refresh()
		// Use the post-refresh geometry for the actual mouse-down.
		frame := app.content_frame(ui.bounds())
		live := app.table_insertions.filter(it.id == target.id)[0] or { panic('Final row dot disappeared') }
		click := rail_view_point(app, live.marker)
		assert click.y > frame.y + 1 && click.y < frame.y + 3.5
		assert app.table_insert_hover == target.id && !C.vmd_test_has_view(handle, c'table-insert-symbol')
		assert app.table_insertion_at(frame, click) == target.id
		fire_quote_block(0, click, false)
		press := window.table_insert_press or { panic('Final row dot did not capture mouse-down') }
		assert press.target == target.id
		fire_quote_block(2, click, false)
		assert quote_edge_grid(app.source).spec.rows == count + 1
		assert run_desktop_edit_history(false) && app.source == baseline
		println('PASS: First/last columns and final row at zoom ${zoom}, 8-point-or-larger visible circles, stable hover, and clickable dot at the viewport rim.')
		exit(0)
	}
}
