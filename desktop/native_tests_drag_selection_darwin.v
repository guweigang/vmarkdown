module main

$if desktop_ui_test ? {
	import ui

	fn C.vmd_test_drag_document_text(voidptr, f64, f64, f64, f64)
	fn C.vmd_test_document_width(voidptr, f64)

	const quote_selection_text = '修改采购金额，等待结果自动更新。'
	const quote_test_widths = [650.0, 760.0, 880.0, 980.0, 1080.0, 1200.0, 1360.0]

	fn check_quote_selection() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_quote_selection)
			return
		}
		mut app := (unsafe { desktop }).current()
		app.switch_mode(.edit)
		prepare_quote_selection(0)
	}

	fn prepare_quote_selection(stage int) {
		// The resize notification and the next focus must not race a queued
		// scroll from the previous drag. Finish layout before picking endpoints.
		C.vmd_test_document_width(ui.native_window_handle(), quote_test_widths[(stage / 3) % quote_test_widths.len])
		ui.refresh()
		after_native_test(fn [stage] () {
			mut app := (unsafe { desktop }).current()
			app.visual.selection = VisualSelection{}
			delivery_focus(mut app, if stage % 3 == 2 { '公式诊断与依赖' } else { quote_selection_text })
			after_native_test(fn [stage] () { wait_quote_viewport(stage, ui.scroll_offset(ui.text_view_scroll_id(preview_id)), 20) })
		})
	}

	fn wait_quote_viewport(stage int, offset f64, tries int) {
		after_native_test(fn [stage, offset, tries] () {
			current := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			if current != offset {
				assert tries > 0, 'Quote viewport kept moving before drag'
				wait_quote_viewport(stage, current, tries - 1)
				return
			}
			drag_quote_selection(stage)
		})
	}

	fn drag_quote_selection(stage int) {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(fn [stage] () { drag_quote_selection(stage) })
			return
		}
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		start := layout.document.text.index(quote_selection_text) or { panic('Missing quote') }
		end := start + quote_selection_text.len
		drag_rendered_range(app, frame, layout, start, end, stage % 3 == 1)
		after_native_test(fn [stage, start, end] () {
			mut window := unsafe { desktop }
			mut app := window.current()
			assert_rendered_drag(app, start, end, 'quote stage ${stage}')
			if stage == quote_test_widths.len * 6 - 1 {
				println('PASS: Purchase quote mouse selection maps both endpoints to rendered glyphs in continuous and paged views.')
				exit(0)
			}
			if stage == quote_test_widths.len * 3 - 1 { window.page_action('paper:toggle') or { panic(err) } }
			prepare_quote_selection(stage + 1)
		})
	}

	fn drag_rendered_range(app &Desktop, frame ui.Rect, layout ui.TextViewLayout, start int, end int, reverse bool) {
		first, last := drag_endpoint_runs(layout, start, end)
		colors := ui.text_view_colors(desktop_theme())
		x := frame.x + reader_inset(frame.width) - app.horizontal_offset()
		y := frame.y - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		a := visual_run_x_at(first, start, visual_text_style(first, colors))
		b := visual_run_x_at(last, end, visual_text_style(last, colors))
		mut first_y := y + first.frame.y + first.frame.height / 2
		mut last_y := y + last.frame.y + last.frame.height / 2
		if first_y < frame.y + 32 || last_y > frame.y + frame.height - 32 {
			// A pending caret reveal may have scrolled after the width change.
			// Reposition before mouse-down and derive points from the actual offset.
			scroll := ui.text_view_scroll_id(preview_id)
			centered := (first.frame.y + last.frame.y - frame.height) / 2
			ui.scroll_to_offset(scroll, if centered > 0 { centered } else { 0.0 })
			offset := ui.scroll_offset(scroll)
			first_y = frame.y + first.frame.y + first.frame.height / 2 - offset
			last_y = frame.y + last.frame.y + last.frame.height / 2 - offset
		}
		assert first_y >= frame.y && last_y <= frame.y + frame.height, 'Drag endpoints ${first_y}, ${last_y} outside ${frame}'
		eprintln('Drag endpoints ${x + a},${first_y} to ${x + b},${last_y} offset=${ui.scroll_offset(ui.text_view_scroll_id(preview_id))}')
		handle := ui.native_window_handle()
		// Keep AppKit's queued gesture and WindowServer's pointer on the same
		// window. A pointer left over the system menu can steal the mouse-up.
		C.vmd_test_move_document_pointer(handle, if reverse { x + b } else { x + a },
			if reverse { last_y } else { first_y })
		if reverse {
			C.vmd_test_drag_document_text(handle, x + b, last_y, x + a, first_y)
		} else {
			C.vmd_test_drag_document_text(handle, x + a, first_y, x + b, last_y)
		}
	}

	fn drag_endpoint_runs(layout ui.TextViewLayout, start int, end int) (ui.TextViewItem, ui.TextViewItem) {
		first := layout.items.filter(it.kind == .text && it.rendered_start <= start && it.rendered_end > start)[0] or { panic('Missing start run') }
		last := layout.items.filter(it.kind == .text && it.rendered_start < end && it.rendered_end >= end)[0] or { panic('Missing end run') }
		return first, last
	}

	fn assert_rendered_drag(app &Desktop, start int, end int, label string) {
		range := app.rendered_selection() or { panic('${label}: missing mouse selection') }
		actual := app.preview.doc.text[range.start..range.end]
		assert range.start == start && range.end == end, '${label}: scroll=${ui.scroll_offset(ui.text_view_scroll_id(preview_id))} selected "${actual}" (wanted "${app.preview.doc.text[start..end]}")'
	}

	struct EditDragCase {
		first string
		last string
		first_focus string
		last_focus string
	}

	const edit_drag_cases = [
		EditDragCase{'核对 PRICE', '的试算和中文', '前段从这里开始', '前段从这里开始'},
		EditDragCase{'ICE(A1)', 'TOTAL(B2)', '前段从这里开始', '前段从这里开始'},
		EditDragCase{'合同金额', '完整保留这一句。', '前段从这里开始', '前段从这里开始'},
		EditDragCase{'核对数量', 'SKU_2026 和中文标点。', '第二段核对数量', '第二段核对数量'},
		EditDragCase{'再发出中文', '这句话完整保留。', '表格下方从这里开始', '表格下方从这里开始'},
		EditDragCase{'完整保留这一句', '确认发货。', '前段从这里开始', '第二段核对数量'},
		EditDragCase{'再发出中文', '核验到这里结束。', '表格下方从这里开始', '末段记录归档日期'},
		EditDragCase{'确认发货', '的结果，再发出', '第二段核对数量', '表格下方从这里开始'},
	]
	const edit_drag_streak = [0, 3, 4, 1]

	fn check_edit_drag_selection() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_edit_drag_selection)
			return
		}
		mut app := (unsafe { desktop }).current()
		app.switch_mode(.edit)
		prepare_edit_drag_selection(0)
	}

	fn prepare_edit_drag_selection(stage int) {
		group := edit_drag_cases.len * 4
		if stage >= group * 4 {
			index := edit_drag_streak[stage - group * 4]
			reveal_edit_drag_selection(stage, group, edit_drag_cases[index], stage % 2 == 1, false)
			return
		}
		C.vmd_test_document_width(ui.native_window_handle(), if (stage / group) % 2 == 0 { 760.0 } else { 1100.0 })
		mut app := (unsafe { desktop }).current()
		app.visual.selection = VisualSelection{}
		app.visual.active = -1
		app.refresh_visual_at_scroll()
		after_native_test(fn [stage, group] () {
			mut app := (unsafe { desktop }).current()
			test := edit_drag_cases[(stage % group) / 4]
			reverse := stage % 2 == 1
			active := stage % 4 < 2
			delivery_focus(mut app, if !active { '交付核验' } else if reverse { test.last_focus } else { test.first_focus })
			after_native_test(fn [stage, group, test, reverse, active] () {
				reveal_edit_drag_selection(stage, group, test, reverse, active)
			})
		})
	}

	fn reveal_edit_drag_selection(stage int, group int, test EditDragCase, reverse bool, active bool) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		start := layout.document.text.index(test.first) or { panic(test.first) }
		end := (layout.document.text.index_after(test.last, start) or { panic(test.last) }) + test.last.len
		label := 'drag ${stage} first "${test.first}" reverse ${reverse} active ${active} paged ${app.paged}'
		first, last := drag_endpoint_runs(layout, start, end)
		first_y := first.frame.y + first.frame.height / 2
		last_y := last.frame.y + last.frame.height / 2
		scroll := ui.text_view_scroll_id(preview_id)
		offset := ui.scroll_offset(scroll)
		// Normal selections should not start the edge-autoscroll timer.
		// Auto-scroll itself is exercised by the long drag suite.
		if first_y < offset + 48 || last_y > offset + frame.height - 48 {
			centered := (first_y + last_y - frame.height) / 2
			target := if centered > 0 { centered } else { 0.0 }
			app.preview_y = target
			app.reader_scroll = none
			ui.refresh()
			ui.scroll_to_offset(scroll, target)
		}
		after_native_test(fn [stage, group, label, reverse, start, end] () {
			run_edit_drag_selection(stage, group, label, reverse, start, end)
		})
	}

	fn run_edit_drag_selection(stage int, group int, label string, reverse bool, start int, end int) {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(fn [stage, group, label, reverse, start, end] () {
				run_edit_drag_selection(stage, group, label, reverse, start, end)
			})
			return
		}
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		println('${label} frame=${frame.width}x${frame.height} offset=${ui.scroll_offset(ui.text_view_scroll_id(preview_id))}')
		drag_rendered_range(app, frame, layout, start, end, reverse)
		verify_edit_drag_selection(stage, group, label, start, end, 0)
	}

	fn verify_edit_drag_selection(stage int, group int, label string, start int, end int, attempt int) {
		after_native_test(fn [stage, group, label, start, end, attempt] () {
			mut window := unsafe { desktop }
			app := window.current()
			if app.visual.selection.pressed || app.rendered_selection() == none {
				assert attempt < 4, '${label}: gesture did not settle; active block ${app.visual.active}, selection ${app.visual.selection}'
				verify_edit_drag_selection(stage, group, label, start, end, attempt + 1)
				return
			}
			assert_rendered_drag(app, start, end, label)
			if stage + 1 == group * 4 + edit_drag_streak.len {
				println('PASS: ${stage + 1} edit-mode drag selections in continuous and paged views.')
				exit(0)
			}
			if stage + 1 == group * 2 { window.page_action('paper:toggle') or { panic(err) } }
			prepare_edit_drag_selection(stage + 1)
		})
	}
}
