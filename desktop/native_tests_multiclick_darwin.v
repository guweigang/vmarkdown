module main

$if desktop_ui_test ? {
	import ui
	import os

	fn C.vmd_test_body_visible(voidptr, &char) bool
	fn C.vmd_test_counted_click(voidptr, f64, f64, u64, int)
	fn multi_click_step(step int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		direct := os.getenv('VMD_TEST_CLICK_CALLBACK') == '1'
		if step == 0 {
			C.vmd_test_document_size(handle, 720, 760)
			paged := os.getenv('VMD_TEST_FORMAT_PAGED') == '1'
			if app.paged != paged { window.page_action('paper:toggle') or { panic(err) } }
		} else {
			if !direct && !C.vmd_test_window_ready(handle) {
				after_native_test(fn [step] () { multi_click_step(step) })
				return
			}
			frame := app.content_frame(ui.bounds())
			lay := app.reader_display_layout(frame)
			text := lay.document.text
			word := if step >= 5 { 'external' } else { 'report' }
			at := text.index(word) or { panic(text) }
			item := lay.items.filter(it.kind == .text && it.rendered_start <= at && it.rendered_end > at)[0] or { panic('item') }
			line := lay.lines[item.line]
			x := frame.x + reader_inset(frame.width) - app.horizontal_offset() + visual_run_x_at(item, at, visual_text_style(item, ui.text_view_colors(desktop_theme()))) + 2
			y := frame.y + line.frame.y + line.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			if step == 6 {
				assert !app.dirty()
				if dir := os.getenv_opt('VMD_DATA_SHOTS') {
					assert C.vmd_test_snapshot(handle, os.join_path(dir, 'after.png').str)
				}
				view := native_text_view(app.visual_id()) or { panic('missing view') }
				assert C.vmd_test_body_visible(voidptr(view), c'php-worker for external')
				assert app.rendered_selection() == none
				before := app.source
				assert C.vmd_test_insert_text(handle, view, c'字')
				assert app.source.replace('字', '') == before && app.source.count('字') == 1
				assert run_desktop_edit_history(false)
				assert app.source == before && !app.dirty()
				println('PASS triple-click then single-click, visible list editor, insert and undo')
				exit(0)
			}
			if step in [3, 4] {
				range := app.rendered_selection() or { panic('selection missing at ${step}') }
				expected := if step == 3 {
					word
				} else {
					'采购 report ' + '核对金额'.repeat(22)
				}
				assert text[range.start..range.end] == expected
				assert !app.dirty()
				if dir := os.getenv_opt('VMD_DATA_SHOTS') {
					assert C.vmd_test_snapshot(handle, os.join_path(dir, 'click-${step}.png').str)
				}
				if step == 4 {
					assert range.end > line.rendered_end
					if direct {
						window.toggle_read_only()
						assert app.read_only
						pos := text.index('采购 report') or { panic(text) }
						target := lay.items.filter(it.kind == .text && it.rendered_start <= pos && it.rendered_end > pos)[0] or { panic('target') }
						target_x := frame.x + reader_inset(frame.width) - app.horizontal_offset() + visual_run_x_at(target, pos, visual_text_style(target, ui.text_view_colors(desktop_theme()))) + 2
						assert native_visual_pointer(c'visual-position', 4, x, y, false, false)
						assert native_visual_pointer(c'visual-position', 1, target_x, y, false, false)
						assert native_visual_pointer(c'visual-position', 2, target_x, y, false, false)
						dragged := app.rendered_selection() or { panic('read-only extension') }
						assert text[dragged.start..dragged.end] == '采购 report'
						assert app.read_only && !app.dirty()
						println('PASS read-only word extension')
					}
					println('PASS multi-click word, wrapped logical line, inline markup and adjacent line protection')
					if direct { exit(0) }
					after_native_test(fn () { multi_click_step(5) })
					return
				}
			}
			if direct {
				phase := [0, 0, 4, 5][step]
				assert native_visual_pointer(c'visual-position', phase, x, y, false, false)
				assert native_visual_pointer(c'visual-position', 2, x, y, false, false)
			} else {
				C.vmd_test_counted_click(handle, x, y, 0, if step == 5 { 1 } else { step })
			}
		}
		after_native_test(fn [step] () { multi_click_step(step + 1) })
	}
}
