module main

import os
import ui
import rand
import vmarkdown

fn test_review_decision_insert_delete_and_conflicts() ! {
	base := '甲乙🙂丙'
	a := make_review_anchor(base, ui.TextViewRange{ start: 0, end: 0 })!
	b := make_review_anchor(base, ui.TextViewRange{ start: '甲'.len, end: '甲乙'.len })!
	c := make_review_anchor(base, ui.TextViewRange{ start: 0, end: '甲乙'.len })!
	d := make_review_anchor(base, ui.TextViewRange{ start: '甲乙🙂'.len, end: base.len })!
	initial := DecisionPoint{
		text:    base
		entries: [
			ReviewEntry{ id: 'a', kind: .replacement, anchor: a, replacement: '序' },
			ReviewEntry{ id: 'b', kind: .replacement, anchor: b },
			ReviewEntry{ id: 'c', kind: .replacement, anchor: c, replacement: '一' },
			ReviewEntry{ id: 'd', kind: .replacement, anchor: d, replacement: '三' },
			ReviewEntry{ id: 'mark', kind: .comment, anchor: c, message: 'test' },
		]
	}
	if _ := initial.decide(['a', 'b', 'c'], true) {
		assert false
	}
	if _ := initial.decide(['mark'], true) {
		assert false
	}
	if _ := initial.decide(['a', 'a'], true) {
		assert false
	}
	after := initial.decide(['b', 'a'], true)!
	assert after.text == '序甲🙂丙'
	assert after.entries[4].anchor.exact == '甲'
	assert after.entries[3].anchor.locate(after.text) != none
	assert after.entries[2].anchor.locate(after.text) == none
	assert initial.entries[1].state == .pending
	assert initial.decide(['a', 'b', 'c'], false)!.text == base
	shifted := after.relocate('c', after.entries[4].anchor)!
	assert shifted.entries[2].anchor.exact == '甲'
	assert shifted.entries[2].state == .pending
	assert shifted.text == after.text
}

fn test_decision_store_conflicts_and_recovery() ! {
	path := os.join_path(os.temp_dir(), rand.uuid_v4() + '.md')
	store := JsonReviewStore{}
	defer {
		os.rm(path) or {}
		os.rm(store.path(path)) or {}
	}
	base := 'Old 🙂'
	os.write_file(path, base)!
	file := read_desktop_document(path)!
	a := make_review_anchor(base, ui.TextViewRange{ start: 0, end: 3 })!
	point := DecisionPoint{ text: base, entries: [ReviewEntry{ kind: .replacement, id: 'a', anchor: a, replacement: '新' }] }
	store.save(path, ReviewSnapshot{ entries: point.entries })!
	after := point.decide(['a'], true)!
	start := decision_snapshot(store, path, file, point)!
	os.write_file(path, 'external')!
	if _ := commit_decision(store, path, file, start, after) {
		assert false
	}
	assert os.read_file(path)! == 'external'
	os.write_file(path, base)!
	add_review_reply(store, path, 'a', ReviewReply{ id: 'reply', text: 'later' })!
	if _ := commit_decision(store, path, file, start, after) {
		assert false
	}
	assert store.load(path)!.entries[0].replies.len == 1
	delete_review_reply(store, path, 'a', 'reply')!
	snapshot := decision_snapshot(store, path, file, point)!
	journal := PrototypeReviewFile{ version: 2, before_digest: review_digest(base), after_digest: review_digest(after.text), entries: point.entries, after_entries: after.entries }
	store.write_records(path, snapshot, journal)!
	assert store.load(path)!.entries == point.entries
	os.write_file(path, 'third version')!
	if _ := store.load(path) {
		assert false
	}
	os.write_file(path, after.text)!
	recovered := store.load(path)!
	assert recovered.entries == after.entries && recovered.staged
	store.save(path, recovered)!
	assert !store.load(path)!.staged
	commit_decision(store, path, read_desktop_document(path)!, store.load(path)!, point)!
	assert os.read_file(path)! == base
	assert store.load(path)!.entries == point.entries
}

fn test_review_decision_preserves_encoding() ! {
	path := os.join_path(os.temp_dir(), rand.uuid_v4() + '.md')
	store := JsonReviewStore{}
	defer {
		os.rm(path) or {}
		os.rm(store.path(path)) or {}
	}
	text := 'A 文'
	raw := vmarkdown.encode_markdown_text(text, .utf16_le, true)!
	os.write_file_array(path, raw)!
	point := DecisionPoint{ text: text, entries: [ReviewEntry{ id: 'a', kind: .replacement, anchor: make_review_anchor(text, ui.TextViewRange{ start: 0, end: 1 })!, replacement: '中文' }] }
	store.save(path, ReviewSnapshot{ entries: point.entries })!
	next := point.decide(['a'], true)!
	commit_decision(store, path, read_desktop_document(path)!, store.load(path)!, next)!
	assert os.read_bytes(path)! == vmarkdown.encode_markdown_text(next.text, .utf16_le, true)!
	commit_decision(store, path, read_desktop_document(path)!, store.load(path)!, point)!
	assert os.read_bytes(path)! == raw
}

fn test_adjacent_insertions_in_sidebar_and_batch() ! {
	base := 'abc'
	start := make_review_anchor(base, ui.TextViewRange{ start: 0, end: 1 })!
	point := make_review_anchor(base, ui.TextViewRange{ start: 1, end: 1 })!
	mut app := Desktop{ source: base }
	app.review.entries = [
		ReviewEntry{ id: '1', kind: .replacement, anchor: start, author: 'Ada', replacement: 'A' },
		ReviewEntry{ id: '2', kind: .replacement, anchor: point, author: 'Ada', replacement: '?' },
		ReviewEntry{ id: '3', kind: .replacement, anchor: point, author: 'Bob', replacement: '!' },
	]
	assert app.review_rows().filter(it.overlap).map(it.entry.id) == ['2', '3']
	assert review_proof(base, app.review.entries).text == 'Abc'
	app.review.author_filter = 'Ada'
	assert !app.review_rows().any(it.overlap)
	$if macos {
		assert app.batch_candidates().len == 2
		assert revision_choices(base, app.batch_candidates()).all(!it.blocked)
		app.review.filter = .done
		assert app.batch_candidates().len == 0
	}
}

fn test_decision_history_bounded_and_document_specific() {
	mut history := DecisionHistory{}
	for i in 0 .. 22 {
		history.push(ReviewDecision{ path: 'one', before: DecisionPoint{ text: i.str() }, after: DecisionPoint{ text: (i + 1).str() } })
	}
	assert history.undo.len == 20 && history.undo[0].before.text == '2'
	history.push(ReviewDecision{ path: 'two', before: DecisionPoint{ text: '22' }, after: DecisionPoint{ text: '23' } })
	assert history.undo.len == 1
}
