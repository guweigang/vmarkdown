module main

import math
import ui

fn (mut window DesktopWindow) extend_table_drag(layout ui.TextViewLayout, frame ui.Rect, x f64, y f64, end bool) bool {
	mut app := window.current()
	if app.table_range_drag == none { return false }
	local_x := x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	local_y := math.clamp(y - frame.y, 0.0, frame.height - 1)
		+ ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	handled := app.update_table_range(layout, local_x, local_y)
	if end {
		app.table_range_drag = none
	}
	if !handled { return false }
	if end {
		window.stop_drag_scroll()
	} else {
		window.track_drag_scroll(app.id, frame, x, y)
	}
	app.refresh_visual_at_scroll()
	focus_document_preview()
	return true
}

fn (mut window DesktopWindow) shift_table_range(code ui.KeyCode) bool {
	if code !in [.left, .right, .up, .down] || window.search.visible
		|| window.about_open || window.settings_open || studio_is_key() {
		return false
	}
	mut app := window.current()
	focused := ui.focused_text_area_id()
	if !app.table_range_allowed() || (focused != app.visual_id() && app.active_table_axis_selection() == none) {
		return false
	}
	position, cell := app.table_menu_target() or { return false }
	here := TableCoordinate{cell.row, cell.column}
	anchor := app.table_range_anchor(here)
	mut end := here
	if selection := app.active_table_axis_selection() {
		if !selection.whole {
			if range := selection.cells { end = range.end }
		}
	}
	next := TableCoordinate{
		row: int(math.clamp(end.row + if code == .up { -1 } else if code == .down { 1 } else { 0 }, 0, cell.rows.len - 1))
		col: int(math.clamp(end.col + if code == .left { -1 } else if code == .right { 1 } else { 0 }, 0, cell.columns - 1))
	}
	if !app.start_table_range(TableRangeDrag{source: app.source, position: position, anchor: anchor}, next) {
		return false
	}
	app.reveal_table_range_end(next)
	app.refresh_visual_at_scroll()
	focus_document_preview()
	return true
}

fn (mut app Desktop) reveal_table_range_end(end TableCoordinate) {
	frame := app.content_frame(ui.bounds())
	layout := app.reader_display_layout(frame)
	focus := app.table_axis_focus(layout) or { return }
	for i, row in focus.axes.rows {
		if row.index != end.row { continue }
		next := focus.axes.rows[i + 1] or { return }
		top := row.position
		bottom := next.position
		id := ui.text_view_scroll_id(preview_id)
		current := ui.scroll_offset(id)
		if top < current || bottom > current + frame.height {
			app.preview_y = math.max(0, if top < current { top - 20 } else { math.min(bottom - frame.height + 20, top - 20) })
			ui.refresh()
			ui.scroll_to_offset(id, app.preview_y)
		}
		return
	}
}
