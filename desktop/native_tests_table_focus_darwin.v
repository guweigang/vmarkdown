module main

$if desktop_ui_test ? {
	import ui

	fn check_table_focus() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_table_focus)
			return
		}
		mut app := (unsafe { desktop }).current()
		app.switch_mode(.edit)
		delivery_focus(mut app, 'Alpha')
		after_native_test(fn () { check_table_focus_in_view(false) })
	}

	fn check_table_focus_in_view(paged bool) {
		mut window := unsafe { desktop }
		mut app := window.current()
		assert app.paged == paged && app.visual_text() == 'Alpha'
		before := app.source
		click_table_padding(mut app, 1, 2)
		assert app.visual_text() == 'Charlie'
		assert ui.focused_text_area_id() == app.visual_id()
		click_table_padding(mut app, 1, 1)
		assert app.current_blank() != none
		_, blank := app.table_menu_target() or { panic('missing empty cell') }
		assert blank.row == 1 && blank.column == 1
		click_table_padding(mut app, 2, 0)
		assert app.visual_text() == 'Delta'
		frame := app.content_frame(ui.bounds())
		labels := app.table_focus_labels(app.reader_display_layout(frame), reader_inset(frame.width), desktop_theme())
		assert labels.any(it.text == '3' && it.text_style.bold)
		assert labels.any(it.text == 'A' && it.text_style.bold)
		assert labels.any(it.text == 'B' && !it.text_style.bold)
		assert app.source == before
		if !paged {
			window.page_action('paper:toggle') or { panic(err) }
			delivery_focus(mut app, 'Alpha')
			after_native_test(fn () { check_table_focus_in_view(true) })
			return
		}
		app.switch_mode(.preview)
		assert app.table_focus_labels(app.reader_display_layout(frame), reader_inset(frame.width), desktop_theme()).len == 0
		println('PASS: Native clicks switch between filled and empty cells via padding, with active row and column labels in both views.')
		exit(0)
	}

	fn click_table_padding(mut app Desktop, row int, column int) {
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		first := layout.items.filter(it.kind == .text && it.text == 'Alpha')[0] or { panic('missing table') }
		axes := table_axes_at(layout, first.text_x, first.frame.y + first.frame.height / 2) or { panic('missing table geometry') }
		x := axes.columns[column + 1].position - 4
		y := axes.rows[row + 1].position - 4
		C.vmd_test_click_document_point(ui.native_window_handle(),
			frame.x + reader_inset(frame.width) + x - app.horizontal_offset(),
			frame.y + y - ui.scroll_offset(ui.text_view_scroll_id(preview_id)))
	}
}
