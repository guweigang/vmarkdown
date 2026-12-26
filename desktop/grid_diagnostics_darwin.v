module main

import json2
import ui

fn C.vmd_grid_report(&char, bool) &char

struct GridReportRow {
	label   string
	address string
	edit    bool
}

struct GridReport {
	title  string
	detail string
	rows   []GridReportRow
}

struct GridReportChoice {
	address string
	edit    bool
}

fn grid_report_address(g &Grid, address string) string {
	key := address.all_before(':')
	row, col := grid_coords(key) or { return '' }
	return if row < g.spec.rows && col < g.spec.cols { key } else { '' }
}

fn (window &DesktopWindow) grid_report_choice(report GridReport) ?GridReportChoice {
	raw := C.vmd_grid_report(json2.encode(report).str, window.preferences.chinese())
	if isnil(raw) { return none }
	choice := json2.decode[GridReportChoice](unsafe { cstring_to_vstring(raw) }) or { return none }
	if !report.rows.any(it.address == choice.address && it.address != '' && (!choice.edit || it.edit)) {
		return none
	}
	return choice
}

fn (mut window DesktopWindow) show_grid_diagnostics() ! {
	app := window.current()
	failure := app.active_grid_failure() or { return }
	id := app.id
	cell := visual_table_cell(app.source, failure.position) or { return error(tr(.review_changed)) }
	grid := read_grid(app.source, failure.position, cell)!
	issue := failure.issue
	zh := window.preferences.chinese()
	prefix := tr(.formula_diagnostics)
	formula := grid_report_address(grid, issue.cell)
	reference := grid_report_address(grid, issue.reference)
	mut rows := []GridReportRow{}
	if formula != '' {
		rows << GridReportRow{
			label:   (if zh { '出错公式 · ' } else { 'Formula error · ' }) + formula
			address: formula
			edit:    formula in grid.spec.formulas || formula == failure.draft_cell
		}
	}
	if issue.reference != '' && issue.reference != formula {
		rows << GridReportRow{
			label:   (if zh { '相关引用 · ' } else { 'Related reference · ' }) + issue.reference
			address: reference
			edit:    reference in grid.spec.formulas
		}
	}
	subject := [issue.cell, issue.function].filter(it != '').join(' · ')
	choice := window.grid_report_choice(GridReport{
		title:  if subject != '' { prefix + ' · ' + subject } else { prefix }
		detail: issue.detail.all_before('\n').limit(400)
		rows:   rows
	}) or { return }
	window.follow_grid_report(id, failure.source, failure.position, choice,
		if choice.address == failure.draft_cell { ?string(failure.draft_formula) } else { none })!
}

fn (mut window DesktopWindow) show_grid_dependencies(position int, cell VisualTableCell) ! {
	app := window.current()
	id, source := app.id, app.source
	grid := read_grid(source, position, cell)!
	key := grid_address(cell.row, cell.column)
	zh := window.preferences.chinese()
	formula := grid.spec.formulas[key]
	refs := grid_formula_references(formula)
	dependents := grid.formula_dependents(key)
	mut rows := []GridReportRow{}
	for ref in refs {
		target := grid_report_address(grid, ref.label())
		label := if zh { '引用 · ' } else { 'Uses · ' }
		rows << GridReportRow{
			label:   label + ref.label()
			address: target
			edit:    target in grid.spec.formulas
		}
	}
	for name in dependents[..if dependents.len > 128 { 128 } else { dependents.len }] {
		rows << GridReportRow{
			label:   (if zh { '被引用 · ' } else { 'Used by · ' }) + name
			address: name
			edit:    true
		}
	}
	if dependents.len > 128 {
		count := (dependents.len - 128).str()
		rows << GridReportRow{ label: if zh {
			'另有 ${count} 条引用'
		} else {
			'${count} more dependents'
		} }
	}
	if rows.len == 0 {
		rows << GridReportRow{ label: if zh {
			'没有直接依赖'
		} else {
			'No direct dependencies'
		} }
	}
	choice := window.grid_report_choice(GridReport{
		title:  tr(.formula_dependencies) + ' · ' + key
		detail: if formula != '' {
			formula
		} else if zh {
			'当前格没有公式。'
		} else {
			'This cell has no formula.'
		}
		rows:   rows
	}) or { return }
	window.follow_grid_report(id, source, position, choice, none)!
}

fn (mut window DesktopWindow) follow_grid_report(id string, source string, position int, choice GridReportChoice, draft ?string) ! {
	mut app := window.current()
	if app.id != id || app.source != source || app.mode != .edit || app.review.tracking
		|| visual_has_marked_text() || app.visual.pending_lines > 0 {
		return error(tr(.review_changed))
	}
	cell := visual_table_cell(source, position) or { return error(tr(.review_changed)) }
	lines := table_source_lines(source, position, cell) or { return error(tr(.review_changed)) }
	row, col := grid_coords(choice.address)!
	line := lines[table_line_index(row)] or { return error(tr(.review_changed)) }
	span := table_cell_spans(line.text)[col] or { return error(tr(.review_changed)) }
	raw := line.text[span.start..span.end]
	start := line.start + line.prefix.len + span.start
	if raw.trim_space() == '' {
		if !app.focus_empty_table_cell(start + raw.len / 2) {
			return error(tr(.visual_edit_source))
		}
	} else {
		app.focus_table_position(start + raw.len - raw.trim_left(' \t').len)
	}
	app.visual.selection = VisualSelection{}
	app.table_menu = none
	app.reveal_visual_caret()
	app.refresh_visual_at_scroll()
	ui.focus(app.visual_id())
	app.restore_visual_selection()
	if choice.edit {
		at, target := app.table_menu_target() or { return error(tr(.visual_edit_source)) }
		if text := draft {
			window.edit_grid(at, target, true, text)!
		} else {
			window.edit_grid(at, target, true)!
		}
	}
}
