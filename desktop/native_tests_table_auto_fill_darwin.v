module main

$if desktop_ui_test ? {
	import os
	import ui
	import math

	fn C.vmd_test_table_mouse_event(voidptr, int, f64, f64, bool, int)

	fn check_native_table_auto_fill() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_auto_fill)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		paged := os.getenv('VMD_TEST_TABLE_FILL_PAGED') == '1'
		mut grid := quote_edge_grid(app.source)
		grid.cells[2][1] = '1600'
		grid.cells[1][2] = if paged { '96' } else { '120' }
		grid.cells[2][2] = if paged { '128' } else { '160' }
		grid.spec.formulas = {
			'C2': if paged { '=TIERED_DISCOUNT(B2)' } else { '=B2/10' }
			'C3': if paged { '=TIERED_DISCOUNT(B3)' } else { '=B3/10' }
		}
		last := if paged { 13 } else { 4 }
		for row in 3 .. last + 4 { grid.cells << ['采购批次 ${row:02}', '', ''] }
		if paged {
			install_desktop_plugin_code(studio_formula_template.to_string(), '.ts') or { panic(err) }
			grid.spec.repeat_head = true
			grid.spec.heights = []int{len: grid.cells.len, init: 75}
			grid.spec.formulas['C${last + 2}'] = '=B2'
			grid.cells[last + 1][2] = '1200'
		} else {
			grid.cells[last + 1][0] = ''
		}
		grid.spec.rows = grid.cells.len
		baseline, _ := grid.store(app.source, 1, 0) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_size(handle, if paged { 620 } else { 1100 }, if paged {
			505
		} else {
			720
		})
		if paged { window.page_action('paper:toggle') or { panic(err) } }
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, last, paged] () {
			start_quote_auto_fill(baseline, last, paged)
		})
	}

	fn start_quote_auto_fill(baseline string, last int, paged bool) {
		select_quote_block()
		handle := ui.native_window_handle()
		start := fill_handle_point()
		app := (unsafe { desktop }).current()
		for count in 1 .. 3 {
			C.vmd_test_table_mouse_event(handle, 0, start.x, start.y, false, count)
			assert app.table_block_drag != none && app.source == baseline
			C.vmd_test_table_mouse_event(handle, 2, start.x, start.y, false, count)
			if count == 1 {
				assert app.source == baseline
			}
		}
		wait_quote_auto_fill(baseline, last, paged, .automatic, 70)
	}

	fn wait_quote_auto_fill(baseline string, last int, paged bool, mode GridFillMode, tries int) {
		mut window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0
			after_native_test(fn [baseline, last, paged, mode, tries] () {
				wait_quote_auto_fill(baseline, last, paged, mode, tries - 1)
			})
			return
		}
		mut app := window.current()
		result := app.active_table_fill() or { panic('No Fill Options after ${mode}: ${app.status_text()}') }
		assert result.mode == mode
		assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 1}, TableCoordinate{last, 2}}
		assert app.visual.history.undo.len == 1
		grid := quote_edge_grid(app.source)
		assert grid.cells[last + 1][1] == '' && grid.cells[last + 2][1] == '' && grid.cells[last + 2][2] == ''
		assert grid.cells[last + 1][2] == if paged { '1200' } else { '' }
		assert grid.spec.formulas['C${last + 2}'] == if paged { '=B2' } else { '' }
		key := 'C${last + 1}'
		amount := 1200 + (last - 1) * 400
		match mode {
			.automatic {
				assert grid.cells[last][1] == amount.str()
				assert grid.spec.formulas[key] == if paged {
					'=TIERED_DISCOUNT(B${last + 1})'
				} else {
					'=B${last + 1}/10'
				}
			}
			.values {
				assert grid.cells[3][1] == '1200' && grid.cells[4][1] == '1600'
				assert grid.cells[3][2] == if paged { '96' } else { '120' }
				assert key !in grid.spec.formulas
			}
			.series {
				assert grid.cells[last][1] == amount.str() && key !in grid.spec.formulas
				assert grid.cells[last][2] == if paged {
					(96 + (last - 1) * 32).str()
				} else {
					(amount / 10).str()
				}
			}
			.formulas {
				assert grid.cells[3][1] == '1200' && grid.cells[4][1] == '1600'
				assert grid.spec.formulas[key] == if paged {
					'=TIERED_DISCOUNT(B${last + 1})'
				} else {
					'=B${last + 1}/10'
				}
				assert grid.cells[3][2] == if paged { '96' } else { '120' }
			}
		}
		if mode == .formulas {
			final := app.source
			C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
			assert app.source == baseline && quote_selected_range(app).bottom() == 2
			C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, true)
			assert app.source == final && quote_selected_range(app).bottom() == last
			println('PASS: Native double-click fill and Fill Options, paged=${paged}, last row=${last + 1}, stopping rule, formulas, one-step undo/redo.')
			exit(0)
		}

		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Lost quote table') }
		regions := app.table_block_regions(layout, focus.axes, result.fill.selection(), reader_inset(frame.width), layout.height)
		region := regions.last()
		if paged {
			assert region.page > regions[0].page
		}
		app.preview_y = math.max(0, region.frame.y + region.frame.height - frame.height * 0.7)
		ui.refresh()
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		after_native_test(fn [baseline, last, paged, mode] () {
			point := fill_handle_point()
			next, title := match mode {
				.automatic { GridFillMode.values, tr(.table_fill_values) }
				.values { GridFillMode.series, tr(.table_fill_series) }
				else { GridFillMode.formulas, tr(.table_fill_formulas) }
			}
			assert quote_native_context(point.x, point.y, title, 'B4:C${last + 1}', '')
			wait_quote_auto_fill(baseline, last, paged, next, 70)
		})
	}
}
