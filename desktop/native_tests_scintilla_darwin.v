module main

$if desktop_ui_test ? && studio_sci ? {
	import ui
	import os

	fn C.mdx_selfcheck(int) bool
	fn C.mdx_test_key(int) bool

	fn check_studio_scintilla(step int) {
		mut window := unsafe { desktop }
		id := ui.code_editor_text_id(plugin_studio_editor)
		if step == 1 && !studio_is_key() {
			after_native_test(fn () { check_studio_scintilla(1) })
			return
		}
		if step > 0 {
			assert C.mdx_selfcheck(0), 'Scintilla is not mounted'
		}
		println('Studio step ${step}, key=${studio_is_key()}')
		match step {
			0 {
				if !C.vmd_test_window_ready(ui.native_window_handle()) {
					after_native_test(fn () { check_studio_scintilla(0) })
					return
				}
				on_action('plugin:studio')
			}
			1 {
				assert ui.text(id).len > 50, 'Initial length ${ui.text(id).len}, expected ${window.plugin_studio.saved_text.len}'
				assert ui.text(id) == window.plugin_studio.saved_text
				ui.text_area_set_caret(id, 0)
				ui.insert_text_area_text(id, '// 中文🙂\n')
				assert ui.text_area_caret(id) == 8
			}
			2 {
				assert window.plugin_studio.text == '// 中文🙂\n' + window.plugin_studio.saved_text
				ui.text_area_set_selection(id, 3, 4)
				assert C.mdx_selfcheck(9), 'Focus transfer failed to restore selected Chinese and emoji'
				assert C.mdx_selfcheck(10), 'Explicit replacement range lost surrounding text'
				assert C.mdx_selfcheck(1) && ui.text(id) == window.plugin_studio.text
				ui.text_area_set_selection(id, 3, 2)
				assert C.mdx_selfcheck(6)
				assert ui.text(id) == window.plugin_studio.text && ui.text_area_selection_length(id) == 2
				assert C.mdx_selfcheck(7)
				assert ui.text(id).starts_with('// 报价🙂')
				assert C.mdx_selfcheck(1)
				assert ui.text(id).starts_with('// 中文🙂')
				assert C.mdx_selfcheck(2)
				assert ui.text(id).starts_with('// 报价🙂')
				on_action('plugin-studio:wrap')
				on_action('plugin-studio:wrap')
				on_action('plugin-studio:macro')
			}
			3 {
				assert !ui.text(id).starts_with('// 报价🙂')
				assert window.plugin_studio.is_macro()
				before := ui.text(id)
				C.vmd_test_macro_properties(c'')
				click_studio_button('plugin-studio:properties')
				assert ui.text(id).contains('整理标题')
				after_native_test(fn [before, id] () {
					mut studio := unsafe { desktop }
					assert C.mdx_focused()
					C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
					assert ui.text(id) == before
					studio.cycle_script(true)
					after_native_test(fn () { check_studio_scintilla(4) })
				})
				return
			}
			4 {
				assert ui.text(id).starts_with('// 报价🙂')
				assert C.mdx_selfcheck(1)
				assert C.mdx_selfcheck(1)
				assert ui.text(id) == window.plugin_studio.saved_text
				pos := int(source_utf16_offsets(ui.text(id).all_before('function run(')).last()) + 12
				ui.text_area_set_caret(id, pos)
				assert C.mdx_selfcheck(5)
				assert C.mdx_selfcheck(3)
				assert ui.text(id) == window.plugin_studio.saved_text
			}
			5 {
				assert C.mdx_selfcheck(4)
				on_action('plugin-studio:find')
				assert window.plugin_studio.search.open
				window.apply_plugin_search(ui.code_search_close(window.plugin_studio_editor_config(studio_bounds())))
				assert !window.plugin_studio.search.open
				assert ui.text(id) == window.plugin_studio.saved_text
			}
			6 {
				if window.plugin_language.running || window.plugin_language.pending {
					after_native_test(fn () { check_studio_scintilla(6) })
					return
				}
				assert window.plugin_language.error == '', window.plugin_language.error
				assert ui.text(id) == window.plugin_studio.text
				if dir := os.getenv_opt('VMD_TEST_STUDIO_SNAPSHOTS') {
					assert C.vmd_test_snapshot(C.vmd_studio_window(), os.join_path(dir,'studio.png').str)
				}
				if os.getenv('VMD_TEST_IME') == '1' {
					assert C.mdx_focused() && C.vmd_test_select_pinyin()
					ui.text_area_set_caret(id, 0)
					after_native_test(fn () { studio_pinyin_step(0, 0) })
					return
				}
				if os.getenv('VMD_TEST_COMPLETION') == '1' {
					// Scintilla moves to the end of the new indentation on Tab.
					template := ui.text(id)
					prefix := template.all_before('  const {')
					start := int(source_utf16_offsets(prefix).last())
					ui.text_area_set_caret(id, start)
					C.vmd_test_press_text_key(C.vmd_studio_window(), c'\t', 48, false)
					assert ui.text(id) == prefix + '  ' + template[prefix.len..]
					assert ui.text_area_caret(id) == start + 4
					C.vmd_test_press_text_key(C.vmd_studio_window(), c'\x19', 48, true)
					assert ui.text(id) == template
					assert ui.text_area_caret(id) == start + 2
					check_studio_editor_keys(id)
					on_action(plugin_studio_editor + ':component:search:replace_all')
					assert ui.text(id).starts_with('let text')
					window.apply_plugin_search(ui.code_search_close(window.plugin_studio_editor_config(studio_bounds())))
					ui.focus(id)
					ui.set_text(id, window.plugin_studio.saved_text.replace_once('  const {', '  context.ast.queries.l;\n  const {'))
					pos := int(source_utf16_offsets(ui.text(id).all_before('queries.l;') + 'queries.l').last())
					ui.text_area_set_caret(id, pos)
					on_action(id)
					C.vmd_test_press_text_key(C.vmd_studio_window(), c'i', 34, false)
					after_native_test(fn () { check_studio_scintilla(7) })
					return
				}
				println('PASS Studio Scintilla')
				exit(0)
			}
			7 {
				if window.plugin_language.running || window.plugin_language.pending || window.plugin_language.timer {
					after_native_test(fn () { check_studio_scintilla(7) })
					return
				}
				assert window.plugin_language.completions.any(it.name == 'links')
				capture_studio_snapshot('completion')
				C.vmd_test_press_text_key(C.vmd_studio_window(), c'\t', 48, false)
				assert ui.text(id).contains('context.ast.queries.links;')
				C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
				assert ui.text(id).contains('context.ast.queries.li;')
				println('PASS Studio typing, search, replace, TS completion and undo')
				exit(0)
			}
			else {}
		}
		after_native_test(fn [step] () { check_studio_scintilla(step+1) })
	}

	fn studio_pinyin_step(step int, wait int) {
		mut window := unsafe { desktop }
		id := ui.code_editor_text_id(plugin_studio_editor)
		if !C.mdx_focused() || !C.vmd_test_pinyin_is_selected() {
			if step == 0 && wait < 15 {
				after_native_test(fn [wait] () { studio_pinyin_step(0, wait+1) })
				return
			}
			C.vmd_test_restore_input_source()
			panic('IME step ${step}: focus=${C.mdx_focused()} source ready before timeout=false')
		}
		base := window.plugin_studio.saved_text
		keys := [45, 34, 4, 0, 31, 53, 45, 34, 4, 0, 31, 49]
		idx := step % 16
		println('IME step ${step} marked=${visual_has_marked_text()}')
		if idx == 5 || idx == 11 { assert visual_has_marked_text() }
		if idx in [0,6,13,15] {
			assert !visual_has_marked_text()
			assert ui.text(id) == base
			assert window.plugin_studio.text == base
		}
		if step == 21 {
			assert ui.text(id) == base
			assert C.mdx_selfcheck(8)
		} else if idx == 12 || idx == 14 {
			assert ui.text(id) == '你好' + base
			assert window.plugin_studio.text == ui.text(id)
			C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
		} else if idx == 13 {
			C.vmd_test_press_command_key(C.vmd_studio_window(), c'z', 6, true)
		} else if idx == 15 {
			window.cycle_script(true)
			assert window.plugin_studio.is_macro()
			window.cycle_script(true)
			assert ui.text(id) == base && ui.text_area_caret(id) == 0
			if step >= 47 {
				C.vmd_test_restore_input_source()
				println('PASS Apple Pinyin Esc undo redo and tab return x3')
				exit(0)
			}
		} else {
			assert C.mdx_test_key(keys[idx])
		}
		after_native_test(fn [step] () { studio_pinyin_step(step+1, 0) })
	}
}
