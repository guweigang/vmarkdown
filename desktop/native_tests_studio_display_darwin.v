module main

$if desktop_ui_test ? {
	import ui

	fn C.vmd_test_code_layout(bool, bool) bool
	fn C.vmd_test_code_hover(bool) bool
	fn C.vmd_test_code_hover_interrupted() bool
	fn C.vmd_test_code_brackets(int, bool) bool

	fn check_studio_display() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_studio_display)
			return
		}
		on_action('plugin:studio')
		after_native_test(check_studio_fold)
	}

	fn check_studio_fold() {
		mut window := unsafe { desktop }
		if !C.vmd_test_window_ready(C.vmd_studio_window()) || window.plugin_language.running || window.plugin_language.pending {
			after_native_test(check_studio_fold)
			return
		}
		id := ui.code_editor_text_id(plugin_studio_editor)
		source := ui.text(id)
		assert source.contains('MarkDocX.AstContext')
		assert window.plugin_language.error == '', window.plugin_language.error
		assert C.vmd_test_code_layout(true, false)
		ui.text_area_set_caret(id, 0)
		ui.insert_text_area_text(id, '// 中文🙂\n')
		click_studio_button('plugin-studio:wrap')
		assert C.vmd_test_code_layout(false, false)
		click_studio_button('plugin-studio:wrap')
		assert ui.text_area_caret(id) == 8, ui.text_area_caret(id).str()
		C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
		assert ui.text(id) == source
		ui.refresh()
		click_studio_button('plugin-studio-editor:component:fold:4')
		assert window.plugin_studio.folds.len == 1
		assert ui.text(id) == source
		capture_studio_snapshot('fold')
		assert C.vmd_test_code_layout(true, true)
		tab := window.plugin_studio.number
		click_studio_button('plugin-studio:new')
		assert window.plugin_studio.folds.len == 0
		assert C.vmd_test_code_layout(true, false)
		click_studio_button('plugin-studio:pane:scripts')
		click_studio_button('plugin-studio:tab:' + tab.str())
		assert C.vmd_test_code_layout(true, true)
		click_studio_button('plugin-studio-editor:component:fold:4')
		assert window.plugin_studio.folds.len == 0
		assert C.vmd_test_code_layout(true, false)
		click_studio_button('plugin-studio-editor:component:line:2')
		assert desktop_text_selection(id, source).anchor == ui.code_offset(source, 2, 0)
		assert C.vmd_test_code_brackets(0, true)
		after_native_test(fn () { check_studio_pair(0) })
	}

	fn check_studio_pair(step int) {
		wait_studio_pair(step, 10)
	}

	fn wait_studio_pair(step int, retries int) {
		// A selection notification schedules the temporary layout attributes.
		// Observe the same selection without moving the caret again.
		if !C.vmd_test_code_brackets(step, false) && retries > 0 {
			after_native_test(fn [step, retries] () { wait_studio_pair(step, retries - 1) })
			return
		}
		assert C.vmd_test_code_brackets(step, false), 'bracket step ' + step.str()
		if step in [2,6,10] { capture_studio_snapshot('pair-' + step.str()) }
		if step < 12 {
			assert C.vmd_test_code_brackets(step+1, true)
			after_native_test(fn [step] () { check_studio_pair(step+1) })
			return
		}
		println('PASS: both sides of (), {}, [] and clearing the pair on selection.')
		println('PASS: Studio wrap, gutter, fold, line selection and native undo.')
		after_native_test(check_studio_hover)
	}

	fn check_studio_hover() {
		window := unsafe { desktop }
		if !C.vmd_test_window_ready(C.vmd_studio_window()) || window.plugin_language.running || window.plugin_language.pending {
			after_native_test(check_studio_hover)
			return
		}
		capture_studio_snapshot('wrap')
		// Reproduce moving onto a symbol during the automatic signature debounce.
		C.vmd_code_navigation(1, ui.text_area_caret(ui.code_editor_text_id(plugin_studio_editor)))
		assert C.vmd_test_code_hover(false)
		C.vmd_test_after(1.2, finish_studio_hover)
	}

	fn finish_studio_hover() {
		window := unsafe { desktop }
		// A real pointer move or loss of key window cancels hover by design.
		// Require a full stationary interval, bounded by the native test timeout.
		if C.vmd_test_code_hover_interrupted() {
			after_native_test(check_studio_hover)
			return
		}
		if window.plugin_language.running {
			after_native_test(finish_studio_hover)
			return
		}
		assert C.vmd_test_code_hover(true)
		println('PASS: Local TypeScript hover over context.')
		on_action('plugin-studio:close')
		exit(0)
	}
}
