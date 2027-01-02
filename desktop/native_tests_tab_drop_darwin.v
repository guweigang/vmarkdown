module main

$if desktop_ui_test ? {
	import ui
	import os

	fn check_tab_drop(stage int, ticks int) {
		mut window := unsafe { desktop }
		h := ui.native_window_handle()
		dir := os.getenv('VMD_DATA_SHOTS')
		kind := os.getenv('VMD_DROP_KIND')
		if stage == 0 {
			if !C.vmd_test_window_ready(h) {
				after_native_test(fn () { check_tab_drop(0, 0) })
				return
			}
			C.vmd_test_document_size(h, 990, 740)
			i := window.active
			window.current().capture_view()
			window.open_tab(os.join_path(os.dir(window.current().path), '归档记录.md')) or { panic(err) }
			window.restore_active()
			if kind == 'locked' {
				assert C.vmd_test_click_visible_tab_action(h, c'read-only')
			}
			window.activate_tab(i)
			if kind == 'readonly' {
				assert C.vmd_test_click_visible_tab_action(h, c'read-only')
			}
		} else {
			src := window.documents[window.documents.len - 2]
			dst := window.documents.last()
			mut app := window.current()
			frame := app.content_frame(ui.bounds())
			lay := app.reader_display_layout(frame)
			text := lay.document.text
			option := kind.contains('copy')
			copying := option || kind == 'readonly'
			token := if kind == 'whole' {
				'本月核对采购 `B2` 数量，保留原价。'
			} else if kind == 'single' {
				'`B2`'
			} else {
				'采购 `B2` 数量，保留原价。\n\n供应商确认'
			}
			before := src.original.text
			other := dst.original.text
			after := if copying { before } else { before.replace(token, '') }
			inserted := other.replace('等待复核', token + '等待复核')
			cancel := kind in ['cancel', 'copycancel', 'locked', 'quick', 'earlycancel']
			if stage <= 2 {
				assert app.id == src.id
				plain := token.replace('`', '').replace('\n\n', '\n')
				start := text.index(plain) or { panic(text) }
				end := start + plain.len
				if stage == 1 {
					drag_rendered_range(app, frame, lay, start, end, false)
				} else {
					r := app.rendered_selection() or { panic('missing selection') }
					assert r.start == start && r.end == end
					x, y := drop_test_point(app, frame, lay, (text.index('B2') or { panic(text) }) + 1)
					cfg := window.tab_config(ui.bounds().width, desktop_theme())
					layout := ui.tab_bar_layout(cfg) or { panic(err) }
					tab := layout.tabs.last()
					tx := cfg.frame.x + layout.strip.x + tab.x + tab.width / 2 - cfg.offset
					ty := cfg.frame.y + cfg.frame.height / 2
					C.vmd_test_block_drag_event(h, 0, x, y, option && kind != 'latecopy')
					C.vmd_test_block_drag_event(h, 1, tx, ty, option && kind != 'latecopy')
					assert window.text_drop != none
					assert window.active != window.documents.len - 1
					if kind == 'earlycancel' {
						C.vmd_test_press_text_key(h, c'\x1b', 53, false)
						C.vmd_test_block_drag_event(h, 2, tx, ty, false)
					}
					if kind == 'quick' {
						C.vmd_test_block_drag_event(h, 1, x, y, false)
						C.vmd_test_block_drag_event(h, 2, x, y, false)
					}
				}
			} else if stage == 3 {
				assert src.source == before && dst.source == other
				if ticks < 6 {
					after_native_test(fn [ticks] () { check_tab_drop(3, ticks + 1) })
					return
				}
				if kind !in ['quick', 'earlycancel'] {
					assert app.id == dst.id, 'hover failed ${window.active}'
					dx, dy := drop_test_point(app, frame, lay, text.index('等待复核') or { panic(text) })
					C.vmd_test_block_drag_event(h, 1, dx, dy, option)
					if dir != '' {
						assert C.vmd_test_snapshot(h, os.join_path(dir, 'hover.png').str)
					}
					if kind.ends_with('cancel') {
						C.vmd_test_press_text_key(h, c'\x1b', 53, false)
						assert window.text_drop == none
					}
					C.vmd_test_block_drag_event(h, 2, dx, dy, option)
				}
			} else if stage == 4 {
				if dir != '' {
					assert C.vmd_test_snapshot(h, os.join_path(dir, 'after.png').str)
				}
				assert window.text_drop == none
				if cancel {
					assert src.source == before && dst.source == other && !src.dirty() && !dst.dirty()
					assert src.visual.history.undo.len == 0 && dst.visual.history.undo.len == 0
					assert app.id == src.id && app.rendered_selection() != none
					println('PASS ${kind}')
					exit(0)
				}
				assert dst.source == inserted, dst.source
				assert src.source == after, src.source
				assert dst.visual.history.undo.len == 1 && dst.dirty()
				assert src.dirty() == !copying
				C.vmd_test_press_command(h, c'z', 6)
			} else if stage == 5 {
				assert dst.source == other && src.source == after && !dst.dirty()
				C.vmd_test_press_command_key(h, c'Z', 6, true)
			} else if stage == 6 {
				assert dst.source == inserted && src.source == after
				assert C.vmd_test_click_tab_action(h, ui.tab_bar_tab_action(tabs_id, src.id).str)
			} else if stage == 7 {
				assert app.id == src.id && src.source == after
				if dir != '' {
					assert C.vmd_test_snapshot(h, os.join_path(dir, 'origin.png').str)
				}
				if copying {
					assert src.visual.history.undo.len == 0 && !src.dirty()
				} else {
					assert src.visual.history.undo.len == 1
					C.vmd_test_press_command(h, c'z', 6)
				}
			} else if stage == 8 {
				assert src.source == before && !src.dirty() && dst.source == inserted
				if !copying {
					assert app.rendered_selection() != none
					C.vmd_test_press_command_key(h, c'Z', 6, true)
				}
			} else {
				assert src.source == after && dst.source == inserted
				assert os.read_file(src.path) or { panic(err) } == before
				assert os.read_file(dst.path) or { panic(err) } == other
				println('PASS ${kind} undo redo')
				exit(0)
			}
		}
		after_native_test(fn [stage] () { check_tab_drop(stage + 1, 0) })
	}
}
