module main

import math
import ui

const table_axis_drag_threshold = 6.0

struct TableAxisDrop {
	slot  int
	page  int
	line  f64
	error string
}

struct TableAxisDrag {
	action   string
	source   string
	position int
	index    int
	row      bool
	first    int
	last     int
	x        f64
	y        f64
	selection TableAxisSelection
mut:
	active bool
	spec GridSpec
	drop ?TableAxisDrop
}

fn (drag TableAxisDrag) move_at(slot int) ?GridMove {
	// Slot numbers are boundaries in the original order. Removing the
	// dragged group shifts all of the downstream boundaries to the left.
	if slot >= drag.first && slot <= drag.last + 1 { return none }
	start := if slot > drag.last { slot - (drag.last - drag.first + 1) } else { slot }
	return GridMove{ row: drag.row, first: drag.first, last: drag.last, step: start - drag.first }
}

fn (app &Desktop) axis_drop_at(lay ui.TextViewLayout, axes TableAxes, row bool, x f64, y f64) ?TableAxisDrop {
	if row && (x < axes.frame.x - 24 || x >= axes.frame.x + axes.frame.width) { return none }
	for part in app.table_axis_fragments(axes, y, y + table_column_label_height) {
		if !row {
			if y < part.top - table_column_label_height || y >= part.bottom { continue }
			column := table_axis_index(axes.columns, x) or { return none }
			left, right := axes.columns[column], axes.columns[column + 1]
			mark := if x < (left.position + right.position) / 2 { left } else { right }
			return TableAxisDrop{slot: mark.index, page: part.page, line: mark.position}
		}
		if y < part.top || y >= part.bottom { continue }
		start := if part.top > axes.frame.y { table_axis_repeated_header_bottom(lay, axes, part.top) } else { part.top }
		if y < start { return none }
		for i in 0 .. axes.rows.len - 1 {
			mark, next := axes.rows[i], axes.rows[i + 1]
			upper := math.max(start, mark.position)
			lower := math.min(part.bottom, next.position)
			if y >= upper && y < lower {
				return if y < (upper + lower) / 2 {
					TableAxisDrop{slot: mark.index, page: part.page, line: upper}
				} else {
					TableAxisDrop{slot: next.index, page: part.page, line: lower}
				}
			}
		}
	}
	return none
}

fn (app &Desktop) table_axis_drop_preview(lay ui.TextViewLayout, inset f64, height f64, theme ui.ComponentTheme) []ui.Element {
	drag := app.table_axis_drag or { return [] }
	if !drag.active || app.source != drag.source || !app.editing_surface() { return [] }
	drop := drag.drop or { return [] }
	focus := app.table_axis_focus(lay) or { return [] }
	axes := focus.axes
	color := if drop.error == '' { theme.primary } else { theme.danger }
	if drag.row {
		return [ui.view('table-move-preview:${drop.page}', ui.rect(inset + axes.frame.x - 18,
			drop.line - 1, axes.frame.width + 18, 2), ui.BoxStyle{bg: color}, [])]
	}
	mut markers := []ui.Element{}
	for part in app.table_axis_fragments(axes, app.preview_y - height, app.preview_y + 2 * height) {
		rail := table_column_rail(lay, axes, part.top)
		markers << ui.view('table-move-preview:${part.page}', ui.rect(inset + drop.line - 1,
			rail.y, 2, part.bottom - rail.y), ui.BoxStyle{bg: color}, [])
	}
	return markers
}
