module main

$if desktop_ui_test ? {
	import macos
	import math
	import os
	import ui

	fn C.vmd_test_document_size(voidptr, f64, f64)
	fn C.vmd_test_axis_drag_event(voidptr, int, f64, f64)

	fn check_native_axis_drag() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_axis_drag)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		paged := os.getenv('VMD_TEST_TABLE_AXIS_DRAG_PAGED') == '1'
		mut grid := quote_edge_grid(app.source)
		grid.cells[1][2] = '120'
		grid.cells[2][2] = '60'
		grid.cells << ['运费', '75', '1320']
		grid.spec.formulas = {'C2': '=B2/10', 'C3': '=B3/10', 'C4': '=B2+C2'}
		grid.spec.heights = [0, 38, 50]
		if paged {
			grid.spec.repeat_head = true
			for i in 1 .. 44 { grid.cells << ['耗材 ${i:02}', '${i * 100}', ''] }
		}
		grid.spec.rows = grid.cells.len
		baseline, _ := grid.store(app.source, 1, 1) or { panic(err) }
		grid.spec.formulas['C4'] = '=SUM(B2:B3)'
		blocked, _ := grid.store(app.source, 1, 1) or { panic(err) }
		app.source = blocked
		app.update_preview() or { panic(err) }
		C.vmd_test_document_size(handle, if paged { 620 } else { 1100 }, if paged { 490 } else { 720 })
		if paged { window.page_action('paper:toggle') or { panic(err) } }
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, blocked, paged] () { check_axis_drag_protection(baseline, blocked, paged) })
	}

	fn axis_label_point(app &Desktop, row bool, label string, at f64) TableMenuPointer {
		key := if row { 'row' } else { 'column' }
		element := quote_axis_labels(app).filter(it.id.starts_with('table:axis:${key}:')
			&& it.text == label && it.id.ends_with(':0'))[0] or { panic('Missing axis label ${label}') }
		frame := app.content_frame(ui.bounds())
		return TableMenuPointer{
			x: frame.x + element.frame.x + element.frame.width * at - app.horizontal_offset()
			y: frame.y + element.frame.y + element.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		}
	}

	fn axis_quote_row_point(app &Desktop, name string, x f64, at f64) (TableMenuPointer, int, int) {
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		item := layout.items.filter(it.kind == .text && it.text == name && it.rendered_start >= 0)[0] or { panic(name) }
		focus := table_axis_focus_for_item(layout, item, 0) or { panic('Missing row rails for ${name}') }
		axes := focus.axes
		row := axes.rows.filter(it.index == focus.row)[0]
		next := axes.rows.filter(it.index == focus.row + 1)[0]
		part := app.table_axis_fragments(axes, item.frame.y, item.frame.y).filter(it.top <= item.frame.y
			&& it.bottom > item.frame.y)[0] or { panic('Missing page for ${name}') }
		top := math.max(row.position, part.top)
		bottom := math.min(next.position, part.bottom)
		return TableMenuPointer{x, frame.y + top + (bottom - top) * at - ui.scroll_offset(ui.text_view_scroll_id(preview_id))}, focus.row, part.page
	}

	fn check_axis_drag_protection(baseline string, blocked string, paged bool) {
		app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		start := axis_label_point(app, true, '2', 0.5)
		C.vmd_test_click_document_point(handle, start.x, start.y)
		assert (app.active_table_axis_selection() or { panic('Click did not select row') }).index == 1
		test_axis_drag(start, TableMenuPointer{start.x, start.y + 2})
		after_native_test(fn [baseline, blocked, paged] () {
			app := (unsafe { desktop }).current()
			assert app.source == blocked && app.table_axis_drag == none
			// Selection can reveal the row and change the scroll offset.
			start := axis_label_point(app, true, '2', 0.5)
			target, _, page := axis_quote_row_point(app, '咖啡', start.x, 0.8)
			assert page == 0
			handle := ui.native_window_handle()

			C.vmd_test_axis_drag_event(handle, 0, start.x, start.y)
			C.vmd_test_axis_drag_event(handle, 1, target.x, target.y)
			after_native_test(fn [baseline, blocked, paged, target] () {
				app := (unsafe { desktop }).current()
				drop := axis_drag_test_drop(app, 'protected row')
				assert drop.error == tr(.table_move_reference) && drop.slot == 3
				assert app.source == blocked && app.object_drag == none && app.visual.history.undo.len == 0
				C.vmd_test_axis_drag_event(ui.native_window_handle(), 2, target.x, target.y)
				after_native_test(fn [baseline, blocked, paged] () {
					mut app := (unsafe { desktop }).current()
					assert app.source == blocked && app.status == .table_operation_failed && app.table_axis_drag == none
					app.source = baseline
					app.update_preview() or { panic(err) }
					delivery_focus(mut app, '茶叶')
					after_native_test(fn [baseline, paged] () { check_axis_column_drag(baseline, paged) })
				})
			})
		})
	}

	fn test_axis_drag(start TableMenuPointer, target TableMenuPointer) {
		handle := ui.native_window_handle()
		C.vmd_test_axis_drag_event(handle, 0, start.x, start.y)
		C.vmd_test_axis_drag_event(handle, 1, target.x, target.y)
		C.vmd_test_axis_drag_event(handle, 2, target.x, target.y)
	}

	fn axis_drag_test_drop(app &Desktop, check string) TableAxisDrop {
		drag := app.table_axis_drag or { panic('Missing native axis drag during ${check}') }
		assert drag.active
		drop := drag.drop or { panic('Missing axis drop slot during ${check}') }
		id := 'table-move-preview:${drop.page}'
		assert C.vmd_test_has_view(ui.native_window_handle(), id.str)
		assert !C.vmd_test_has_view(ui.native_window_handle(), c'table-insert-preview')
		return drop
	}

	fn check_axis_column_drag(baseline string, paged bool) {
		app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		click_quote_axis(app, 'column', 'C', 0)
		start := axis_label_point(app, false, 'C', 0.5)
		target := axis_label_point(app, false, 'B', 0.12)

		C.vmd_test_axis_drag_event(handle, 0, start.x, start.y)
		assert app.table_axis_drag != none, 'Axis gesture did not begin. menu=${app.table_menu}, pointer=${start}'
		C.vmd_test_axis_drag_event(handle, 1, target.x, target.y)
		after_native_test(fn [baseline, paged, target] () {
			app := (unsafe { desktop }).current()
			drop := axis_drag_test_drop(app, 'escape')
			assert drop.slot == 1 && drop.error == '' && app.source == baseline
			handle := ui.native_window_handle()
			C.vmd_test_press_text_key(handle, c'\x1b', 53, false)
			assert app.table_axis_drag == none
			C.vmd_test_axis_drag_event(handle, 2, target.x, target.y)
			after_native_test(fn [baseline, paged] () { cancel_axis_drop_outside(baseline, paged) })
		})
	}

	fn cancel_axis_drop_outside(baseline string, paged bool) {
		app := (unsafe { desktop }).current()
		assert app.source == baseline && app.visual.history.undo.len == 0
		start := axis_label_point(app, false, 'C', 0.5)
		target := axis_label_point(app, false, 'B', 0.12)
		handle := ui.native_window_handle()

		C.vmd_test_axis_drag_event(handle, 0, start.x, start.y)
		assert app.table_axis_drag != none, 'Axis gesture did not begin. menu=${app.table_menu}, pointer=${start}'
		C.vmd_test_axis_drag_event(handle, 1, target.x, target.y)
		after_native_test(fn [baseline, paged] () {
			app := (unsafe { desktop }).current()
			assert axis_drag_test_drop(app, 'outside cancellation').error == ''
			frame := app.content_frame(ui.bounds())
			C.vmd_test_axis_drag_event(ui.native_window_handle(), 2, frame.x - 4, frame.y + 10)
			after_native_test(fn [baseline, paged] () { axis_column_drop(baseline, paged) })
		})
	}

	fn axis_column_drop(baseline string, paged bool) {
		app := (unsafe { desktop }).current()
		assert app.source == baseline && app.visual.history.undo.len == 0
		start := axis_label_point(app, false, 'C', 0.5)
		target := axis_label_point(app, false, 'B', 0.12)
		test_axis_drag(start, target)
		after_native_test(fn [baseline, paged] () {
			mut app := (unsafe { desktop }).current()
			grid := quote_edge_grid(app.source)
			assert grid.cells[0] == ['商品', '折扣额', '采购金额'], app.status_text()
			assert grid.spec.formulas['B2'] == '=C2/10' && grid.spec.formulas['B4'] == '=C2+B2'
			assert grid.cells[1] == ['茶叶', '120', '1200']
			verify_axis_drag_history(baseline, false, 2, 1)
			C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
			delivery_focus(mut app, '茶叶')
			click_quote_axis(app, 'row', '2', 0)
			if paged {
				start_axis_cross_page(baseline)
			} else {
				start := axis_label_point(app, true, '2', 0.5)
				target, row, _ := axis_quote_row_point(app, '咖啡', start.x, 0.8)

				test_axis_drag(start, target)
				after_native_test(fn [baseline, row] () { verify_axis_row_drop(baseline, row) })
			}
		})
	}

	fn start_axis_cross_page(baseline string) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('missing quote rails') }
		parts := app.table_axis_fragments(focus.axes, 0, layout.height)
		assert parts.len >= 2 && math.abs(ui.bounds().width - 620) <= 2
		part := parts[1]
		item := layout.items.filter(it.kind == .text && it.rendered_start >= 0 && it.text.starts_with('耗材 ')
			&& it.frame.y > part.top + 50 && it.frame.y < part.bottom - 30)[0] or { panic('missing continued quote rows') }
		start := axis_label_point(app, true, '2', 0.5)
		target, _, page := axis_quote_row_point(app, item.text, start.x, 0.8)
		assert page == part.page && target.y > frame.y + frame.height
		scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		handle := ui.native_window_handle()

		C.vmd_test_axis_drag_event(handle, 0, start.x, start.y)
		C.vmd_test_axis_drag_event(handle, 1, start.x, frame.y + frame.height + 4)
		await_axis_cross_page(baseline, item.text, start.x, scroll, 55)
	}

	fn await_axis_cross_page(baseline string, name string, x f64, start f64, tries int) {
		sample_native_drag(fn [baseline, name, x, start, tries] () {
			app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			target, row, page := axis_quote_row_point(app, name, x, 0.8)
			offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			if target.y >= frame.y + frame.height - 35 || offset < start + 40 {
				assert tries > 0, 'Autoscroll stopped at ${offset}, target y ${target.y}'
				await_axis_cross_page(baseline, name, x, start, tries - 1)
				return
			}
			handle := ui.native_window_handle()
			// If a busy display already scrolled past this row, leave the edge
			// and bring the same destination back into view during the drag.
			assert page > 0 && offset >= start + 40
			if target.y <= frame.y + 28 {
				center := frame.y + frame.height / 2
				C.vmd_test_axis_drag_event(handle, 1, x, center)
				assert (unsafe { desktop }).drag_scroll.timer == 0 && app.table_axis_drag != none
				ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), offset + target.y - center)
			}
			point, final_row, final_page := axis_quote_row_point(app, name, x, 0.8)
			assert final_row == row && final_page == page
			assert point.y > frame.y + 28 && point.y < frame.y + frame.height - 28
			C.vmd_test_axis_drag_event(handle, 1, point.x, point.y)
			after_native_test(fn [baseline, point, row, page] () {
				app := (unsafe { desktop }).current()
				drop := axis_drag_test_drop(app, 'cross-page row')
				assert drop.page == page && drop.slot == row + 1 && drop.error == ''
				assert app.source == baseline && app.object_drag == none
				C.vmd_test_axis_drag_event(ui.native_window_handle(), 2, point.x, point.y)
				after_native_test(fn [baseline, row] () { verify_axis_row_drop(baseline, row) })
			})
		})
	}

	fn verify_axis_row_drop(baseline string, destination int) {
		app := (unsafe { desktop }).current()
		grid := quote_edge_grid(app.source)
		assert grid.cells[destination] == ['茶叶', '1200', '120']
		assert grid.spec.heights[destination] == 38
		assert grid.spec.formulas['C${destination + 1}'] == '=B${destination + 1}/10'
		freight := if destination == 2 { 4 } else { 3 }
		assert grid.spec.formulas['C${freight}'] == '=B${destination + 1}+C${destination + 1}'
		verify_axis_drag_history(baseline, true, 1, destination)
		mut window := unsafe { desktop }
		mut doc := window.current()
		C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
		delivery_focus(mut doc, '茶叶')
		if os.getenv('VMD_TEST_TABLE_AXIS_DRAG_PAGED') == '1' {
			// A table with explicit column widths extends beyond the viewport
			// at 150%, so this exercise requires actual horizontal scrolling.
			original := quote_edge_grid(baseline)
			wide_fixture := Grid{...original, delim: '| ---------------- | ----------------: | ----------------: |'}
			wide_source, _ := wide_fixture.store(baseline, 1, 0) or { panic(err) }
			doc.source = wide_source
			doc.update_preview() or { panic(err) }
			window.page_action('paper:zoom:150') or { panic(err) }
			delivery_focus(mut doc, '茶叶')
			after_native_test(fn [wide_source] () { start_axis_horizontal_scroll(wide_source) })
		} else {
			after_native_test(fn [baseline] () { start_group_axis_drag(baseline) })
		}
	}

	fn start_group_axis_drag(baseline string) {
		app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		a_x, a_y := quote_range_point(app, '茶叶')
		c_x, c_y := quote_range_point(app, '60')
		C.vmd_test_click_document_point(handle, a_x, a_y)
		C.vmd_test_shift_click_document_point(handle, c_x, c_y)
		assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 0}, TableCoordinate{2, 2}}
		start := axis_label_point(app, true, '2', 0.5)
		target, _, _ := axis_quote_row_point(app, '运费', start.x, 0.78)

		test_axis_drag(start, target)
		after_native_test(fn [baseline] () {
			app := (unsafe { desktop }).current()
			grid := quote_edge_grid(app.source)
			assert grid.cells.map(it[0]) == ['商品', '运费', '茶叶', '咖啡'], app.status_text()
			assert grid.spec.formulas['C2'] == '=B3+C3'
			assert quote_selected_range(app) == TableCellRange{TableCoordinate{2, 0}, TableCoordinate{3, 2}}
			after := app.source
			handle := ui.native_window_handle()
			C.vmd_test_press_command_key(handle, c'z', 6, false)
			assert app.source == baseline
			assert quote_selected_range(app) == TableCellRange{TableCoordinate{1, 0}, TableCoordinate{2, 2}}
			C.vmd_test_press_command_key(handle, c'z', 6, true)
			assert app.source == after
			finish_axis_drag_test()
		})
	}

	fn start_axis_horizontal_scroll(baseline string, remaining ...int) {
		focus_retries := remaining[0] or { 2 }
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [baseline, focus_retries] () { start_axis_horizontal_scroll(baseline, focus_retries) })
			return
		}
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		label := quote_axis_labels(app).filter(it.id.starts_with('table:axis:column:') && it.text == 'A')[0] or {
			panic('Missing zoomed axis')
		}
		app.preview_y = math.max(0, label.frame.y - 45)
		ui.refresh()
		scroll := ui.text_view_scroll_id(preview_id)
		ui.scroll_to_offset(scroll, app.preview_y)
		ui.scroll_to_horizontal_offset(scroll, 0)
		assert app.sheets.canvas > frame.width
		after_native_test(fn [baseline, focus_retries, handle] () {
			app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			click_quote_axis(app, 'column', 'A', 0)
			start := axis_label_point(app, false, 'A', 0.35)
			far := axis_label_point(app, false, 'C', 0.87)
			assert start.x > frame.x && start.x < frame.x + frame.width
			assert far.x > frame.x + frame.width, 'Zoom must place C offscreen: ${far.x}'
			focus_losses := C.vmd_test_focus_losses(handle)
			C.vmd_test_axis_drag_event(handle, 0, start.x, start.y)
			C.vmd_test_axis_drag_event(handle, 1, frame.x + frame.width + 4, start.y)
			await_axis_horizontal_scroll(baseline, app.horizontal_offset(), 55, focus_losses, focus_retries)
		})
	}

	fn await_axis_horizontal_scroll(baseline string, initial f64, tries int, focus_losses u64, focus_retries int) {
		after_native_test(fn [baseline, initial, tries, focus_losses, focus_retries] () {
			app := (unsafe { desktop }).current()
			if C.vmd_test_focus_losses(ui.native_window_handle()) != focus_losses {
				assert app.table_axis_drag == none && app.source == baseline
				assert focus_retries > 0, 'The test window repeatedly lost keyboard focus'
				println('Horizontal drag interrupted by AppKit focus loss, restarting the gesture.')
				start_axis_horizontal_scroll(baseline, focus_retries - 1)
				return
			}
			frame := app.content_frame(ui.bounds())
			target := axis_label_point(app, false, 'C', 0.85)
			offset := app.horizontal_offset()
			if target.x >= frame.x + frame.width - 14 || offset < initial + 40 {
				assert tries > 0, 'Horizontal autoscroll stopped at ${offset}, target x ${target.x}. ${axis_scroll_test_description()}'
				await_axis_horizontal_scroll(baseline, initial, tries - 1, focus_losses, focus_retries)
				return
			}
			assert target.x > frame.x
			handle := ui.native_window_handle()
			C.vmd_test_axis_drag_event(handle, 1, target.x, target.y)
			after_native_test(fn [baseline, target] () {
				app := (unsafe { desktop }).current()
				assert axis_drag_test_drop(app, 'horizontal zoom').slot == 3 && app.source == baseline
				C.vmd_test_axis_drag_event(ui.native_window_handle(), 2, target.x, target.y)
				after_native_test(fn [baseline] () {
					app := (unsafe { desktop }).current()
					grid := quote_edge_grid(app.source)
					assert grid.cells[0] == ['采购金额', '折扣额', '商品'], app.status_text()
					assert grid.spec.formulas['B2'] == '=A2/10' && grid.spec.formulas['B4'] == '=A2+B2'
					verify_axis_drag_history(baseline, false, 0, 2)
					finish_axis_drag_test()
				})
			})
		})
	}

	fn axis_scroll_test_description() string {
		window := unsafe { desktop }
		app := window.current()
		native := macos.Id(ui.native_window_handle())
		content := macos.msg_id(native, 'contentView')
		scroll := find_native_view(content, ui.text_view_scroll_id(preview_id), false) or { return 'No scroll view' }
		clip := macos.msg_rect(macos.msg_id(scroll, 'contentView'), 'bounds')
		doc := macos.msg_rect(macos.msg_id(scroll, 'documentView'), 'frame')
		return 'drag=${app.table_axis_drag != none} key=${macos.msg_bool(native, 'isKeyWindow')} timer=${window.drag_scroll.timer} clip=${clip} doc=${doc}'
	}

	fn finish_axis_drag_test() {
		println('PASS: Native quote axis clicks, protected drop preview, Escape, column and row dragging, formula migration and undo/redo.')
		exit(0)
	}

	fn verify_axis_drag_history(baseline string, row bool, first int, last int) {
		app := (unsafe { desktop }).current()
		final := app.source
		assert app.visual.history.undo.len == 1
		assert (app.active_table_axis_selection() or { panic('Missing moved axis') }).index == last
		handle := ui.native_window_handle()
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline
		before := app.active_table_axis_selection() or { panic('Missing original axis') }
		assert before.row == row && before.index == first
		C.vmd_test_press_command_key(handle, c'z', 6, true)
		assert app.source == final
		assert (app.active_table_axis_selection() or { panic('Missing redone axis') }).index == last
	}
}
