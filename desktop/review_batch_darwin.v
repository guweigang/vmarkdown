module main

import ui
import json2
import math
import vmarkdown

fn C.vmd_revision_batch(&char, bool) &char
fn C.vmd_reanchor(&char, &char, &char, bool) bool

struct RevisionChoice {
	divided bool
	vote bool
	reason   string
	id       string
	author   string
	position int
	line     int
	before   string
	after    string
	blocked  bool
}

struct RevisionSelection {
	ids    []string
	reject bool
}

fn (app &Desktop) batch_candidates() []ReviewEntry {
	return app.review.entries.filter(it.kind == .replacement && it.state == .pending && app.review.matches(it))
}

fn revision_choices(base string, entries []ReviewEntry) []RevisionChoice {
	proof := review_proof(base, entries)
	blocked := proof.omitted.map(it.id)
	mut choices := []RevisionChoice{}
	for entry in entries {
		r := entry.anchor.locate(base) or { ui.TextViewRange{ start: max_int, end: max_int } }
		choices << RevisionChoice{
			divided: entry.divided()
			reason:   if entry.ai_suggestion() { entry.message + if entry.ai_votes.len>0 {" · "+entry.opinions((unsafe {desktop}).preferences.chinese())}else{""} } else { '' }
			id:       entry.id
			author:   entry.author
			position: r.start
			line:     if r.start == max_int { 0 } else { 1 + base[..r.start].count('\n') }
			before:   entry.anchor.exact
			after:    entry.replacement
			blocked:  entry.id in blocked
		}
	}
	choices.sort(a.position < b.position)
	return choices
}

fn (app &Desktop) revision_target(entry ReviewEntry) !ReviewAnchor {
	if entry.anchor.exact == '' {
		if app.mode != .source || app.editor_selection.anchor != app.editor_selection.caret {
			return error(tr(.revision_cursor))
		}
		at := byte_offset(app.source, app.editor_selection.caret)
		return make_review_anchor(app.source, ui.TextViewRange{ start: at, end: at })
	}
	range := app.review_selection(.comment)!
	return app.anchor_review_selection(range)
}

fn (mut window DesktopWindow) manage_decision(mut app Desktop, action string) ! {
	if app.review.draft != none { return error(tr(.review_draft_pending)) }
	if visual_has_marked_text() || app.visual.pending_lines > 0 {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	if app.dirty() { return error(tr(.review_save_first)) }
	zh := window.preferences.chinese()
	file := app.original
	path := app.path
	before := DecisionPoint{ text: file.text, entries: app.review.entries.clone() }
	snapshot := decision_snapshot(window.review_store, path, file, before)!
	mut transitions:=[]NativeTransition{}
	mut after := DecisionPoint{}
	mut next_id := ''
	if action in ['review:undo-decision', 'review:redo-decision'] {
		redo := action == 'review:redo-decision'
		history := app.review.decisions
		if (redo && history.redo.len == 0) || (!redo && history.undo.len == 0) { return }
		step := if redo { history.redo.last() } else { history.undo.last() }
		expected := if redo { step.before } else { step.after }
		if step.path != path || expected != before { return error(tr(.revision_history_changed)) }
		if t:=step.transition {
			transitions << if redo {NativeTransition{t.before,t.after,''}}else{NativeTransition{t.after,t.before,''}}
		}
		after = if redo { step.after } else { step.before }
	} else if action == 'review:batch' {
		candidates := app.batch_candidates()
		if candidates.len == 0 { return error(tr(.revision_empty)) }
		mut choices := revision_choices(before.text, candidates)
  if app.native_round!="" && candidates.all(it.ai_group!="") {
   choices=choices.map(RevisionChoice{...it,vote:true})
  }
		data := json2.encode(choices)
		raw := C.vmd_revision_batch(data.str, zh)
		if isnil(raw) { return }
		answer := json2.decode[RevisionSelection](unsafe { cstring_to_vstring(raw) }, strict: true)!
		if answer.ids.len == 0 { return }
		allowed := choices.filter(answer.reject || !it.blocked).map(it.id)
		if answer.ids.any(it !in allowed) { return error(tr(.review_changed)) }
		if !answer.reject { validate_check(before,answer.ids)! }
		after = before.portable_decide(answer.ids, !answer.reject, app.native_round, window.author_name())!
	} else if action.starts_with('review:reanchor:') {
		id := action.all_after('review:reanchor:')
		entry := before.entries[review_index(before.entries, id)!]
		anchor := app.revision_target(entry)!
		after = before.relocate(id, anchor)!
		location := if anchor.exact == '' {
			anchor.prefix + '│' + anchor.suffix
		} else {
			anchor.exact
		}
		if !C.vmd_reanchor(entry.anchor.exact.str, location.str, entry.replacement.str, zh) {
			return
		}
		next_id = id
	} else {
		id := action.all_after_last(':')
		if action.starts_with('review:accept:') { validate_check(before,[id])! }
		after = before.portable_decide([id], action.starts_with('review:accept:'), app.native_round,window.author_name())!
		if app.review.section == .revisions {
			if candidate := next_review(app.review_rows(), id, false) {
				if candidate != id { next_id = candidate }
			}
		}
	}
	if native_path(path) && before.entries.any(it.ai_group!='') {
  _,book:=native_read(path)!
  if book.round_id!=app.native_round {return error(tr(.review_changed))}
 }
 window.apply_decision(mut app,action,next_id,path,file,before,snapshot,after,...transitions)!
}

fn (mut window DesktopWindow) apply_decision(mut app Desktop, action string, next_id string, path string, file vmarkdown.MarkdownFile, before DecisionPoint, snapshot ReviewSnapshot, after DecisionPoint, transitions ...NativeTransition) ! {
	if window.current().id != app.id || app.path != path || app.original != file || app.dirty() || app.review.entries != before.entries || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return error(tr(.review_changed))
	}
	if after.text != before.text { build_preview(after.text)! }
	mut step:=ReviewDecision{path:path,before:before,after:after}
	if transitions.len>0 {
		t:=transitions[0]
		if !native_path(path) || app.package_layout()!=t.before || app.read_only {return error(tr(.review_changed))}
		raw,mut book:=native_read(path)!
		if (t.digest!='' && review_digest(raw.bytestr())!=t.digest) || book.text!=before.text || book.entries!=before.entries || book.layout!=t.before {return error(tr(.review_changed))}
		book.text=after.text
		book.entries=after.entries
		book.layout=t.after
		book.collect_assets(path)!
		book.publish(path,raw)!
		app.native_layout=t.after
		app.paged=t.after.paged
		app.paper_options=t.after.paper
		step=ReviewDecision{...step,transition:t}
	} else {
	commit_decision(window.review_store, path, file, snapshot, after) or {
		// A failed finalization may follow a successful document replacement.
		if disk := read_desktop_document(path) {
			if disk.text == after.text && after.text != before.text {
				window.load_review_entries(mut app) or { return err }
				app.update_review_document(disk)!
				app.refresh_revision_projection()
			}
		}
		return err
	}
	}
	mut history := &app.review.decisions
	match action {
		'review:undo-decision' { history.redo << history.undo.pop() }
		'review:redo-decision' { history.undo << history.redo.pop() }
		else { history.push(step) }
	}
	app.review.entries = after.entries
	app.review.edit_history = ReviewEditHistory{}
	app.review.target = none
	app.review.selected_id = ''
	if before.text != after.text {
		disk := read_desktop_document(path)!
		if disk.text != after.text { return error(tr(.review_changed)) }
		app.update_review_document(disk)!
	}
	app.refresh_revision_projection()
	app.select_review_section(.revisions)
	if app.mode == .edit && app.review.tracking { app.restore_visual_selection() }
	if next_id != '' {
		entry := app.review.entries[review_index(app.review.entries, next_id)!]
		if r := app.review_entry_range(entry) {
			app.review.selected_id = next_id
			app.show_review_target(r)
			reveal_review_view('review-card:' + next_id)
		}
	}
	window.install_menus()
	ui.refresh()
}

fn (app &Desktop) decision_tools(w f64, y f64, theme ui.ComponentTheme) []ui.Element {
	x := review_controls_inset
	h := review_control_height
	icons := review_icon_pair_x(w)
	caption := tr(.revision_batch)
	width := math.min(icons - x - review_control_gap,
		math.ceil(ui.measure_text_width(caption, ui.TextStyle{ size: 12 })) + 18)
	label := review_control_caption(caption, tr(.revision_batch_short), width, 12)
	row_y := y + 6
	return [
		ui.view('review-decision-divider', ui.rect(x, y, w - 2 * x, 1), ui.BoxStyle{ bg: theme.border }, []),
		review_control('review:batch', label, caption, '', ui.rect(x, row_y, width, h), theme, app.path != '', false),
		review_control('review:undo-decision', '', tr(.revision_undo), 'arrow.uturn.backward',
			ui.rect(icons, row_y, h, h), theme, app.review.decisions.undo.len > 0, false),
		review_control('review:redo-decision', '', tr(.revision_redo), 'arrow.uturn.forward',
			ui.rect(icons + h + review_control_gap, row_y, h, h), theme, app.review.decisions.redo.len > 0, false),
	]
}
