module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn check_native_table_rails() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_rails)
			return
		}
		width := os.getenv('VMD_TEST_RAIL_WIDTH').int()
		zoom := os.getenv('VMD_TEST_RAIL_ZOOM').int()
		mut window := unsafe { desktop }
		mut app := window.current()
		mut quote := quote_edge_grid(app.source)
		quote.spec.repeat_head = true
		quote.cells[1][2] = '120'
		quote.cells[2][2] = '60'
		quote.spec.formulas = {
			'C2': '=B2/10'
			'C3': '=B3/10'
		}
		for row in 1 .. 42 { quote.cells << ['耗材批次 ${row:02}', '100', ''] }
		quote.spec.rows = quote.cells.len
		quote.spec.heights = []int{len: quote.cells.len, init: 38}
		baseline, _ := quote.store(app.source, 1, 1) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_size(handle, width, 540)
		window.page_action('paper:toggle') or { panic(err) }
		window.change_sheet_view('paper:zoom:${zoom}')
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, width, zoom] () {
			verify_rail_page(baseline, width, zoom, 0)
		})
	}

	fn rail_view_point(app &Desktop, r ui.Rect) TableMenuPointer {
		frame := app.content_frame(ui.bounds())
		return TableMenuPointer{
			x: frame.x + r.x + r.width / 2 - app.horizontal_offset()
			y: frame.y + r.y + r.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		}
	}

	fn verify_rail_page(baseline string, width int, zoom int, page int) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		assert math.abs(ui.bounds().width - width) <= 2
		if zoom > 0 {
			assert math.abs(app.sheets.scale - f64(zoom) / 100) < 0.001
		}
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote table') }
		axes := focus.axes
		part := app.table_axis_fragments(axes, 0, layout.height)[page] or { panic('Missing continued sheet') }
		inset := reader_inset(frame.width)
		app.preview_y = math.max(0, part.top - 42)
		ui.refresh()
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		if axes.frame.x + inset > frame.width / 3 || zoom == 200 {
			ui.scroll_to_horizontal_offset(ui.text_view_scroll_id(preview_id), axes.frame.x + inset - 55)
		}
		after_native_test(fn [baseline, width, zoom, page, part] () {
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			focus := app.table_axis_focus(layout) or { panic('Lost quote axes') }
			inset := reader_inset(frame.width)
			if zoom == 200 {
				assert app.horizontal_offset() > 0
			}
			controls := app.table_focus_labels(layout, inset, desktop_theme(), frame.height)
			axes := focus.axes
			handle := ui.native_window_handle()
			for i in 0 .. axes.columns.len - 1 {
				id := 'table:axis:column:${focus.position}:${i}:${part.page}'
				button := controls.filter(it.id == id)[0] or { panic('Missing column ${i} at ${width}px, zoom ${zoom}, page ${page}') }
				assert math.abs(button.frame.x - inset - axes.columns[i].position) < 0.01
				assert math.abs(button.frame.x + button.frame.width - inset - axes.columns[i + 1].position) < 0.01
				assert math.abs(button.frame.y + button.frame.height - part.top) < 0.01
				assert C.vmd_test_has_view(handle, id.str)
			}
			header_id := 'table:axis:row:${focus.position}:0:${part.page}'
			header := controls.filter(it.id == header_id)[0] or { panic('Missing row 1 on page ${page} at ${zoom}%') }
			header_height := axes.rows[1].position - axes.rows[0].position
			assert math.abs(header.frame.y - part.top) < 0.01
			assert math.abs(header.frame.height - header_height) < 0.01, 'Header label height ${header.frame.height} differs from grid ${header_height} at ${zoom}% on page ${page}'
			first := axes.rows.filter(it.index > 0 && it.position >= part.top + header_height - 0.01
				&& it.position < part.bottom)[0] or { panic('Missing first data row') }
			row_id := 'table:axis:row:${focus.position}:${first.index}:${part.page}'
			row := controls.filter(it.id == row_id)[0] or { panic('Missing data rail on page ${page}') }
			assert math.abs(row.frame.y - first.position) < 0.01
			assert C.vmd_test_row_axis_top_stroke(handle, header_id.str)
			assert C.vmd_test_row_axis_top_stroke(handle, row_id.str)
			assert math.abs(header.frame.x + header.frame.width - inset - axes.frame.x) < 0.01
			assert math.abs(row.frame.x + row.frame.width - inset - axes.frame.x) < 0.01
			click_quote_axis(app, 'row', '1', part.page)
			assert C.vmd_test_copy_selection(handle, c'商品\t采购金额\t折扣额')
			click_quote_axis(app, 'row', (first.index + 1).str(), part.page)
			selected := app.active_table_axis_selection() or { panic('No data row select') }
			assert selected.row && selected.index == first.index
			// A continued page uses the original table's logical columns.
			column := controls.filter(it.text == 'A' && it.id.ends_with(':${part.page}'))[0]
			point := rail_view_point(app, column.frame)
			C.vmd_test_click_document_point(handle, point.x, point.y + column.frame.height / 2 - 2)
			chosen := app.active_table_axis_selection() or { panic('Missing column selection') }
			assert !chosen.row && chosen.index == 0 && app.source == baseline
			assert app.object_drag == none
			C.vmd_test_press_text_key(handle, c'\x1b', 53, false)
			if page == 1 && width == 1100 && zoom == 150 {
				mut window := unsafe { desktop }
				C.vmd_test_document_size(handle, 620, 540)
				window.change_sheet_view('paper:zoom:75')
				assert app.source == baseline && app.table_insert_hover == ''
				after_native_test(fn [baseline] () { verify_rail_page(baseline, 620, 75, 2) })
				return
			}
			if page < 2 {
				next := page + 1
				after_native_test(fn [baseline, width, zoom, next] () {
					verify_rail_page(baseline, width, zoom, next)
				})
			} else {
				after_native_test(fn [baseline, width, zoom, part] () {
					verify_rail_insertion(baseline, width, zoom, part, false)
				})
			}
		})
	}

	fn verify_rail_insertion(baseline string, width int, zoom int, part TableAxisFragment, row bool) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		inset := reader_inset(frame.width)
		focus := app.table_axis_focus(layout) or { panic('Lost continued quote axes') }
		header_bottom := table_axis_repeated_header_bottom(layout, focus.axes, part.top)
		target := if row {
			app.table_insertions.filter(it.row && it.continuation
				&& math.abs(it.frame.y + it.frame.height / 2 - header_bottom) < 0.01)[0] or {
				panic('Missing row insertion below the repeated header')
			}
		} else {
			app.table_insertions.filter(!it.row && it.index == 1
				&& it.frame.y >= part.top - table_column_label_height - table_insert_dot_size / 2 && it.frame.y < part.top)[0] or {
				panic('Missing column insertion on the repeated header at ${width}px, zoom ${zoom}')
			}
		}
		boundary := target.frame.x + target.frame.width / 2
		if row {
			assert target.marker.x + target.marker.width / 2 == table_row_label_left(inset + focus.axes.frame.x)
			assert target.frame.x + target.frame.width < inset + focus.axes.frame.x
		} else {
			rail := table_column_rail(layout, focus.axes, part.top)
			assert target.marker.y + target.marker.height / 2 == rail.y
			assert math.abs(boundary - inset - focus.axes.columns[1].position) < 0.01
			assert target.frame.y + target.frame.height <= part.top - 3.9
		}
		symbol := table_insertion_symbol(layout, inset, target, true, desktop_theme()).frame
		assert symbol.width > table_insert_dot_size
		assert math.abs(symbol.x + symbol.width / 2 - target.marker.x - target.marker.width / 2) < 0.01
		assert math.abs(symbol.y + symbol.height / 2 - target.marker.y - target.marker.height / 2) < 0.01
		for item in layout.items {
			if item.kind != .text { continue }
			assert item.frame.y + item.frame.height <= symbol.y
				|| item.frame.y >= symbol.y + symbol.height
				|| item.text_x + inset + item.advance <= symbol.x
				|| item.text_x + inset >= symbol.x + symbol.width
		}

		app.preview_y = math.max(0, part.top - 42)
		ui.refresh()
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		if boundary > frame.width - 45 {
			ui.scroll_to_horizontal_offset(ui.text_view_scroll_id(preview_id), boundary - frame.width / 2)
		}
		after_native_test(fn [baseline, width, zoom, target, part, row, symbol] () {
			app := (unsafe { desktop }).current()
			point := rail_view_point(app, target.marker)
			handle := ui.native_window_handle()
			C.vmd_test_hover_document_point(handle, point.x, point.y)
			ui.refresh()
			assert app.table_insert_hover == target.id, 'Expected ${target.id}, got ${app.table_insert_hover} at ${point}'
			assert C.vmd_test_has_view(handle, target.id.str)
			assert C.vmd_test_has_view(handle, c'table-insert-symbol')
			outside := if row { TableMenuPointer{point.x + symbol.width / 2 - 0.5, point.y + 1} }
				else { TableMenuPointer{point.x, point.y - symbol.height / 2 + 0.5} }
			assert app.table_insertion_at(app.content_frame(ui.bounds()), outside) == ''
			hit := unsafe { cstring_to_vstring(C.vmd_test_document_hit(handle, outside.x, outside.y)) }
			assert !hit.starts_with('table:insert:') && hit != 'table-insert-symbol', hit
			if row { assert hit.starts_with('table:axis:row:'), 'Circle swallowed the row label: ${hit}' }
			fire_quote_block(0, point, false)
			assert app.table_axis_drag == none && app.object_drag == none && app.active_table_axis_selection() == none
			fire_quote_block(2, point, false)
			grid := quote_edge_grid(app.source)
			old := quote_edge_grid(baseline)
			if row {
				assert grid.spec.rows == old.spec.rows + 1 && grid.spec.cols == old.spec.cols
				assert grid.cells[target.index].all(it == '')
				assert grid.cells[target.index + 1] == old.cells[target.index]
			} else {
				assert grid.spec.cols == old.spec.cols + 1 && grid.spec.rows == old.spec.rows
				assert grid.spec.formulas['D2'] == '=C2/10' && grid.spec.formulas['D3'] == '=C3/10'
			}
			assert app.object_drag == none && app.active_table_axis_selection() == none
			assert run_desktop_edit_history(false) && app.source == baseline
			if !row {
				mut doc := (unsafe { desktop }).current()
				doc.preview_y = math.max(0, part.top - 42)
				ui.refresh()
				ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), doc.preview_y)
				after_native_test(fn [baseline, width, zoom, part] () {
					verify_rail_insertion(baseline, width, zoom, part, true)
				})
				return
			}
			println('PASS: Quote table rails and native insertion at width ${width}, zoom ${zoom}%, with repeated page headers.')
			exit(0)
		})
	}
}
