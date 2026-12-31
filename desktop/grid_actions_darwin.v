module main

import os
import json2
import ui

#include "@VMODROOT/desktop/grid_darwin.h"

fn C.vmd_grid_form(&char, &char, &char, bool, bool) &char
fn C.vmd_grid_file() &char
fn C.vmd_grid_xlsx(&char) &char

fn spreadsheet_source(path string) !string {
	if os.file_size(path) > 8388608 { return error('文件超过 8 MiB / File exceeds 8 MiB') }
	mut rows := [][]string{}
	if path.to_lower().ends_with('.xlsx') {
		raw := C.vmd_grid_xlsx(path.str)
		if isnil(raw) {
			return error('无法读取第一张工作表，请检查文件和公式缓存 / Cannot read first worksheet or cached values')
		}
		rows = sparse_grid(json2.decode[map[string]string](unsafe { cstring_to_vstring(raw) })!)!
	} else {
		rows = spreadsheet_rows(os.read_file(path)!, if path.to_lower().ends_with('.csv') {
			u8(44)
		} else {
			u8(9)
		})!
	}
	for i, row in rows { rows[i] = row.map(escape_visual_literal(it, false)) }
	result := paste_grid(rows) or { return error('表格格式无效 / Invalid sheet') }
	if result.text.len > desktop_document_bytes { return error('表格过大 / Table too large') }
	return result.text + '\n'
}

fn (mut window DesktopWindow) import_grid(path string) ! {
	if window.documents.len >= desktop_tab_limit { return error(tr(.document_tab_limit)) }
	source := spreadsheet_source(path)!
	preview := build_preview(source)!
	if !preview.doc.root.children.any(it.kind == .table) {
		return error('表格格式无效 / Invalid table')
	}
	window.new_tab()
	mut draft := window.current()
	draft.source = source
	draft.replace_preview(preview)
	draft.set_source_caret(2)
	window.restore_active()
}

fn (mut window DesktopWindow) grid_action(key string) ! {
	mut app := window.current()
	if studio_is_key() || window.about_open || window.settings_open || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return error(tr(.visual_edit_source))
	}
	id, before := app.id, app.source
	if key == 'import' {
		if app.id != '' { app.capture_view() }
		path := C.vmd_grid_file()
		if isnil(path) { return }
		if window.current().id != id || app.source != before { return error(tr(.review_changed)) }
		window.import_grid(unsafe { cstring_to_vstring(path) })!
		return
	}
	if key == 'diagnostics' {
		window.show_grid_diagnostics()!
		return
	}
	pos, cell := app.table_menu_target() or { return error('请先点选表格单元格 / Select a cell first') }
	if key == 'dependencies' {
		window.show_grid_dependencies(pos, cell)!
		return
	}
	window.edit_grid(pos, cell, key == 'formula')!
}

fn (mut window DesktopWindow) edit_grid(pos int, cell VisualTableCell, start_formula bool, draft ...string) ! {
	mut app := window.current()
	if app.mode != .edit || app.review.tracking || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return error(tr(.visual_edit_source))
	}
	id, before := app.id, app.source
	mut g := read_grid(before, pos, cell)!
	key := grid_address(cell.row, cell.column)
	defaults := GridCommand{
		height:      g.spec.heights[cell.row] or { 0 }
		border:      g.spec.border
		shade:       g.spec.shade
		repeat_head: g.spec.repeat_head
		formula:     draft[0] or { g.spec.formulas[key] }
		across:      if cell.column + 1 < cell.columns {
			2
		} else {
			1
		}
	}
	chinese := window.preferences.chinese()
	catalog := grid_formula_catalog(g, cell.row, cell.column, defaults.formula, desktop_plugin_files(), chinese)
	raw := C.vmd_grid_form(json2.encode(defaults).str, key.str, json2.encode(catalog).str, chinese,
		start_formula)
	if isnil(raw) { return }
	if window.current().id != id || app.source != before { return error(tr(.review_changed)) }
	cmd := json2.decode[GridCommand](unsafe { cstring_to_vstring(raw) })!
	window.submit_grid_command(pos,cell,mut g,cmd)!
}

fn (mut window DesktopWindow) submit_grid_command(pos int, cell VisualTableCell, mut g Grid, cmd GridCommand) ! {
	mut app := window.current()
	if !app.editing_surface() || app.review.tracking { return }
	before:=app.source
	key:=grid_address(cell.row,cell.column)
	g.apply_command(cell.row, cell.column, cmd)!
	row := if cmd.op == 'sum' { g.spec.rows - 1 } else { cell.row }
	draft_cell := if cmd.op == 'formula' { key } else { '' }
	if grid_has_external_calls(g.spec.formulas) {
		window.enqueue_grid_calculation(mut app, GridCalculationJob{
			grid: g
			position: pos
			row: row
			col: cell.column
			draft_cell: draft_cell
			draft_formula: if draft_cell != '' { cmd.formula } else { '' }
		})
		return
	}
	g.calculate() or {
		if err is GridFormulaIssue {
			app.remember_grid_failure(pos, err, draft_cell, if draft_cell != '' { cmd.formula } else { '' })
			window.install_menus()
			ui.refresh()
			return
		}
		return err
	}
	app.grid_failure = none
	window.install_menus()
	next, caret := g.store(before, row, cell.column)!
	app.install_object_source(next, caret)!
	app.reveal_visual_caret()
}
