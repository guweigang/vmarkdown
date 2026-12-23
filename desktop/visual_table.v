module main

import math
import ui
import vmarkdown

struct VisualTableCell {
	rows          []vmarkdown.TableRowNode
	row           int
	column        int
	columns       int
	marker_offset int = -1
	marker_size   int
}

// In a GFM table, Return moves down the current column, adding a row when
// there is no row below. The Markdown delimiter row remains part of the header.
fn (mut app Desktop) enter_visual_table(block VisualBlock) bool {
	position := block.spans[0].source_start
	cell := visual_table_cell(app.source, position) or { return false }
	if cell.row+1==cell.rows.len && app.source.contains(grid_prefix) {
		return app.apply_table_edit(position,cell,.row_below)
	}
	return app.advance_visual_table_cell(cell.rows, cell.row, cell.column, cell.columns, position)
}

fn visual_table_cell(source string, position int) ?VisualTableCell {
	ast := vmarkdown.parse_with_options(source, desktop_parse_options) or { return none }
	for visit in ast.find_all(.table) {
		node := visit.node
		if node is vmarkdown.TableNode {
			mut rows := node.head.clone()
			rows << node.body
			for row_index, row in rows {
				for column, cell in row.cells {
					if cell.span.is_valid() && position >= cell.span.start
						&& position < cell.span.end {
						return VisualTableCell{ rows: rows, row: row_index, column: column, columns: node.columns }
					}
				}
			}
		}
	}
	return none
}

fn (app &Desktop) blank_table_cell(blank VisualBlank) ?VisualTableCell {
	// An empty cell has no source span until the same placeholder used by
	// the editor layout is present. Preceding spans keep their byte offsets.
	source := app.source[..blank.offset] + blank.marker + app.source[blank.offset..]
	cell := visual_table_cell(source, blank.offset)?
	return VisualTableCell{ ...cell, marker_offset: blank.offset, marker_size: blank.marker.len }
}

fn (cell VisualTableCell) empty_body_row(line string) bool {
	// The parser can drop surplus cells. Verify the raw row before deleting it.
	prefix := markdown_line_prefix(line)
	return cell.row > 0 && line[prefix.body..].trim(' |\t') == ''
}

fn visual_table_line_end(source string, position int) int {
	end := source.index_after('\n', position) or { source.len }
	return if end > position && source[end - 1] == `\r` { end - 1 } else { end }
}

fn (mut app Desktop) enter_blank_table_cell(blank VisualBlank) bool {
	cell := app.blank_table_cell(blank) or { return false }
	line_end := visual_table_line_end(app.source, blank.offset)
	if next := cell.rows[cell.row + 1] {
		if target := next.cells[cell.column] {
			if target.span.is_valid() {
				return app.focus_table_position(target.span.start - blank.marker.len)
			}
		}
		newline := app.source.index_after('\n', line_end) or { return false }
		start := if cell.row == 0 {
			(app.source.index_after('\n', newline + 1) or { return false }) + 1
		} else {
			newline + 1
		}
		end := visual_table_line_end(app.source, start)
		offset := empty_table_cell_offset(app.source[start..end], cell.column) or { return false }
		return app.focus_empty_table_cell(start + offset)
	}
	line_start := markdown_line_start(app.source, blank.offset)
	if app.source.contains(grid_prefix) && cell.empty_body_row(app.source[line_start..line_end]) {
		return app.apply_table_edit(blank.offset,cell,.delete_row)
	}
	prefix_end := if cell.empty_body_row(app.source[line_start..line_end]) {
		app.source[..line_start].trim_right('\r\n').len
	} else {
		line_end
	}
	line_break := if app.source.contains('\r\n') { '\r\n' } else { '\n' }
	suffix := app.source[line_end..]
	separator := if suffix.len > line_break.len && !suffix.starts_with(line_break.repeat(2)) {
		line_break
	} else {
		''
	}
	head := app.source[..prefix_end] + line_break.repeat(2)
	return app.open_visual_blank(head + separator + suffix, head.len, -1)
}

fn (mut app Desktop) backspace_blank_table_cell(blank VisualBlank) bool {
	cell := app.blank_table_cell(blank) or { return false }
	start := markdown_line_start(app.source, blank.offset)
	end := visual_table_line_end(app.source, blank.offset)
	if cell.empty_body_row(app.source[start..end]) {
		if app.source.contains(grid_prefix){return app.apply_table_edit(blank.offset,cell,.delete_row)}
		previous := cell.rows[cell.row - 1]
		target := previous.cells[cell.column] or { vmarkdown.TableCellNode{} }
		head := app.source[..start].trim_right('\r\n')
		source := head + app.source[end..]
		preview := app.edit_preview(source) or { return false }
		if target.span.is_valid() {
			app.accept_visual_source(source, preview, target.span.end)
			return true
		}
		for i := preview.visual_blocks.len - 1; i >= 0; i-- {
			block := preview.visual_blocks[i]
			if block.kind == .table_cell && block.spans.last().source_end <= head.len {
				app.accept_visual_source(source, preview, block.spans.last().source_end)
				return true
			}
		}
		return false
	}
	// In a populated row, move left without touching the other cells.
	for row := cell.row; row >= 0; row-- {
		cells := cell.rows[row].cells
		last := if row == cell.row { cell.column - 1 } else { cells.len - 1 }
		for column := last; column >= 0; column-- {
			if cells[column].span.is_valid() {
				return app.focus_table_position(cells[column].span.end)
			}
		}
	}
	return false
}

fn (mut app Desktop) focus_table_position(position int) bool {
	app.set_source_caret(position)
	app.visual.active = app.block_for_source() or { -1 }
	app.visual.blank = none
	return true
}

fn (mut app Desktop) advance_visual_table_cell(rows []vmarkdown.TableRowNode, row int, column int, columns int, position int) bool {
	mut line_end := visual_table_line_end(app.source, position)
	if row == 0 {
		newline := app.source.index_after('\n', line_end) or { return false }
		line_end = visual_table_line_end(app.source, newline + 1)
	}
	if row + 1 < rows.len {
		target := rows[row + 1].cells[column] or { return false }
		if target.span.is_valid() {
			return app.focus_table_position(target.span.start)
		}
		newline := app.source.index_after('\n', line_end) or { return false }
		start := newline + 1
		end := visual_table_line_end(app.source, start)
		offset := empty_table_cell_offset(app.source[start..end], column) or { return false }
		return app.focus_empty_table_cell(start + offset)
	}
	line_break := if app.source.contains('\r\n') { '\r\n' } else { '\n' }
	line_prefix := line_break + '| ' + '| '.repeat(column)
	line_suffix := ' |' + ' |'.repeat(columns - column - 1)
	offset := line_end + line_prefix.len
	return app.open_visual_blank(app.source[..line_end] + line_prefix + line_suffix +
		app.source[line_end..], offset, -1)
}

fn empty_table_cell_offset(line string, column int) ?int {
	body := markdown_line_prefix(line).body
	text := line[body..]
	cell := table_cell_spans(text)[column] or { return none }
	if text[cell.start..cell.end].trim(' \t') != '' {
		return none
	}
	return body + cell.end
}

fn (mut app Desktop) focus_empty_table_cell(offset int) bool {
	blank := new_visual_blank_with_padding(app.source, app.preview.doc, offset, -1, '', app.preview) or { return false }
	if blank.kind != .table_cell {
		return false
	}
	app.activate_empty_edit_item(blank)
	return true
}

// TextView lays out cell contents with padding. Use its grid to hit the
// entire empty cell, including padding and space below a short cell.
fn table_cell_frame_at(layout ui.TextViewLayout, x f64, y f64) ?ui.Rect {
	mut top := -math.inf(1)
	mut bottom := math.inf(1)
	mut left := -math.inf(1)
	mut right := math.inf(1)
	for item in layout.items {
		if item.kind != .fill || item.role != .border || item.container != -1 {
			continue
		}
		rect := item.frame
		if rect.height == 1 && x >= rect.x && x < rect.x + rect.width {
			if rect.y <= y {
				top = math.max(top, rect.y)
			} else {
				bottom = math.min(bottom, rect.y)
			}
		} else if rect.width == 1 && y >= rect.y && y < rect.y + rect.height {
			if rect.x <= x {
				left = math.max(left, rect.x)
			} else {
				right = math.min(right, rect.x)
			}
		}
	}
	if math.is_inf(top, 0) || math.is_inf(bottom, 0) || math.is_inf(left, 0) || math.is_inf(right, 0) {
		return none
	}
	return ui.rect(left, top, right - left, bottom - top)
}
