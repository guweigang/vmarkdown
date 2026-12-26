module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_figure_png(&char, int, int, bool) bool
	fn C.vmd_test_image_form(int, &char)
	fn C.vmd_test_figure_native_view(voidptr, &char, f64, f64) bool
	fn C.vmd_test_figure_pdf(&char, int, f64, f64)

	fn check_native_image_layout() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_image_layout)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		if app.paged { window.page_action('paper:toggle') or { panic(err) } }
		folder := os.dir(app.path)
		first := os.join_path(folder, '原图.png')
		replacement := os.join_path(folder, '替换.png')
		assert C.vmd_test_figure_png(first.str, 200, 100, false)
		assert C.vmd_test_figure_png(replacement.str, 160, 160, true)
		with_list, _ := refresh_fields(app.source, 0, 'figures', true) or { panic(err) }
		app.source = with_list
		app.update_preview() or { panic(err) }
		app.resolve_images()
		app.prepare_visual_editor()
		ui.refresh()
		after_native_test(check_native_image_properties)
	}

	fn check_native_image_properties() {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_image_properties)
			return
		}
		folder := os.dir(app.path)
		baseline := app.source
		for step in 0 .. 2 {
			layout := app.reader_display_layout(app.content_frame(ui.bounds()))
			target := layout.items.filter(it.kind == .image && it.alt == '供应商包装图')[0] or { panic('Missing report image') }
			objects := app.editable_objects() or { panic(err) }
			assert app.image_object_index(objects, image_control_id(target)) or { -1 } == 0
			C.vmd_test_image_form(step, folder.str)
			window.edit_local_object(image_control_id(target)) or { panic(err) }
			first := (local_objects(app.source) or { panic(err) })[0]
			assert first.title == '采购图示' && first.body == '供应商包装图'
			assert app.source.contains(doc_marker('fig', 'supplierfigure', '1'))
			assert app.source.contains('[图 1　定稿包装图](#vmd-ref-supplierfigure)')
			assert app.source.contains('![存档包装图](原图.png "存档图示")')
			if step == 0 {
				assert first.width == 260 && first.height == 130 && !first.ratio_free
				assert first.url == '原图.png'
				after_size := app.source
				shown := app.reader_display_layout(app.content_frame(ui.bounds()))
				resized := shown.items.filter(it.kind == .image && it.alt == '供应商包装图')[0]
				C.vmd_test_image_form(2, folder.str)
				window.edit_local_object(image_control_id(resized)) or { panic(err) }
				assert app.source == after_size && app.visual.history.undo.len == 1
				continue
			}
			assert first.width == 260 && first.height == 164 && first.ratio_free
			assert first.url == '替换.png'
		}
		assert app.visual.history.undo.len == 2
		final := app.source
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source.contains('height="130"') && !app.source.contains('替换.png')
		C.vmd_test_press_command_key(handle, c'z', 6, false)
		assert app.source == baseline
		C.vmd_test_press_command_key(handle, c'Z', 6, true)
		assert app.source.contains('height="130"') && app.source.contains('定稿包装图')
		C.vmd_test_press_command_key(handle, c'Z', 6, true)
		assert app.source == final
		ui.refresh()
		after_native_test(check_native_image_rendering)
	}

	fn check_native_image_rendering() {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		initial := app.reader_display_layout(app.content_frame(ui.bounds()))
		image := initial.items.filter(it.kind == .image && it.alt == '供应商包装图')[0]
		assert image.frame.width == 260 && image.frame.height == 164
		assert C.vmd_test_figure_native_view(handle, c'供应商包装图', 260, 164)
		window.page_action('paper:toggle') or { panic(err) }
		window.page_action('paper:zoom:100') or { panic(err) }
		after_native_test(check_native_image_pdf)
	}

	fn check_native_image_pdf() {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_image_pdf)
			return
		}
		layout := app.reader_display_layout(app.content_frame(ui.bounds()))
		image := layout.items.filter(it.kind == .image && it.alt == '供应商包装图')[0]
		caption := layout.items.filter(it.kind == .text && it.link < 0 && it.text.contains('定稿包装图'))[0]
		stride := math.ceil(app.sheets.height) + sheet_gap
		page := int((image.frame.y - sheet_gap) / stride)
		caption_page := int((caption.frame.y - sheet_gap) / stride)
		assert app.paged && page == 1 && page == caption_page, 'Image page ${page + 1}, caption page ${caption_page + 1}, layout pages ${app.sheets.count}'
		assert image.frame.width == 260 && image.frame.height == 164
		app.preview_y = math.max(0, image.frame.y - 90)
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		ui.refresh()
		assert C.vmd_test_figure_native_view(handle, c'供应商包装图', 260, 164)
		path := app.path + '.pdf'
		C.vmd_test_figure_pdf(path.str, page, 260, 164)
		window.page_action('paper:show') or { panic(err) }
		assert os.is_file(path)
		println('PASS: Native purchase report image dimensions, ratio, picker replacement, linked caption, continuous and paged layout, PDF and undo/redo.')
		exit(0)
	}
}
