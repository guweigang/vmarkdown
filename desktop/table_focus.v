module main

import math
import ui

struct TableAxisMark {
	index    int
	position f64
}

struct TableAxes {
	frame   ui.Rect
	columns []TableAxisMark
	rows    []TableAxisMark
}

// The logical borders remain available for tables with hidden grid lines.
// Their indices also survive page projection and zoom.
fn table_axes_at(layout ui.TextViewLayout, x f64, y f64) ?TableAxes {
	for edge in layout.items {
		f := edge.frame
		if edge.kind != .fill || edge.grid_col != 0 || edge.container != -1
			|| x < f.x || y < f.y || y >= f.y + f.height {
			continue
		}
		mut columns := []TableAxisMark{}
		for item in layout.items {
			r := item.frame
			if item.kind == .fill && item.grid_col >= 0 && item.container == -1
				&& r.y == f.y && r.height == f.height && r.x >= f.x {
				columns << TableAxisMark{item.grid_col, r.x}
			}
		}
		columns.sort(a.position < b.position)
		if columns.len < 2 || x >= columns.last().position { continue }
		right := columns.last().position
		// The row border includes the final rail. That logical unit grows
		// to two points at 200% zoom, even though the stroke stays one point.
		mut rows := []TableAxisMark{}
		for item in layout.items {
			r := item.frame
			if item.kind == .fill && item.grid_row >= 0 && item.container == -1
				&& r.x == f.x && math.abs(r.width - (right - f.x)) < 2.1
				&& r.y >= f.y - 1 && r.y <= f.y + f.height + 1 {
				rows << TableAxisMark{item.grid_row, r.y}
			}
		}
		rows.sort(a.position < b.position)
		return TableAxes{ frame: ui.rect(f.x, f.y, right - f.x, f.height), columns: columns, rows: rows }
	}
	return none
}

fn table_axis_index(marks []TableAxisMark, position f64) ?int {
	if marks.len < 2 { return none }
	for i in 0 .. marks.len - 1 {
		if position >= marks[i].position && position < marks[i + 1].position {
			return i
		}
	}
	return none
}

fn table_focus_targets(layout ui.TextViewLayout, inset f64, top f64, height f64) []ui.Element {
	mut targets := []ui.Element{}
	for i, item in layout.items {
		f := item.frame
		if item.kind != .fill || item.grid_col != 0 || item.container != -1
			|| f.y >= top + height || f.y + f.height <= top {
			continue
		}
		axes := table_axes_at(layout, f.x + 1, f.y + math.min(1.0, f.height / 2)) or { continue }
		// The native editor and resize grips are layered above this target.
		// The rest of the grid, including row padding, shares one hit view.
		r := axes.frame
		targets << ui.draggable_view('${selection_hit_id}:table:${i}',
			ui.rect(inset + r.x, r.y, r.width, r.height), ui.BoxStyle{ transparent: true }, [])
	}
	return targets
}

fn table_focus_cell_frame(layout ui.TextViewLayout, x f64, y f64) ?ui.Rect {
	axes := table_axes_at(layout, x, y)?
	col := table_axis_index(axes.columns, x)?
	row := table_axis_index(axes.rows, y)?
	left := axes.columns[col].position
	top := axes.rows[row].position
	for item in layout.items {
		r := item.frame
		if item.grid_band && item.container == -1 && x >= r.x && x < r.x + r.width
			&& y >= r.y && y < r.y + r.height {
			return r
		}
	}
	return ui.rect(left, top, axes.columns[col + 1].position - left, axes.rows[row + 1].position - top)
}

fn table_focus_pointer_item(layout ui.TextViewLayout, blocks []VisualBlock, x f64, y f64) ?ui.TextViewItem {
	cell := table_focus_cell_frame(layout, x, y)?
	mut match_index := -1
	mut dy := math.inf(1)
	mut dx := math.inf(1)
	for i, item in layout.items {
		if item.kind != .text || item.container != -1 { continue }
		line := layout.lines[item.line] or { continue }
		f := line.frame
		mid_y := f.y + f.height / 2
		if mid_y < cell.y || mid_y >= cell.y + cell.height
			|| f.x + f.width <= cell.x || f.x >= cell.x + cell.width {
			continue
		}
		if item.alt != visual_blank_id && !item.alt.starts_with(empty_table_hit_prefix) {
			if !is_visual_navigation_text(item) { continue }
			index := visual_navigation_block(blocks, item) or { continue }
			if blocks[index].kind != .table_cell { continue }
		}
		vertical := math.max(0, math.max(f.y - y, y - f.y - f.height))
		horizontal := math.max(0, math.max(item.text_x - x, x - item.text_x - item.advance))
		if vertical < dy || (vertical == dy && horizontal < dx) {
			match_index = i
			dy = vertical
			dx = horizontal
		}
	}
	return layout.items[match_index] or { none }
}

fn (app &Desktop) editing_table_cell() bool {
	if app.mode != .edit { return false }
	if blank := app.current_blank() { return blank.kind == .table_cell }
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	return block.kind == .table_cell
}

const table_column_label_height = 18.0
const table_row_label_width = 18.0

fn table_row_label_left(table_left f64) f64 {
	return table_left - table_row_label_width
}

struct TableAxisFocus {
	axes     TableAxes
	position int
	row      int
	column   int
}

fn table_axis_focus_for_item(layout ui.TextViewLayout, item ui.TextViewItem, source_position int) ?TableAxisFocus {
	line := layout.lines[item.line] or { return none }
	x := line.frame.x + math.min(1.0, line.frame.width / 2)
	y := line.frame.y + line.frame.height / 2
	axes := table_axes_at(layout, x, y)?
	row := table_axis_index(axes.rows, y)?
	col := table_axis_index(axes.columns, x)?
	return TableAxisFocus{ axes: axes, position: source_position, row: axes.rows[row].index, column: axes.columns[col].index }
}

fn (app &Desktop) table_axis_focus(layout ui.TextViewLayout) ?TableAxisFocus {
	blank := app.current_blank()
	block := app.preview.visual_blocks[app.visual.active] or { VisualBlock{} }
	range := app.visual.selection.range()
	editing_cell := if b := blank { b.kind == .table_cell } else { block.kind == .table_cell }
	if !editing_cell && range == none { return none }
	mut fallback := ?TableAxisFocus(none)
	for item in layout.items {
		if item.kind != .text || item.container != -1 { continue }
		if b := blank {
			if b.kind == .table_cell && item.alt == visual_blank_id {
				if focus := table_axis_focus_for_item(layout, item, b.offset) { return focus }
			}
		}
		if item.rendered_start < 0 || item.rendered_end <= item.rendered_start { continue }
		if blank == none && block.kind == .table_cell && item.rendered_start >= block.range.start
			&& item.rendered_end <= block.range.end {
			if focus := table_axis_focus_for_item(layout, item, block.spans[0].source_start) {
				return focus
			}
		}
		if selected := range {
			if fallback == none && item.rendered_start < selected.end && item.rendered_end > selected.start {
				index := visual_navigation_block(app.preview.visual_blocks, item) or { continue }
				cell := app.preview.visual_blocks[index]
				if cell.kind == .table_cell {
					fallback = table_axis_focus_for_item(layout, item, cell.spans[0].source_start)
				}
			}
		}
	}
	return fallback
}

struct TableAxisHighlights {
	rows    map[int]bool
	columns map[int]bool
}

fn (app &Desktop) table_axis_highlights(layout ui.TextViewLayout, focus TableAxisFocus) TableAxisHighlights {
	if selected := app.active_table_axis_selection() {
		if rect := selected.cells {
			mut rows := map[int]bool{}
			mut cols := map[int]bool{}
			for row in rect.top() .. rect.bottom() + 1 { rows[row] = true }
			for col in rect.left() .. rect.right() + 1 { cols[col] = true }
			return TableAxisHighlights{ rows: rows, columns: cols }
		}
		return if selected.row {
			TableAxisHighlights{ rows: {
				selected.index: true
			} }
		} else {
			TableAxisHighlights{ columns: {
				selected.index: true
			} }
		}
	}
	mut rows := {
		focus.row: true
	}
	mut columns := {
		focus.column: true
	}
	if selected := app.rendered_selection() {
		for item in layout.items {
			if item.kind != .text || item.container != -1 || item.rendered_start < 0
				|| item.rendered_start >= selected.end || item.rendered_end <= selected.start {
				continue
			}
			line := layout.lines[item.line] or { continue }
			x := line.frame.x + math.min(1.0, line.frame.width / 2)
			y := line.frame.y + line.frame.height / 2
			r := focus.axes.frame
			if x < r.x || x >= r.x + r.width || y < r.y || y >= r.y + r.height { continue }
			row := table_axis_index(focus.axes.rows, y) or { continue }
			col := table_axis_index(focus.axes.columns, x) or { continue }
			rows[focus.axes.rows[row].index] = true
			columns[focus.axes.columns[col].index] = true
		}
	}
	return TableAxisHighlights{ rows: rows, columns: columns }
}

struct TableAxisFragment {
	page   int
	top    f64
	bottom f64
}

fn (app &Desktop) table_axis_fragments(axes TableAxes, top f64, bottom f64) []TableAxisFragment {
	start := axes.frame.y
	end := start + axes.frame.height
	if end < top || start > bottom { return [] }
	if !app.paged {
		return [TableAxisFragment{ top: start, bottom: end }]
	}
	sheets := app.sheets
	stride := math.ceil(sheets.height) + sheet_gap
	first := math.max(0, int(math.max(top, start) / stride))
	last := math.min(sheets.count - 1, int(math.min(bottom, end) / stride))
	if last < first { return [] }
	mut fragments := []TableAxisFragment{}
	for page in first .. last + 1 {
		body_top := sheets.origin(page) + sheets.top
		upper := math.max(start, body_top)
		lower := math.min(end, body_top + sheets.body_height)
		if lower > upper {
			fragments << TableAxisFragment{ page: page, top: upper, bottom: lower }
		}
	}
	return fragments
}

fn (app &Desktop) table_focus_labels(layout ui.TextViewLayout, inset f64, theme ui.ComponentTheme, viewport ...f64) []ui.Element {
	if !app.editing_surface() || app.visual.selection.pressed { return [] }
	focus := app.table_axis_focus(layout) or { return [] }
	axes := focus.axes
	active := app.table_axis_highlights(layout, focus)
	selection := app.active_table_axis_selection()
	height := viewport[0] or { layout.height }
	top := app.preview_y - height
	bottom := app.preview_y + height * 2
	mut controls := []ui.Element{}
	for part in app.table_axis_fragments(axes, top, bottom) {
		rail := table_column_rail(layout, axes, part.top)
		corner := table_corner_frame(axes, rail, inset)
		if rail.height >= 8 && corner.x >= 0 {
			id := 'table:axis:all:${focus.position}:0:${part.page}'
			active_corner := if selected := selection { selected.whole } else { false }
			title := tr(.table_select_all)
			controls << ui.with_tooltip(ui.Element{
				...ui.button(id, '▦', corner, table_axis_style(true, active_corner, theme),
					ui.TextStyle{size: 10, bold: active_corner, color: if active_corner {theme.primary} else {theme.muted_foreground}, align: .center, valign: .middle})
				accessibility_label: title
			}, title + if (unsafe { desktop }).preferences.chinese() { ' · 右键查看表格操作' } else { ' · Right-click for table actions' })
		}
		for i in 0 .. axes.columns.len - 1 {
			mark := axes.columns[i]
			left := inset + mark.position
			width := axes.columns[i + 1].position - mark.position
			label := grid_address(0, mark.index).trim_right('1')
			if rail.height >= 8 {
				controls << table_axis_button(focus.position, part.page, mark.index, false, label,
					ui.rect(left, rail.y, width, rail.height), active.columns[mark.index], theme)
			}
			if selected := selection {
				if selected.cells == none && !selected.row && selected.index == mark.index {
					controls << table_axis_band(ui.rect(left, part.top, width, part.bottom - part.top), theme)
				}
			}
		}
		rows_top := if part.top > axes.frame.y { table_axis_repeated_header_bottom(layout, axes, part.top) } else { part.top }
		if rows_top > part.top {
			if selected := selection {
				if selected.cells == none && selected.row && selected.index == 0 {
					controls << table_axis_band(ui.rect(inset + axes.frame.x, part.top, axes.frame.width, rows_top - part.top), theme)
				}
			}
			controls << table_row_axis_elements(focus.position, part.page, 0, inset + axes.frame.x,
				part.top, rows_top, active.rows[0], theme)
		}
		if selected := selection {
			if rect := selected.cells {
				left := axes.columns[rect.left()] or { continue }
				right := axes.columns[rect.right() + 1] or { continue }
				if rect.top() == 0 && rows_top > part.top {
					controls << table_axis_band(ui.rect(inset + left.position, part.top, right.position - left.position, rows_top - part.top), theme)
				}
				mut upper := math.inf(1)
				mut lower := 0.0
				for i in 0 .. axes.rows.len - 1 {
					mark := axes.rows[i]
					if mark.index >= rect.top() && mark.index <= rect.bottom() {
						upper = math.min(upper, mark.position)
						lower = math.max(lower, axes.rows[i + 1].position)
					}
				}
				upper = math.max(rows_top, upper)
				lower = math.min(part.bottom, lower)
				if lower > upper {
					controls << table_axis_band(ui.rect(inset + left.position, upper, right.position - left.position, lower - upper), theme)
				}
			}
		}
		for i in 0 .. axes.rows.len - 1 {
			mark := axes.rows[i]
			next := axes.rows[i + 1].position
			upper := math.max(mark.position, rows_top)
			lower := math.min(next, part.bottom)
			if lower <= upper || lower < top || upper > bottom { continue }
			if selected := selection {
				if selected.cells == none && selected.row && selected.index == mark.index {
					controls << table_axis_band(ui.rect(inset + axes.frame.x, upper, axes.frame.width, lower - upper), theme)
				}
			}
			controls << table_row_axis_elements(focus.position, part.page, mark.index, inset + axes.frame.x,
				upper, lower, active.rows[mark.index], theme)
		}
		// Each row starts with the same stroke as its grid row. Continue
		// the table's closing line separately at the last logical boundary.
		if last := axes.rows[axes.rows.len - 1] {
			if last.position > rows_top && last.position <= part.bottom
				&& last.position >= top && last.position <= bottom {
				controls << ui.view('table-row-rail-end:${focus.position}:${part.page}',
					ui.rect(table_row_label_left(inset + axes.frame.x), last.position, table_row_label_width, 1),
					ui.BoxStyle{ bg: ui.text_view_colors(theme).border }, [])
			}
		}
	}
	return controls
}

fn table_column_rail(layout ui.TextViewLayout, axes TableAxes, bottom f64) ui.Rect {
	mut top := math.max(0.0, bottom - table_column_label_height)
	// The rail is an editing overlay. Fit it into the available gap even at
	// reduced page zoom so it never paints over the paragraph above the grid.
	left := table_row_label_left(axes.frame.x)
	right := axes.frame.x + axes.frame.width + table_insert_size / 2
	for item in layout.items {
		r := item.frame
		if r.y >= bottom || r.y + r.height + table_insert_dot_size / 2 <= top || item.container >= 0 { continue }
		x, width := if item.kind == .text { item.text_x, item.advance } else if item.kind in [.image, .container] {
			r.x, r.width
		} else { continue }
		if x < right && x + width > left {
			top = math.min(bottom, r.y + r.height + table_insert_dot_size / 2)
		}
	}
	return ui.rect(axes.frame.x, top, axes.frame.width, bottom - top)
}

fn table_corner_frame(axes TableAxes, rail ui.Rect, inset f64) ui.Rect {
	return ui.rect(table_row_label_left(inset + axes.frame.x),
		rail.y, table_row_label_width, rail.height)
}

fn table_axis_repeated_header_bottom(layout ui.TextViewLayout, axes TableAxes, top f64) f64 {
	for header in layout.items {
		r := header.frame
		if header.role == .table_header && header.grid_height == 0 && header.container == -1
			&& math.abs(r.x - 1 - axes.frame.x) <= 1.1 && math.abs(r.y - 1 - top) <= 1.1
			&& math.abs(r.width + 1 - axes.frame.width) <= 1.1 {
			return r.y + r.height
		}
	}
	return top
}

fn table_row_axis_elements(position int, page int, row int, left f64, top f64, bottom f64,
	active bool, theme ui.ComponentTheme) []ui.Element {
	frame := ui.rect(table_row_label_left(left), top, table_row_label_width, bottom - top)
	if frame.height >= 5 {
		return [table_axis_button(position, page, row, true, (row + 1).str(), frame, active, theme)]
	}
	return [ui.view('', frame, table_axis_style(true, active, theme), [])]
}

fn table_axis_style(row bool, active bool, theme ui.ComponentTheme) ui.BoxStyle {
	return ui.BoxStyle{
		bg: if active { theme.primary } else { theme.muted }
		opacity: if active { 0.20 } else { 1.0 }
		border_color: if row { ui.text_view_colors(theme).border } else { theme.border }
		border_left: if row { 1.0 } else { 0.0 }
		border_top: 1.0
		border_right: if row { 0.0 } else { 1.0 }
	}
}

fn table_axis_band(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	return ui.view('', frame, ui.BoxStyle{ bg: theme.primary, opacity: 0.17 }, [])
}

fn table_axis_button(position int, page int, index int, row bool, label string, frame ui.Rect,
	active bool, theme ui.ComponentTheme) ui.Element {
	id := 'table:axis:${if row { 'row' } else { 'column' }}:${position}:${index}:${page}'
	title := tr(if row { UiText.table_select_row } else { UiText.table_select_column }).replace('{mark}', label)
	return ui.with_tooltip(ui.Element{
		...ui.button(id, label, frame, table_axis_style(row, active, theme),
			ui.TextStyle{
				color:  if active { theme.primary } else { theme.muted_foreground }
				size:   math.min(10.0, frame.height - 1)
				align:  .center
				valign: .middle
				bold:   active
			})
		accessibility_label: title
	}, title + if (unsafe { desktop }).preferences.chinese() { ' · 拖动排序' } else { ' · Drag to reorder' })
}
