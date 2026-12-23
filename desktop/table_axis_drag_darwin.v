module main

import math
import ui

fn table_draggable_axis(action string) bool {
	return action.starts_with('table:axis:row:') || action.starts_with('table:axis:column:')
}

fn (app &Desktop) table_axis_drag_at(action string, x f64, y f64) ?TableAxisDrag {
	if !app.table_range_allowed() || app.review.tracking || app.visual.selection.pressed { return none }
	parts := action.split(':')
	if parts.len != 6 { return none }
	row := parts[2] == 'row'
	index := parts[4].int()
	if row && index == 0 { return none }
	position := parts[3].int()
	return TableAxisDrag{ action: action, source: app.source, position: position, index: index, row: row,
		x: x, y: y, first: index, last: index,
		selection: TableAxisSelection{ row: row, index: index, position: position } }
}

fn (mut app Desktop) prepare_axis_drag(drag TableAxisDrag, layout ui.TextViewLayout) ?TableAxisDrag {
	focus := app.table_axis_focus(layout)?
	if focus.position != drag.position || app.source != drag.source { return none }
	cell := app.table_axis_cell(drag.position)?
	grid := read_grid(app.source, drag.position, cell) or { return none }
	mut first, mut last := drag.index, drag.index
	mut selection := drag.selection
	if selected := app.table_selection_bookmark() {
		bounds := selected.bounds(cell)
		lo, hi := if drag.row { bounds.top(), bounds.bottom() } else { bounds.left(), bounds.right() }
		whole_axis := if drag.row {
			bounds.left() == 0 && bounds.right() == cell.columns - 1
		} else {
			bounds.top() == 0 && bounds.bottom() == cell.rows.len - 1
		}
		if !selected.whole && (selected.cells != none || selected.row == drag.row)
			&& whole_axis && drag.index >= lo && drag.index <= hi {
			first, last = lo, hi
			selection = selected
		}
	}
	return TableAxisDrag{...drag, active: true, first: first, last: last, spec: grid.spec, selection: selection}
}

fn (mut app Desktop) refresh_axis_drop(frame ui.Rect, layout ui.TextViewLayout, point TableMenuPointer) {
	mut drag := app.table_axis_drag or { return }
	focus := app.table_axis_focus(layout) or {
		drag.drop = none
		app.table_axis_drag = drag
		return
	}
	x := math.clamp(point.x - frame.x, 0.0, frame.width - 1) - reader_inset(frame.width) + app.horizontal_offset()
	y := math.clamp(point.y - frame.y, 0.0, frame.height - 1) + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	spot := app.axis_drop_at(layout, focus.axes, drag.row, x, y) or {
		drag.drop = none
		app.table_axis_drag = drag
		return
	}
	move := drag.move_at(spot.slot) or {
		drag.drop = none
		app.table_axis_drag = drag
		return
	}
	old := drag.drop or { TableAxisDrop{slot: -1} }
	message := if old.slot == spot.slot {
		old.error
	} else {
		validate_axis_drop(drag.spec, move)
	}
	drag.drop = TableAxisDrop{...spot, error: message}
	app.table_axis_drag = drag
}

fn validate_axis_drop(spec GridSpec, move GridMove) string {
	permutation := move.permutation(if move.row { spec.rows } else { spec.cols }) or { return err.msg() }
	spec.reordered(permutation) or { return err.msg() }
	return ''
}

fn (mut window DesktopWindow) cancel_table_axis_drag() {
	window.stop_drag_scroll()
	window.current().table_axis_drag = none
	ui.request_refresh()
}

fn (mut window DesktopWindow) handle_table_axis_drag(action string, phase NativeDocumentDragPhase, x f64, y f64) bool {
	mut app := window.current()
	if phase == .start {
		drag := app.table_axis_drag_at(action, x, y) or { return false }
		app.table_axis_drag = drag
		return true
	}
	if phase == .cancel {
		window.cancel_table_axis_drag()
		return true
	}
	mut drag := app.table_axis_drag or { return true }
	if drag.action != action || app.source != drag.source || !app.table_range_allowed() || app.review.tracking {
		window.cancel_table_axis_drag()
		return true
	}
	frame := app.content_frame(ui.bounds())
	point := TableMenuPointer{x, y}
	if !drag.active {
		distance := if drag.row { math.abs(y - drag.y) } else { math.abs(x - drag.x) }
		if distance < table_axis_drag_threshold {
			if phase == .end {
				app.table_axis_drag = none
				if table_menu_contains(frame, point) && math.abs(x - drag.x) < table_axis_drag_threshold
					&& math.abs(y - drag.y) < table_axis_drag_threshold {
					app.handle_table_axis_selection(action)
				}
			}
			return true
		}
		if phase == .end {
			window.cancel_table_axis_drag()
			return true
		}
		app.capture_view()
		layout := app.reader_display_layout(frame)
		drag = app.prepare_axis_drag(drag, layout) or {
			window.cancel_table_axis_drag()
			return true
		}
		app.table_axis_drag = drag
		app.table_insert_hover = ''
	}
	if phase == .end && !table_menu_contains(frame, point) {
		window.cancel_table_axis_drag()
		return true
	}
	layout := app.reader_display_layout(frame)
	app.refresh_axis_drop(frame, layout, point)
	if phase == .end {
		finished := app.table_axis_drag or { return true }
		window.cancel_table_axis_drag()
		if drop := finished.drop {
			if drop.error != '' {
				app.set_status(.table_operation_failed, drop.error)
			} else if move := finished.move_at(drop.slot) {
				if cell := app.table_axis_cell(finished.position) {
					app.move_table_cells(finished.position, cell, move, finished.selection) or {
						app.set_status(.table_operation_failed, err.msg())
					}
				}
			}
		}
		app.refresh_visual_at_scroll()
		return true
	}
	if table_axis_scroll_delta(frame, drag.row, x, y) != 0 {
		window.schedule_drag_scroll(app.id, x, y)
	} else {
		window.stop_drag_scroll()
	}
	app.refresh_visual_at_scroll()
	return true
}

fn table_axis_scroll_delta(frame ui.Rect, row bool, x f64, y f64) f64 {
	if row { return drag_scroll_delta(frame, x, y) }
	if y < frame.y || y >= frame.y + frame.height { return 0 }
	return drag_edge_delta(x, frame.x, frame.width)
}

fn (mut window DesktopWindow) tick_table_axis_scroll(scroll VisualDragScroll, drag TableAxisDrag) {
	mut app := window.current()
	if scroll.document_id != app.id || !drag.active || app.source != drag.source
		|| !app.table_range_allowed() || app.review.tracking {
		window.cancel_table_axis_drag()
		return
	}
	frame := app.content_frame(ui.bounds())
	delta := table_axis_scroll_delta(frame, drag.row, scroll.x, scroll.y)
	if delta == 0 {
		window.stop_drag_scroll()
		return
	}
	id := ui.text_view_scroll_id(preview_id)
	before := if drag.row { ui.scroll_offset(id) } else { app.horizontal_offset() }
	if drag.row {
		ui.scroll_to_offset(id, math.max(0, before + delta))
		app.preview_y = ui.scroll_offset(id)
	} else if app.paged {
		ui.scroll_to_horizontal_offset(id, math.max(0, before + delta))
	}
	after := if drag.row { app.preview_y } else { app.horizontal_offset() }
	if math.abs(after - before) < 0.5 {
		window.stop_drag_scroll()
		return
	}
	layout := app.reader_display_layout(frame)
	app.refresh_axis_drop(frame, layout, TableMenuPointer{scroll.x, scroll.y})
	app.refresh_visual_at_scroll()
	window.drag_scroll.timer = ui.after(0.035, tick_drag_scroll)
}
