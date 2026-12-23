module main

$if desktop_ui_test ? {
	import ui

	fn check_long_drag_edit(test LongDragTest, rendered_start int, rendered_end int) {
		app := (unsafe { desktop }).current()
		original := app.source
		rendered := app.preview.doc.text
		before := if test.stage < 4 { '核验记录 011' } else { '核验记录 143' }
		after := if test.stage < 4 { '核验记录 012' } else { '核验记录 156' }
		reverse := test.stage % 2 == 1
		start_text := before + if reverse { '。采购组已' } else { '。采购' }
		end_text := after + if reverse { '。采购' } else { '。采购组已' }
		start := (original.index(start_text) or { panic(start_text) }) + start_text.len
		end := (original.index(end_text) or { panic(end_text) }) + end_text.len
		handle := ui.native_window_handle()
		action := ['cut', 'delete', 'paste', 'forward delete', 'cut', 'paste'][test.stage]
		replacement := if action == 'paste' { '替换🙂已核对' } else { '' }
		markdown := if test.stage == 5 { '<strong>替换🙂</strong>已核对' } else { replacement }
		expected := original[..start] + markdown + original[end..]
		expected_display := rendered[..rendered_start] + replacement + rendered[rendered_end..]
		caret := start + markdown.len
		match action {
			'cut' {
				assert C.vmd_test_cut_selection(handle, rendered[rendered_start..rendered_end].str, test.stage == 4), 'Cut must put the complete selection on the clipboard'
			}
			'paste' {
				assert C.vmd_test_paste_selection(handle, replacement.str, test.stage == 5)
			}
			'forward delete' {
				C.vmd_test_press_text_key(handle, c'\xef\x9c\xa8', 117, false)
			}
			else {
				C.vmd_test_press_text_key(handle, c'\x7f', 51, false)
			}
		}
		after_native_test(fn [test, action, original, expected, expected_display, caret, rendered_start, rendered_end, start, end] () {
			app := (unsafe { desktop }).current()
			assert_long_edit_result(app, expected, expected_display, caret, action)
			C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
			after_native_test(fn [test, action, original, expected, expected_display, caret, rendered_start, rendered_end, start, end] () {
				app := (unsafe { desktop }).current()
				assert app.source == original, '${action}: undo did not restore the source'
				assert_rendered_drag(app, rendered_start, rendered_end, action + ' undo')
				assert app.visual.selection.anchor == test.anchor && app.visual.selection.end == test.end
				assert app.source_caret() == if test.anchor > test.end { start } else { end }
				C.vmd_test_press_command_key(ui.native_window_handle(), c'Z', 6, true)
				after_native_test(fn [test, action, original, expected, expected_display, caret] () {
					app := (unsafe { desktop }).current()
					assert_long_edit_result(app, expected, expected_display, caret, action + ' redo')
					C.vmd_test_press_command_key(ui.native_window_handle(), c'z', 6, false)
					after_native_test(fn [test, action, original] () {
						mut window := unsafe { desktop }
						assert window.current().source == original
						println('PASS: ${action}, stage ${test.stage}: exact source, caret, selection on undo and redo.')
						if test.stage == 5 { exit(0) }
						if test.stage in [1, 3] { window.page_action('paper:toggle') or { panic(err) } }
						prepare_long_drag(test.stage + 1)
					})
				})
			})
		})
	}

	fn assert_long_edit_result(app &Desktop, expected string, expected_display string, caret int, label string) {
		assert app.source == expected, '${label}: unexpected Markdown source'
		assert app.preview.doc.text == expected_display, '${label}: unexpected rendered text'
		assert app.source_caret() == caret && app.editor_selection.collapsed(), '${label}: wrong caret'
		assert app.rendered_selection() == none, '${label}: old selection is still active'
		assert ui.focused_text_area_id() == app.visual_id(), '${label}: editor did not regain focus'
		block := app.preview.visual_blocks[app.visual.active] or { panic('missing caret block') }
		rendered := block.rendered_position(caret)
		position := app.preview.doc.text[block.range.start..rendered].len_utf8()
		selection := desktop_text_selection(app.visual_id(), app.visual_text())
		assert selection.anchor == position && selection.caret == position, '${label}: wrong native insertion point'
	}
}
