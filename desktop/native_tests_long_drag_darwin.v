module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_document_drag_event(voidptr, int, f64, f64)
	fn C.vmd_test_copy_selection(voidptr, &char) bool
	fn C.vmd_test_selection_highlight_at(voidptr, &char, u32, f64, f64) bool
	fn C.vmd_test_cut_selection(voidptr, &char, bool) bool
	fn C.vmd_test_paste_selection(voidptr, &char, bool) bool

	struct LongDragTest {
		stage int
		anchor int
		end int
		offset f64
	}

	fn check_long_drag_selection() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_long_drag_selection)
			return
		}
		mut window := unsafe { desktop }
		window.current().switch_mode(.edit)
		if !window.current().paged { window.page_action('paper:toggle') or { panic(err) } }
		window.page_action('paper:zoom:75') or { panic(err) }
		prepare_long_drag(0)
	}

	fn prepare_long_drag(stage int) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		reverse := stage % 2 == 1
		before := if stage < 4 { '核验记录 011' } else { '核验记录 143' }
		after := if stage < 4 { '核验记录 012' } else { '核验记录 156' }
		first := if reverse { after } else { before }
		last := if reverse { before } else { after }
		anchor_text := first + '。采购'
		end_text := last + '。采购组已'
		anchor := (layout.document.text.index(anchor_text) or { panic(anchor_text) }) + anchor_text.len
		end := (layout.document.text.index(end_text) or { panic(end_text) }) + end_text.len
		app.visual.selection = VisualSelection{}
		app.visual.active = -1
		app.refresh_visual_at_scroll()
		after_native_test(fn [stage, reverse, first, last, anchor, end] () {
			mut app := (unsafe { desktop }).current()
			delivery_focus(mut app, if stage % 2 == 0 { first } else { last })
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			item := long_drag_item(layout, anchor)
			if app.paged {
				other := long_drag_item(layout, end)
				first_page := app.sheets.origin(0)
				period := app.sheets.origin(1) - first_page
				pages := math.abs(int((item.frame.y - first_page) / period) - int((other.frame.y - first_page) / period))
				assert pages >= if stage < 4 { 1 } else { 2 }, 'fixture endpoints must span the intended pages'
			}
			target_y := math.max(0, item.frame.y - frame.height * (if reverse { 0.72 } else { 0.28 }))
			app.preview_y = target_y
			app.reader_scroll = none
			ui.refresh()
			app.restore_visual_selection()
			ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), target_y)
			after_native_test(fn [stage, reverse, anchor, end] () {
				mut app := (unsafe { desktop }).current()
				frame := app.content_frame(ui.bounds())
				layout := app.reader_display_layout(frame)
				x, y := long_drag_point(app, frame, layout, anchor)
				assert y > frame.y && y < frame.y + frame.height
				handle := ui.native_window_handle()
				offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
				eprintln('Long drag ${stage}: start ${x},${y}, offset ${offset}')
				if os.getenv('GITHUB_ACTIONS') == 'true' { C.vmd_test_move_document_pointer(handle, x, y) }
				C.vmd_test_document_drag_event(handle, 0, x, y)
				C.vmd_test_document_drag_event(handle, 1, x, if reverse { frame.y - 4 } else { frame.y + frame.height + 4 })
				await_long_drag_scroll(LongDragTest{stage, anchor, end, offset}, 0)
			})
		})
	}

	fn long_drag_item(layout ui.TextViewLayout, position int) ui.TextViewItem {
		for item in layout.items {
			if item.kind == .text && item.rendered_start <= position && position < item.rendered_end {
				return item
			}
		}
		panic('Missing drag position ${position}')
	}

	fn long_drag_point(app &Desktop, frame ui.Rect, layout ui.TextViewLayout, position int) (f64, f64) {
		item := long_drag_item(layout, position)
		x := frame.x + reader_inset(frame.width) - app.horizontal_offset()
		y := frame.y - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		return x + visual_run_x_at(item, position, visual_text_style(item, ui.text_view_colors(desktop_theme()))),
			y + item.frame.y + item.frame.height / 2
	}

	// Observe each completed edge-scroll step. A wall-clock poll can jump
	// over the entire visible target on a short, busy hosted display.
	struct DragScrollObserver {
	mut:
		callback fn () = unsafe { nil }
		deactivating bool
		source string
		losses u64
	}

	const long_drag_observer = &DragScrollObserver{}

	fn check_interrupted_drag_scroll() {
		mut observer := unsafe { long_drag_observer }
		if observer.callback == unsafe { nil } { return }
		observer.callback = unsafe { nil }
		focused := C.vmd_test_pinyin_window_has_focus(ui.native_window_handle())
		eprintln('Drag scroll interrupted: case=${os.getenv("VMD_TEST_CASE")} focused=${focused}')
		if focused { exit(1) }
		if !observer.deactivating {
			// Only a lost foreground window is eligible for an isolated rerun.
			exit(75)
		}
		// The drag owner clears its state after invalidating the timer.
		offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		after_native_test(fn [offset] () {
			window := unsafe { desktop }
			app := window.current()
			assert C.vmd_test_focus_losses(ui.native_window_handle()) > long_drag_observer.losses
			assert window.drag_scroll.timer == 0 && !app.visual.selection.pressed
			assert app.table_block_drag == none && app.source == long_drag_observer.source
			assert ui.scroll_offset(ui.text_view_scroll_id(preview_id)) == offset
			println('PASS: focus loss cancelled the drag without a write or further scrolling.')
			exit(0)
		})
	}

	fn sample_completed_drag_scroll() {
		mut observer := unsafe { long_drag_observer }
		if observer.callback == unsafe { nil } { return }
		callback := observer.callback
		observer.callback = unsafe { nil }
		callback()
		if observer.callback != unsafe { nil } && !observer.deactivating
			&& os.getenv('VMD_TEST_DRAG_DEACTIVATE') == '1' {
			observer.deactivating = true
			observer.source = (unsafe { desktop }).current().source
			observer.losses = C.vmd_test_focus_losses(ui.native_window_handle())
			assert C.vmd_test_pinyin_activate_finder()
		}
	}

	fn await_long_drag_scroll(test LongDragTest, tick int) {
		mut observer := unsafe { long_drag_observer }
		observer.callback = fn [test, tick] () {
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
			x, y := long_drag_point(app, frame, layout, test.end)
			travel := if test.stage % 2 == 0 { offset - test.offset } else { test.offset - offset }
			if tick % 10 == 0 { eprintln('Long drag ${test.stage}: tick ${tick} travel ${travel} target y ${y}') }
			assert tick < 120, 'stage ${test.stage}: edge scroll traveled ${travel} pt, target y=${y}, viewport=${frame}'
			if travel < 60 || y < frame.y + 72 || y > frame.y + frame.height - 72 {
				await_long_drag_scroll(test, tick + 1)
				return
			}
			assert app.visual.selection.pressed && app.visual.selection.anchor == test.anchor
			assert if test.stage % 2 == 0 { app.visual.selection.end > test.end } else { app.visual.selection.end < test.end }
			handle := ui.native_window_handle()
			if test.stage == 6 {
				edge_x, _ := long_drag_point(app, frame, layout, test.anchor)
				C.vmd_test_document_drag_event(handle, 2, edge_x, frame.y + frame.height + 4)
				after_native_test(fn [test] () { verify_release_at_edge(test) })
				return
			}
			C.vmd_test_document_drag_event(handle, 3, x, y)
			after_native_test(fn [test] () { settle_long_drag(test, 10) })
		}
	}

	fn verify_release_at_edge(test LongDragTest) {
		window := unsafe { desktop }
		app := window.current()
		assert !app.visual.selection.pressed && window.drag_scroll.timer == 0
		range := app.rendered_selection() or { panic('edge release cleared the selection') }
		assert range.start == test.anchor && range.end > test.end
		scroll := ui.text_view_scroll_id(preview_id)
		offset := ui.scroll_offset(scroll)
		after_native_test(fn [range, scroll, offset] () {
			assert ui.scroll_offset(scroll) == offset, 'releasing at the edge must end scrolling'
			app := (unsafe { desktop }).current()
			assert_rendered_drag(app, range.start, range.end, 'release at edge')
			expected := app.preview.doc.text[range.start..range.end]
			assert C.vmd_test_copy_selection(ui.native_window_handle(), expected.str)
			println('PASS: Releasing at the edge stops scrolling, keeps the selection, and allows ⌘C.')
			exit(0)
		})
	}

	fn settle_long_drag(test LongDragTest, remaining int) {
		// NSTimers can fire in the tracking run loop before AppKit handles
		// the posted drag. Wait for actual departure before sampling offsets.
		window := unsafe { desktop }
		assert window.current().visual.selection.pressed
		if window.drag_scroll.timer != 0 {
			assert remaining > 0, 'Edge scroll did not stop after moving back into the document'
			after_native_test(fn [test, remaining] () { settle_long_drag(test, remaining - 1) })
			return
		}
		scroll := ui.text_view_scroll_id(preview_id)
		offset := ui.scroll_offset(scroll)
		after_native_test(fn [test, scroll, offset] () {
			assert ui.scroll_offset(scroll) == offset, 'scrolling must stop when the pointer moves away from the edge'
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			// The final edge tick can land between queuing the departure
			// event and dispatching it. Aim from the now stationary viewport.
			x, y := long_drag_point(app, frame, layout, test.end)
			assert y > frame.y + drag_scroll_edge && y < frame.y + frame.height - drag_scroll_edge, 'Drag target outside stationary viewport: y=${y}, frame=${frame}, offset=${offset}'
			handle := ui.native_window_handle()
			C.vmd_test_document_drag_event(handle, 1, x, y)
			C.vmd_test_document_drag_event(handle, 2, x, y)
			after_native_test(fn [test, scroll, offset] () {
				assert ui.scroll_offset(scroll) == offset, 'releasing the mouse must stop drag scrolling'
				verify_long_drag(test)
			})
		})
	}

	fn verify_long_drag(test LongDragTest) {
		mut app := (unsafe { desktop }).current()
		start := math.min(test.anchor, test.end)
		end := math.max(test.anchor, test.end)
		assert_rendered_drag(app, start, end, 'long drag ${test.stage}')
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		reverse := test.stage % 2 == 1
		assert_long_drag_highlight(app, frame, layout, test.end, !reverse)
		assert C.vmd_test_copy_selection(ui.native_window_handle(), layout.document.text[start..end].str), '⌘C must copy exactly the highlighted text'
		assert_rendered_drag(app, start, end, 'after ⌘C ${test.stage}')
		if os.getenv('VMD_TEST_CASE') == 'long-drag-edit' {
			check_long_drag_edit(test, start, end)
			return
		}
		start_item := long_drag_item(layout, test.anchor)
		app.preview_y = math.max(0, start_item.frame.y - frame.height / 2)
		app.reader_scroll = none
		ui.refresh()
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		after_native_test(fn [test, reverse] () { verify_long_drag_anchor(test, reverse) })
	}

	fn verify_long_drag_anchor(test LongDragTest, reverse bool) {
		mut window := unsafe { desktop }
		mut app := window.current()
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		assert_long_drag_highlight(app, frame, layout, test.anchor, reverse)
		println('PASS: Long drag ${test.stage}, paged ${app.paged}, reverse ${reverse}: stationary edge scroll, painted endpoint and exact ⌘C.')
		if test.stage in [1, 3] { window.page_action('paper:toggle') or { panic(err) } }
		prepare_long_drag(test.stage + 1)
	}

	fn assert_long_drag_highlight(app &Desktop, frame ui.Rect, layout ui.TextViewLayout, position int, selected_before bool) {
		// Both boundaries are inside Chinese prose. Sample the centre of
		// each adjacent three-byte character in the native highlight layer.
		a, y := long_drag_point(app, frame, layout, position - 3)
		b, _ := long_drag_point(app, frame, layout, position)
		c, _ := long_drag_point(app, frame, layout, position + 3)
		handle := ui.native_window_handle()
		color := if desktop_is_dark() { u32(0x304967) } else { u32(0xc9dfff) }
		assert C.vmd_test_selection_highlight_at(handle, preview_id.str, color, (a + b) / 2, y) == selected_before
		assert C.vmd_test_selection_highlight_at(handle, preview_id.str, color, (b + c) / 2, y) != selected_before
	}
}
