module main

import macos
import math
import ui

const drag_scroll_edge = 28.0

fn drag_scroll_delta(frame ui.Rect, x f64, y f64) f64 {
	if x < frame.x || x > frame.x + frame.width {
		return 0
	}
	return drag_edge_delta(y, frame.y, frame.height)
}

fn drag_edge_delta(point f64, start f64, length f64) f64 {
	above := drag_scroll_edge - (point - start)
	below := drag_scroll_edge - (start + length - point)
	if above > 0 {
		return -math.min(38.0, 4.0 + above * 0.85)
	}
	if below > 0 {
		return math.min(38.0, 4.0 + below * 0.85)
	}
	return 0
}

fn (mut app Desktop) document_drag_position(frame ui.Rect, window_x f64, window_y f64) ?int {
	layout := app.reader_display_layout(frame)
	x := window_x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	// Outside the viewport, extend only to the line currently at the edge.
	y := math.clamp(window_y - frame.y, 0.0, frame.height - 1)
		+ ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	item := app.sheet_pointer_item(layout, x, y)?
	return visual_pointer_offset(layout, item, x, ui.text_view_colors(desktop_theme()))
}

fn (mut window DesktopWindow) track_drag_scroll(id string, frame ui.Rect, x f64, y f64) {
	if drag_scroll_delta(frame, x, y) == 0 {
		window.stop_drag_scroll()
		return
	}
	window.schedule_drag_scroll(id, x, y)
}

fn (mut window DesktopWindow) schedule_drag_scroll(id string, x f64, y f64) {
	if window.drag_scroll.document_id != id {
		window.stop_drag_scroll()
	}
	window.drag_scroll.document_id = id
	window.drag_scroll.x = x
	window.drag_scroll.y = y
	if window.drag_scroll.timer == 0 {
		window.drag_scroll.timer = ui.after(0.035, tick_drag_scroll)
	}
}

fn (mut window DesktopWindow) stop_drag_scroll() {
	if window.drag_scroll.timer != 0 {
		ui.cancel_timer(window.drag_scroll.timer)
	}
	$if desktop_ui_test ? {
		// A queued mouse-down may reset an idle timer before the first drag event.
		if window.drag_scroll.document_id != '' {
			check_interrupted_drag_scroll()
		}
	}
	window.drag_scroll = VisualDragScroll{}
}

fn tick_drag_scroll() {
	mut window := unsafe { desktop }
	window.drag_scroll.timer = 0
	drag := window.drag_scroll
	mut app := window.current()
	if app.image_move != none {
		window.tick_image_move_scroll(drag)
		return
	}
	if block := app.table_block_drag {
		if !macos.msg_bool(macos.Id(ui.native_window_handle()), 'isKeyWindow') {
			window.cancel_table_block_drag()
		} else {
			window.tick_table_block_scroll(drag, block)
		}
		return
	}
	if axis := app.table_axis_drag {
		if !macos.msg_bool(macos.Id(ui.native_window_handle()), 'isKeyWindow') {
			window.cancel_table_axis_drag()
		} else {
			window.tick_table_axis_scroll(drag, axis)
		}
		return
	}
	if drag.document_id != app.id || app.mode != .edit || (window.text_drop == none && !app.visual.selection.pressed && app.table_range_drag == none) {
		window.stop_drag_scroll()
		return
	}
	if !macos.msg_bool(macos.Id(ui.native_window_handle()), 'isKeyWindow') {
		app.visual.selection.pressed = false
		app.table_range_drag = none
		window.stop_drag_scroll()
		return
	}
	frame := app.content_frame(ui.bounds())
	delta := drag_scroll_delta(frame, drag.x, drag.y)
	if delta == 0 {
		window.stop_drag_scroll()
		return
	}
	scroll := ui.text_view_scroll_id(preview_id)
	before := ui.scroll_offset(scroll)
	ui.scroll_to_offset(scroll, math.max(0.0, before + delta))
	app.preview_y = ui.scroll_offset(scroll)
	if math.abs(app.preview_y - before) < 0.5 {
		window.stop_drag_scroll()
		return
	}
	if drop := window.text_drop {
		window.text_drop_event(1, drag.x, drag.y, drop.copying)
		return
	}
	if app.table_range_drag != none {
		layout := app.reader_display_layout(frame)
		x := drag.x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
		y := math.clamp(drag.y - frame.y, 0.0, frame.height - 1) + app.preview_y
		if app.update_table_range(layout, x, y) {
			app.refresh_visual_at_scroll()
			window.drag_scroll.timer = ui.after(0.035, tick_drag_scroll)
			$if desktop_ui_test ? { sample_completed_drag_scroll() }
			return
		}
	}
	if app.visual.selection.unit != .character {
		app.extend_visual_unit(drag.x, drag.y)
	} else if position := app.document_drag_position(frame, drag.x, drag.y) {
		app.visual.selection.end = position
	}
	window.drag_scroll.timer = ui.after(0.035, tick_drag_scroll)
	$if desktop_ui_test ? {
		sample_completed_drag_scroll()
	}
}
