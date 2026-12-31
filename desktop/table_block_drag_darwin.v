module main

import math
import ui

fn (mut app Desktop) begin_table_block_drag(point TableMenuPointer, copy bool, fill bool) bool {
	if !app.table_range_allowed() || app.review.tracking || app.table_axis_drag != none { return false }
	frame := app.content_frame(ui.bounds())
	layout := app.reader_display_layout(frame)
	focus := app.table_axis_focus(layout) or { return false }
	selection := app.table_selection_bookmark()
	bounds := if fill {
		app.fill_source(focus) or { return false }
	} else {
		selected := selection or { return false }
		if selected.whole { return false }
		selected.cells or { return false }
	}
	if bounds.top() == 0 { return false }
	x := point.x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	y := point.y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	grab := if fill {
		TableCoordinate{bounds.bottom(), bounds.right()}
	} else {
		app.table_drag_coordinate(layout, focus.axes, x, y) or { return false }
	}
	if !bounds.contains(grab) { return false }
	app.table_block_drag = TableBlockDrag{ source: app.source, position: focus.position, bounds: bounds,
		selection: selection, grab: grab, start: point, copy: copy, fill: fill }
	return true
}

fn (mut app Desktop) update_table_block_drop(frame ui.Rect, point TableMenuPointer, copy bool) {
	mut drag := app.table_block_drag or { return }
	grid := drag.grid or { return }
	previous := drag.drop
	drag.copy = copy
	drag.drop = none
	defer { app.table_block_drag = drag }
	layout := app.reader_display_layout(frame)
	focus := app.table_axis_focus(layout) or { return }
	if focus.position != drag.position { return }
	x := math.clamp(point.x - frame.x, 0.0, frame.width - 1) - reader_inset(frame.width) + app.horizontal_offset()
	y := math.clamp(point.y - frame.y, 0.0, frame.height - 1) + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	at := app.table_drag_coordinate(layout, focus.axes, x, y) or { return }
	if drag.fill {
		fill := grid_fill_toward(drag.bounds, at) or { return }
		if old := previous {
			if plan := old.fill {
				if plan.target == fill.target && plan.rows == fill.rows { drag.drop = old; return }
			}
		}
		changes := fill.values(&grid) or {
			drag.drop = TableBlockDrop{fill: fill, error: err.msg()}
			return
		}
		drag.drop = TableBlockDrop{fill: fill, changes: changes}
		return
	}
	target := TableCoordinate{at.row - drag.grab.row + drag.bounds.top(), at.col - drag.grab.col + drag.bounds.left()}
	transfer := GridTransfer{source: drag.bounds, target: target, copy: copy}
	if !copy && transfer.row_delta() == 0 && transfer.col_delta() == 0 { return }
	if old := previous {
		if old.transfer.target == target && old.transfer.copy == copy {
			drag.drop = old
			return
		}
	}
	message := validate_table_block_drop(transfer, &grid)
	drag.drop = TableBlockDrop{transfer: transfer, error: message}
}

fn validate_table_block_drop(transfer GridTransfer, grid &Grid) string {
	transfer.formulas(grid) or { return err.msg() }
	return ''
}

fn (app &Desktop) table_block_drag_valid(drag TableBlockDrag) bool {
	return app.source == drag.source && app.table_range_allowed() && !app.review.tracking
		&& same_table_selection(app.table_selection_bookmark(), drag.selection)
}

fn (mut window DesktopWindow) cancel_table_block_drag() {
	window.stop_drag_scroll()
	window.current().table_block_drag = none
	ui.request_refresh()
}

fn (mut window DesktopWindow) table_block_pointer(phase NativeDocumentDragPhase, point TableMenuPointer, copy bool, fill bool) bool {
	mut app := window.current()
	if phase == .start { return app.begin_table_block_drag(point, copy, fill) }
	if phase == .cancel {
		window.cancel_table_block_drag()
		return true
	}
	mut drag := app.table_block_drag or { return true }
	if !app.table_block_drag_valid(drag) {
		window.cancel_table_block_drag()
		return true
	}
	frame := app.content_frame(ui.bounds())
	if phase == .double_click {
		if drag.grid == none {
			window.cancel_table_block_drag()
			if table_menu_contains(frame, point) { window.double_click_table_fill(mut app, drag, point) }
			app.refresh_visual_at_scroll()
			return true
		}
		return window.table_block_pointer(.end, point, copy, fill)
	}
	if phase == .end && (drag.grid == none || !table_menu_contains(frame, point)) {
		window.cancel_table_block_drag()
		return true
	}
	if drag.grid == none {
		if math.max(math.abs(point.x - drag.start.x), math.abs(point.y - drag.start.y)) < table_axis_drag_threshold {
			return true
		}
		cell := app.table_axis_cell(drag.position) or {
			window.cancel_table_block_drag()
			return true
		}
		drag.grid = read_grid(app.source, drag.position, cell) or {
			window.cancel_table_block_drag()
			return true
		}
		app.table_block_drag = drag
		app.table_insert_hover = ''
	}
	app.update_table_block_drop(frame, point, copy)
	if phase == .end {
		finished := app.table_block_drag or { return true }
		window.cancel_table_block_drag()
		if drop := finished.drop {
			if drop.error != '' {
				app.set_status(.table_operation_failed, drop.error)
			} else if grid := finished.grid {
				window.commit_block_drop(mut app, grid, finished.position, drop) or {
					app.report_table_fill_error(finished.position, err)
				}
			}
		}
	} else {
		dx, dy := app.table_block_scroll_delta(frame, point)
		if dx != 0 || dy != 0 {
			window.schedule_drag_scroll(app.id, point.x, point.y)
		} else {
			window.stop_drag_scroll()
		}
	}
	app.refresh_visual_at_scroll()
	return true
}

fn (app &Desktop) table_block_scroll_delta(frame ui.Rect, point TableMenuPointer) (f64, f64) {
	dx := if app.paged { table_axis_scroll_delta(frame, false, point.x, point.y) } else { 0.0 }
	dy := drag_scroll_delta(frame, point.x, point.y)
	return dx, dy
}

fn (mut window DesktopWindow) tick_table_block_scroll(scroll VisualDragScroll, drag TableBlockDrag) {
	mut app := window.current()
	if scroll.document_id != app.id || drag.grid == none || !app.table_block_drag_valid(drag) {
		window.cancel_table_block_drag()
		return
	}
	frame := app.content_frame(ui.bounds())
	point := TableMenuPointer{scroll.x, scroll.y}
	dx, dy := app.table_block_scroll_delta(frame, point)
	id := ui.text_view_scroll_id(preview_id)
	x, y := app.horizontal_offset(), ui.scroll_offset(id)
	if dx != 0 { ui.scroll_to_horizontal_offset(id, math.max(0, x + dx)) }
	if dy != 0 { ui.scroll_to_offset(id, math.max(0, y + dy)) }
	app.preview_y = ui.scroll_offset(id)
	if math.abs(app.horizontal_offset() - x) < 0.5 && math.abs(app.preview_y - y) < 0.5 {
		window.stop_drag_scroll()
		return
	}
	app.update_table_block_drop(frame, point, drag.copy)
	app.refresh_visual_at_scroll()
	window.drag_scroll.timer = ui.after(0.035, tick_drag_scroll)
	$if desktop_ui_test ? {
		sample_completed_drag_scroll()
	}
}

fn (mut window DesktopWindow) commit_block_drop(mut app Desktop, grid Grid, position int, drop TableBlockDrop) ! {
	mut next := if drop.fill != none { grid.filled(drop.changes)! } else { grid.transferred(drop.transfer)! }
	destination := if fill := drop.fill { fill.selection() } else { drop.transfer.destination() }
	fill_edit := if fill := drop.fill {
		cell := app.table_axis_cell(position) or { return error(tr(.table_fill_boundary)) }
		?TableFillEdit(TableFillEdit{fill: fill, baseline: app.source, position: position, cell: cell})
	} else { none }
	window.commit_grid_batch(mut app, mut next, position, TableAxisSelection{cells: destination}, fill_edit)!
}

fn (mut window DesktopWindow) commit_grid_batch(mut app Desktop, mut grid Grid, position int,
	selection TableAxisSelection, fill ?TableFillEdit) ! {
	batch := TableBatchPaste{
		selection: app.table_selection_bookmark()
		selection_after: selection
		caret: app.editor_selection
		fill: fill
	}
	if grid_has_external_calls(grid.spec.formulas) {
		window.enqueue_grid_calculation(mut app, GridCalculationJob{grid: grid, position: position, batch: batch})
		return
	}
	grid.calculate()!
	edit := batch.grid_result(grid, app.source)!
	if !app.install_table_batch(edit, selection, fill) { return error(tr(.visual_edit_source)) }
}
