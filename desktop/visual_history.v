module main

import math
import ui

struct EditBlankPosition {
	offset  int
	exit_at int
	padding string
}

struct EditPosition {
	selection ui.TextSelection
	blank     ?EditBlankPosition
	passage   ?VisualSelection
	table     ?TableAxisSelection
}

struct VisualEditStep {
	start   int
	removed string
	added   string
	before  EditPosition
	after   EditPosition
}

struct VisualEditHistory {
mut:
	undo []VisualEditStep
	redo []VisualEditStep
}

fn desktop_edit_history_state(redo bool) int {
	$if macos { if studio_is_key() { return -1 } }
	app := (unsafe { desktop }).current()
	focus := ui.focused_text_area_id()
	passage_focused := $if macos { focus == app.passage_input_id() } $else { false }
	if app.id == '' || !app.editing_surface() || (focus != '' && focus != app.visual_id() && !passage_focused)
		|| visual_has_marked_text() || app.visual.pending_lines > 0 {
		return -1
	}
	available := if app.review.tracking {
		if redo { app.review.edit_history.redo.len } else { app.review.edit_history.undo.len }
	} else {
		if redo { app.visual.history.redo.len } else { app.visual.history.undo.len }
	}
	return if available > 0 { 1 } else { 0 }
}

fn run_desktop_edit_history(redo bool) bool {
	state := desktop_edit_history_state(redo)
	if state <= 0 {
		return state == 0
	}
	mut window := unsafe { desktop }
	mut app := window.current()
	app.visual.replaying_history = true
	defer {
		app.visual.replaying_history = false
	}
	if app.review.tracking {
		window.undo_review_edit(mut app, redo) or { app.set_status(.review_record_failed, err.msg()) }
	} else {
		stack := if redo { app.visual.history.redo } else { app.visual.history.undo }
		passage := (stack[stack.len - 1] or { return true }).before.passage != none
		$if macos {
			clear_native_visual_undo(app.visual_id())
		}
		app.undo_visual_edit(redo) or { app.set_status(.preview_failed, err.msg()) }
		if passage {
			app.restore_passage_edit_view()
			return true
		}
	}
	if app.active_table_axis_selection() != none {
		app.refresh_visual_at_scroll()
		focus_document_preview()
		return true
	}
	app.sync_visual_editor_text()
	ui.refresh()
	app.restore_visual_selection()
	app.reveal_visual_caret()
	return true
}

fn edit_blank_position(blank VisualBlank) EditBlankPosition {
	return EditBlankPosition{ offset: blank.offset, exit_at: blank.exit_at, padding: blank.padding }
}

fn (mut app Desktop) record_visual_edit(source string, caret int, blank ?EditBlankPosition) {
	if app.mode != .edit {
		return
	}
	app.record_document_edit(source, caret, blank)
}

fn (mut app Desktop) record_document_edit(source string, caret int, blank ?EditBlankPosition) {
	if app.review.tracking || source == app.source {
		return
	}
	position := source[..caret].len_utf8()
	step := visual_edit_step(app.source, source, caret, EditPosition{
		selection: app.editor_selection
		table: app.table_selection_bookmark()
		passage: if app.visual.selection.range() != none {
			?VisualSelection(VisualSelection{
				anchor: app.visual.selection.anchor
				end: app.visual.selection.end
			})
		} else { none }
		blank: if current := app.current_blank() {
			?EditBlankPosition(edit_blank_position(current))
		} else {
			none
		}
	}, EditPosition{ selection: ui.TextSelection{ anchor: position, caret: position }, blank: blank })
	app.visual.history.undo << step
	app.visual.history.redo.clear()
	app.trim_visual_history()
}

fn (mut app Desktop) trim_visual_history() {
	first := retained_history_start(app.visual.history.undo.map(it.removed.len + it.added.len))
	if first > 0 {
		app.visual.history.undo.delete_many(0, first)
	}
}

fn visual_edit_step(before string, source string, caret int, before_position EditPosition, after_position EditPosition) VisualEditStep {
	// Compare bytes to keep ordinary typing on the fast path. Move both
	// cuts to rune boundaries before storing the changed fragments.
	mut start := 0
	prefix_limit := math.min(caret, math.min(before.len, source.len))
	for start < prefix_limit && before[start] == source[start] {
		start++
	}
	for start > 0 && start < before.len && before[start] & 0xc0 == 0x80 {
		start--
	}
	mut tail := 0
	for tail < math.min(before.len - start, source.len - start)
		&& before[before.len - tail - 1] == source[source.len - tail - 1] {
		tail++
	}
	for tail > 0 && before[before.len - tail] & 0xc0 == 0x80 {
		tail--
	}
	return VisualEditStep{
		start: start
		removed: before[start..before.len - tail].clone()
		added: source[start..source.len - tail].clone()
		before: before_position
		after: after_position
	}
}

fn (mut app Desktop) undo_visual_edit(redo bool) ! {
	stack := if redo { app.visual.history.redo } else { app.visual.history.undo }
	step := stack[stack.len - 1] or { return }
	old := if redo { step.removed } else { step.added }
	new := if redo { step.added } else { step.removed }
	position := if redo { step.after } else { step.before }
	end := step.start + old.len
	if end > app.source.len || app.source[step.start..end] != old {
		app.visual.history = VisualEditHistory{}
		return
	}
	source := app.source[..step.start] + new + app.source[end..]
	preview := app.edit_preview(source)!
	app.visual.blank = none
	app.visual.selection = VisualSelection{}
	app.visual.vertical_goal = none
	app.slash_menu = none
	app.snippet = none
	app.table_menu = none
	app.grid_generation++
	app.install_visual_source(source, preview, byte_offset(source, position.selection.caret))
	app.editor_selection = position.selection
	if passage := position.passage {
		if range := passage.range() {
			if ui.text_view_valid_range(preview.doc.text, range.start, range.end) {
				app.visual.selection = passage
			}
		}
	}
	if blank := position.blank {
		if restored := new_visual_blank_with_padding(source, preview.doc, blank.offset, blank.exit_at,
			blank.padding, preview) {
			app.visual.active = -1
			app.visual.blank = restored
		}
	}
	if table := position.table {
		app.table_axis_selection = TableAxisSelection{ ...table, source: source }
	}
	if redo {
		app.visual.history.undo << app.visual.history.redo.pop()
	} else {
		app.visual.history.redo << app.visual.history.undo.pop()
	}
}
