module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_move_document_pointer(voidptr, f64, f64)
	fn C.vmd_test_hover_document_point(voidptr, f64, f64)

	fn check_native_table_edges() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_edges)
			return
		}
		assert os.getenv('VMD_TEST_PLUGINS') != ''
		install_desktop_plugin_code(studio_formula_template.to_string(), '.ts') or { panic(err) }
		mut window := unsafe { desktop }
		mut app := window.current()
		mut quote := quote_edge_grid(app.source)
		quote.spec.formulas['C2'] = '=TIERED_DISCOUNT(B2)'
		quote.spec.formulas['C3'] = '=TIERED_DISCOUNT(B3)'
		// A stale cache makes the first edit prove it actually recalculated.
		quote.cells[1][2] = '77'
		quote.cells[2][2] = '24'
		baseline, _ := quote.store(app.source, 1, 1) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_width(handle, 1100)
		if os.getenv('VMD_TEST_TABLE_EDGES_PAGED') == '1' {
			window.page_action('paper:toggle') or { panic(err) }
		}
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline] () { await_quote_edge_reflow(baseline, 15) })
	}

	fn await_quote_edge_reflow(baseline string, tries int) {
		if math.abs(ui.bounds().width - 1100) > 2 {
			assert tries > 0, 'Native quote fixture did not reach the requested window width'
			after_native_test(fn [baseline, tries] () { await_quote_edge_reflow(baseline, tries - 1) })
			return
		}
		test_quote_resize_edges(baseline)
	}

	fn quote_edge_grid(source string) Grid {
		at := source.index('茶叶') or { panic('Missing quote row') }
		cell := visual_table_cell(source, at) or { panic('Missing quote cell') }
		return read_grid(source, at, cell) or { panic(err) }
	}

	fn check_quote_insertion_geometry(app &Desktop) {
		frame := app.content_frame(ui.bounds())
		inset := reader_inset(frame.width)
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote axes') }
		rail := table_column_rail(layout, focus.axes, focus.axes.frame.y)
		assert app.table_insertions.any(it.row) && app.table_insertions.any(!it.row)
		for target in app.table_insertions {
			if target.row {
				assert target.marker.x + target.marker.width / 2 == table_row_label_left(inset + focus.axes.frame.x)
				assert target.marker.y + target.marker.height / 2 == focus.axes.rows[target.index].position
			} else {
				assert target.marker.y + target.marker.height / 2 == rail.y
				assert target.marker.x + target.marker.width / 2 == inset + focus.axes.columns[target.index].position
				assert target.frame.y + target.frame.height < focus.axes.frame.y
			}
			for item in layout.items {
				if item.kind != .text || item.frame.y >= focus.axes.frame.y { continue }
				assert item.frame.y + item.frame.height <= target.frame.y
					|| item.text_x + inset + item.advance <= target.frame.x
					|| item.text_x + inset >= target.frame.x + target.frame.width,
					'Column insertion control overlaps text above the table'
			}
			circle := table_insertion_symbol(layout, inset, target, true, desktop_theme())
			assert circle.frame.width == circle.frame.height
			assert math.abs(circle.frame.x + circle.frame.width / 2 - target.marker.x - target.marker.width / 2) < 0.01
			assert math.abs(circle.frame.y + circle.frame.height / 2 - target.marker.y - target.marker.height / 2) < 0.01
			assert circle.frame.width > table_insert_dot_size
			for item in layout.items {
				if item.kind != .text { continue }
				assert item.frame.y + item.frame.height <= circle.frame.y
					|| item.frame.y >= circle.frame.y + circle.frame.height
					|| item.text_x + inset + item.advance <= circle.frame.x
					|| item.text_x + inset >= circle.frame.x + circle.frame.width
			}
			for stroke in circle.children {
				assert stroke.frame.x + stroke.frame.width / 2 == circle.frame.width / 2
				assert stroke.frame.y + stroke.frame.height / 2 == circle.frame.height / 2
			}
		}
	}

	fn test_quote_resize_edges(baseline string) {
		mut app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		check_quote_insertion_geometry(app)
		for row in [false, true] {
			frame := app.content_frame(ui.bounds())
			grips := app.resize_controls(app.reader_display_layout(frame), reader_inset(frame.width))
			axis := if row { ':row:' } else { ':column:' }
			grip := grips.filter(it.id.contains(axis))[0] or { panic('Missing resize grip') }
			marker := grip.children[0]
			if row {
				layout := app.reader_display_layout(frame)
				focus := app.table_axis_focus(layout) or { panic('Missing quote axes') }
				inset := reader_inset(frame.width)
				assert grip.frame.x >= inset + focus.axes.frame.x
				assert grip.frame.x + grip.frame.width <= inset + focus.axes.columns[1].position
				assert marker.frame.width == table_resize_marker_length
				assert marker.frame.height == table_resize_marker_thickness
				assert grip.frame.y + marker.frame.y + marker.frame.height / 2 == focus.axes.rows[1].position
			} else {
				assert marker.frame.height == table_resize_marker_length
				assert marker.frame.width == table_resize_marker_thickness
			}
			assert marker.box.bg == table_resize_marker_color && marker.box.radius == 3
			assert C.vmd_test_grip_edge_motion(handle, grip.id.str, 0, 0)
			assert app.source == baseline && !C.vmd_test_has_view(handle, c'table-insert-preview')
			assert C.vmd_test_grip_edge_motion(handle, grip.id.str, if row { 0 } else { -25 },
				if row { 30 } else { 0 })
			assert app.source != baseline, 'Resize ${axis} did not commit ${grip.id}. ${app.status_text()}'
			grid := quote_edge_grid(app.source)
			assert grid.spec.cols == 3 && grid.spec.rows == 3
			assert grid.spec.formulas['C2'] == '=TIERED_DISCOUNT(B2)'
			assert !C.vmd_test_has_view(handle, c'table-insert-preview')
			assert run_desktop_edit_history(false)
			assert app.source == baseline
		}
		hover_quote_insertion(baseline, '', false)
	}

	fn hover_quote_insertion(baseline string, column_version string, row bool) {
		mut app := (unsafe { desktop }).current()
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, column_version, row] () {
			app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			target := app.table_insertions.filter(it.row == row && it.index == 1)[0] or {
				panic('Missing insertion boundary')
			}
			x := frame.x + target.frame.x + target.frame.width / 2 - app.horizontal_offset()
			y := frame.y + target.frame.y + target.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			handle := ui.native_window_handle()
			// The visual gap between the insertion control and resize grip is inert.
			gap_x := if row { x + target.frame.width / 2 + 1 } else { x }
			gap_y := if row { y } else { y + target.frame.height / 2 + 1 }
			assert app.table_insertion_at(frame, TableMenuPointer{gap_x, gap_y}) == ''
			C.vmd_test_hover_document_point(handle, gap_x, gap_y)
			C.vmd_test_click_document_point(handle, gap_x, gap_y)
			assert app.source == if row { column_version } else { baseline }
			after_native_test(fn [baseline, column_version, row, target] () {
				app := (unsafe { desktop }).current()
				frame := app.content_frame(ui.bounds())
				x := frame.x + target.frame.x + target.frame.width / 2 - app.horizontal_offset()
				y := frame.y + target.frame.y + target.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
				assert app.table_insertion_at(frame, TableMenuPointer{x, y}) == target.id, 'Insertion strip outside the viewport: target=${target.frame}, viewport=${frame}, point=${x},${y}, pressed=${app.visual.selection.pressed}'
				after_native_test(fn [baseline, column_version, row, target, x, y] () {
					window := unsafe { desktop }
					app := window.current()
					handle := ui.native_window_handle()
					C.vmd_test_move_document_pointer(handle, x, y)
					C.vmd_test_hover_document_point(handle, x, y)
					ui.refresh()
					assert app.table_insert_hover == target.id, 'Native hover ${window.table_pointer}, wanted ${x},${y}'
					assert C.vmd_test_has_view(handle, c'table-insert-preview')
					assert app.source == if row { column_version } else { baseline }
					// Beginning and ending a drag inside the plus must not activate it.
					C.vmd_test_drag_document_text(handle, x - 6, y, x + 6, y)
					after_native_test(fn [baseline, column_version, row, target, x, y] () {
						app := (unsafe { desktop }).current()
						assert app.source == if row {
							column_version
						} else {
							baseline
						}
						generation := app.grid_generation
						// Re-enter after the drag so the next click begins on the visible plus.
						after_native_test(fn [baseline, column_version, row, target, generation, x, y] () {
							click_quote_insertion(baseline, column_version, row, target, generation, x, y)
						})
					})
				})
			})
		})
	}

	fn click_quote_insertion(baseline string, column_version string, row bool, target TableInsertionTarget, generation u64, x f64, y f64) {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [baseline, column_version, row, target, generation, x, y] () {
				click_quote_insertion(baseline, column_version, row, target, generation, x, y)
			})
			return
		}
		C.vmd_test_hover_document_point(handle, x, y)
		ui.refresh()
		window := unsafe { desktop }
		assert window.current().table_insert_hover == target.id
		fire_quote_block(0, TableMenuPointer{x, y}, false)
		press := window.table_insert_press or { panic('Visible insertion control did not capture mouse-down') }
		assert press.target == target.id
		fire_quote_block(2, TableMenuPointer{x, y}, false)
		after_native_test(fn [baseline, column_version, row, generation] () {
			assert (unsafe { desktop }).current().grid_generation > generation
			verify_quote_insertion(baseline, column_version, row, 40)
		})
	}

	fn verify_quote_insertion(baseline string, column_version string, row bool, tries int) {
		window := unsafe { desktop }
		app := window.current()
		if window.grid_running || window.grid_pending.len > 0 {
			assert tries > 0
			after_native_test(fn [baseline, column_version, row, tries] () {
				verify_quote_insertion(baseline, column_version, row, tries - 1)
			})
			return
		}
		assert app.status != .formula_failed, app.status_text()
		assert app.grid_generation > 0
		grid := quote_edge_grid(app.source)
		if !row {
			assert grid.spec.cols == 4 && grid.spec.rows == 3
			assert grid.spec.formulas['D2'] == '=TIERED_DISCOUNT(C2)'
			assert grid.spec.formulas['D3'] == '=TIERED_DISCOUNT(C3)'
			assert grid.cells[1][3] == '96' && grid.cells[2][3] == '24'
			hover_quote_insertion(baseline, app.source, true)
			return
		}
		assert grid.spec.cols == 4 && grid.spec.rows == 4
		assert grid.spec.formulas['D3'] == '=TIERED_DISCOUNT(C3)'
		assert grid.spec.formulas['D4'] == '=TIERED_DISCOUNT(C4)'
		assert grid.cells[2][3] == '96' && grid.cells[3][3] == '24'
		assert run_desktop_edit_history(false)
		assert app.source == column_version
		assert run_desktop_edit_history(false)
		assert app.source == baseline
		assert run_desktop_edit_history(true)
		assert app.source == column_version
		assert run_desktop_edit_history(true)
		assert quote_edge_grid(app.source).spec.formulas['D3'] == '=TIERED_DISCOUNT(C3)'
		assert (os.read_file(app.path) or { panic(err) }) == app.original.text
		println('PASS: Native quote-table edge insertion and resize use separate targets. Formula references, caches, undo and redo survive both insertions.')
		exit(0)
	}
}
