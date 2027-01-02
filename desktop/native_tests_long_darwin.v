module main

$if desktop_ui_test ? {
	import os
	import ui
	import time

	fn check_long_edit() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_long_edit)
			return
		}
		run_long_edit_commands()
	}

	fn run_long_edit_commands() {
		mut window := unsafe { desktop }
		mut app := window.current()
		app.switch_mode(.edit)
		// Measure typing on one visual row with the inspector open. A user's
		// saved window and sidebar widths can otherwise force a line wrap here.
		window.directory.shown = false
		C.vmd_test_document_size(ui.native_window_handle(), 1170, 810)
		app.select_sidebar_tab(.properties)
		delivery_focus(mut app, '终稿核对')
		after_native_test(fn () { measure_long_edit(false) })
	}

	fn measure_long_edit(paged bool) {
		mut window := unsafe { desktop }
		mut app := window.current()
		assert app.paged == paged && app.ruler_visible() == paged
		assert app.visual_text() == '终稿核对'
		ui.text_area_set_caret(app.visual_id(), 0)
		mut samples := []i64{}
		builds := (unsafe { native_test_timer }).builds
		for i in 0 .. 24 {
			editor := native_text_view(app.visual_id()) or { panic('No native editor') }
			watch := time.new_stopwatch()
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c'字')
			samples << watch.elapsed().microseconds()
			assert app.visual_text() == '字'.repeat(i + 1) + '终稿核对'
			assert app.source_caret() == app.source.index('终稿核对') or { panic('missing text') }
		}
		samples.sort()
		n := (unsafe { native_test_timer }).builds - builds
		println('Typing paged=${paged} bytes=${app.source.len} n=${samples.len} median_us=${samples[12]} p95_us=${samples[22]} builds=${n}')
		assert n <= 2, 'Stable text input repeatedly rebuilt the window'
		after_native_test(fn [paged] () {
			mut window := unsafe { desktop }
			mut app := window.current()
			assert ui.focused_text_area_id() == app.visual_id()
			assert ui.text(app.visual_id()) == app.visual_text()
			assert desktop_edit_history_state(false) == 1, 'Missing document undo: pending=${app.visual.pending_lines}, undo=${app.visual.history.undo.len}'
			assert run_desktop_edit_history(false)
			assert app.visual_text() == '字'.repeat(23) + '终稿核对', 'Undo did not restore the last character: ${app.status_text()}'
			assert run_desktop_edit_history(true)
			assert app.visual_text() == '字'.repeat(24) + '终稿核对'
			assert os.read_file(app.path) or { panic(err) } == app.original.text
			if paged {
				println('PASS: Long document native typing, caret, undo/redo and disk isolation in both views.')
				exit(0)
			}
			app.open_document(app.path) or { panic(err) }
			window.restore_active()
			window.page_action('paper:ruler') or { panic(err) }
			delivery_focus(mut app, '终稿核对')
			after_native_test(fn () { measure_long_edit(true) })
		})
	}
}
