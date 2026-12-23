module main

import ui

struct TableBatchPaste {
	edit      TableEditResult
	selection ?TableAxisSelection
	caret     ui.TextSelection
	selection_after ?TableAxisSelection
	fill ?TableFillEdit
}

fn can_paste_table_selection() bool {
	app := (unsafe { desktop }).current()
	return can_copy_document_selection() && app.active_table_axis_selection() != none
		&& app.table_range_allowed() && !app.review.tracking
}

fn (mut window DesktopWindow) paste_table_rectangle(text string) bool {
	mut app := window.current()
	if text == '' || !app.table_range_allowed() || app.review.tracking { return true }
	position, cell := app.table_menu_target() or { return false }
	selection := app.table_selection_bookmark()
	window.apply_table_batch(mut app, position, cell, selection, text) or {
		if err is GridFormulaIssue {
			app.record_grid_refresh_failure(position, err)
		} else {
			app.set_status(.table_paste_failed, if err.msg() == tr(.table_paste_failed) { '' } else { err.msg() })
		}
		ui.refresh()
	}
	return true
}

fn (mut window DesktopWindow) apply_table_batch(mut app Desktop, position int, cell VisualTableCell,
	selection ?TableAxisSelection, text string) ! {
	mut rows := spreadsheet_rows(text.replace('\r\n', '\n'), 9) or { return error(tr(.table_paste_failed)) }
	mut target := cell
	if selected := selection {
		bounds := selected.bounds(cell)
		height := bounds.bottom() - bounds.top() + 1
		width := bounds.right() - bounds.left() + 1
		if height * width > 100000 { return error(tr(.table_paste_failed)) }
		if rows.len == 1 && rows[0].len == 1 {
			value := rows[0][0]
			rows = [][]string{len: height, init: []string{len: width, init: value}}
		} else if rows.len != height || rows[0].len != width {
			return error(tr(.table_paste_size))
		}
		target = VisualTableCell{...cell, row: bounds.top(), column: bounds.left()}
	}
	edit := table_paste_values(app.source, position, cell, TableCoordinate{target.row, target.column}, rows)!
	if edit.source == app.source { return }
	lines := table_source_lines(edit.source, edit.caret, target) or { return error(tr(.table_paste_failed)) }
	_, spec := grid_metadata(edit.source, lines[0].start)!
	mut result := edit
	if spec.formulas.len != 0 {
		mut grid := read_grid(edit.source, edit.caret, target)!
		if grid_has_external_calls(spec.formulas) {
			window.enqueue_grid_calculation(mut app, GridCalculationJob{
				grid: grid
				position: position
				lines: lines
				batch: TableBatchPaste{edit: edit, selection: selection, caret: app.editor_selection}
			})
			return
		}
		grid.calculate()!
		result = finish_table_batch(edit, grid, lines)!
	}
	if !app.install_table_batch(result, selection, none) { return error(tr(.table_paste_failed)) }
}

fn finish_table_batch(edit TableEditResult, grid Grid, lines []TableSourceLine) !TableEditResult {
	edits := grid.result_edits(lines)!
	source, caret := structure_edits(edit.source, edit.caret, edits)!
	if source.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	return TableEditResult{...edit, source: source, caret: caret, cell_end: edit.cell_end + caret - edit.caret}
}

fn (batch TableBatchPaste) grid_result(grid Grid, source string) !TableEditResult {
	target := batch.selection_after or { return error(tr(.table_transfer_boundary)) }
	range := target.cells or { return error(tr(.table_transfer_boundary)) }
	baseline := if fill := batch.fill { fill.baseline } else { source }
	return grid_edit_result(grid, baseline, range.anchor)
}

fn (mut app Desktop) install_table_batch(edit TableEditResult, selection ?TableAxisSelection, fill ?TableFillEdit) bool {
	if !app.editing_surface() || app.review.tracking { return false }
	if edit.source == app.source {
		if planned := fill {
			if planned.result != '' { app.table_fill_edit = TableFillEdit{...planned, result: app.source} }
		}
		return true
	}
	// Replacing the last fill uses its original undo position, even if the
	// recalculated source differs from both previous versions of the table.
	mut replaced := ?VisualEditStep(none)
	mut combined := VisualEditStep{}
	if planned := fill {
		pending := visual_edit_step(app.source, edit.source, edit.caret, EditPosition{}, EditPosition{})
		if pending.removed.len + pending.added.len > desktop_undo_bytes { return false }
		if planned.result != '' {
			if planned.result != app.source || !same_table_selection(planned.selection, app.table_selection_bookmark()) {
				return false
			}
			last := app.visual.history.undo[app.visual.history.undo.len - 1] or { return false }
			end := last.start + last.added.len
			if end > app.source.len || app.source[last.start..end] != last.added
				|| app.source[..last.start] + last.removed + app.source[end..] != planned.baseline {
				return false
			}
			combined = visual_edit_step(planned.baseline, edit.source, edit.caret, last.before, EditPosition{})
			if combined.removed.len + combined.added.len > desktop_undo_bytes { return false }
			replaced = app.visual.history.undo.pop()
		}
	}
	app.grid_applying = true
	defer { app.grid_applying = false }
	if !app.install_table_edit(edit) {
		if step := replaced { app.visual.history.undo << step }
		return false
	}
	app.visual.selection = VisualSelection{}
	if selected := selection {
		if !selected.whole {
			if range := selected.cells { app.restore_table_range_anchor(range.anchor) }
		}
		if position, _ := app.table_menu_target() {
			app.table_axis_selection = TableAxisSelection{...selected, source: app.source, position: position}
			last := app.visual.history.undo.len - 1
			if step := app.visual.history.undo[last] {
				app.visual.history.undo[last] = VisualEditStep{...step,
					after: EditPosition{
						selection: app.editor_selection
						table: app.table_selection_bookmark()
						blank: if blank := app.current_blank() { ?EditBlankPosition(edit_blank_position(blank)) } else { none }
					}}
			}
		}
	}
	if planned := fill {
		if replaced != none {
			if app.source == planned.baseline {
				app.visual.history.undo.pop()
			} else {
				last := app.visual.history.undo.len - 1
				if step := app.visual.history.undo[last] {
					app.visual.history.undo[last] = VisualEditStep{...combined, after: step.after}
					app.trim_visual_history()
				}
			}
		}
		if app.source != planned.baseline {
			app.table_fill_edit = TableFillEdit{...planned, result: app.source, selection: app.table_selection_bookmark()}
		}
	}
	app.refresh_visual_at_scroll()
	if app.active_table_axis_selection() != none {
		focus_document_preview()
	} else {
		app.restore_visual_selection()
		app.reveal_visual_caret()
	}
	return true
}


fn (mut app Desktop) restore_table_range_anchor(anchor TableCoordinate) {
	position, cell := app.table_menu_target() or { return }
	if cell.row == anchor.row && cell.column == anchor.col { return }
	lines := table_source_lines(app.source, position, cell) or { return }
	line := lines[table_line_index(anchor.row)] or { return }
	start, end, blank := table_line_cell_position(line, anchor.col) or { return }
	if blank {
		app.focus_empty_table_cell(line.start + end)
	} else {
		app.focus_table_position(line.start + start)
	}
}
