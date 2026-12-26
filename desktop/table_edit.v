module main

import vmarkdown

enum TableEditAction {
	row_above
	row_below
	column_left
	column_right
	delete_row
	delete_column
}

fn (action TableEditAction) inserts() bool {
	return action in [.row_above, .row_below, .column_left, .column_right]
}

struct TableSourceLine {
	start   int
	end     int
	newline string
	prefix  string
	text    string
}

struct TableEditResult {
	source   string
	caret    int
	cell_end int
	blank    bool
}

// The header and delimiter occupy separate physical lines. Body rows occupy
// one line each, including rows whose AST cells all have unknown spans.
fn table_source_lines(source string, position int, cell VisualTableCell) ?[]TableSourceLine {
	mut start := markdown_line_start(source, position)
	for _ in 0 .. if cell.row == 0 { 0 } else { cell.row + 1 } {
		if start == 0 {
			return none
		}
		start = markdown_line_start(source, start - 1)
	}
	mut lines := []TableSourceLine{cap: cell.rows.len + 1}
	for i in 0 .. cell.rows.len + 1 {
		end := visual_table_line_end(source, start)
		lf := source.index_after('\n', end) or { source.len }
		next := if lf < source.len { lf + 1 } else { lf }
		if i < cell.rows.len && next == end {
			return none
		}
		raw := source[start..end]
		body := markdown_line_prefix(raw).body
		lines << TableSourceLine{
			start:   start
			end:     end
			newline: source[end..next]
			prefix:  raw[..body]
			text:    raw[body..]
		}
		start = next
	}
	return lines
}

// GFM uses unescaped pipes as boundaries. Keep the source of each cell
// verbatim so links, code and escaped pipes survive column operations.
fn table_cell_spans(text string) []vmarkdown.SourceSpan {
	end := text.trim_right(' \t').len
	mut start := if text.starts_with('|') { 1 } else { 0 }
	mut cells := []vmarkdown.SourceSpan{}
	mut escaped := false
	for i in start .. end {
		ch := text[i]
		if ch == `|` && !escaped {
			cells << vmarkdown.SourceSpan{ start: start, end: i }
			start = i + 1
		}
		escaped = ch == u8(92) && !escaped
	}
	if start < end || end == 0 {
		cells << vmarkdown.SourceSpan{ start: start, end: end }
	}
	return cells
}

fn (line TableSourceLine) cells() []string {
	return table_cell_spans(line.text).map(line.text[it.start..it.end].trim(' \t'))
}

fn (cell VisualTableCell) original_table_offset(position int) int {
	if cell.marker_offset < 0 || position <= cell.marker_offset {
		return position
	}
	return position - if position - cell.marker_offset < cell.marker_size {
		position - cell.marker_offset
	} else {
		cell.marker_size
	}
}

fn (line TableSourceLine) matches_table_row(row vmarkdown.TableRowNode, cell VisualTableCell) bool {
	fields := table_cell_spans(line.text)
	start := line.start + line.prefix.len
	for i, value in row.cells {
		if !value.span.is_valid() {
			continue
		}
		field := fields[i] or { return false }
		if cell.original_table_offset(value.span.start) < start + field.start
			|| cell.original_table_offset(value.span.end) > start + field.end {
			return false
		}
	}
	return true
}

fn (line TableSourceLine) with_cells(cells []string) TableSourceLine {
	return TableSourceLine{ ...line, text: '| ' + cells.join(' | ') + ' |' }
}

fn table_line_cell_position(line TableSourceLine, column int) ?(int, int, bool) {
	span := table_cell_spans(line.text)[column] or { return none }
	raw := line.text[span.start..span.end]
	first := raw.len - raw.trim_left(' \t').len
	return line.prefix.len + span.start + first, line.prefix.len + span.end, raw.trim(' \t') == ''
}

fn (cell VisualTableCell) permits(action TableEditAction) bool {
	return match action {
		.row_above, .delete_row { cell.row > 0 }
		.delete_column { cell.columns > 1 }
		else { true }
	}
}

fn table_edit_source(source string, position int, cell VisualTableCell, action TableEditAction) ?TableEditResult {
	if !cell.permits(action) {
		return none
	}
	mut lines := table_source_lines(source, position, cell)?
	start, end := lines[0].start, lines.last().end
	newline := lines[0].newline
	mut row := if cell.row == 0 { 0 } else { cell.row + 1 }
	mut column := cell.column
	match action {
		.row_above, .row_below {
			row = if row == 0 {
				2
			} else if action == .row_above {
				row
			} else {
				row + 1
			}
			continuation := lines[1]
			inserted := TableSourceLine{ prefix: continuation.prefix, newline: newline }
			lines.insert(row, inserted.with_cells([]string{len: cell.columns}))
		}
		.delete_row {
			lines.delete(row)
			if row >= lines.len {
				row = if lines.len == 2 { 0 } else { lines.len - 1 }
			}
		}
		.column_left, .column_right, .delete_column {
			column += if action == .column_right { 1 } else { 0 }
			for i, line in lines {
				if i != 1 {
					row_index := if i == 0 { 0 } else { i - 1 }
					if !line.matches_table_row(cell.rows[row_index], cell) {
						return none
					}
				}
				mut cells := line.cells()
				if i <= 1 && cells.len != cell.columns {
					return none
				}
				for cells.len < cell.columns {
					cells << ''
				}
				if action == .delete_column {
					cells.delete(column)
				} else {
					cells.insert(column, if i == 1 { '---' } else { '' })
				}
				lines[i] = line.with_cells(cells)
			}
			if action == .delete_column && column == cell.columns - 1 {
				column--
			}
		}
	}
	mut updated := grid_structure(source,start,cell,action)?
	mut caret := start
	mut cell_end := start
	mut blank := false
	for i, line in lines {
		if i == row {
			offset, limit, empty := table_line_cell_position(line, column)?
			caret = updated.len + offset
			cell_end = updated.len + limit
			blank = empty
		}
		updated += line.prefix + line.text
		if i < lines.len - 1 {
			updated += if line.newline == '' { newline } else { line.newline }
		}
	}
	return TableEditResult{ source: updated + source[end..], caret: caret, cell_end: cell_end, blank: blank }
}

fn (mut app Desktop) apply_table_edit(position int, cell VisualTableCell, action TableEditAction) bool {
	result := table_edit_source(app.source, position, cell, action) or { return false }
	$if macos {
		if action.inserts() && !app.grid_applying {
			app.grid_applying = true
			installed := app.install_table_edit(result)
			app.grid_applying = false
			if installed { app.queue_grid_edit(app.source_caret(), true) }
			return installed
		}
	}
	return app.install_table_edit(result)
}

fn (mut app Desktop) install_table_edit(result TableEditResult) bool {
	preview := app.edit_preview(result.source) or { return false }
	if result.blank {
		blank := new_visual_blank_with_padding(result.source, preview.doc, result.caret, -1, '', preview) or { return false }
		if blank.kind != .table_cell {
			return false
		}
		app.accept_visual_source(result.source, preview, result.caret, blank)
		return true
	}
	for block in preview.visual_blocks {
		start := block.spans[0].source_start
		if block.kind == .table_cell && start >= result.caret && start < result.cell_end {
			app.accept_visual_source(result.source, preview, start)
			return true
		}
	}
	return false
}
