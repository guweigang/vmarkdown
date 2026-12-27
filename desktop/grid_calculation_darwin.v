module main

import time
import ui
import os

struct GridCalculationResult {
	job   GridCalculationJob
	text  string
	caret int
	edits []VisualChange
	batch ?TableEditResult
	error string
	issue ?GridFormulaIssue
}

struct GridCalculationDelivery {
	results chan GridCalculationResult = chan GridCalculationResult{cap: 1}
}

const grid_calculation_delivery = &GridCalculationDelivery{}

fn (mut app Desktop) queue_grid_edit(caret int, include_builtins ...bool) {
	if app.mode != .edit || app.review.tracking || !app.source.contains(grid_prefix) {
		return
	}
	block := app.preview.visual_blocks[app.visual.active] or { VisualBlock{} }
	blank_table := if blank := app.current_blank() { blank.kind == .table_cell } else { false }
	if block.kind != .table_cell && !blank_table {
		return
	}
	cell := if blank := app.current_blank() {
		app.blank_table_cell(blank) or { return }
	} else {
		visual_table_cell(app.source, caret) or { return }
	}
	lines := table_source_lines(app.source, caret, cell) or { return }
	_, spec := grid_metadata(app.source, lines[0].start) or { return }
	if spec.formulas.len == 0 || (!(include_builtins[0] or { false }) && !grid_has_external_calls(spec.formulas)) {
		return
	}
	grid := read_grid(app.source, caret, cell) or { return }
	mut window := unsafe { desktop }
	if window.current().id != app.id { return }
	window.enqueue_grid_calculation(mut app, GridCalculationJob{ grid: grid, lines: lines, position: caret, automatic: true })
}

fn (mut window DesktopWindow) enqueue_grid_calculation(mut app Desktop, job GridCalculationJob) {
	app.grid_generation++
	app.grid_failure = none
	app.set_status(.formula_calculating, '')
	window.grid_pending = window.grid_pending.filter(it.tab != app.id)
	window.grid_pending << GridCalculationJob{
		...job
		tab:        app.id
		source:     app.source
		saved:      app.original.text
		path:       app.path
		generation: app.grid_generation
	}
	window.start_grid_calculation()
}

fn (mut window DesktopWindow) start_grid_calculation() {
	if window.grid_running || window.grid_pending.len == 0 { return }
	job := window.grid_pending[0]
	window.grid_pending.delete(0)
	window.grid_running = true
	spawn calculate_grid_in_worker(job)
}

// Loading TypeScript runs in a separate, bounded compiler session. Charge
// that work once per table, before starting the shared evaluation deadline.
struct PreparedGridFunction {
	decl DesktopFormulaDeclaration
	parameters []GridFormulaParameter
	executable string
}

fn installed_formula_registry(requested map[string]bool) !(map[string]GridFormulaFunction, u64) {
	prepare_until := time.sys_mono_now() + u64(15 * time.second)
	mut prepared := []PreparedGridFunction{}
	mut registry := grid_builtin_functions.clone()
	providers := grid_formula_providers(desktop_plugin_files())
	for name, _ in requested {
		plugin := providers[name] or { continue }
		decl := plugin.manifest.functions[0]
		script := os.read_file(plugin.path) or { continue }
		manifest := desktop_plugin_manifest(script) or { continue }
		if manifest != plugin.manifest { continue }
		parameters := decl.signature() or { continue }
		executable := prepare_grid_function(script, plugin.path.ends_with('.ts'), prepare_until) or {
			detail := err.msg()
			registry[decl.name] = GridFormulaFunction{
				parameters: parameters
				external: true
				evaluate: fn [detail] (_ []GridFormulaArgument) !f64 { return error(detail) }
			}
			continue
		}
		prepared << PreparedGridFunction{decl, parameters, executable}
	}
	check_grid_deadline(prepare_until)!
	deadline := time.sys_mono_now() + u64(3 * time.second)
	for item in prepared {
		decl, executable := item.decl, item.executable
		registry[decl.name] = GridFormulaFunction{
			parameters: item.parameters
			external:   true
			evaluate:   fn [executable, decl, deadline] (args []GridFormulaArgument) !f64 {
				check_grid_deadline(deadline)!
				reply := run_table_function(executable, false, decl, grid_formula_json(args)!) or {
					return error(decl.name + ': ' + err.msg())
				}
				return grid_number(reply.result) or { return error('Expected a finite formula result') }
			}
		}
	}
	return registry, deadline
}

fn prepare_grid_function(script string, typescript bool, deadline u64) !string {
	check_grid_deadline(deadline)!
	if !typescript { return script }
	reply := desktop_script_reply('formula-compile', DesktopScriptRequest{ script: script })!
	if reply.error != '' { return error(reply.error) }
	return reply.result
}

fn check_grid_deadline(deadline u64) ! {
	if time.sys_mono_now() > deadline {
		return error('整表重算超时 / Table calculation timed out')
	}
}

fn calculate_grid_in_worker(job GridCalculationJob) {
	result := evaluate_grid_job(job) or {
		GridCalculationResult{
			job: job
			error: err.msg()
			issue: if err is GridFormulaIssue { ?GridFormulaIssue(err) } else { none }
		}
	}
	grid_calculation_delivery.results <- result
	C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, receive_grid_calculation)
}

fn evaluate_grid_job(job GridCalculationJob) !GridCalculationResult {
	mut grid := job.grid
	registry, deadline := installed_formula_registry(grid_external_call_names(grid.spec.formulas))!
	grid.calculate(registry)!
	check_grid_deadline(deadline)!
	if batch := job.batch {
		edit := if batch.selection_after != none {
			batch.grid_result(grid, job.source)!
		} else {
			finish_table_batch(batch.edit, grid, job.lines)!
		}
		return GridCalculationResult{job: job, batch: edit}
	}
	if job.automatic {
		return GridCalculationResult{ job: job, edits: grid.result_edits(job.lines)! }
	}
	text, caret := grid.store(job.source, job.row, job.col)!
	return GridCalculationResult{ job: job, text: text, caret: caret }
}

fn receive_grid_calculation(_ voidptr) {
	mut window := unsafe { desktop }
	result := <-grid_calculation_delivery.results
	window.grid_running = false
	window.apply_grid_calculation(result)
	window.start_grid_calculation()
	ui.refresh()
}

fn (mut window DesktopWindow) apply_grid_calculation(result GridCalculationResult) {
	job := result.job
	mut app := window.documents.filter(it.id == job.tab)[0] or { return }
	if app.read_only || app.grid_generation != job.generation { return }
	if window.current().id != job.tab || app.path != job.path || app.source != job.source
		|| app.original.text != job.saved || app.mode != .edit || app.review.tracking
		|| studio_is_key() || visual_has_marked_text() || app.visual.pending_lines > 0 {
		app.set_status(.formula_recalculate, '')
		return
	}
	if batch := job.batch {
		if !same_table_selection(app.table_selection_bookmark(), batch.selection)
			|| (batch.selection == none && app.editor_selection != batch.caret) {
			app.set_status(.none, '')
			return
		}
	}
	if result.error != '' {
		if issue := result.issue {
			app.remember_grid_failure(job.position, issue, job.draft_cell, job.draft_formula)
		} else {
			app.set_status(.formula_failed, result.error.all_before('\n').limit(200))
		}
		window.install_menus()
		return
	}
	app.grid_applying = true
	defer { app.grid_applying = false }
	if edit := result.batch {
		batch := job.batch or { return }
		target := if transferred := batch.selection_after { ?TableAxisSelection(transferred) } else { batch.selection }
		if !app.install_table_batch(edit, target, batch.fill) {
			app.set_status(.table_paste_failed, '')
			return
		}
	} else if job.automatic {
		app.install_grid_cache(result.edits) or {
			app.set_status(.formula_failed, err.msg().limit(200))
			return
		}
	} else {
		app.install_object_source(result.text, result.caret) or {
			app.set_status(.formula_failed, err.msg().limit(200))
			return
		}
	}
	app.grid_failure = none
	app.set_status(.none, '')
	window.install_menus()
}

fn (mut app Desktop) install_grid_cache(edits []VisualChange) ! {
	// Keep the current selection even if it moved during calculation.
	source, caret := structure_edits(app.source, app.source_caret(), edits)!
	if source == app.source { return }
	_, anchor := structure_edits(app.source, byte_offset(app.source, app.editor_selection.anchor), edits)!
	preview := app.edit_preview(source)!
	history := app.visual.history.undo.len - 1
	step := app.visual.history.undo[history] or { return error(tr(.formula_recalculate)) }
	end := step.start + step.added.len
	if end > app.source.len || app.source[step.start..end] != step.added {
		return error(tr(.formula_recalculate))
	}
	before := app.source[..step.start] + step.removed + app.source[end..]
	old_blank := app.current_blank()
	next_blank := if blank := old_blank {
		new_visual_blank_with_padding(source, preview.doc, caret, -1, blank.padding, preview)
	} else {
		none
	}
	app.visual.blank = none
	app.install_visual_source(source, preview, caret)
	app.set_source_selection(anchor, caret)
	if blank := next_blank {
		app.visual.active = -1
		app.visual.blank = blank
	}
	app.visual.history.undo[history] = visual_edit_step(before, source, caret, step.before, EditPosition{
		selection: app.editor_selection
		blank:     if blank := next_blank {
			?EditBlankPosition(edit_blank_position(blank))
		} else {
			none
		}
	})
	app.trim_visual_history()
	app.refresh_visual_at_scroll()
	app.sync_visual_editor_text()
	app.restore_visual_selection()
}
