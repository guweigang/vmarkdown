module main

$if desktop_ui_test ? {
	import os
	import ui

	// The report is the active tab, the illustrated MDocX is the first tab.
	fn check_editor_polish() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_editor_polish)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		narrow := os.getenv('VMD_TEST_FORMAT_PAGED') == '1'
		C.vmd_test_document_size(handle, if narrow { 620 } else { 1000 }, 740)
		if app.paged != narrow { window.page_action('paper:toggle') or { panic(err) } }
		if narrow { window.change_sheet_view('paper:zoom:75') }
		after_native_test(fn () {
			mut doc := (unsafe { desktop }).current()
			delivery_focus(mut doc, '建议按本季度')
			after_native_test(check_editor_palette)
		})
	}

	fn check_editor_palette() {
		mut app := (unsafe { desktop }).current()
		before := app.source
		ui.text_area_set_selection(app.visual_id(), 0, '建议按本季度的实际用量集中采购'.runes().len)
		ui.refresh()
		selection := app.rendered_selection() or { panic('missing selection') }
		assert app.preview.doc.text[selection.start..selection.end] == '建议按本季度的实际用量集中采购'
		frame := app.content_frame(ui.bounds())
		bar := app.selection_actions(frame, desktop_theme()) or { panic('No selection toolbar') }
		assert bar.frame.x >= frame.x && bar.frame.x + bar.frame.width <= frame.x + frame.width
		assert bar.children.filter(it.kind == .button && it.tooltip != '').len == 8
		inspector_snapshot('selection')
		assert app.focus_table_position(before.index('85.00') or { panic('missing cell') })
		ui.refresh()
		after_native_test(fn [before] () {
			mut window := unsafe { desktop }
			mut app := window.current()
			handle := ui.native_window_handle()
			x, y := quote_range_point(app, '85.00')
			C.vmd_test_hover_document_point(handle, x, y)
			ui.refresh()
			assert !C.vmd_test_has_view(handle, c'table-menu-trigger')
			inspector_snapshot('table')
			assert quote_native_context(x, y, '', '', '')
			assert app.source == before
			target := app.table_insertions.filter(!it.row && it.index == 2)[0] or { panic('missing column') }
			frame := app.content_frame(ui.bounds())
			cx := frame.x + target.frame.x + target.frame.width / 2 - app.horizontal_offset()
			cy := frame.y + target.frame.y + target.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			C.vmd_test_hover_document_point(handle, cx, cy)
			ui.refresh()
			assert app.table_insert_hover == target.id
			inspector_snapshot('insert')
			assert app.source == before
			window.activate_tab(0)
			assert window.table_pointer == none && window.table_insert_press == none
			assert app.table_insert_hover == '' && app.table_insert_symbol == none
			assert app.source == before
			after_native_test(check_editor_image)
		})
	}

	fn check_editor_image() {
		mut window := unsafe { desktop }
		mut app := window.current()
		before := app.source
		frame := app.content_frame(ui.bounds())
		image := app.reader_display_layout(frame).items.filter(it.kind == .image)[0] or { panic('missing image') }
		handle := ui.native_window_handle()
		C.vmd_test_hover_document_point(handle, 1, 1)
		ui.refresh()
		id := image_control_id(image)
		assert !C.vmd_test_has_view(handle, id.str)
		inspector_snapshot('image')
		x := frame.x + reader_inset(frame.width) + image.frame.x + image.frame.width / 2 - app.horizontal_offset()
		y := frame.y + image.frame.y + image.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		C.vmd_test_hover_document_point(handle, x, y)
		ui.refresh()
		assert C.vmd_test_has_view(handle, id.str)
		inspector_snapshot('image-hover')
		assert quote_native_context(x, y, if window.preferences.chinese() { '图片格式' } else { 'Format Image' }, '', '')
		assert app.visual.inspected_image != none && app.source == before
		inspector_snapshot('image-format')
		println('PASS: Editor toolbar, table hover, insertion and image context.')
		exit(0)
	}
}
