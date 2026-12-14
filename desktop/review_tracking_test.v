module main

import os
import ui
import vmarkdown

@[heap]
struct ReviewApiFixture {
mut:
	entries []ReviewEntry
	version int
}

struct FixtureReviewStore {
	data &ReviewApiFixture
}

fn (store FixtureReviewStore) load(_ string) !ReviewSnapshot {
	return ReviewSnapshot{ token: store.data.version.str(), entries: store.data.entries.clone() }
}

fn (store FixtureReviewStore) save(_ string, snapshot ReviewSnapshot) ! {
	mut data := store.data
	if snapshot.token != data.version.str() {
		return error('stale review snapshot')
	}
	data.entries = snapshot.entries.clone()
	data.version++
}

fn test_tracking_groups_an_edit_and_keeps_source_accepted_until_review() {
	path := os.join_path(os.temp_dir(), 'vmd-tracking-${os.getpid()}.md')
	defer { os.rm(path) or {} }
	source := 'Start 🙂. Remove this. Change red.'
	os.write_file(path, source)!
	store := FixtureReviewStore{ data: &ReviewApiFixture{} }
	mut window := DesktopWindow{ review_store: store, review_author: 'Alice' }
	window.open_tab(path)!
	mut app := window.current()
	app.mode = .edit
	app.review.tracking = true
	app.review.author = window.author_name()
	first := 'Start 🙂中文. Remove this. Change red.'
	for proposed in ['Start 🙂中. Remove this. Change red.', first] {
		app.accept_visual_source(proposed, build_preview(proposed)!, proposed.index('.')?)
		window.record_revision(mut app)!
		assert app.review.entries.len == 1
		assert app.review.entries[0].anchor.exact == ''
		assert os.read_file(path)! == source
	}
	insertion := app.review.entries[0]
	assert insertion.replacement == '中文'
	assert app.review_decorations().len == 1
	app.mode = .source
	app.refresh_revision_projection()
	assert app.source == source
	assert app.review.projection == none
	assert app.editor_config(ui.rect(0, 0, 600, 400)).read_only
	assert !app.dirty()

	app.mode = .edit
	app.refresh_revision_projection()
	assert app.source == first
	for proposed in ['Start 🙂中文. Remove . Change red.', 'Start 🙂中文. Remove this. Change blue.'] {
		app.accept_visual_source(proposed, build_preview(proposed)!, proposed.len)
		window.record_revision(mut app)!
	}
	assert app.review.entries.len == 3
	assert app.review.entries[1].replacement == ''
	assert app.review.entries[2].replacement == 'blue'
	ids := app.review.entries.map(it.id)
	reply := ReviewReply{ id: 'reply', author: 'Bob', text: 'Could we be more specific?' }
	add_review_reply(store, path, ids[0], reply)!
	revisited := 'Start 🙂中文稿. Remove this. Change blue.'
	app.accept_visual_source(revisited, build_preview(revisited)!, revisited.index('.')?)
	window.record_revision(mut app)!
	assert app.review.entries.map(it.id) == ids
	assert app.review.entries[0].replacement == '中文稿'
	assert app.review.entries[0].replies == [reply]
	assert os.read_file(path)! == source

	mut reopened := DesktopWindow{ review_store: store }
	reopened.open_tab(path)!
	assert reopened.current().review.entries.len == 3
	accept_review(store, path, vmarkdown.read_markdown_file(path)!, insertion.id)!
	snapshot := store.load(path)!
	assert snapshot.entries[0].state == .accepted
	assert snapshot.entries[0].replies == [reply]
	accepted := 'Start 🙂中文稿. Remove this. Change red.'
	assert os.read_file(path)! == accepted
	assert snapshot.entries[1].anchor.locate(accepted) != none
	accept_review(store, path, vmarkdown.read_markdown_file(path)!, snapshot.entries[1].id)!
	reject_review(store, path, snapshot.entries[2].id)!
	assert os.read_file(path)! == 'Start 🙂中文稿. Remove . Change red.'
	assert store.load(path)!.entries[2].state == .rejected
	window.load_review_entries(mut app)!
	assert app.review.entries.map(it.state) == [.accepted, .accepted, .rejected]
}

fn test_tracking_undo_within_a_session_removes_the_unneeded_suggestion() {
	path := os.join_path(os.temp_dir(), 'vmd-tracking-undo-${os.getpid()}.md')
	defer { os.rm(path) or {} }
	os.write_file(path, 'One.')!
	store := FixtureReviewStore{ data: &ReviewApiFixture{} }
	mut window := DesktopWindow{ review_store: store }
	window.open_tab(path)!
	mut app := window.current()
	app.review.tracking = true
	app.review.author = window.author_name()
	app.mode = .edit
	app.accept_visual_source('Two.', build_preview('Two.')!, 3)
	window.record_revision(mut app)!
	assert store.load(path)!.entries.len == 1
	app.accept_visual_source('One.', build_preview('One.')!, 3)
	window.record_revision(mut app)!
	assert store.load(path)!.entries.len == 0
	assert app.review.projection?.patches.len == 0
}

fn test_pending_deletion_preserves_all_text_even_when_the_proposal_is_empty() {
	base := '删除🙂'
	entry := ReviewEntry{
		id:     'delete-all'
		author: 'Alice'
		kind:   .replacement
		anchor: make_review_anchor(base, ui.TextViewRange{ start: 0, end: base.len })!
	}
	assert project_review_edits(base, [entry], 'Alice').source == ''
	projection := project_review_edits(base, [entry], 'Alice', true)
	mut app := Desktop{ source: projection.source, mode: .edit }
	app.review.tracking = true
	app.review.projection = projection
	app.review.entries = [entry]
	app.update_preview()!
	assert app.source == base
	marks := app.review_decorations()
	assert marks.len == 1 && marks[0].deletion
	assert marks[0].range == ui.TextViewRange{ start: 0, end: base.len }
	layout := app.preview_layout(650)
	colors := ui.text_view_colors(desktop_theme())
	for dark in [false, true] {
		markers := draw_review_marks(marks, layout, 0, colors, dark)
		assert markers.len == 1
		assert markers[0].box.bg == review_deletion_accent(dark)
		runs := review_deleted_text_runs([ui.TextRun{ text: base }], 0, marks, dark)
		assert runs.len == 1 && runs[0].text == base && runs[0].style.strikethrough
		assert runs[0].style.color == review_deletion_accent(dark)
	}
}

fn test_insertion_anchor_relocates_after_an_unrelated_edit() {
	source := 'Text before the anchor 🙂, then after the anchor.'
	at := source.index(',')?
	anchor := make_review_anchor(source, ui.TextViewRange{ start: at, end: at })!
	prefix := 'New paragraph.\n\n'
	located := anchor.locate(prefix + source)?
	assert located.start == prefix.len + at
	assert located.end == located.start
	assert anchor.locate(source + ' ' + source) == none
}
