module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_document_hit(voidptr, f64, f64) &char

	fn check_native_table_insert_press() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_insert_press)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		mut quote := quote_edge_grid(app.source)
		for i in 1 .. 43 { quote.cells << ['耗材批次 ${i:02}', '100', ''] }
		count := quote.cells.len
		quote.spec.rows = count
		quote.spec.repeat_head = true
		quote.spec.heights = []int{len: count, init: 38}
		quote.spec.formulas = {
			'C2':        '=B${count}/10'
			'C3':        '=SUM(B4:B${count})'
			'C${count}': '=B${count}/10'
		}
		quote.calculate() or { panic(err) }
		baseline, _ := quote.store(app.source, 1, 1) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_size(handle, 620, 540)
		window.page_action('paper:toggle') or { panic(err) }
		if os.getenv('VMD_TEST_INSERT_MOMENTUM') == '1' {
			window.change_sheet_view('paper:zoom:50')
			after_native_test(fn [baseline] () { begin_quote_momentum([baseline]) })
			return
		}
		zoom := if os.getenv('VMD_TEST_INSERT_ZOOM') == '50' { 50 } else { 200 }
		window.change_sheet_view('paper:zoom:${zoom}')
		after_native_test(fn [baseline] () { begin_quote_insert_press(baseline, 0) })
	}

	fn advance_quote_scroll(points f64) {
		scroll := ui.text_view_scroll_id(preview_id)
		ui.scroll_to_offset(scroll, ui.scroll_offset(scroll) + points)
	}

	fn begin_quote_momentum(states []string) {
		mut app := (unsafe { desktop }).current()
		delivery_focus(mut app, '茶叶')
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote axes') }
		part := app.table_axis_fragments(focus.axes, 0, layout.height)[1 + (states.len - 1) % 2] or {
			panic('Missing continued page')
		}
		assert math.abs(ui.bounds().width - 620) < 2 && app.sheets.scale == 0.5
		scroll := ui.text_view_scroll_id(preview_id)
		app.preview_y = part.top - 230
		ui.refresh()
		ui.scroll_to_offset(scroll, app.preview_y)
		// Replay fast scroll and its decaying tail in the AppKit scroll view.
		advance_quote_scroll(136)
		advance_quote_scroll(40)
		advance_quote_scroll(12)
		assert ui.scroll_offset(scroll) > part.top - 100, 'Scroll failed to reach the continued page'
		ui.refresh()
		after_native_test(fn [states, part] () { quote_momentum_click(states, part.page) })
	}

	fn quote_momentum_click(states []string, page int) {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [states, page] () { quote_momentum_click(states, page) })
			return
		}
		app := (unsafe { desktop }).current()
		scroll := ui.text_view_scroll_id(preview_id)
		frame := app.content_frame(ui.bounds())
		targets := app.table_insertions.filter(it.row && it.continuation && it.id.ends_with(':${page}'))
		assert targets.len > 2
		target := targets[1]
		next := targets[2]
		point := rail_view_point(app, target.marker)
		quote_insert_scroll(handle, point)
		assert app.table_insertion_at(frame, point) == target.id, 'Initial point missed the continued row'
		hit := unsafe { cstring_to_vstring(C.vmd_test_document_hit(handle, point.x, point.y)) }
		fire_quote_block(0, point, false)
		press := (unsafe { desktop }).table_insert_press or { panic('No down during momentum at ${hit}') }
		assert press.target == target.id
		advance_quote_scroll(next.marker.y - target.marker.y)
		assert app.table_insertion_at(frame, point) == next.id, 'Momentum did not reach the adjacent insert point'
		fire_quote_block(2, point, false)
		assert app.source == states.last() && app.active_table_axis_selection() == none
		assert app.visual.history.undo.len == states.len - 1
		point_again := rail_view_point(app, target.marker)
		quote_insert_scroll(handle, point_again)
		fire_quote_block(0, point_again, false)
		retry := (unsafe { desktop }).table_insert_press or { panic('No second down during momentum') }
		assert retry.target == target.id
		before_up := ui.scroll_offset(scroll)
		advance_quote_scroll(4)
		delta := ui.scroll_offset(scroll) - before_up
		assert delta > 1 && app.table_insertion_at(frame, point_again) == target.id
		println('Momentum on page ${page + 1}: ${target.id} -> ${next.id} canceled; same target moved ${delta} pt')
		fire_quote_block(2, point_again, false)
		assert app.active_table_axis_selection() == none
		assert app.source != states.last(), 'Same insertion point failed to commit during momentum'
		check_quote_momentum_result(states, target.index, 30)
	}

	fn check_quote_momentum_result(states []string, row int, tries int) {
		window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0, 'Recalculation did not complete'
			after_native_test(fn [states, row, tries] () {
				check_quote_momentum_result(states, row, tries - 1)
			})
			return
		}
		app := window.current()
		check_quote_inserted_grid(app, states.last(), row, states.len)
		mut snapshots := states.clone()
		snapshots << app.source
		if snapshots.len < 4 {
			after_native_test(fn [snapshots] () { begin_quote_momentum(snapshots) })
			return
		}
		handle := ui.native_window_handle()
		for i := snapshots.len - 2; i >= 0; i-- {
			C.vmd_test_press_command_key(handle, c'z', 6, false)
			assert app.source == snapshots[i]
		}
		for i in 1 .. snapshots.len {
			C.vmd_test_press_command_key(handle, c'Z', 6, true)
			assert app.source == snapshots[i]
		}
		println('PASS: Three consecutive continued-page inserts during momentum at 50%, adjacent-row cancellation, formulas and full undo/redo.')
		exit(0)
	}

	fn quote_insert_scroll(handle voidptr, point TableMenuPointer) {
		C.vmd_test_hover_document_point(handle, point.x, point.y)
		ui.refresh()
	}

	fn begin_quote_insert_press(baseline string, round int) {
		mut app := (unsafe { desktop }).current()
		delivery_focus(mut app, '茶叶')
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote axes') }
		part := app.table_axis_fragments(focus.axes, 0, layout.height)[1 + round % 2] or { panic('Need two continued sheets') }
		header_end := table_axis_repeated_header_bottom(layout, focus.axes, part.top)
		assert header_end > part.top
		row := focus.axes.rows.filter(it.index > 2 && it.index < focus.axes.rows.len - 2
			&& math.abs(it.position - header_end) < 0.01)[0] or { panic('Missing first continued data row') }
		assert math.abs(ui.bounds().width - 620) < 2 && app.sheets.scale in [0.5, 2.0]
		app.preview_y = math.max(0, part.top - 35)
		ui.refresh()
		scroll := ui.text_view_scroll_id(preview_id)
		ui.scroll_to_offset(scroll, app.preview_y)
		low_zoom := app.sheets.scale == 0.5
		offset := if low_zoom { 0.0 } else { 30.0 + round * 11 }
		ui.scroll_to_horizontal_offset(scroll, offset)
		after_native_test(fn [baseline, round, part, row, offset, low_zoom] () {
			app := (unsafe { desktop }).current()
			handle := ui.native_window_handle()
			if !C.vmd_test_window_ready(handle) {
				after_native_test(fn [baseline, round] () {
					begin_quote_insert_press(baseline, round)
				})
				return
			}
			assert math.abs(app.horizontal_offset() - offset) < 1
			target := app.table_insertions.filter(it.row && it.continuation && it.index == row.index
				&& it.id.ends_with(':${part.page}'))[0] or { panic('No row insert dot after scroll') }
			point := rail_view_point(app, target.marker)
			away := TableMenuPointer{-1, -1}
			if round % 3 != 0 {
				quote_insert_scroll(handle, point)
				assert app.table_insert_hover == target.id
				assert C.vmd_test_has_view(handle, target.id.str)
			} else {
				quote_insert_scroll(handle, away)
				assert app.table_insert_hover == '' && !C.vmd_test_has_view(handle, target.id.str)
			}
			if low_zoom {
				quote_insert_scroll(handle, point)
				symbol := app.table_insert_symbol or { panic('Missing low zoom row insert circle') }
				rim := TableMenuPointer{point.x + symbol.frame.width / 2 - 0.5, point.y}
				assert app.table_insertion_at(app.content_frame(ui.bounds()), rim) == ''
				quote_insert_scroll(handle, rim)
				assert app.table_insert_hover == target.id
				quote_insert_scroll(handle, point)
				assert app.table_insertion_at(app.content_frame(ui.bounds()), point) == target.id
			}
			hit := unsafe { cstring_to_vstring(C.vmd_test_document_hit(handle, point.x, point.y)) }
			println('Insert round ${round + 1}, page ${part.page + 1}, horizontal offset ${offset}, hit ${hit}')
			assert !hit.starts_with('size:'), 'Row resize covers the insert dot'
			if round == 1 || round == 4 {
				fire_quote_block(0, point, false)
				if round == 1 {
					fire_quote_block(1, TableMenuPointer{point.x + 16, point.y}, false)
				} else {
					scroll := ui.text_view_scroll_id(preview_id)
					y := ui.scroll_offset(scroll)
					if low_zoom {
						ui.scroll_to_offset(scroll, y + 28)
					} else {
						ui.scroll_to_horizontal_offset(scroll, offset + 28)
					}
					fire_quote_block(2, point, false)
					if low_zoom {
						ui.scroll_to_offset(scroll, y)
					} else {
						ui.scroll_to_horizontal_offset(scroll, offset)
					}
					quote_insert_scroll(handle, point)
				}
				if round == 1 { fire_quote_block(2, point, false) }
				assert app.source == baseline && app.active_table_axis_selection() == none
			}
			fire_quote_block(0, point, false)
			press := (unsafe { desktop }).table_insert_press or { panic('Press was lost at ${hit}') }
			assert press.target == target.id
			assert app.table_axis_drag == none && app.object_drag == none
			scroll := ui.text_view_scroll_id(preview_id)
			before_up := ui.scroll_offset(scroll)
			if round % 3 == 2 {
				// A refresh and a stale hover notification between down and up must
				// neither redirect the click nor erase ownership of the press.
				quote_insert_scroll(handle, away)
			}
			assert app.table_insertion_at(app.content_frame(ui.bounds()), point) == target.id
			if low_zoom && round % 2 == 0 {
				ui.scroll_to_offset(scroll, before_up + 1)
				ui.refresh()
				assert ui.scroll_offset(scroll) != before_up
			}
			assert app.table_insertion_at(app.content_frame(ui.bounds()), point) == target.id
			println('Down and up in ${target.id}; scroll Y ${before_up} -> ${ui.scroll_offset(scroll)}')
			fire_quote_block(2, point, false)
			assert app.active_table_axis_selection() == none, 'An axis stole the insert click (${hit})'
			assert app.source != baseline, 'Insert click did not commit (${hit}), hover=${app.table_insert_hover}, status=${app.status_text()}'
			check_quote_insert_press_result(baseline, round, row.index, 30)
		})
	}

	fn check_quote_insert_press_result(baseline string, round int, row int, tries int) {
		window := unsafe { desktop }
		if window.grid_running {
			assert tries > 0, 'Recalculation did not complete'
			after_native_test(fn [baseline, round, row, tries] () {
				check_quote_insert_press_result(baseline, round, row, tries - 1)
			})
			return
		}
		app := window.current()
		check_quote_inserted_grid(app, baseline, row, 1)
		after := app.source
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline
		C.vmd_test_press_command_key(handle, c'Z', 6, true)
		assert app.source == after
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline
		if round == 8 {
			println('PASS: Nine row insert clicks across two continued sheets at ${app.sheets.scale * 100:g}%, with scrolling, recalculation, undo and redo.')
			exit(0)
		}
		after_native_test(fn [baseline, round] () { begin_quote_insert_press(baseline, round + 1) })
	}

	fn check_quote_inserted_grid(app &Desktop, baseline string, row int, undo_count int) {
		assert app.grid_failure == none
		original := quote_edge_grid(baseline)
		inserted := quote_edge_grid(app.source)
		count := inserted.spec.rows
		assert count == original.spec.rows + 1 && inserted.spec.cols == original.spec.cols
		assert inserted.cells[row].all(it == '') && inserted.cells[row + 1] == original.cells[row]
		assert inserted.spec.formulas['C2'] == '=B${count}/10'
		assert inserted.spec.formulas['C3'] == '=SUM(B4:B${count})'
		assert inserted.spec.formulas['C${count}'] == '=B${count}/10'
		assert 'C${count - 1}' !in inserted.spec.formulas
		assert inserted.cells[1][2] == original.cells[1][2] && inserted.cells[2][2] == original.cells[2][2]
		assert inserted.cells.last() == original.cells.last()
		assert app.visual.history.undo.len == undo_count
	}
}
