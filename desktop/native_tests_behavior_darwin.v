module main

$if desktop_ui_test ? {
	import os
	import ui
	import macos
	#include "@VMODROOT/desktop/tests/native_behavior.h"
	fn C.vmd_behavior_context(voidptr) bool
	fn C.vmd_behavior_local(voidptr) bool
	fn C.vmd_behavior_commands(voidptr) bool

	fn native_behavior_step(stage int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		if stage == 0 {
			C.vmd_test_document_size(ui.native_window_handle(), 840, 690)
			if app.paged != (os.getenv('VMD_TEST_FORMAT_PAGED') == '1') {
				window.page_action('paper:toggle') or { panic(err) }
			}
		} else if stage == 1 {
			delivery_focus(mut app, 'alpha')
		} else if stage == 2 {
			view := native_text_view(app.visual_id()) or { panic('missing editor') }
			assert C.vmd_behavior_local(voidptr(view))
			println('PASS native deletion and marked replacement')
			assert C.vmd_behavior_commands(voidptr(view))
			println('PASS AppKit movement, extension, line edges, AX role and selected text')
		} else if stage == 3 {
			if dir := os.getenv_opt('VMD_DATA_SHOTS') {
				assert C.vmd_test_snapshot(ui.native_window_handle(), os.join_path(dir, 'word.png').str)
			}
			view := native_text_view(app.visual_id()) or { panic('missing editor') }
			if os.getenv('VMD_TEST_BODY_KEYS') == '1' {
				assert C.vmd_behavior_context(voidptr(view))
				println('PASS native context menu preserves word selection')
				C.vmd_test_press_command(ui.native_window_handle(), c'a', 0)
			} else {
				macos.msg_void1(view, 'selectAll:', macos.Id(unsafe { nil }))
			}
		} else {
			range := app.rendered_selection() or { panic('missing selection') }
			assert range.start == 0 && range.end == app.preview.doc.text.len, '${range} vs ${app.preview.doc.text.len}'
			assert !app.dirty()
			if dir := os.getenv_opt('VMD_DATA_SHOTS') {
				assert C.vmd_test_snapshot(ui.native_window_handle(), os.join_path(dir, 'all.png').str)
			}
			println('PASS select entire document')
			before := app.source
			text := app.preview.doc.text
			start := text.index('beta') or { panic('start') }
			end := (text.index('交付日期') or { panic('end') }) + '交付日期'.len
			app.visual.selection = VisualSelection{ anchor: end, end: start, dragged: true }
			edit := app.plan_passage_edit('替换🙂') or { panic(err) }
			app.read_only = true
			app.apply_passage_edit(edit)
			assert app.source == before && !app.dirty()
			app.read_only = false
			app.apply_passage_edit(edit)
			assert app.preview.doc.text == text[..start] + '替换🙂' + text[end..]
			assert app.dirty()
			app.undo_visual_edit(false) or { panic(err) }
			assert app.source == before && !app.dirty()
			assert app.visual.selection.anchor == end && app.visual.selection.end == start
			app.undo_visual_edit(true) or { panic(err) }
			assert app.source == edit.source && app.dirty()
			app.undo_visual_edit(false) or { panic(err) }
			assert app.source == before
			println('PASS readonly guard, reverse selection, cross-block replacement, undo, redo')
			exit(0)
		}
		after_native_test(fn [stage] () { native_behavior_step(stage + 1) })
	}
}
