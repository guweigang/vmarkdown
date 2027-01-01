module main

import crypto.sha256
import json2
import os
import rand
import ui
import vmarkdown

const review_context = 32
const review_prototype_version = 1
const review_sidecar_suffix = '.review.json'

struct ReviewAnchor {
	detached bool @[omitempty] // ambiguous online quote, keep the thread but disable navigation
	start  int // UTF-8 byte offset in the decoded Markdown
	exact  string
	prefix string
	suffix string
	base   string
}

enum ReviewKind {
	comment
	replacement
	underline
	block_mark
}

fn (kind ReviewKind) is_mark() bool {
	return kind in [.underline, .block_mark]
}

fn (kind ReviewKind) title() UiText {
	return match kind {
		.comment { .review_comment }
		.replacement { .review_suggest }
		.underline { .selection_underline }
		.block_mark { .selection_block }
	}
}

enum ReviewState {
	pending
	applying
	accepted
	rejected
}

struct ReviewReply {
	id     string
	author string
	text   string
}

struct ReviewVote {
 id string
 round string
 who string
 approve bool
}

fn (e ReviewEntry) divided() bool {
 return e.ai_votes.any(it.approve) && e.ai_votes.any(!it.approve)
}

fn (e ReviewEntry) opinions(zh bool) string {
 mut lines:=[]string{}
 if e.divided() {lines<<if zh {'意见分歧'}else{'Disagreement'}}
 for v in e.ai_votes {
  lines<<v.who+' · '+if v.approve {if zh {'赞成'}else{'Agree'}}else{if zh {'反对'}else{'Disagree'}}
 }
 if e.ai_decider!='' {lines<<(if zh {'决定人 · '}else{'Decided by · '})+e.ai_decider}
 return lines.join(' · ')
}

struct ReviewEntry {
 ai_group string @[omitempty]
 ai_spec string @[omitempty]
	id          string
	author      string
	kind        ReviewKind
	anchor      ReviewAnchor
	message     string
	replacement string
mut:
	ai_votes []ReviewVote @[omitempty]
 ai_decider string @[omitempty]
 resolved_by string @[omitempty]
	state       ReviewState
	apply_after string
	replies     []ReviewReply
}

fn review_digest(source string) string {
	return sha256.hexhash(source)
}

fn make_review_anchor(source string, range ui.TextViewRange) !ReviewAnchor {
	if !ui.text_view_valid_range(source, range.start, range.end) {
		return error(tr(.review_select))
	}
	mut left := if range.start > review_context { range.start - review_context } else { 0 }
	mut right := if range.end + review_context < source.len {
		range.end + review_context
	} else {
		source.len
	}
	for left < range.start && source[left] & 0xc0 == 0x80 {
		left++
	}
	for right < source.len && source[right] & 0xc0 == 0x80 {
		right++
	}
	return ReviewAnchor{
		start:  range.start
		exact:  source[range.start..range.end]
		prefix: source[left..range.start]
		suffix: source[range.end..right]
		base:   review_digest(source)
	}
}

fn (anchor ReviewAnchor) locate(source string) ?ui.TextViewRange {
	if anchor.detached || anchor.exact.len > source.len {
		return none
	}
	if anchor.start >= 0 && anchor.start <= source.len - anchor.exact.len {
		end := anchor.start + anchor.exact.len
		if source[anchor.start..end] == anchor.exact && review_digest(source) == anchor.base
			&& ui.text_view_valid_range(source, anchor.start, end) {
			return ui.TextViewRange{ start: anchor.start, end: end }
		}
	}
	// For insertion points, search for the joined context, then split it back
	// into its left and right halves to recover the original byte boundary.
	needle := if anchor.exact == '' { anchor.prefix + anchor.suffix } else { anchor.exact }
	if needle == '' {
		return none
	}
	// Require all available context after external edits. A quote can occur
	// elsewhere even when the original occurrence was changed or deleted.
	mut following := 0
	mut found := -1
	for following < source.len {
		at := source.index_after(needle, following) or { break }
		start := at + if anchor.exact == '' { anchor.prefix.len } else { 0 }
		end := start + anchor.exact.len
		if (anchor.prefix != '' || anchor.suffix != '')
			&& start >= anchor.prefix.len && end <= source.len - anchor.suffix.len
			&& source[start - anchor.prefix.len..start] == anchor.prefix
			&& source[end..end + anchor.suffix.len] == anchor.suffix
			&& ui.text_view_valid_range(source, start, end) {
			if found >= 0 {
				return none
			}
			found = start
		}
		following = at + 1
	}
	if found < 0 {
		return none
	}
	return ui.TextViewRange{ start: found, end: found + anchor.exact.len }
}

fn (entry ReviewEntry) propose(source string) !string {
	if entry.kind != .replacement || entry.state != .pending {
		return error(tr(.review_unavailable))
	}
	range := entry.anchor.locate(source) or { return error(tr(.review_conflict)) }
	return source[..range.start] + entry.replacement + source[range.end..]
}

struct ReviewSnapshot {
	staged bool
	// Opaque revision token. An HTTP store can implement this with an ETag.
	token string
mut:
	entries []ReviewEntry
}

interface ReviewStore {
	load(document string) !ReviewSnapshot
	save(document string, snapshot ReviewSnapshot) !
}

struct JsonReviewStore {}

struct PrototypeReviewFile {
	before_digest string        @[omitempty]
	after_digest  string        @[omitempty]
	after_entries []ReviewEntry @[omitempty]
	version       int
	entries       []ReviewEntry
}

fn (store JsonReviewStore) path(document string) string {
	return document + review_sidecar_suffix
}

fn (store JsonReviewStore) load(document string) !ReviewSnapshot {
	if native_path(document) {
		_,book:=native_read(document)!
		return book.snapshot()
	}
	path := store.path(document)
	if !os.exists(path) {
		return ReviewSnapshot{}
	}
	content := os.read_file(path)!
	data := json2.decode[PrototypeReviewFile](content)!
	if data.version == 2 {
		// A journal can select records, never cause a document write.
		digest := review_digest(os.read_file(document)!)
		if digest != data.before_digest && digest != data.after_digest {
			return error(tr(.review_conflict))
		}
		return ReviewSnapshot{
			token:   review_digest(content)
			staged:  true
			entries: if digest == data.after_digest { data.after_entries } else { data.entries }
		}
	}
	if data.version != review_prototype_version {
		return error(tr(.review_version))
	}
	return ReviewSnapshot{ token: review_digest(content), entries: data.entries }
}

fn (store JsonReviewStore) save(document string, snapshot ReviewSnapshot) ! {
	if native_path(document) {
		native_review_write(document,snapshot,snapshot.entries)!
		return
	}
	store.write_records(document, snapshot, PrototypeReviewFile{ version: review_prototype_version, entries: snapshot.entries })!
}

fn (store JsonReviewStore) write_records(document string, snapshot ReviewSnapshot, records PrototypeReviewFile) ! {
	path := store.path(document)
	current := store.load(document)!
	if current.token != snapshot.token || (current.staged && (!snapshot.staged || current.entries != snapshot.entries)) {
		return error(tr(.review_changed))
	}
	content := json2.encode(records,
		prettify:       true
		legacy_layout:  true
		escape_unicode: true
		time_as_unix:   true
	) + '\n'
	if current.token != '' {
		original := vmarkdown.read_markdown_file_with_encoding(path, 'utf-8')!
		if review_digest(original.text) != snapshot.token {
			return error(tr(.review_changed))
		}
		vmarkdown.save_markdown_file_if_unchanged(path, original, content)!
	} else {
		temporary := path + '.' + rand.uuid_v4()
		defer { os.rm(temporary) or {} }
		os.write_file(temporary, content)!
		os.link(temporary, path)!
	}
}

fn review_index(entries []ReviewEntry, id string) !int {
	for i, entry in entries {
		if entry.id == id {
			return i
		}
	}
	return error(tr(.review_unavailable))
}

fn delete_review_entry(store ReviewStore, path string, id string) ! {
	mut snapshot := store.load(path)!
	index := review_index(snapshot.entries, id) or { return error(tr(.review_changed)) }
	if snapshot.entries[index].state == .applying {
		return error(tr(.review_conflict))
	}
	snapshot.entries.delete(index)
	store.save(path, snapshot)!
}

fn add_review_reply(store ReviewStore, path string, id string, reply ReviewReply) ! {
	mut snapshot := store.load(path)!
	index := review_index(snapshot.entries, id)!
	if snapshot.entries[index].resolved_by != '' { return error(tr(.review_changed)) }
	if snapshot.entries[index].kind.is_mark() || reply.text.trim_space() == '' {
		return error(tr(.review_select))
	}
	snapshot.entries[index].replies << reply
	store.save(path, snapshot)!
}

fn delete_review_reply(store ReviewStore, path string, id string, reply_id string) ! {
	mut snapshot := store.load(path)!
	index := review_index(snapshot.entries, id)!
	for i, reply in snapshot.entries[index].replies {
		if reply.id == reply_id {
			snapshot.entries[index].replies.delete(i)
			store.save(path, snapshot)!
			return
		}
	}
	return error(tr(.review_changed))
}

fn reject_review(store ReviewStore, path string, id string) ! {
	mut snapshot := store.load(path)!
	index := review_index(snapshot.entries, id)!
	if snapshot.entries[index].state != .pending || snapshot.entries[index].kind != .replacement {
		return error(tr(.review_unavailable))
	}
	snapshot.entries[index].state = .rejected
	store.save(path, snapshot)!
}

fn recover_review(store ReviewStore, path string, accepted string) !ReviewSnapshot {
	mut snapshot := store.load(path)!
	digest := review_digest(accepted)
	mut changed := false
	for i, entry in snapshot.entries {
		if entry.state != .applying {
			continue
		}
		if digest == entry.apply_after {
			snapshot.entries[i].state = .accepted
			snapshot.entries[i].apply_after = ''
			rebase_pending_review_anchors(mut snapshot.entries, entry, accepted)
			changed = true
		}
	}
	if changed {
		store.save(path, snapshot)!
		return store.load(path)
	}
	return snapshot
}

// Re-anchor review records after applying a change, including after a restart
// between the Markdown write and the review-store write.
fn rebase_pending_review_anchors(mut entries []ReviewEntry, applied ReviewEntry, accepted string) {
	start := applied.anchor.start
	finish := start + applied.replacement.len
	if !ui.text_view_valid_range(accepted, start, finish)
		|| accepted[start..finish] != applied.replacement {
		return
	}
	before := accepted[..start] + applied.anchor.exact + accepted[finish..]
	if review_digest(before) != applied.anchor.base {
		return
	}
	old_end := start + applied.anchor.exact.len
	delta := finish - old_end
	for mut entry in entries {
		if entry.state != .pending {
			continue
		}
		range := entry.anchor.locate(before) or { continue }
		if range.start == start && range.end == start && old_end == start {
			continue
		}
		updated := if range.end <= start {
			range
		} else if range.start >= old_end {
			ui.TextViewRange{ start: range.start + delta, end: range.end + delta }
		} else if entry.kind != .replacement {
			// Comments and marks follow a known replacement of their text.
			// Overlapping pending replacements still need to be reviewed again.
			ui.TextViewRange{
				start: if range.start < start { range.start } else { start }
				end:   if range.end > old_end { range.end + delta } else { finish }
			}
		} else {
			continue
		}
		if updated.start == updated.end && range.start != range.end {
			// A fully removed annotation still needs manual relocation.
			continue
		}
		entry = ReviewEntry{
			...entry
			anchor: make_review_anchor(accepted, updated) or { continue }
		}
	}
}

fn accept_review(store ReviewStore, path string, original vmarkdown.MarkdownFile, id string) ! {
	mut snapshot := store.load(path)!
	if snapshot.entries.any(it.state == .applying) {
		return error(tr(.review_conflict))
	}
	index := review_index(snapshot.entries, id)!
	entry := snapshot.entries[index]
	if native_path(path) {
		before := DecisionPoint{text:original.text,entries:snapshot.entries}
		commit_decision(store,path,original,snapshot,before.decide([id],true)!)!
		return
	}
	candidate := entry.propose(original.text)!
	range := entry.anchor.locate(original.text) or { return error(tr(.review_conflict)) }
	// Check encoding before recording intent. A staged entry makes interruption
	// between writing the Markdown and updating the review recoverable.
	vmarkdown.encode_markdown_text(candidate, original.encoding, original.bom)!
	snapshot.entries[index] = ReviewEntry{
		...entry
		anchor:      make_review_anchor(original.text, range)!
		state:       .applying
		apply_after: review_digest(candidate)
	}
	store.save(path, snapshot)!
	vmarkdown.save_markdown_file_if_unchanged(path, original, candidate) or {
		mut staged := store.load(path) or { return err }
		if i := review_index(staged.entries, id) {
			if staged.entries[i].state == .applying && staged.entries[i].apply_after == review_digest(candidate) {
				staged.entries[i].state = .pending
				staged.entries[i].apply_after = ''
				store.save(path, staged) or { return err }
			}
		}
		return err
	}
	recover_review(store, path, candidate)!
}
