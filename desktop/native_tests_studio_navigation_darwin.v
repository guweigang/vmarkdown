module main

$if desktop_ui_test ? {
	import ui

	fn C.vmd_test_studio_symbol(&char, int, bool) bool
	fn C.vmd_test_studio_hint(&char, &char) bool

	fn test_navigation_step(step int) {
		mut window := unsafe { desktop }
		handle := if step == 0 { ui.native_window_handle() } else { C.vmd_studio_window() }
		if !C.vmd_test_window_ready(handle) || window.plugin_language.pending || window.plugin_language.running {
			after_native_test(fn [step] () { test_navigation_step(step) })
			return
		}
		id := ui.code_editor_text_id(plugin_studio_editor)
		assert window.plugin_language.error == '', window.plugin_language.error
		match step {
			0 {
				on_action('plugin:studio')
				on_action('plugin-studio:macro')
			}
			1 {
				assert C.vmd_test_studio_symbol(c'doc.find(', 9, false)
			}
			2 {
				assert C.vmd_test_studio_hint(c'find(', c'needle')
				C.vmd_test_press_text_key(handle, c'\x1b', 53, false)
				assert window.plugin_studio.open && C.vmd_test_studio_hint(c'', c'')
				// Let AppKit finish ordering out the signature panel before the next click.
				after_native_test(fn () { test_navigation_step(3) })
				return
			}
			3 {
				assert C.vmd_test_studio_symbol(c'doc.find(', 5, true)
			}
			4 {
				assert C.vmd_test_studio_hint(c'markdocx.d.ts:', c'')
				assert window.plugin_studio.returns.len == 0
				assert C.vmd_test_studio_symbol(c'doc.find(', 1, true)
			}
			5 {
				assert window.plugin_studio.returns.len == 1
				assert ui.text_area_selection_length(id) == 3
				assert ui.text_area_caret(id) == window.plugin_studio.text.all_before('doc = ctx.document').runes().len
				on_action('plugin-studio:back')
				assert ui.text_area_caret(id) == window.plugin_studio.text.all_before('doc.find(').runes().len + 9
				assert ui.text(id) == window.plugin_studio.saved_text
				println('PASS: Macro signature, Esc, SDK declaration, Command-click local definition and back.')
				on_action('plugin-studio:formula')
			}
			6 {
				source := window.plugin_studio.text.replace('Math.round(amount * rate * 100) / 100', 'discount(amount, Math.round(rate * 100)) / 100') +
					'\n// 采购🙂\nfunction discount(value: number, percent: number) {\n  return value * percent;\n}\n'
				ui.set_text(id, source)
				on_action(id)
				assert C.vmd_test_studio_symbol(c'discount(amount, ', 17, false)
			}
			7 {
				assert C.vmd_test_studio_hint(c'discount(', c'percent')
				assert C.vmd_test_studio_symbol(c'Math.round(', 11, false)
			}
			8 {
				assert C.vmd_test_studio_hint(c'round(', c'x:')
				C.vmd_test_hover_document_point(ui.native_window_handle(), 10, 10)
				assert C.vmd_test_studio_hint(c'round(', c'x:')
				assert C.vmd_test_studio_symbol(c'discount(amount', 2, true)
			}
			9 {
				assert window.plugin_studio.returns.len == 1
				assert ui.text_area_selection_length(id) == 8
				assert ui.text_area_caret(id) == ui.text(id).all_before('discount(value').runes().len + 1
				on_action('plugin-studio:back')
				assert ui.text_area_caret(id) == ui.text(id).all_before('Math.round(').runes().len + 11
				on_action('plugin-studio:run')
			}
			10 {
				if window.script_busy {
					after_native_test(fn () { test_navigation_step(10) })
					return
				}
				trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
				assert trial.outcome.message == '96'
				println('PASS: Formula argument highlight, nested call, Unicode definition, back and trial 96.')
				on_action('plugin-studio:close')
				exit(0)
			}
			else { panic('Unexpected navigation test step') }
		}
		mut timer := unsafe { native_test_timer }
		timer.callback = fn [step] () { test_navigation_step(step + 1) }
		C.vmd_test_after(0.65, run_native_test_callback)
	}
}
