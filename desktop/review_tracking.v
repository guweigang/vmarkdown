module main

import math
import rand
import strings
import ui

struct ProjectedRevision {
	entry    ReviewEntry
	accepted ui.TextViewRange
	working  ui.TextViewRange
}

struct ReviewProjection {
	source  string
	patches []ProjectedRevision
}

fn project_review_edits(source string, entries []ReviewEntry, author string) ReviewProjection {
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
		working.write_string(revision.entry.replacement)
		patches << ProjectedRevision{
			...revision
			working: ui.TextViewRange{ start: start, end: working.len }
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
		entries.insert(index, ReviewEntry{
			id:          if id == '' { rand.uuid_v4() } else { id }
			author:      author
			kind:        .replacement
			anchor:      anchor
			replacement: replacement
			replies:     replies
		})
	} else if previous := original {
		if replies.len > 0 {
			entries.insert(index, ReviewEntry{ ...previous, state: .rejected, replies: replies })
		}
	}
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
	app.review.projection = window.save_revision(mut app, projection, app.source,
		app.editor_selection.caret)!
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
		working := project_review_edits(base, app.review.entries, app.review.author)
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
		app.accept_visual_source(source, preview, byte_offset(source, next.caret))
		app.editor_selection = next
		if app.mode == .edit {
			app.prepare_visual_editor()
		}
	}
	app.review.projection = projection
}

fn (app &Desktop) review_entry_range(entry ReviewEntry) ?ui.TextViewRange {
	projection := app.review.projection or { return entry.anchor.locate(app.source) }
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
