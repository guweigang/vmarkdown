module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_copy_selection_from_menu(&char) bool
	fn C.vmd_test_row_axis_top_stroke(voidptr, &char) bool

	fn check_native_table_axis() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_table_axis)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		paged := os.getenv('VMD_TEST_TABLE_AXIS_PAGED') == '1'
		width := os.getenv('VMD_TEST_TABLE_AXIS_WIDTH').int()
		mut quote := quote_edge_grid(app.source)
		quote.spec.formulas['C2'] = '=TIERED_DISCOUNT(B2)'
		quote.cells[1][2] = '96'
		quote.cells[2][2] = ''
		if paged {
			quote.spec.repeat_head = true
			for i in 0 .. 36 {
				quote.cells << ['耗材 ${i + 1}', '100', '0']
			}
			quote.spec.rows = quote.cells.len
		}
		baseline, _ := quote.store(app.source, 1, 1) or { panic(err) }
		app.source = baseline
		app.update_preview() or { panic(err) }
		C.vmd_test_document_width(handle, width)
		if paged {
			window.page_action('paper:toggle') or { panic(err) }
		}
		delivery_focus(mut app, '茶叶')
		after_native_test(fn [baseline, paged, width] () {
			assert math.abs(ui.bounds().width - width) <= 2
			check_quote_axes(baseline, paged)
		})
	}

	fn quote_axis_labels(app &Desktop) []ui.Element {
		frame := app.content_frame(ui.bounds())
		return app.table_focus_labels(app.reader_display_layout(frame), reader_inset(frame.width), desktop_theme(), frame.height)
	}

	fn check_quote_axis_geometry(app &Desktop) {
		frame := app.content_frame(ui.bounds())
		inset := reader_inset(frame.width)
		layout := app.reader_display_layout(frame)
		focus := app.table_axis_focus(layout) or { panic('Missing quote table') }
		controls := app.table_focus_labels(layout, inset, desktop_theme(), frame.height)
		handle := ui.native_window_handle()
		for i in 0 .. focus.axes.columns.len - 1 {
			mark := focus.axes.columns[i]
			id := 'table:axis:column:${focus.position}:${mark.index}:0'
			button := controls.filter(it.id == id)[0] or { panic('Missing column label') }
			assert C.vmd_test_has_view(handle, id.str)
			assert button.frame.x == inset + mark.position
			assert button.frame.width == focus.axes.columns[i + 1].position - mark.position
			assert button.frame.y + button.frame.height == focus.axes.frame.y
			assert !button.box.transparent && button.box.radius == 0
			assert button.text_style.bold == (mark.index == focus.column)
		}
		for i in 0 .. 3 {
			mark := focus.axes.rows[i]
			id := 'table:axis:row:${focus.position}:${mark.index}:0'
			band := controls.filter(it.id == id)[0] or { panic('Missing row label background') }
			assert C.vmd_test_has_view(handle, id.str)
			assert math.abs(band.frame.x + band.frame.width - inset - focus.axes.frame.x) < 0.01
			assert C.vmd_test_row_axis_top_stroke(handle, id.str)
			assert band.frame.y == mark.position
			assert band.frame.y + band.frame.height == focus.axes.rows[i + 1].position
			assert !band.box.transparent && band.box.radius == 0
			assert band.box.bg == if mark.index == focus.row { desktop_theme().primary } else { desktop_theme().muted }
		}
		if !app.paged {
			id := 'table-row-rail-end:${focus.position}:0'
			stroke := controls.filter(it.id == id)[0] or { panic('Missing terminal row separator') }
			assert stroke.frame.y == focus.axes.rows.last().position
			assert stroke.frame.height == 1 && stroke.frame.x + stroke.frame.width == inset + focus.axes.frame.x
			assert C.vmd_test_has_view(handle, id.str)
		}
	}

	fn click_quote_axis(app &Desktop, axis string, label string, page int) {
		control := quote_axis_labels(app).filter(it.id.starts_with('table:axis:${axis}:')
			&& it.id.ends_with(':${page}') && it.text == label)[0] or {
			panic('Missing ${axis} label ${label} on page ${page}')
		}
		frame := app.content_frame(ui.bounds())
		// Exercise the edge adjacent to the resize grip, where mis-hits matter most.
		x := frame.x + control.frame.x + control.frame.width - 2 - app.horizontal_offset()
		y := frame.y + control.frame.y + control.frame.height - 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		assert frame.x <= x && x < frame.x + frame.width && frame.y <= y && y < frame.y + frame.height,
			'Label ${label} outside viewport at ${x},${y} in ${frame}'
		assert app.table_insertion_at(frame, TableMenuPointer{x, y}) == ''
		C.vmd_test_click_document_point(ui.native_window_handle(), x, y)
	}

	fn check_quote_axes(baseline string, paged bool) {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		check_quote_axis_geometry(app)
		undo := app.visual.history.undo.len
		generation := app.grid_generation
		assert quote_axis_labels(app).any(it.text == 'A' && it.text_style.bold)
		assert quote_axis_labels(app).any(it.text == '2' && it.text_style.bold)
		click_quote_axis(app, 'row', '2', 0)
		row := app.active_table_axis_selection() or { panic('Failed to select row 2') }
		assert row.row && row.index == 1
		assert C.vmd_test_copy_selection(handle, c'茶叶\t1200\t96')
		assert C.vmd_test_copy_selection_from_menu(c'茶叶\t1200\t96')
		assert quote_axis_labels(app).filter(it.text_style.bold).map(it.text) == ['2']
		click_quote_axis(app, 'column', 'B', 0)
		column := app.active_table_axis_selection() or { panic('Failed to select column B') }
		assert !column.row && column.index == 1
		mut values := ['采购金额', '1200', '600']
		if paged {
			for _ in 0 .. 36 { values << '100' }
		}
		assert C.vmd_test_copy_selection(handle, values.join('\n').str)
		assert quote_axis_labels(app).filter(it.text_style.bold).all(it.text == 'B')
		C.vmd_test_press_text_key(handle, c'\x1b', 53, false)
		assert app.active_table_axis_selection() == none
		assert app.visual_text() == '茶叶'
		assert ui.focused_text_area_id() == app.visual_id()
		delivery_focus(mut app, '96 |')
		click_quote_axis(app, 'column', 'C', 0)
		position := app.source.index('96 |') or { panic('Missing formula result') }
		cell := visual_table_cell(app.source, position) or { panic('Missing C2') }
		C.vmd_test_grid_report_choice(0, c'B2', false)
		window.show_grid_dependencies(position, cell) or { panic(err) }
		assert app.active_table_axis_selection() == none
		assert app.visual_text() == '1200'
		labels := quote_axis_labels(app)
		assert labels.any(it.text == '2' && it.text_style.bold)
		assert labels.any(it.text == 'B' && it.text_style.bold)
		click_quote_axis(app, 'row', '2', 0)
		app.remember_grid_failure(position, GridFormulaIssue{
			cell:      'C2'
			function:  'TIERED_DISCOUNT'
			reference: 'B2'
			detail:    'Function unavailable'
		}, '', '')
		C.vmd_test_grid_report_choice(0, c'C2', false)
		window.show_grid_diagnostics() or { panic(err) }
		assert app.active_table_axis_selection() == none
		assert app.visual_text() == '96'
		assert quote_axis_labels(app).any(it.text == 'C' && it.text_style.bold)
		assert quote_axis_labels(app).any(it.text == '2' && it.text_style.bold)
		click_quote_axis(app, 'row', '3', 0)
		assert C.vmd_test_copy_selection(handle, c'咖啡\t600\t')
		assert app.source == baseline && app.grid_generation == generation
		assert app.visual.history.undo.len == undo && app.object_drag == none
		assert !C.vmd_test_has_view(handle, c'table-insert-preview')
		if paged {
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			focus := app.table_axis_focus(layout) or { panic('Missing quote axes') }
			parts := app.table_axis_fragments(focus.axes, 0, layout.height)
			assert parts.len >= 2, 'The procurement table must span multiple pages.'
			app.preview_y = math.max(0, parts[1].top - 45)
			ui.refresh()
			ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
			after_native_test(fn [baseline, generation, undo, parts] () {
				app := (unsafe { desktop }).current()
				click_quote_axis(app, 'row', '1', parts[1].page)
				header := app.active_table_axis_selection() or { panic('Repeated header selection failed') }
				assert header.row && header.index == 0, 'Clicked the repeated header, received ${header.row}:${header.index}'
				assert C.vmd_test_copy_selection(ui.native_window_handle(), c'商品\t采购金额\t折扣额')
				click_quote_axis(app, 'column', 'B', parts[1].page)
				selected := app.active_table_axis_selection() or { panic('Column selection failed on continued page') }
				assert !selected.row && selected.index == 1
				assert quote_axis_labels(app).any(it.text == 'B' && it.text_style.bold && it.id.ends_with(':${parts[1].page}'))
				assert app.source == baseline && app.grid_generation == generation
				assert app.visual.history.undo.len == undo && app.object_drag == none
				assert !C.vmd_test_has_view(ui.native_window_handle(), c'table-insert-preview')
				finish_quote_axes()
			})
			return
		}
		finish_quote_axes()
	}

	fn finish_quote_axes() {
		println('PASS: Native quote-table axis clicks, copy, cancellation and formula navigation preserve document and size, including the continued page when paged.')
		exit(0)
	}
}
