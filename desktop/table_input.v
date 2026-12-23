module main

import ui
import strings

fn table_line_index(row int) int {
	return if row == 0 { 0 } else { row + 1 }
}

fn (mut app Desktop) tab_table(position int, cell VisualTableCell, back bool) bool {
	mut index := cell.row * cell.columns + cell.column + if back { -1 } else { 1 }
	lines := table_source_lines(app.source, position, cell) or { return false }
	_, spec := grid_metadata(app.source, lines[0].start) or { return false }
	for index >= 0 && index < cell.rows.len * cell.columns {
		r, c := index / cell.columns, index % cell.columns
		if !spec.spans.any(it.contains(r, c) && (it.r != r || it.c != c)) { break }
		index += if back { -1 } else { 1 }
	}
	if index < 0 { return true }
	if index == cell.rows.len * cell.columns {
		return app.apply_table_edit(position, VisualTableCell{ ...cell, column: 0 }, .row_below)
	}
	row := index / cell.columns
	column := index % cell.columns
	line := lines[table_line_index(row)] or { return false }
	if !line.matches_table_row(cell.rows[row], cell) { return false }
	start, limit, blank := table_line_cell_position(line, column) or { return false }
	if blank { return app.focus_empty_table_cell(line.start + limit) }
	value := cell.rows[row].cells[column] or { return false }
	if !value.span.is_valid() { return false }
	at := cell.original_table_offset(value.span.start)
	if at < line.start + start || at >= line.start + limit { return false }
	return app.focus_table_position(at)
}

// Apply only a complete rectangle. Preserve syntax outside the pasted cells.
fn table_paste(source string, position int, cell VisualTableCell, text string) !TableEditResult {
	if text.len > desktop_document_bytes || !text.contains('\t') { return error(tr(.table_paste_failed)) }
	rows := spreadsheet_rows(text, 9) or { return error(tr(.table_paste_failed)) }
	result := table_paste_values(source, position, cell, TableCoordinate{cell.row, cell.column}, rows)!
	next, at := grid_refresh(result.source, result.caret, cell, result.caret)!
	return TableEditResult{ ...result, source: next, caret: at, cell_end: result.cell_end + at - result.caret }
}

fn table_paste_values(source string, position int, cell VisualTableCell, target TableCoordinate, rows [][]string) !TableEditResult {
	if rows.len == 0 || rows[0].len == 0 { return error(tr(.table_paste_failed)) }
	if target.row + rows.len > cell.rows.len { return error(tr(.table_paste_failed)) }
	lines := table_source_lines(source, position, cell) or { return error(tr(.table_paste_failed)) }
	_, spec := grid_metadata(source, lines[0].start) or { return error(tr(.table_paste_failed)) }
	mut out := strings.new_builder(source.len)
	mut cursor := 0
	mut width := 0
	mut caret := 0
	mut empty := false
	mut limit := 0
	for i, row in rows {
		values := row
		if i == 0 { width = values.len }
		if width != values.len || target.col + width > cell.columns { return error(tr(.table_paste_failed)) }
		line := lines[table_line_index(target.row + i)] or { return error(tr(.table_paste_failed)) }
		if !line.matches_table_row(cell.rows[target.row + i], cell) { return error(tr(.table_paste_failed)) }
		spans := table_cell_spans(line.text)
		if spans.len != cell.columns { return error(tr(.table_paste_failed)) }
		for j, value in values {
			r, c := target.row + i, target.col + j
			if spec.spans.any(it.contains(r, c)) || grid_address(r, c) in spec.formulas {
				return error(tr(.table_paste_protected))
			}
			span := spans[target.col + j]
			raw := line.text[span.start..span.end]
			padding := if raw.trim(' \t') == '' {
				raw.len / 2
			} else {
				raw.len - raw.trim_left(' \t').len
			}
			start := line.start + line.prefix.len + span.start + padding
			end := start + raw.trim(' \t').len
			out.write_string(source[cursor..start])
			if i == 0 && j == 0 {
				caret = out.len
				empty = value.trim_space() == ''
			}
			out.write_string(escape_visual_literal(value.replace('\t', ' '), false))
			if i == 0 && j == 0 { limit = out.len }
			cursor = end
		}
	}
	out.write_string(source[cursor..])
	if out.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	return TableEditResult{ source: out.str(), caret: caret, blank: empty, cell_end: limit }
}

fn (mut window DesktopWindow) table_input(back bool, paste string) bool {
	mut app := window.current()
	if !app.editing_surface() || ui.focused_text_area_id() != app.visual_id() || visual_has_marked_text() {
		return false
	}
	$if macos {
		if paste != '' { return window.paste_table_rectangle(paste) }
	}
	position, cell := app.table_menu_target() or { return false }
	changed := if paste != '' {
		if result := table_paste(app.source, position, cell, paste) {
			app.install_table_edit(result)
		} else {
			if err is GridFormulaIssue {
				app.record_grid_refresh_failure(position, err)
				ui.refresh()
				return true
			}
			false
		}
	} else {
		app.tab_table(position, cell, back)
	}
	if changed {
		app.visual.selection = VisualSelection{}
		window.record_revision_or_restore(mut app)
		ui.refresh()
		app.restore_visual_selection()
		app.reveal_visual_caret()
	} else {
		app.set_status(if paste != '' { .table_paste_failed } else { .visual_edit_source }, '')
		ui.refresh()
	}
	return true
}
