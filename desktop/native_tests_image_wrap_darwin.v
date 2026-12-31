module main

$if desktop_ui_test ? {
	import math
	import os
	import ui

	fn C.vmd_test_wrap_form(int)
	fn C.vmd_test_focus_losses(voidptr) u64
	fn C.vmd_test_figure_pdf_at(&char, int, f64, f64, f64)

	fn wrap_test_picture(layout ui.TextViewLayout) ui.TextViewItem {
		return layout.items.filter(it.kind == .image && it.alt == '供应商包装图')[0] or { panic('Missing picture') }
	}

	fn wrap_test_text(layout ui.TextViewLayout, prefix string) ui.TextViewItem {
		return layout.items.filter(it.kind == .text && it.text.starts_with(prefix))[0] or {
			panic('Missing paragraph ${prefix}')
		}
	}

	fn check_native_image_wrap() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_image_wrap)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		if app.paged { window.page_action('paper:toggle') or { panic(err) } }
		app.sidebar_visible = false
		window.directory.shown = false
		folder := os.dir(app.path)
		picture := os.join_path(folder, '包装.png')
		archive := os.join_path(folder, '存档.png')
		assert C.vmd_test_figure_png(picture.str, 150, 75, true)
		assert C.vmd_test_figure_png(archive.str, 120, 66, false)
		src, _ := refresh_fields(app.source, 0, 'figures', true) or { panic(err) }
		app.source = src
		app.update_preview() or { panic(err) }
		app.resolve_images()
		app.prepare_visual_editor()
		C.vmd_test_document_size(handle, 680, 555)
		ui.refresh()
		after_native_test(fn [src] () { check_wrap_left(src) })
	}

	fn check_wrap_left(baseline string) {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [baseline] () { check_wrap_left(baseline) })
			return
		}
		initial := app.reader_display_layout(app.content_frame(ui.bounds()))
		C.vmd_test_wrap_form(1)
		window.edit_local_object(image_control_id(wrap_test_picture(initial))) or { panic(err) }
		left := app.reader_display_layout(app.content_frame(ui.bounds()))
		image := wrap_test_picture(left)
		body := wrap_test_text(left, '原装说明')
		assert app.source.contains('data-vmd-wrap="left"')
		assert body.text_x >= image.frame.x + image.frame.width + 8, 'Layout width ${left.width}, render ${body.text_x} vs image ${image.frame}, bands ${left.items.filter(it.figure_band).len}'
		assert math.abs(left.lines[body.line].frame.y - image.frame.y) < 1
		assert left.lines.any(it.rendered_start > body.rendered_start && it.frame.y > image.frame.y + image.frame.height
			&& it.frame.x == image.frame.x), 'Text did not regain full width'
		anchored := app.source
		window.page_action('paper:toggle') or { panic(err) }
		window.page_action('paper:zoom:100') or { panic(err) }
		after_native_test(fn [baseline, anchored] () { begin_native_image_drag(baseline, anchored, 2) })
	}

	fn begin_native_image_drag(baseline string, anchored string, focus_retries int) {
		mut app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [baseline, anchored, focus_retries] () { begin_native_image_drag(baseline, anchored, focus_retries) })
			return
		}
		frame := app.content_frame(ui.bounds())
		image := wrap_test_picture(app.reader_display_layout(frame))
		app.preview_y = math.max(0, image.frame.y - 105)
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		ui.refresh()
		inset := reader_inset(frame.width)
		start := rail_view_point(app, ui.rect(inset + image.frame.x + 3, image.frame.y + 3, 25, 25))
		C.vmd_test_hover_document_point(handle, start.x, start.y)
		ui.refresh()
		hit := unsafe { cstring_to_vstring(C.vmd_test_document_hit(handle, start.x, start.y)) }
		assert hit.starts_with(image_move_prefix), 'Image drag must start on the visible handle, hit ${hit}'
		focus_losses := C.vmd_test_focus_losses(handle)
		fire_quote_block(0, start, false)
		assert app.image_move != none, 'Image move handle did not take mouse-down'
		edge := TableMenuPointer{start.x, frame.y + frame.height - 4}
		fire_quote_block(1, edge, false)
		scroll := ui.text_view_scroll_id(preview_id)
		before := ui.scroll_offset(scroll)
		after_native_test(fn [baseline, anchored, before, focus_losses, focus_retries] () {
			finish_native_image_drag(baseline, anchored, before, 100, focus_losses, focus_retries)
		})
	}

	fn finish_native_image_drag(baseline string, anchored string, before f64, attempts int, focus_losses u64, focus_retries int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		scroll := ui.text_view_scroll_id(preview_id)
		if C.vmd_test_focus_losses(ui.native_window_handle()) != focus_losses {
			// A real focus transfer cancels the gesture. Reacquire the test window
			// and restart only when AppKit observed that external interruption.
			assert app.image_move == none && app.source == anchored
			assert focus_retries > 0, 'The test window repeatedly lost keyboard focus'
			println('Image drag interrupted by AppKit focus loss, restarting the gesture.')
			after_native_test(fn [baseline, anchored, focus_retries] () {
				begin_native_image_drag(baseline, anchored, focus_retries - 1)
			})
			return
		}
		assert app.image_move != none, 'Cross-page drag lost pointer ownership while scrolling'
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		body := wrap_test_text(layout, '续页验收说明')
		visible_y := body.frame.y - ui.scroll_offset(scroll)
		if visible_y >= frame.height - 70 {
			assert attempts > 0, 'Edge autoscroll did not reach the second-page paragraph'
			fire_quote_block(1, TableMenuPointer{frame.x + frame.width / 2, frame.y + frame.height - 4}, false)
			after_native_test(fn [baseline, anchored, before, attempts, focus_losses, focus_retries] () {
				finish_native_image_drag(baseline, anchored, before, attempts - 1, focus_losses, focus_retries)
			})
			return
		}
		assert ui.scroll_offset(scroll) > before, 'Drag did not autoscroll at the lower edge'
		// Aim at the visible text, not the middle of an entire line box.
		// If a slow frame scrolled past it, reverse using the same drag.
		if visible_y < drag_scroll_edge {
			assert attempts > 0, 'Could not bring the anchor into the viewport'
			fire_quote_block(1, TableMenuPointer{frame.x + frame.width / 2, frame.y + 4}, false)
			after_native_test(fn [baseline, anchored, before, attempts, focus_losses, focus_retries] () {
				finish_native_image_drag(baseline, anchored, before, attempts - 1, focus_losses, focus_retries)
			})
			return
		}
		target := body.frame
		point := rail_view_point(app, ui.rect(reader_inset(frame.width) + target.x,
			target.y, target.width, target.height))
		fire_quote_block(1, point, false)
		drag := app.image_move or { panic('Cross-page drag lost pointer ownership') }
		drop := drag.drop or { panic('No anchor on the second page; point=${point} frame=${frame} target=${target} scroll=${ui.scroll_offset(scroll)}') }
		assert app.source[drop.at..].starts_with('续页验收说明')
		fire_quote_block(2, point, false)
		moved := app.source
		assert moved != anchored && app.image_move == none
		assert moved.contains(doc_marker('fig', 'supplierfigure', '2') + '\n\n图 2　定稿包装图\n\n续页验收说明')
		assert moved.contains('[图 2](#vmd-ref-supplierfigure)') && moved.contains('[图 2　定稿包装图](#vmd-ref-supplierfigure)')
		assert moved.contains('[图 1](#vmd-ref-archivefigure)')
		after_native_test(fn [baseline, anchored, moved] () { check_wrap_right(baseline, anchored, moved) })
	}

	fn check_wrap_right(baseline string, anchored string, moved string) {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [baseline, anchored, moved] () { check_wrap_right(baseline, anchored, moved) })
			return
		}
		C.vmd_test_wrap_form(2)
		window.edit_local_object(image_control_id(wrap_test_picture(app.reader_display_layout(app.content_frame(ui.bounds()))))) or { panic(err) }
		final := app.source
		assert final.contains('data-vmd-wrap="right"'), 'The right-wrap dialog did not apply'
		assert app.visual.history.undo.len == 3
		for state in [moved, anchored, baseline] {
			C.vmd_test_press_command_key(handle, c'z', 6, false)
			assert app.source == state
		}
		for state in [anchored, moved, final] {
			C.vmd_test_press_command_key(handle, c'Z', 6, true)
			assert app.source == state
		}
		after_native_test(check_wrapped_image_pdf)
	}

	fn check_wrapped_image_pdf() {
		mut window := unsafe { desktop }
		mut app := window.current()
		screen := app.reader_display_layout(app.content_frame(ui.bounds()))
		image := wrap_test_picture(screen)
		body := wrap_test_text(screen, '续页验收说明')
		assert screen.lines[body.line].frame.x + screen.lines[body.line].frame.width < image.frame.x
		assert math.abs(screen.lines[body.line].frame.y - image.frame.y) < 1
		assert image.frame.y > app.sheets.origin(1) && image.frame.y < app.sheets.origin(2)
		paper := app.paper_snapshot() or { panic(err) }
		printed := paper.layout(app.sheets.print_width, app.sheets.print_height)
		print_image := wrap_test_picture(printed)
		assert math.abs(print_image.frame.x + app.sheets.left - image.frame.x) < 1
		file := app.path + '.pdf'
		margin := sheet_layout(app.paper_options, app.sheets.print_width).left
		C.vmd_test_figure_pdf_at(file.str, 1, 150, 75, print_image.frame.x + margin)
		window.page_action('paper:show') or { panic(err) }
		assert os.is_file(file)
		println('PASS: Native left/right image wrap, full-width continuation, edge scrolling and cross-page drag, linked caption, figure references, PDF and three-step undo/redo.')
		exit(0)
	}
}
