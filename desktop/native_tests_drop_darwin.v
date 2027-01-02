module main

$if desktop_ui_test ? {
	import os
	import ui

	fn drop_test_point(app &Desktop, frame ui.Rect, lay ui.TextViewLayout, at int) (f64, f64) {
		item := lay.items.filter(it.kind == .text && it.rendered_start <= at && it.rendered_end > at)[0] or { panic('drop run') }
		x := frame.x + reader_inset(frame.width) - app.horizontal_offset() + visual_run_x_at(item, at, visual_text_style(item, ui.text_view_colors(desktop_theme()))) + 0.5
		y := frame.y + item.frame.y + item.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		return x, y
	}

	fn check_text_drop(stage int, ticks int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		kind := os.getenv('VMD_DROP_KIND')
		paged := os.getenv('VMD_TEST_FORMAT_PAGED') == '1'
		if stage == 0 {
			if !C.vmd_test_window_ready(handle) {
				after_native_test(fn () { check_text_drop(0, 0) })
				return
			}
			C.vmd_test_document_size(handle, 960, 740)
			if app.paged != paged { window.page_action('paper:toggle') or { panic(err) } }
		} else {
			frame := app.content_frame(ui.bounds())
			lay := app.reader_display_layout(frame)
			text := lay.document.text
			before := app.original.text
			option := kind.contains('copy')
			token := if kind.starts_with('span') {
				'采购 `B2` 数量，保留原价。\n\n供应商确认'
			} else if kind.starts_with('code') {
				'`B2`'
			} else {
				'采购 `B2` 数量'
			}
			expected := (if option { before } else { before.replace(token, '') }).replace('等待复核', token + '等待复核')
			original := build_preview(before) or { panic(err) }
			start := original.doc.text.index(if kind.starts_with('code') {
				'B2'
			} else {
				'采购 B2'
			}) or { panic(text) }
			end := start + token.replace('`', '').replace('\n\n', '\n').len
			if stage <= 3 {
				x, y := drop_test_point(app, frame, lay, (text.index('B2') or { panic(text) }) + 1)
				dx, dy := drop_test_point(app, frame, lay, text.index('等待复核') or { panic(text) })
				if stage == 1 {
					drag_rendered_range(app, frame, lay, start, end, false)
				} else if stage == 2 {
					r := app.rendered_selection() or { panic('missing selection') }
					assert r.start == start && r.end == end, '${r} vs ${start}..${end} ${text}'
					C.vmd_test_block_drag_event(handle, 0, x, y, option)
					C.vmd_test_block_drag_event(handle, 1, dx, if dy > frame.y + frame.height - 35 {
						frame.y + frame.height - 4
					} else {
						dy
					}, option)
				} else {
					assert app.source == before
					if dy > frame.y + frame.height - 35 {
						assert ticks < 50, 'not scrolling ${dy}'
						after_native_test(fn [ticks] () { check_text_drop(3, ticks + 1) })
						return
					}
					C.vmd_test_block_drag_event(handle, 1, dx, dy, option)
					assert window.text_drop != none, 'no active drag'
					drop := window.text_drop or { panic('drag lost') }
					assert drop.target == text.index('等待复核') or { panic(text) }, 'bad target ${drop.target}'
					assert app.plan_text_drop(drop.range, drop.target, option) != none, 'bad plan ${drop.range} ${text}'
					if dir := os.getenv_opt('VMD_DATA_SHOTS') {
						assert C.vmd_test_snapshot(handle, os.join_path(dir, 'drag.png').str)
					}
					if kind.ends_with('cancel') {
						C.vmd_test_press_text_key(handle, c'\x1b', 53, false)
						assert window.text_drop == none, "escape did not reach drag"
					}
					C.vmd_test_block_drag_event(handle, 2, dx, dy, option)
				}
			} else if stage == 4 {
				if dir := os.getenv_opt('VMD_DATA_SHOTS') {
					assert C.vmd_test_snapshot(handle, os.join_path(dir, 'after.png').str)
				}
				if kind.ends_with('cancel') {
					assert app.source == before && !app.dirty() && app.visual.history.undo.len == 0
					assert ui.scroll_offset(ui.text_view_scroll_id(preview_id)) < 1
					restored := app.rendered_selection() or { panic('selection lost') }
					assert restored.start == start && restored.end == end, '${restored} expected ${start}..${end}'
					println('PASS cancel')
					exit(0)
				}
				assert app.source == expected, app.source
				assert app.visual.history.undo.len == 1
				C.vmd_test_press_command(handle, c'z', 6)
			} else if stage == 5 {
				assert app.source == before && !app.dirty()
				restored := app.rendered_selection() or { panic('selection lost') }
				assert restored.start == start && restored.end == end, '${restored} expected ${start}..${end}'
				C.vmd_test_press_command_key(handle, c'Z', 6, true)
			} else {
				assert app.source == expected && app.dirty()
				assert os.read_file(app.path) or { panic(err) } == before
				println('PASS ${kind} paged=${paged} undo redo')
				exit(0)
			}
		}
		after_native_test(fn [stage] () { check_text_drop(stage + 1, 0) })
	}
}
