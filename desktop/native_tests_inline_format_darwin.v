module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_reader_ink_sample(voidptr, &char) u64

	fn check_native_inline_format() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_inline_format)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		baseline := app.source
		C.vmd_test_document_width(handle, 780)
		if os.getenv('VMD_TEST_FORMAT_PAGED') == '1' {
			window.page_action('paper:toggle') or { panic(err) }
		}
		delivery_focus(mut app, '采购报价')
		after_native_test(fn [baseline] () { native_italic_toolbar(baseline) })
	}

	fn native_italic_toolbar(baseline string) {
		mut app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		plain_ink := C.vmd_test_reader_ink_sample(handle, c'采购报价')
		assert plain_ink != 0, 'Plain Chinese text is not mounted'
		ui.text_area_set_selection(app.visual_id(), 0, '采购报价'.runes().len)
		ui.refresh()
		assert C.vmd_test_click_studio_button(handle, c'format:italic')
		assert app.source.starts_with('*采购报价*')
		assert C.vmd_test_copy_selection(handle, c'采购报价')
		after_native_test(fn [baseline, plain_ink] () {
			mut app := (unsafe { desktop }).current()
			handle := ui.native_window_handle()
			slanted_ink := C.vmd_test_reader_ink_sample(handle, c'采购报价')
			assert slanted_ink != 0 && slanted_ink != plain_ink, 'Chinese italic must change the mounted glyphs (${plain_ink} → ${slanted_ink})'
			C.vmd_test_press_command_key(handle, c'z', 6, false)
			assert app.source == baseline
			assert C.vmd_test_copy_selection(handle, c'采购报价')
			C.vmd_test_press_command_key(handle, c'Z', 6, true)
			assert app.source.starts_with('*采购报价*')
			assert C.vmd_test_copy_selection(handle, c'采购报价')
			C.vmd_test_press_command_key(handle, c'i', 34, false)
			assert app.source == baseline
			delivery_focus(mut app, '甲(乙)丙')
			after_native_test(fn [baseline] () { native_strike_shortcut(baseline) })
		})
	}

	fn native_strike_shortcut(baseline string) {
		mut app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		ui.text_area_set_selection(app.visual_id(), 1, 3)
		ui.refresh()
		C.vmd_test_press_command_key(handle, c'X', 7, true)
		assert app.source != baseline
		range := app.rendered_selection() or { panic('Strikethrough lost the selection') }
		assert app.preview.doc.text[range.start..range.end] == '(乙)'
		assert app.preview.selection_format_range(range, .strike) != none
		assert C.vmd_test_copy_selection(handle, c'(乙)')
		assert C.vmd_test_click_studio_button(handle, c'format:strike')
		assert app.source == baseline
		println('PASS: Native italic ink, strikethrough, toolbar, keyboard, UTF-16 selection and undo/redo.')
		exit(0)
	}
}
