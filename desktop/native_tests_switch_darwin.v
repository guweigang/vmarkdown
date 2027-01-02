module main

$if desktop_ui_test ? {
	import os
	import ui

	fn selection_switch(n int, stage int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [n, stage] () { selection_switch(n, stage) })
			return
		}
		if stage < 0 {
			C.vmd_test_document_size(handle, 990, 810)
			if app.paged != (os.getenv('VMD_TEST_FORMAT_PAGED') == '1') {
				window.page_action('paper:toggle') or { panic(err) }
			}
			after_native_test(fn () { selection_switch(os.getenv('VMD_SWITCH_START').int(), 0) })
			return
		}
		words := ['budget','vendor','subtotal','amount']
		// 48 ordered transitions followed by forward and reverse cross-block drags.
		cross := n >= 48
		mode := if cross { 2 } else { n % 4 }
		from := if cross { 0 } else { (n / 4) % 4 }
		to := if cross { n % 4 } else { (from + 1 + n / 16) % 4 }
		word := words[from]
		target := words[to]
		label := '${n} ${word} -> ${target} ${["double","triple","drag","all"][mode]}'
		frame := app.content_frame(ui.bounds())
		lay := app.reader_display_layout(frame)
		text := lay.document.text
		click := if stage >= 2 { target } else { word }
		start := text.index(click) or { panic(click) }
		at := start + 2
		item := lay.items.filter(it.kind == .text && it.rendered_start <= at && it.rendered_end > at)[0] or { panic(click) }
		x := frame.x + reader_inset(frame.width) - app.horizontal_offset() + visual_run_x_at(item, at, visual_text_style(item, ui.text_view_colors(desktop_theme()))) + 0.5
		y := frame.y + item.frame.y + item.frame.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		assert y >= frame.y && y < frame.y + frame.height, label
		match stage {
			0 { C.vmd_test_counted_click(handle, x, y, 0, 1) }
			1 {
				match mode {
					0, 1 { C.vmd_test_counted_click(handle, x, y, 0, mode + 2) }
					2 {
						end := if cross {
							(text.index(words[2]) or { panic(words[2]) }) + words[2].len
						} else { start + word.len }
						drag_rendered_range(app, frame, lay, start, end, if cross { n >= 52 } else { n >= 16 })
					}
					else { C.vmd_test_press_command(handle, c'a', 0) }
				}
			}
			2 {
				range := app.rendered_selection() or { panic('missing selection ${label}') }
				selected := text[range.start..range.end]
				assert selected.contains(word), '${label}: ${selected}'
				if cross { assert selected.contains(words[1]) && selected.contains(words[2]), label }
				if mode == 3 && from != 3 { assert selected == text, label }
				if mode == 0 { assert selected == word, label }
				if mode == 1 { assert selected.len > word.len, label }
				assert !app.dirty()
				C.vmd_test_counted_click(handle, x, y, 0, 1)
			}
			else {
				if dir := os.getenv_opt('VMD_DATA_SHOTS') {
					assert C.vmd_test_snapshot(handle, os.join_path(dir,'switch-${n}.png').str)
				}
				view := native_text_view(app.visual_id()) or { panic('missing field ${label}') }
				assert C.vmd_test_body_visible(voidptr(view),target.str), label
				assert app.rendered_selection() == none && !app.dirty(), label
				before := app.source
				pos := (before.index(target) or { panic(target) }) + 2
				assert app.source_caret() == pos, '${label}: caret ${app.source_caret()} vs ${pos}'
				assert C.vmd_test_insert_text(handle, view, c'复核')
				assert app.source == before[..pos] + '复核' + before[pos..], '${label}: ${app.source}'
				assert run_desktop_edit_history(false)
				assert app.source == before && !app.dirty(), label
				println('PASS ${label}')
				if n == 55 { exit(0) }
				after_native_test(fn [n] () { selection_switch(n + 1, 0) })
				return
			}
		}
		after_native_test(fn [n, stage] () { selection_switch(n, stage + 1) })
	}
}
