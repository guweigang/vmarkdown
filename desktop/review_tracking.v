module main

import math
import rand
import strings
import ui

struct ProjectedRevision {
	entry    ReviewEntry
	accepted ui.TextViewRange
	working  ui.TextViewRange
	retained bool
}

struct ReviewProjection {
	source  string
	patches []ProjectedRevision
}

struct ReviewEditStep {
	start        int
	removed      string
	inserted     string
	before_caret int
	after_caret  int
}

struct ReviewEditHistory {
mut:
	undo []ReviewEditStep
	redo []ReviewEditStep
}

fn project_review_edits(source string, entries []ReviewEntry, author string, retain_deletions ...bool) ReviewProjection {
	show_deleted := retain_deletions.len > 0 && retain_deletions[0]
	mut revisions := []ProjectedRevision{}
	for entry in entries {
		if entry.author != author || entry.kind != .replacement || entry.state != .pending {
			continue
		}
		range := entry.anchor.locate(source) or { continue }
		revisions << ProjectedRevision{ entry: entry, accepted: range }
	}
	revisions.sort(a.accepted.start < b.accepted.start)
	mut working := strings.new_builder(source.len)
	mut cursor := 0
	mut patches := []ProjectedRevision{cap: revisions.len}
	for revision in revisions {
		range := revision.accepted
		if range.start < cursor || (patches.len > 0 && patches.last().accepted.start == range.start) {
			continue
		}
		working.write_string(source[cursor..range.start])
		start := working.len
		retained := show_deleted && revision.entry.replacement == '' && range.start < range.end
		working.write_string(if retained {
			source[range.start..range.end]
		} else {
			revision.entry.replacement
		})
		patches << ProjectedRevision{
			...revision
			working:  ui.TextViewRange{ start: start, end: working.len }
			retained: retained
		}
		cursor = range.end
	}
	working.write_string(source[cursor..])
	return ReviewProjection{ source: working.str(), patches: patches }
}

// A removed or inserted span can have zero width on one side of the map.
// The caller chooses which boundary is needed at that point.
fn (projection ReviewProjection) map_offset(offset int, to_accepted bool, after bool) int {
	mut shift := 0
	for patch in projection.patches {
		from := if to_accepted { patch.working } else { patch.accepted }
		to := if to_accepted { patch.accepted } else { patch.working }
		if offset < from.start {
			break
		}
		if offset <= from.end {
			if patch.retained {
				return to.start + offset - from.start
			}
			if offset == from.start && from.start < from.end {
				return to.start
			}
			if offset == from.end && from.start < from.end {
				return to.end
			}
			return if after { to.end } else { to.start }
		}
		shift = to.end - from.end
	}
	return offset + shift
}

// Merge a change into the pending edits it touches. Edits elsewhere in the
// document keep their own IDs, even after revisiting an earlier paragraph.
fn revise_projected_edits(base string, projection ReviewProjection, edited string, caret int, author string, mut entries []ReviewEntry) ! {
	change := visual_change(projection.source, edited, caret)
	mut left := change.start
	mut right := change.end
	for {
		start := left
		end := right
		for patch in projection.patches {
			if patch.working.end >= left && patch.working.start <= right {
				left = math.min(left, patch.working.start)
				right = math.max(right, patch.working.end)
			}
		}
		if start == left && end == right {
			break
		}
	}
	range := ui.TextViewRange{
		start: projection.map_offset(left, true, false)
		end:   projection.map_offset(right, true, true)
	}
	replacement := edited[left..right + edited.len - projection.source.len]
	anchor := make_review_anchor(base, range)!
	mut id := ''
	mut index := entries.len
	mut replies := []ReviewReply{}
	mut original := ?ReviewEntry(none)
	for patch in projection.patches {
		if patch.working.end >= left && patch.working.start <= right {
			if id == '' {
				id = patch.entry.id
				original = patch.entry
			}
			replies << patch.entry.replies
			at := review_index(entries, patch.entry.id)!
			index = math.min(index, at)
			entries.delete(at)
		}
	}
	if replacement != anchor.exact {
		// Keep only changed bytes after merging. Undoing part of a deletion
		// can restore an edge of the old range and leave a smaller deletion.
		trimmed := visual_change(anchor.exact, replacement, replacement.runes().len)
		narrow := make_review_anchor(base, ui.TextViewRange{
			start: range.start + trimmed.start
			end:   range.start + trimmed.end
		})!
		entries.insert(index, ReviewEntry{
			id:          if id == '' { rand.uuid_v4() } else { id }
			author:      author
			kind:        .replacement
			anchor:      narrow
			replacement: trimmed.text
			replies:     replies
		})
	} else if previous := original {
		if replies.len > 0 {
			entries.insert(index, ReviewEntry{ ...previous, state: .rejected, replies: replies })
		}
	}
}

// Retained deletion ranges occupy space in the editor but are absent from
// the proposed Markdown. Convert between the two without diffing their text.
fn (projection ReviewProjection) working_offset(offset int) int {
	mut removed := 0
	for patch in projection.patches {
		if patch.retained && offset > patch.working.start {
			removed += math.min(offset, patch.working.end) - patch.working.start
		}
	}
	return offset - removed
}

fn (projection ReviewProjection) display_offset(offset int, after bool) int {
	mut position := offset
	for patch in projection.patches {
		if patch.retained && (patch.working.start < position || (after && patch.working.start == position)) {
			position += patch.working.end - patch.working.start
		}
	}
	return position
}

fn (window &DesktopWindow) record_revision(mut app Desktop) ! {
	if !app.review.tracking {
		return
	}
	base := app.original.text
	projection := app.review.projection or { ReviewProjection{ source: base } }
	if app.source == projection.source {
		return
	}
	working := project_review_edits(base, app.review.entries, app.review.author)
	change := visual_change(projection.source, app.source, app.editor_selection.caret)
	start := projection.working_offset(change.start)
	end := projection.working_offset(change.end)
	source := working.source[..start] + change.text + working.source[end..]
	caret := start + change.text.len
	if source != working.source {
		window.save_revision(mut app, working, source, source[..caret].runes().len)!
		app.review.edit_history.redo.clear()
		app.review.edit_history.undo << ReviewEditStep{
			start:        start
			removed:      working.source[start..end].clone()
			inserted:     change.text.clone()
			before_caret: end
			after_caret:  caret
		}
		first := retained_history_start(app.review.edit_history.undo.map(it.removed.len + it.inserted.len))
		if first > 0 {
			app.review.edit_history.undo.delete_many(0, first)
		}
	}
	next := project_review_edits(base, app.review.entries, app.review.author, true)
	// A key pressed inside a retained deletion can move past it without
	// creating a second deletion or leaving the caret stuck in the range.
	after := source == working.source && projection.patches.any(it.retained
		&& it.working.start == change.start && change.end < it.working.end)
	app.install_revision_display(next, caret, after)!
}

fn (window &DesktopWindow) undo_review_edit(mut app Desktop, redo bool) ! {
	stack := if redo { app.review.edit_history.redo } else { app.review.edit_history.undo }
	step := stack[stack.len - 1] or { return }
	expected := if redo { step.removed } else { step.inserted }
	insert := if redo { step.inserted } else { step.removed }
	caret := if redo { step.after_caret } else { step.before_caret }
	base := app.original.text
	working := project_review_edits(base, app.review.entries, app.review.author)
	end := step.start + expected.len
	if end > working.source.len || working.source[step.start..end] != expected {
		app.review.edit_history = ReviewEditHistory{}
		return error(tr(.review_changed))
	}
	source := working.source[..step.start] + insert + working.source[end..]
	window.save_revision(mut app, working, source, source[..caret].runes().len)!
	display := project_review_edits(base, app.review.entries, app.review.author, true)
	app.install_revision_display(display, caret, false)!
	app.set_source_caret(display.display_offset(caret, false))
	app.prepare_visual_editor()
	if redo {
		app.review.edit_history.undo << app.review.edit_history.redo.pop()
	} else {
		app.review.edit_history.redo << app.review.edit_history.undo.pop()
	}
}

fn (mut app Desktop) install_revision_display(display ReviewProjection, working_caret int, after bool) ! {
	if display.source != app.source {
		preview := build_preview(display.source)!
		app.visual.blank = none
		app.install_visual_source(display.source, preview, display.display_offset(working_caret, after))
	}
	app.review.projection = display
}

fn (window &DesktopWindow) save_revision(mut app Desktop, projection ReviewProjection, source string, caret int) !ReviewProjection {
	base := app.original.text
	author := app.review.author
	store := window.review_store
	mut snapshot := store.load(app.path)!
	current := project_review_edits(base, snapshot.entries, author)
	if current.source != projection.source
		|| current.patches.map(it.entry.id) != projection.patches.map(it.entry.id)
		|| current.patches.map(it.accepted) != projection.patches.map(it.accepted) {
		app.review.entries = snapshot.entries
		return error(tr(.review_changed))
	}
	revise_projected_edits(base, current, source, caret, author, mut snapshot.entries)!
	next := project_review_edits(base, snapshot.entries, author)
	if next.source != source {
		return error(tr(.review_changed))
	}
	store.save(app.path, snapshot)!
	app.review.entries = snapshot.entries
	return next
}

fn (window &DesktopWindow) record_revision_or_restore(mut app Desktop) {
	window.record_revision(mut app) or {
		app.refresh_revision_projection()
		ui.set_text(app.visual_id(), app.visual_text())
		app.set_status(.review_record_failed, err.msg())
	}
}

fn (app &Desktop) accepted_review_selection() ui.TextSelection {
	projection := app.review.projection or { return app.editor_selection }
	anchor := projection.map_offset(byte_offset(projection.source, app.editor_selection.anchor), true, false)
	caret := projection.map_offset(byte_offset(projection.source, app.editor_selection.caret), true, false)
	base := app.original.text
	return ui.TextSelection{ anchor: base[..anchor].runes().len, caret: base[..caret].runes().len }
}

// Keep the same accepted-source position when switching between the proposed
// view and the accepted document, or when a suggestion is accepted/rejected.
fn (mut app Desktop) refresh_revision_projection() {
	if app.review.projection == none && (!app.review.tracking || app.mode != .edit) {
		return
	}
	base := app.original.text
	selection := app.accepted_review_selection()
	mut source := base
	mut projection := ?ReviewProjection(none)
	mut next := selection
	if app.mode == .edit && app.review.tracking {
		working := project_review_edits(base, app.review.entries, app.review.author, true)
		source = working.source
		projection = working
		next = ui.TextSelection{
			anchor: source[..working.map_offset(byte_offset(base, selection.anchor), false, false)].runes().len
			caret:  source[..working.map_offset(byte_offset(base, selection.caret), false, false)].runes().len
		}
	}
	if source != app.source {
		preview := build_preview(source) or {
			app.set_status(.preview_failed, err.msg())
			return
		}
		app.install_visual_source(source, preview, byte_offset(source, next.caret))
		app.editor_selection = next
		if app.mode == .edit {
			app.prepare_visual_editor()
		}
	}
	app.review.projection = projection
}

fn (app &Desktop) review_entry_range(entry ReviewEntry) ?ui.TextViewRange {
	projection := app.review.projection or {
		if range := entry.anchor.locate(app.source) {
			return range
		}
		return app.review_range_after_line_insertion(entry.anchor)
	}
	for patch in projection.patches {
		if patch.entry.id == entry.id {
			return patch.working
		}
	}
	range := entry.anchor.locate(app.original.text)?
	start := projection.map_offset(range.start, false, true)
	end := if range.start == range.end {
		start
	} else {
		projection.map_offset(range.end, false, false)
	}
	if start > end {
		return none
	}
	return ui.TextViewRange{ start: start, end: end }
}

// An unsaved paragraph insertion can change an anchor's surrounding context
// without changing its marked text. Only map the range when the entire edit
// can be accounted for by inserted line breaks outside that range.
fn (app &Desktop) review_range_after_line_insertion(anchor ReviewAnchor) ?ui.TextViewRange {
	base := app.original.text
	added := app.source.len - base.len
	if app.mode != .edit || added <= 0 || anchor.exact == '' {
		return none
	}
	range := anchor.locate(base)?
	mut at := 0
	for at < base.len && base[at] == app.source[at] {
		at++
	}
	if (at > range.start && at < range.end)
		|| app.source[at..at + added].trim('\r\n') != ''
		|| app.source[at + added..] != base[at..] {
		return none
	}
	offset := if at <= range.start { added } else { 0 }
	return ui.TextViewRange{ start: range.start + offset, end: range.end + offset }
}
