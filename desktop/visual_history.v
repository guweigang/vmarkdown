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
	app := (unsafe { desktop }).current()
	focus := ui.focused_text_area_id()
	if app.id == '' || app.mode != .edit || (focus != '' && focus != app.visual_id())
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
	window := unsafe { desktop }
	mut app := window.current()
	if app.review.tracking {
		window.undo_review_edit(mut app, redo) or { app.set_status(.review_record_failed, err.msg()) }
	} else {
		app.undo_visual_edit(redo) or { app.set_status(.preview_failed, err.msg()) }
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
	before := app.source
	// Compare bytes to keep ordinary typing on the fast path. Move both
	// cuts to rune boundaries before storing the changed fragments.
	mut start := 0
	for start < math.min(caret, math.min(before.len, source.len)) && before[start] == source[start] {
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
	position := utf8_str_len(source[..caret])
	app.visual.history.undo << VisualEditStep{
		start:   start
		removed: before[start..before.len - tail].clone()
		added:   source[start..source.len - tail].clone()
		before:  EditPosition{
			selection: app.editor_selection
			blank:     if current := app.current_blank() {
				?EditBlankPosition(edit_blank_position(current))
			} else {
				none
			}
		}
		after:   EditPosition{ selection: ui.TextSelection{ anchor: position, caret: position }, blank: blank }
	}
	app.visual.history.redo.clear()
	first := retained_history_start(app.visual.history.undo.map(it.removed.len + it.added.len))
	if first > 0 {
		app.visual.history.undo.delete_many(0, first)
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
	app.install_visual_source(source, preview, byte_offset(source, position.selection.caret))
	app.editor_selection = position.selection
	if blank := position.blank {
		if restored := new_visual_blank_with_padding(source, preview.doc, blank.offset, blank.exit_at,
			blank.padding, preview) {
			app.visual.active = -1
			app.visual.blank = restored
		}
	}
	if redo {
		app.visual.history.undo << app.visual.history.redo.pop()
	} else {
		app.visual.history.redo << app.visual.history.undo.pop()
	}
}
