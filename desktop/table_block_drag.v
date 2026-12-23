module main

import math
import ui

const table_block_edge_size = 5.0

struct TableBlockRegion {
	page int
	frame ui.Rect
}

struct TableBlockDrop {
	transfer GridTransfer
	fill ?GridFill
	changes []GridFillValue
	error string
}

struct TableBlockDrag {
	source string
	position int
	selection ?TableAxisSelection
	fill bool
	bounds TableCellRange
	grab TableCoordinate
	start TableMenuPointer
mut:
	grid ?Grid
	copy bool
	drop ?TableBlockDrop
}

fn (app &Desktop) table_block_regions(layout ui.TextViewLayout, axes TableAxes, range TableCellRange,
	inset f64, height f64) []TableBlockRegion {
	top := math.max(0, range.top())
	bottom := math.min(axes.rows.len - 2, range.bottom())
	left := math.max(0, range.left())
	right := math.min(axes.columns.len - 2, range.right())
	if bottom < top || right < left { return [] }
	upper := axes.rows[top].position
	lower := axes.rows[bottom + 1].position
	x := inset + axes.columns[left].position
	width := axes.columns[right + 1].position - axes.columns[left].position
	mut regions := []TableBlockRegion{}
	for part in app.table_axis_fragments(axes, app.preview_y - height, app.preview_y + 2 * height) {
		body := if part.top > axes.frame.y { table_axis_repeated_header_bottom(layout, axes, part.top) } else { part.top }
		y := math.max(upper, body)
		end := math.min(lower, part.bottom)
		if end > y && width > 0 {
			regions << TableBlockRegion{page: part.page, frame: ui.rect(x, y, width, end - y)}
		}
	}
	return regions
}

fn table_block_edges(r ui.Rect, thickness f64) []ui.Rect {
	w := math.min(thickness, r.width / 2)
	h := math.min(thickness, r.height / 2)
	return [
		ui.rect(r.x, r.y, r.width, h),
		ui.rect(r.x, r.y + r.height - h, r.width, h),
		ui.rect(r.x, r.y + h, w, r.height - 2 * h),
		ui.rect(r.x + r.width - w, r.y + h, w, r.height - 2 * h),
	]
}

fn (app &Desktop) table_block_handles(layout ui.TextViewLayout, inset f64, height f64, theme ui.ComponentTheme) []ui.Element {
	if app.review.tracking || app.table_range_drag != none
		|| app.table_axis_drag != none || app.table_block_drag != none { return [] }
	selected := app.active_table_axis_selection() or { return [] }
	bounds := selected.cells or { return [] }
	if selected.whole || bounds.top() == 0 { return [] }
	focus := app.table_axis_focus(layout) or { return [] }
	mut elements := []ui.Element{}
	for region in app.table_block_regions(layout, focus.axes, bounds, inset, height) {
		strokes := table_block_edges(region.frame, 1.5)
		for i, edge in table_block_edges(region.frame, table_block_edge_size) {
			if edge.height < 1 { continue }
			stroke := strokes[i]
			id := 'table:block-edge:${region.page}:${i}'
			elements << ui.with_tooltip(ui.draggable_view_with_cursor(id, edge, ui.BoxStyle{transparent: true},
				'pointing_hand', [ui.view('', ui.rect(stroke.x - edge.x, stroke.y - edge.y,
					math.min(stroke.width, edge.width), math.min(stroke.height, edge.height)),
					ui.BoxStyle{bg: theme.primary}, [])]), tr(.table_transfer_grip))
		}
	}
	return elements
}

fn (drop TableBlockDrop) range() TableCellRange {
	if fill := drop.fill { return fill.target }
	return drop.transfer.destination()
}

fn (app &Desktop) fill_source(focus TableAxisFocus) ?TableCellRange {
	if selected := app.active_table_axis_selection() {
		if selected.whole { return none }
		bounds := selected.cells?
		if bounds.top() == 0 { return none }
		return bounds
	}
	if !app.editing_table_cell() || focus.row == 0 || app.rendered_selection() != none { return none }
	at := TableCoordinate{focus.row, focus.column}
	return TableCellRange{at, at}
}

fn (app &Desktop) table_fill_handle(layout ui.TextViewLayout, inset f64, height f64, theme ui.ComponentTheme) []ui.Element {
	if !app.editing_surface() || app.review.tracking || app.visual.selection.pressed
		|| app.table_range_drag != none || app.table_axis_drag != none || app.table_block_drag != none { return [] }
	focus := app.table_axis_focus(layout) or { return [] }
	bounds := app.fill_source(focus) or { return [] }
	// A logical row border can be projected at the start of the next page.
	// The handle belongs to the last portion of the selected rows that is actually drawn.
	regions := app.table_block_regions(layout, focus.axes, bounds, inset, math.max(height, layout.height))
	region := regions[regions.len - 1] or { return [] }
	r := region.frame
	if r.y + r.height < app.preview_y - height || r.y + r.height > app.preview_y + 2 * height { return [] }
	return [ui.with_tooltip(ui.draggable_view_with_cursor('table:fill-handle:${region.page}',
		ui.rect(r.x + r.width - 10, r.y + r.height - 10, 11, 11),
		ui.BoxStyle{transparent: true}, 'crosshair',
		[ui.view('', ui.rect(1, 1, 10, 10), ui.BoxStyle{bg: theme.background}, [
			ui.view('', ui.rect(1, 1, 8, 8), ui.BoxStyle{bg: theme.primary}, [])
		])]), tr(.table_fill_handle))]
}

fn (app &Desktop) table_block_preview(layout ui.TextViewLayout, inset f64, height f64, theme ui.ComponentTheme) []ui.Element {
	drag := app.table_block_drag or { return [] }
	drop := drag.drop or { return [] }
	focus := app.table_axis_focus(layout) or { return [] }
	color := if drop.error == '' { theme.primary } else { theme.danger }
	mut elements := []ui.Element{}
	for region in app.table_block_regions(layout, focus.axes, drop.range(), inset, height) {
		r := region.frame
		if drop.fill != none {
			elements << ui.view('table-fill-preview:${region.page}', r, ui.BoxStyle{bg: color, opacity: 0.12}, [])
		}
		for i, edge in table_block_edges(r, 2) {
			elements << ui.view('table-block-preview:${region.page}:${i}', edge, ui.BoxStyle{bg: color}, [])
		}
		if drop.transfer.copy && drop.error == '' {
			elements << ui.label('table-block-copy:${region.page}', '+', ui.rect(r.x, r.y, 18, 18),
				ui.TextStyle{size: 15, color: color, bold: true, align: .center})
		}
	}
	return elements
}

struct TableFillEdit {
	fill      GridFill
	mode      GridFillMode
	baseline  string
	position  int
	cell      VisualTableCell
	result    string
	selection ?TableAxisSelection
}
