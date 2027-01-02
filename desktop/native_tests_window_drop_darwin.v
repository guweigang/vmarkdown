module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_drop_test_setup(voidptr, bool)
	fn C.vmd_drop_test_point(voidptr, f64, f64, &char)
	fn check_window_drop(stage int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		h := ui.native_window_handle()
		dir := os.getenv('VMD_DATA_SHOTS')
		src := os.getenv('VMD_DROP_KIND') == 'src'
		if stage == 0 {
			if !C.vmd_test_window_ready(h) {
				after_native_test(fn () { check_window_drop(0) })
				return
			}
			C.vmd_drop_test_setup(h, src)
		} else if stage == 1 && src {
			frame := app.content_frame(ui.bounds())
			lay := app.reader_display_layout(frame)
			a := lay.document.text.index('采购 B2') or { panic('start') }
			drag_rendered_range(app, frame, lay, a, a + '采购 B2 数量'.len, false)
		} else if stage == 2 {
			frame := app.content_frame(ui.bounds())
			lay := app.reader_display_layout(frame)
			at := if src {
				(lay.document.text.index('B2') or { panic('B2') }) + 1
			} else {
				lay.document.text.index('等待复核') or { panic('target') }
			}
			x, y := drop_test_point(app, frame, lay, at)
			if src {
				assert app.rendered_selection() != none
			}
			C.vmd_drop_test_point(h, x, y, os.join_path(dir, 'point').str)
		} else if stage > 2 {
			path := os.join_path(dir, 'step')
			if os.is_file(path) {
				cmd := os.read_file(path) or { panic(err) }
				os.rm(path) or { panic(err) }
				match cmd {
					'quit' { exit(0) }
					'undo' { C.vmd_test_press_command(h, c'z', 6) }
					'redo' { C.vmd_test_press_command_key(h, c'Z', 6, true) }
					'lock' {
						assert C.vmd_test_click_visible_tab_action(h, c'read-only')
					}
					else {
						assert cmd in ['before', 'after', 'again', 'cancel', 'undone', 'redone',
							'locked', 'incoming']
						assert C.vmd_test_snapshot(h, os.join_path(dir, cmd + '.png').str)
						os.write_file(os.join_path(dir, cmd + '.txt'), '${app.visual.history.undo.len} ${app.dirty()}\n' + app.source) or { panic(err) }
					}
				}
			}
		}
		after_native_test(fn [stage] () { check_window_drop(stage + 1) })
	}
}
