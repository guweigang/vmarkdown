module main

import math
import macos
import ui

fn (app &Desktop) active_table_fill() ?TableFillEdit {
	fill := app.table_fill_edit?
	if fill.result != app.source || !app.table_range_allowed() || app.review.tracking
		|| fill.selection == none || app.status == .formula_calculating
		|| !same_table_selection(fill.selection, app.table_selection_bookmark()) {
		return none
	}
	return fill
}

fn (mut window DesktopWindow) double_click_table_fill(mut app Desktop, drag TableBlockDrag, point TableMenuPointer) {
	if !drag.fill || drag.grid != none || app.status == .formula_calculating
		|| math.max(math.abs(point.x - drag.start.x), math.abs(point.y - drag.start.y)) >= table_axis_drag_threshold {
		return
	}
	position := drag.position
	cell := app.table_axis_cell(position) or { return }
	grid := read_grid(app.source, position, cell) or { return }
	fill := grid_fill_down(&grid, drag.bounds) or {
		app.set_status(.table_operation_failed, err.msg())
		return
	}
	changes := fill.values(&grid) or {
		app.set_status(.table_operation_failed, err.msg())
		return
	}
	window.commit_block_drop(mut app, grid, position, TableBlockDrop{ fill: fill, changes: changes }) or {
		app.report_table_fill_error(position, err)
	}
}

fn (app &Desktop) table_fill_items(fill TableFillEdit) []ui.MenuItem {
	target := fill.fill.target
	address := grid_address(target.top(), target.left())
	last := grid_address(target.bottom(), target.right())
	label := if address == last { address } else { address + ':' + last }
	mut items := [ui.MenuItem{ title: label, enabled: false }, ui.MenuItem{ separator: true }]
	for mode in [GridFillMode.automatic, .values, .series, .formulas] {
		title := match mode {
			.automatic { tr(.table_fill_auto) }
			.values { tr(.table_fill_values) }
			.series { tr(.table_fill_series) }
			.formulas { tr(.table_fill_formulas) }
		}
		items << ui.MenuItem{ id: 'table-fill-option:${int(mode)}', title: title, checked: mode == fill.mode }
	}
	return items
}

fn (mut window DesktopWindow) show_table_fill_options(point TableMenuPointer) {
	app := window.current()
	fill := app.active_table_fill() or { return }
	id := app.id
	menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
	defer { macos.release(menu) }
	mut actions := []string{}
	append_native_menu_commands(menu, app.table_fill_items(fill), mut actions)
	choice := C.vmd_run_workspace_menu(ui.native_window_handle(), menu, point.x, point.y)
	if choice > 0 && choice <= actions.len && window.current().id == id && app.source == fill.result {
		window.apply_table_fill_option(actions[choice - 1])
	}
}

fn (mut window DesktopWindow) apply_table_fill_option(action string) {
	mut app := window.current()
	old := app.active_table_fill() or { return }
	index := action.all_after('table-fill-option:').int()
	if index < int(GridFillMode.automatic) || index > int(GridFillMode.formulas) { return }
	mode := unsafe { GridFillMode(index) }
	if mode == old.mode { return }
	window.change_table_fill(mut app, TableFillEdit{ ...old, mode: mode }) or {
		app.report_table_fill_error(old.position, err)
	}
	ui.refresh()
}

fn (mut window DesktopWindow) change_table_fill(mut app Desktop, edit TableFillEdit) ! {
	grid := read_grid(edit.baseline, edit.position, edit.cell)!
	changes := edit.fill.values(&grid, edit.mode)!
	mut next := grid.filled(changes)!
	window.commit_grid_batch(mut app, mut next, edit.position,
		TableAxisSelection{ cells: edit.fill.selection() }, edit)!
}

fn (mut app Desktop) report_table_fill_error(position int, err IError) {
	if err is GridFormulaIssue {
		app.record_grid_refresh_failure(position, err)
	} else {
		app.set_status(.table_operation_failed, err.msg())
	}
}
