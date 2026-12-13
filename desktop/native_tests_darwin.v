module main

$if desktop_ui_test ? {
	import macos
	import os
	import ui

	#flag -framework ApplicationServices

	#include "@VMODROOT/desktop/tests/welcome_open.m"
	#include "@VMODROOT/desktop/tests/language_switch.m"
	#include "@VMODROOT/desktop/tests/edit_save.m"

	fn C.vmd_test_open_welcome(voidptr, &char, &char) bool
	fn C.vmd_test_has_document_tab(voidptr, &char, &char) bool
	fn C.vmd_test_select_language(bool) bool
	fn C.vmd_test_mode_labels(voidptr, bool) bool
	fn C.vmd_test_click_mode(voidptr, &char) bool
	fn C.vmd_test_press_command(voidptr, &char, u16)
	fn C.vmd_test_insert_text(voidptr, macos.Id, &char) bool
	fn C.vmd_test_after(f64, fn ())

	struct NativeTestTimer {
	mut:
		callback fn () = unsafe { nil }
	}

	const native_test_timer = &NativeTestTimer{}

	fn after_native_test(callback fn ()) {
		mut timer := unsafe { native_test_timer }
		timer.callback = callback
		C.vmd_test_after(0.1, run_native_test_callback)
	}

	fn run_native_test_callback() {
		timer := unsafe { native_test_timer }
		timer.callback()
	}

	fn run_macos_ui_test() {
		if os.getenv('VMD_TEST_CASE') == 'language' {
			after_native_test(fn () {
				assert C.vmd_test_select_language(false), 'Could not set the initial language to Simplified Chinese.'
				after_native_test(fn () {
					switch_test_language(true)
				})
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-save' {
			after_native_test(check_native_edit_save)
			return
		}
		run_welcome_open_test()
	}

	fn run_welcome_open_test() {
		after_native_test(fn () {
			path := os.real_path(os.getenv('VMD_TEST_MARKDOWN'))
			assert os.is_file(path)
			window := unsafe { desktop }
			assert window.documents.len == 0
			assert C.vmd_test_open_welcome(ui.native_window_handle(), &char(os.dir(path).str),
				&char(os.file_name(path).str))
			after_native_test(fn [path] () {
				opened := unsafe { desktop }
				assert opened.documents.len == 1
				app := opened.current()
				assert app.path == path
				assert app.title() == os.file_name(path)
				assert app.preview.doc.text.contains('The native file picker opened this Markdown document.')
				tab := ui.tab_bar_tab_action(tabs_id, app.id)
				assert C.vmd_test_has_document_tab(ui.native_window_handle(), &char(tab.str),
					&char(app.title().str))
				println('PASS: Welcome Open selected the Markdown file and activated its tab.')
				exit(0)
			})
		})
	}

	fn switch_test_language(english bool) {
		assert C.vmd_test_select_language(english), 'Could not select the language from the macOS menu.'
		// Give AppKit a turn to apply the new footer after the menu action.
		after_native_test(fn [english] () {
			check_native_language_switch(english)
			if english {
				switch_test_language(false)
			} else {
				exit(0)
			}
		})
	}

	fn check_native_language_switch(english bool) {
		handle := ui.native_window_handle()
		assert C.vmd_test_mode_labels(handle, english), 'The footer and View menu must show the same localized mode names.'
		// Start somewhere other than Read so the shortcut has to switch modes.
		mode := if english { 'source' } else { 'edit' }
		assert C.vmd_test_click_mode(handle, &char(mode.str))
		window := unsafe { desktop }
		assert window.current().mode == if english { DesktopMode.source } else { DesktopMode.edit }
		C.vmd_test_press_command(handle, c'2', 19)
		assert window.current().mode == .preview, 'Command-2 must enter Read mode.'
		language := if english { 'English' } else { 'Simplified Chinese' }
		println('PASS: ${language} footer, View menu and Command-2.')
	}
	fn check_native_edit_save() {
		handle := ui.native_window_handle()
		mut window := unsafe { desktop }
		mut app := window.current()
		path := app.path
		original := os.read_file(path) or { panic(err) }
		assert app.mode == .preview
		assert app.preview.doc.text.contains('Footnote detail')
		assert app.preview.doc.text.contains('Table cell')
		println('Native edit regression: opening rendered Edit.')

		// Enter rendered Edit at the end of a paragraph that contains Chinese
		// and a non-BMP rune. This also exercises the source caret conversion.
		text := '中文写作🙂'
		start := original.index(text) or { panic('missing mixed-document fixture text') }
		caret := start + text.len
		app.set_source_caret(caret)
		assert C.vmd_test_click_mode(handle, c'edit')
		assert app.mode == .edit
		assert app.visual_text() == text
		assert app.source_caret() == caret
		after_native_test(fn [path, original, caret] () {
			check_native_rendered_edit(path, original, caret, 50)
		})
	}

	fn check_native_rendered_edit(path string, original string, caret int, retries int) {
		handle := ui.native_window_handle()
		window := unsafe { desktop }
		app := window.current()
		editor := native_text_view(app.visual_id())
		selection := desktop_text_selection(app.visual_id(), app.visual_text())
		if editor == none || selection.caret != app.visual_text().runes().len {
			assert retries > 0, 'Rendered editor did not restore the caret. Window: ${ui.bounds()}; editor mounted: ${editor != none}; caret: ${selection.caret}'
			after_native_test(fn [path, original, caret, retries] () {
				check_native_rendered_edit(path, original, caret, retries - 1)
			})
			return
		}
		assert C.vmd_test_insert_text(handle, editor or { panic('missing rendered editor') }, c'已修改')
		after := original[..caret] + '已修改' + original[caret..]
		assert app.source == after
		assert app.dirty()
		assert os.read_file(path) or { panic(err) } == original
		println('Native edit regression: checking Source and undo.')

		assert C.vmd_test_click_mode(handle, c'source')
		after_native_test(fn [path, original, after, caret] () {
			check_native_source_save(path, original, after, caret, 50)
		})
	}

	fn check_native_source_save(path string, original string, after string, caret int, retries int) {
		handle := ui.native_window_handle()
		window := unsafe { desktop }
		app := window.current()
		assert app.mode == .source
		assert app.source_caret() == caret + '已修改'.len
		editor := native_text_view(app.editor_text_id())
		selection := desktop_text_selection(app.editor_text_id(), app.source)
		if editor == none || selection.caret != app.editor_selection.caret {
			assert retries > 0, 'Source editor did not restore the caret. Window: ${ui.bounds()}; editor mounted: ${editor != none}; caret: ${selection.caret}'
			after_native_test(fn [path, original, after, caret, retries] () {
				check_native_source_save(path, original, after, caret, retries - 1)
			})
			return
		}
		assert C.vmd_test_insert_text(handle, editor or { panic('missing source editor') }, c'A')
		assert app.source == original[..caret] + '已修改A' + original[caret..]
		// AppKit closes its event's undo group before a separate keyboard event.
		after_native_test(fn [path, after] () {
			check_native_undo_and_save(path, after)
		})
	}

	fn check_native_undo_and_save(path string, after string) {
		handle := ui.native_window_handle()
		mut window := unsafe { desktop }
		app := window.current()
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == after
		C.vmd_test_press_command(handle, c'2', 19)
		assert app.mode == .preview
		assert app.preview.doc.text.contains('中文写作🙂已修改')
		C.vmd_test_press_command(handle, c's', 1)
		assert !app.dirty()
		assert os.read_file(path) or { panic(err) } == after

		C.vmd_test_press_command(handle, c'w', 13)
		assert window.documents.len == 0
		window.open_tab(path) or { panic(err) }
		window.restore_active()
		reopened := window.current()
		assert reopened.source == after
		assert reopened.preview.doc.text.contains('中文写作🙂已修改')
		assert !reopened.dirty()
		println('PASS: Native rendered Edit, Source caret, undo, Read, save and reopen.')
		exit(0)
	}
}
