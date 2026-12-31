module main

import macos
import ui

fn (mut window DesktopWindow) table_context(event voidptr, hit_id string) bool {
	mut app := window.current()
	if !app.table_range_allowed() || window.about_open || window.settings_open || window.search.visible {
		return false
	}
	frame := app.content_frame(ui.bounds())
	point := TableMenuPointer{C.vmd_context_coordinate(event, false), C.vmd_context_coordinate(event, true)}
	if !table_menu_contains(frame, point) { return false }
	if hit_id.starts_with('table:fill-handle:') {
		window.show_table_fill_options(point)
		return true
	}
	if hit_id.starts_with('size:') || hit_id.starts_with('table:insert:') { return true }
	if hit_id.starts_with('table:axis:') {
		app.handle_table_axis_selection(hit_id)
	} else {
		layout := app.reader_display_layout(frame)
		x := point.x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
		y := point.y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		target := app.table_pointer_seed(layout, x, y) or { return false }
		at := app.table_drag_coordinate(layout, target.axes, x, y) or { return false }
		if !app.table_selection_contains(layout, target.axes, at) {
			app.table_axis_selection = none
			app.visual.selection = VisualSelection{}
			app.search_highlight = none
			if !app.focus_table_coordinate(target.position) { return false }
			app.refresh_visual_at_scroll()
			app.restore_visual_selection()
		}
	}
	position, cell := app.table_menu_target() or { return false }
	lines := table_source_lines(app.source, position, cell) or { return false }
	_, spec := grid_metadata(app.source, lines[0].start) or { return false }
	selection := app.table_selection_bookmark()
	bounds := table_context_bounds(cell, selection)
	can_write := !app.review.tracking
	mut items := table_context_items(cell, spec, bounds, selection, can_write)
	if fill := app.active_table_fill() {
		items << ui.MenuItem{separator: true}
		items << ui.MenuItem{title: tr(.table_fill_options), items: app.table_fill_items(fill)}
	}
	menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
	defer { macos.release(menu) }
	mut actions := []string{}
	append_native_menu_commands(menu, items, mut actions)
	id, source := app.id, app.source
	choice := C.vmd_run_workspace_menu(ui.native_window_handle(), menu, point.x, point.y)
	if choice <= 0 || choice > actions.len { return true }
	if window.current().id != id || app.source != source || !app.editing_surface()
		|| !same_table_selection(selection, app.table_selection_bookmark()) {
		return true
	}
	action := actions[choice - 1]
	if action.starts_with('table-fill-option:') {
		window.apply_table_fill_option(action)
		return true
	}
	window.perform_table_context_action(action, position, cell, bounds, selection, lines) or {
		app.set_status(.table_operation_failed, err.msg())
		ui.refresh()
	}
	return true
}

fn (app &Desktop) table_selection_contains(layout ui.TextViewLayout, axes TableAxes, at TableCoordinate) bool {
	selected := app.active_table_axis_selection() or { return false }
	focus := app.table_axis_focus(layout) or { return false }
	if focus.axes.frame != axes.frame { return false }
	cell := app.table_axis_cell(selected.position) or { return false }
	bounds := selected.bounds(cell)
	return at.row >= bounds.top() && at.row <= bounds.bottom()
		&& at.col >= bounds.left() && at.col <= bounds.right()
}

fn table_context_bounds(cell VisualTableCell, selection ?TableAxisSelection) TableCellRange {
	if selected := selection { return selected.bounds(cell) }
	at := TableCoordinate{cell.row, cell.column}
	return TableCellRange{at, at}
}

fn table_protected_cells(spec GridSpec, bounds TableCellRange) bool {
	for name, _ in spec.formulas {
		r, c := grid_coords(name) or { return true }
		if r in bounds.top() .. bounds.bottom() + 1 && c in bounds.left() .. bounds.right() + 1 {
			return true
		}
	}
	return spec.spans.any(it.r <= bounds.bottom() && it.r + it.down > bounds.top()
		&& it.c <= bounds.right() && it.c + it.across > bounds.left())
}

fn table_context_items(cell VisualTableCell, spec GridSpec, bounds TableCellRange, selection ?TableAxisSelection, can_write bool) []ui.MenuItem {
	mut items := [
		ui.MenuItem{id: 'copy', title: tr(.table_copy_contents)},
		ui.MenuItem{separator: true},
		ui.MenuItem{id: 'all', title: tr(.table_select_all), enabled: if selected := selection { !selected.whole } else { true }},
	]
	if !can_write { return items }
	items.insert(1, ui.MenuItem{id: 'paste', title: tr(.table_paste_contents)})
	items.insert(2, ui.MenuItem{id: 'clear', title: tr(.table_clear_contents), enabled: !table_protected_cells(spec, bounds)})
	if selection == none {
		mut structure := []ui.MenuItem{}
		for entry in cell.menu_items() {
			op := TableEditAction.from_string(entry.id) or { continue }
			if op == .delete_row { structure << ui.MenuItem{separator: true} }
			structure << ui.MenuItem{id: 'structure:' + entry.id, title: entry.label, enabled: entry.enabled}
		}
		items << ui.MenuItem{title: if (unsafe { desktop }).preferences.chinese() { '行与列' } else { 'Rows and Columns' }, items: structure}
	}
	rows := selection == none || (bounds.left() == 0 && bounds.right() == cell.columns - 1)
	cols := selection == none || (bounds.top() == 0 && bounds.bottom() == cell.rows.len - 1)
	mut moves := []ui.MenuItem{}
	if rows && (bounds.top() > 1 || (bounds.top() == 1 && bounds.bottom() < cell.rows.len - 1)) {
		moves << ui.MenuItem{id: 'up', title: tr(.table_move_rows_up), enabled: bounds.top() > 1}
		moves << ui.MenuItem{id: 'down', title: tr(.table_move_rows_down), enabled: bounds.bottom() < cell.rows.len - 1}
	}
	if cols && (bounds.left() > 0 || bounds.right() < cell.columns - 1) {
		moves << ui.MenuItem{id: 'left', title: tr(.table_move_columns_left), enabled: bounds.left() > 0}
		moves << ui.MenuItem{id: 'right', title: tr(.table_move_columns_right), enabled: bounds.right() < cell.columns - 1}
	}
	if moves.len != 0 {
		items << ui.MenuItem{separator: true}
		items << moves
	}
	if selection == none || (bounds.top() == bounds.bottom() && bounds.left() == bounds.right()) {
		items << ui.MenuItem{separator: true}
		items << ui.MenuItem{id: 'formula', title: tr(.table_set_formula)}
		items << ui.MenuItem{id: 'dependencies', title: tr(.formula_dependencies)}
		if (unsafe { desktop }).current().active_grid_failure() != none {
			items << ui.MenuItem{id: 'diagnostics', title: tr(.formula_diagnostics)}
		}
	}
	items << ui.MenuItem{separator: true}
	items << ui.MenuItem{id: 'properties', title: tr(.table_properties_data)}
	return items
}

fn (mut window DesktopWindow) perform_table_context_action(action string, position int, cell VisualTableCell,
	bounds TableCellRange, selection ?TableAxisSelection, lines []TableSourceLine) ! {
	mut app := window.current()
	if action == 'all' {
		app.select_entire_table(position, cell)
		app.refresh_visual_at_scroll()
		focus_document_preview()
		return
	}
	if action == 'copy' {
		text := app.table_selection_text(bounds, cell, lines) or { return }
		ok := ui.set_clipboard_text(text)
		app.set_status(if ok { .copied } else { .copy_failed }, '')
		ui.refresh()
		return
	}
	if !app.table_range_allowed() || app.review.tracking { return }
	if action.starts_with('structure:') {
		if selection != none { return }
		op := TableEditAction.from_string(action.all_after('structure:')) or { return }
		if !cell.permits(op) { return }
		before := app.source
		app.capture_view()
		if before != app.source { return }
		if !app.apply_table_edit(position, cell, op) { return error(tr(.visual_edit_source)) }
		app.visual.selection = VisualSelection{}
		app.refresh_visual_at_scroll()
		app.restore_visual_selection()
		app.reveal_visual_caret()
		return
	}
	match action {
		'paste' { window.paste_table_rectangle(ui.clipboard_text() or { return }) }
		'clear' { window.paste_table_rectangle('""') }
		'formula' { window.edit_grid(position, cell, true)! }
		'dependencies' { window.show_grid_dependencies(position, cell)! }
		'diagnostics' { window.show_grid_diagnostics()! }
		'properties' { window.edit_grid(position, cell, false)! }
		'up', 'down', 'left', 'right' {
			row := action in ['up', 'down']
			if selection != none && ((row && (bounds.left() != 0 || bounds.right() != cell.columns - 1))
				|| (!row && (bounds.top() != 0 || bounds.bottom() != cell.rows.len - 1))) {
				return error(tr(.table_move_boundary))
			}
			move := GridMove{
				row: row
				first: if row { bounds.top() } else { bounds.left() }
				last: if row { bounds.bottom() } else { bounds.right() }
				step: if action in ['up', 'left'] { -1 } else { 1 }
			}
			app.move_table_cells(position, cell, move, selection)!
		}
		else {}
	}
}

fn (mut app Desktop) move_table_cells(position int, cell VisualTableCell, move GridMove,
	selection ?TableAxisSelection) ! {
	grid := read_grid(app.source, position, cell)!
	permutation := move.permutation(if move.row { grid.spec.rows } else { grid.spec.cols })!
	next := grid.reordered(permutation)!
	anchor := permutation.coordinate(TableCoordinate{cell.row, cell.column})!
	moved := if selected := selection { ?TableAxisSelection(permutation.selection(selected)!) } else { none }
	source, caret := next.store(app.source, anchor.row, anchor.col)!
	raw := next.cells[anchor.row][anchor.col]
	edit := TableEditResult{ source: source, caret: caret, blank: raw == '', cell_end: caret + raw.len }
	if !app.install_table_batch(edit, moved, none) { return error(tr(.visual_edit_source)) }
}
