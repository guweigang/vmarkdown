module main

import ui

struct TableAxisSelection {
	source   string
	position int
	index    int
	row      bool
	whole    bool
	cells    ?TableCellRange
}

fn (app &Desktop) active_table_axis_selection() ?TableAxisSelection {
	selection := app.table_axis_selection?
	if app.editing_surface() && app.source == selection.source { return selection }
	return none
}

fn (app &Desktop) table_axis_cell(position int) ?VisualTableCell {
	if blank := app.current_blank() {
		if blank.kind == .table_cell && blank.offset == position {
			return app.blank_table_cell(blank)
		}
	}
	return visual_table_cell(app.source, position)
}

fn (mut app Desktop) handle_table_axis_selection(action string) bool {
	if !action.starts_with('table:axis:') { return false }
	if !app.editing_surface() || app.object_drag != none || app.table_menu != none
		|| app.visual.selection.pressed || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return true
	}
	parts := action.split(':')
	if parts.len != 6 || parts[2] !in ['row', 'column', 'all'] { return true }
	position := parts[3].int()
	index := parts[4].int()
	row := parts[2] == 'row'
	whole := parts[2] == 'all'
	frame := app.content_frame(ui.bounds())
	layout := app.reader_display_layout(frame)
	focus := app.table_axis_focus(layout) or { return true }
	if position != focus.position { return true }
	cell := app.table_axis_cell(position) or { return true }
	if index < 0 || index >= (if row { cell.rows.len } else { cell.columns }) { return true }
	before := app.source
	app.capture_view()
	if app.source != before {
		app.refresh_visual_at_scroll()
		return true
	}
	if !app.editing_table_cell() {
		app.focus_table_position(position)
	}
	app.visual.selection = VisualSelection{}
	app.table_insert_hover = ''
	app.search_highlight = none
	if whole {
		app.select_entire_table(position, cell)
	} else {
		app.table_axis_selection = TableAxisSelection{ source: before, position: position, index: index, row: row }
	}
	app.refresh_visual_at_scroll()
	focus_document_preview()
	return true
}

fn (mut app Desktop) select_entire_table(position int, cell VisualTableCell) {
	// Keep the current cell as the editor focus. The rectangle is the full table.
	app.table_axis_selection = TableAxisSelection{ source: app.source, position: position, whole: true,
		cells: TableCellRange{ TableCoordinate{0, 0}, TableCoordinate{cell.rows.len - 1, cell.columns - 1} } }
	app.visual.selection = VisualSelection{}
	app.table_insert_hover = ''
	app.search_highlight = none
}

fn (app &Desktop) table_axis_clipboard() ?string {
	selection := app.active_table_axis_selection()?
	cell := app.table_axis_cell(selection.position)?
	lines := table_source_lines(app.source, selection.position, cell)?
	return app.table_selection_text(selection.bounds(cell), cell, lines)
}

fn (app &Desktop) table_selection_text(bounds TableCellRange, cell VisualTableCell, lines []TableSourceLine) ?string {
	mut rows := []string{cap: bounds.bottom() - bounds.top() + 1}
	mut block_index := 0
	for r in bounds.top() .. bounds.bottom() + 1 {
		line := lines[table_line_index(r)] or { return none }
		values := line.cells()
		mut fields := []string{cap: bounds.right() - bounds.left() + 1}
		for c in bounds.left() .. bounds.right() + 1 {
			mut value := values[c] or { '' }
			if value != '' {
				if entry := cell.rows[r].cells[c] {
					if entry.span.is_valid() {
						start := cell.original_table_offset(entry.span.start)
						end := cell.original_table_offset(entry.span.end)
						for block_index < app.preview.visual_blocks.len
							&& app.preview.visual_blocks[block_index].spans.last().source_end <= start {
							block_index++
						}
						if block := app.preview.visual_blocks[block_index] {
							if block.kind == .table_cell && block.spans[0].source_start < end {
								value = app.preview.doc.text[block.range.start..block.range.end]
							}
						}
					}
				}
			}
			fields << if value == '' && bounds.left() != bounds.right() { '' } else { table_clipboard_field(value) }
		}
		rows << fields.join('\t')
	}
	return rows.join('\n')
}

fn table_clipboard_field(value string) string {
	if value == '' || value.starts_with('"') || value.contains('\t') || value.contains('\n') {
		return '"' + value.replace('"', '""') + '"'
	}
	return value
}


fn (app &Desktop) table_selection_bookmark() ?TableAxisSelection {
	selected := app.active_table_axis_selection()?
	return TableAxisSelection{ ...selected, source: '' }
}

fn same_table_selection(a ?TableAxisSelection, b ?TableAxisSelection) bool {
	if first := a {
		second := b or { return false }
		if first.position != second.position || first.row != second.row || first.whole != second.whole || first.index != second.index {
			return false
		}
		if range := first.cells {
			other := second.cells or { return false }
			return range == other
		}
		return second.cells == none
	}
	return b == none
}
