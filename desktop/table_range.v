module main

import math
import ui

struct TableCoordinate {
	row int
	col int
}

struct TableCellRange {
	anchor TableCoordinate
	end    TableCoordinate
}

fn (r TableCellRange) top() int { return math.min(r.anchor.row, r.end.row) }
fn (r TableCellRange) bottom() int { return math.max(r.anchor.row, r.end.row) }
fn (r TableCellRange) left() int { return math.min(r.anchor.col, r.end.col) }
fn (r TableCellRange) right() int { return math.max(r.anchor.col, r.end.col) }

fn (s TableAxisSelection) bounds(cell VisualTableCell) TableCellRange {
	if range := s.cells { return range }
	if s.row {
		return TableCellRange{TableCoordinate{s.index, 0}, TableCoordinate{s.index, cell.columns - 1}}
	}
	return TableCellRange{TableCoordinate{0, s.index}, TableCoordinate{cell.rows.len - 1, s.index}}
}

struct TableRangeDrag {
	source   string
	position int
	axes     TableAxes
	anchor   TableCoordinate
}

fn (app &Desktop) table_range_allowed() bool {
	return app.editing_surface() && app.object_drag == none
		&& app.table_menu == none && app.visual.pending_lines == 0 && !visual_has_marked_text()
}

fn (app &Desktop) table_pointer_seed(layout ui.TextViewLayout, x f64, y f64) ?TableRangeDrag {
	if !app.table_range_allowed() { return none }
	item := table_focus_pointer_item(layout, app.preview.visual_blocks, x, y)?
	mut at := -1
	if item.alt.starts_with(empty_table_hit_prefix) {
		at = item.alt.all_after(empty_table_hit_prefix).int()
	} else if item.alt == visual_blank_id {
		blank := app.current_blank()?
		at = blank.offset
	} else {
		block := app.preview.visual_blocks[visual_navigation_block(app.preview.visual_blocks, item)?]
		at = block.spans[0].source_start
	}
	focus := table_axis_focus_for_item(layout, item, at)?
	return TableRangeDrag{ source: app.source, position: at, axes: focus.axes,
		anchor: TableCoordinate{focus.row, focus.column} }
}

// Hit-test in the original table's coordinates, excluding the page margins
// and the display-only copy of its header.
fn (app &Desktop) table_drag_coordinate(lay ui.TextViewLayout, axes TableAxes, x f64, y f64) ?TableCoordinate {
	row := table_axis_index(axes.rows, y)?
	col := table_axis_index(axes.columns, x)?
	if app.paged {
		s := app.sheets
		page := int(math.max(0, y - sheet_gap) / (math.ceil(s.height) + sheet_gap))
		top := s.origin(page) + s.top
		if y < top || y >= top + s.body_height { return none }
		if top > axes.frame.y && y < table_axis_repeated_header_bottom(lay, axes, top) { return none }
	}
	return TableCoordinate{axes.rows[row].index, axes.columns[col].index}
}

fn (mut app Desktop) start_table_range(drag TableRangeDrag, end TableCoordinate) bool {
	before := app.source
	if before != drag.source { return false }
	// A drag may start in an inactive empty cell or in row padding.
	if !app.focus_table_coordinate(drag.position) { return false }
	position, _ := app.table_menu_target() or { return false }
	app.visual.selection = VisualSelection{}
	app.table_insert_hover = ''
	app.search_highlight = none
	app.review.target = none
	app.table_axis_selection = TableAxisSelection{ source: before, position: position,
		cells: TableCellRange{drag.anchor, end} }
	focus_document_preview()
	return true
}

fn (mut app Desktop) focus_table_coordinate(position int) bool {
	if cell := visual_table_cell(app.source, position) {
		if app.editing_table_cell() {
			at, active := app.table_menu_target() or { return app.focus_table_position(position) }
			if active.row == cell.row && active.column == cell.column
				&& markdown_line_start(app.source, position) == markdown_line_start(app.source, at) {
				return true
			}
		}
		return app.focus_table_position(position)
	}
	return app.focus_empty_table_cell(position)
}

fn (mut app Desktop) update_table_range(lay ui.TextViewLayout, x f64, y f64) bool {
	drag := app.table_range_drag or { return false }
	if drag.source != app.source || !app.editing_surface() { return false }
	current := app.active_table_axis_selection()
	end := app.table_drag_coordinate(lay, drag.axes, x, y) or { return current != none }
	if selected := current {
		if range := selected.cells {
			if end != range.end {
				app.table_axis_selection = TableAxisSelection{...selected,
					cells: TableCellRange{range.anchor, end}}
			}
			return true
		}
	}
	return end != drag.anchor && app.start_table_range(drag, end)
}

fn (mut app Desktop) extend_table_range(lay ui.TextViewLayout, x f64, y f64) bool {
	if !app.table_range_allowed() { return false }
	focus := app.table_axis_focus(lay) or { return false }
	end := app.table_drag_coordinate(lay, focus.axes, x, y) or { return false }
	anchor := app.table_range_anchor(TableCoordinate{focus.row, focus.column})
	if !app.start_table_range(TableRangeDrag{source: app.source, position: focus.position, anchor: anchor}, end) {
		return false
	}
	app.refresh_visual_at_scroll()
	focus_document_preview()
	return true
}

fn (app &Desktop) table_range_anchor(fallback TableCoordinate) TableCoordinate {
	if selected := app.active_table_axis_selection() {
		if !selected.whole { if range := selected.cells { return range.anchor } }
	}
	return fallback
}
