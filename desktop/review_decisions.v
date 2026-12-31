module main

import ui
import os
import vmarkdown

struct DecisionPoint {
	text    string
	entries []ReviewEntry
}

struct NativeTransition {
	before NativeLayout
	after NativeLayout
	digest string
}

struct ReviewDecision {
	transition ?NativeTransition
	path   string
	before DecisionPoint
	after  DecisionPoint
}

struct DecisionHistory {
mut:
	undo []ReviewDecision
	redo []ReviewDecision
}

fn (mut history DecisionHistory) push(step ReviewDecision) {
	if history.undo.len > 0 && (history.undo.last().path != step.path || history.undo.last().after != step.before) {
		history.undo.clear()
	}
	history.undo << step
	if history.undo.len > 20 { history.undo.delete(0) }
	history.redo.clear()
}

fn (point DecisionPoint) decide(ids []string, accept bool) !DecisionPoint {
	mut chosen := []ReviewEntry{}
	mut seen := map[string]bool{}
	mut entries := point.entries.clone()
	for i, entry in point.entries {
		if entry.id !in ids { continue }
		if seen[entry.id] || entry.kind != .replacement || entry.state != .pending {
			return error(tr(.review_changed))
		}
		seen[entry.id] = true
		chosen << entry
		entries[i].state = if accept { .accepted } else { .rejected }
	}
	if chosen.len == 0 || chosen.len != ids.len { return error(tr(.review_unavailable)) }
	if !accept { return DecisionPoint{ text: point.text, entries: entries } }
	proof := review_proof(point.text, chosen)
	if proof.omitted.len > 0 { return error(tr(.review_conflict)) }
	projection := ReviewProjection{ source: proof.text, patches: proof.patches }
	// Map once from the same original, including marks spanning several edits.
	for mut entry in entries {
		if entry.state != .pending { continue }
		r := entry.anchor.locate(point.text) or { continue }
		if entry.kind == .replacement && proof.patches.any(it.accepted.start == r.start || (it.accepted.start < r.end && it.accepted.end > r.start)) {
			continue
		}
		start := projection.map_offset(r.start, false, true)
		end := if r.end == r.start { start } else { projection.map_offset(r.end, false, false) }
		mut left := start
		mut right := end
		if entry.kind != .replacement && r.start != r.end {
			for patch in proof.patches {
				if patch.accepted.start < r.start && r.start < patch.accepted.end {
					left = patch.working.start
				}
				if patch.accepted.start < r.end && r.end < patch.accepted.end {
					right = patch.working.end
				}
			}
		}
		if left > right || (left == right && r.start != r.end) { continue }
		anchor := make_review_anchor(proof.text, ui.TextViewRange{ start: left, end: right })!
		entry = ReviewEntry{ ...entry, anchor: anchor }
	}
	return DecisionPoint{ text: proof.text, entries: entries }
}

fn (point DecisionPoint) relocate(id string, anchor ReviewAnchor) !DecisionPoint {
	mut entries := point.entries.clone()
	i := review_index(entries, id)!
	entry := entries[i]
	if entry.state != .pending || entry.kind != .replacement || anchor.base != review_digest(point.text) || anchor.locate(point.text) == none || (entry.anchor.exact == '') != (anchor.exact == '') || anchor.exact == entry.replacement {
		return error(tr(.review_select))
	}
	entries[i] = ReviewEntry{ ...entry, anchor: anchor }
	return DecisionPoint{ text: point.text, entries: entries }
}

fn decision_snapshot(store ReviewStore, path string, file vmarkdown.MarkdownFile, expected DecisionPoint) !ReviewSnapshot {
	snapshot := store.load(path)!
	if snapshot.staged || snapshot.entries.any(it.state == .applying) {
		return error(tr(.review_conflict))
	}
	if file.text != expected.text || read_desktop_document(path)! != file || snapshot.entries != expected.entries {
		return error(tr(.review_changed))
	}
	return snapshot
}

fn commit_decision(store ReviewStore, path string, file vmarkdown.MarkdownFile, snapshot ReviewSnapshot, after DecisionPoint) ! {
	if snapshot.staged || store.load(path)!.token != snapshot.token || read_desktop_document(path)! != file {
		return error(tr(.review_changed))
	}
	if native_path(path) {
		native_store_text(path,file.text,after.text,none,ReviewSnapshot{token:snapshot.token,entries:after.entries})!
		return
	}
	if after.text == file.text {
		store.save(path, ReviewSnapshot{ token: snapshot.token, entries: after.entries })!
		return
	}
	if after.text.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	encoded := vmarkdown.encode_markdown_text(after.text, file.encoding, file.bom)!
	if encoded.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	if store is JsonReviewStore {
		journal := PrototypeReviewFile{
			version:       2
			entries:       snapshot.entries
			after_entries: after.entries
			before_digest: review_digest(os.read_file(path)!)
			after_digest:  review_digest(encoded.bytestr())
		}
		store.write_records(path, snapshot, journal)!
		staged := store.load(path)!
		if !staged.staged || staged.entries != snapshot.entries {
			return error(tr(.review_changed))
		}
		vmarkdown.save_markdown_file_if_unchanged(path, file, after.text) or {
			if rollback := store.load(path) {
				if rollback.token == staged.token && rollback.entries == snapshot.entries {
					store.save(path, rollback) or {}
				}
			}
			return err
		}
		current := store.load(path)!
		if current.token != staged.token || current.entries != after.entries {
			return error(tr(.review_changed))
		}
		store.save(path, current)!
	} else {
		return error(tr(.review_unavailable))
	}
}
