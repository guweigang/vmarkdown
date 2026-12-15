module main

import os
import ui
import vmarkdown

fn anchor_for(source string, quote string) !ReviewAnchor {
	start := source.index(quote) or { return error('missing fixture quote') }
	return make_review_anchor(source, ui.TextViewRange{ start: start, end: start + quote.len })
}

fn test_review_comment_follows_inserted_paragraph() {
	text := '# 审阅\n\n这是前文。\n\n**需要复核 🙂**\n\n这是后文。\n'
	anchor := anchor_for(text, '需要复核 🙂')!
	updated := '新加的一段。\n\n' + text
	range := anchor.locate(updated) or { panic('missing relocated comment') }
	assert range.start > anchor.start
	assert updated[range.start..range.end] == '需要复核 🙂'
}

fn test_contextual_review_drafts_persist_multiline_comments_and_replies() {
	root := os.join_path(os.temp_dir(), 'vmd-review-drafts-${os.getpid()}')
	os.mkdir(root)!
	defer { os.rmdir_all(root) or {} }
	path := os.join_path(root, 'draft.md')
	source := '# Draft\n\nReview this passage.\n'
	os.write_file(path, source)!
	mut app := Desktop{}
	app.open_document(path)!
	window := DesktopWindow{ review_author: 'Alice' }
	anchor := anchor_for(source, 'this passage')!
	comment_id := window.store_review_draft(app, ReviewDraft{
		anchor: anchor
		text:   ' First line.\n\nSecond paragraph. '
	})!
	window.store_review_draft(app, ReviewDraft{
		entry_id: comment_id
		text:     ' Reply on line one.\nLine two. '
	})!
	saved := window.review_store.load(path)!
	assert saved.entries.len == 1
	assert saved.entries[0].anchor == anchor
	assert saved.entries[0].message == 'First line.\n\nSecond paragraph.'
	assert saved.entries[0].replies[0].text == 'Reply on line one.\nLine two.'
	assert os.read_file(path)! == source
	card := review_card_text(saved.entries[0].message, 0, 0, 250, ui.TextStyle{ size: 13 })
	assert card.children.map(it.text) == ['First line.', 'Second paragraph.']
	assert card.children[1].frame.y == 2 * card.children[0].frame.height
}

fn test_contextual_replacement_draft_preserves_markdown_and_defers_the_edit() {
	path := os.join_path(os.temp_dir(), 'vmd-replacement-draft-${os.getpid()}.md')
	store := JsonReviewStore{}
	defer {
		os.rm(path) or {}
		os.rm(store.path(path)) or {}
	}
	source := 'We support **desktop** today.\n'
	os.write_file(path, source)!
	mut app := Desktop{}
	app.open_document(path)!
	window := DesktopWindow{ review_author: 'Alice' }
	mut draft := ReviewDraft{
		kind:    .replacement
		section: .revisions
		anchor:  anchor_for(source, 'desktop')!
		quote:   'desktop'
		text:    'desktop'
	}
	assert !draft.ready()
	draft.text = 'macOS*'
	id := window.store_review_draft(app, draft)!
	snapshot := store.load(path)!
	assert snapshot.entries.len == 1
	assert snapshot.entries[0].id == id
	assert snapshot.entries[0].kind == .replacement
	assert snapshot.entries[0].replacement == 'macOS\\*'
	assert snapshot.entries[0].state == .pending
	assert os.read_file(path)! == source
	accept_review(store, path, vmarkdown.read_markdown_file(path)!, id)!
	assert os.read_file(path)! == 'We support **macOS\\*** today.\n'
}

fn test_contextual_replacement_draft_accepts_multiline_code_and_deletion() {
	code := '```v\nlet x = 1\n```\n'
	code_range := anchor_for(code, 'let x = 1')!.locate(code) or { panic('missing code range') }
	code_draft := ReviewDraft{ kind: .replacement, quote: 'let x = 1', text: 'let x = 2\nlet y = 3' }
	assert code_draft.replacement_for(code, code_range)! == code_draft.text

	line := 'Remove this word.\n'
	word_range := anchor_for(line, 'this ')!.locate(line) or { panic('missing word range') }
	deletion := ReviewDraft{ kind: .replacement, quote: 'this ' }
	assert deletion.ready()
	assert deletion.replacement_for(line, word_range)! == ''
}

fn test_review_duplicate_quote_with_same_context_needs_relocation() {
	text := 'Before.\n\n**同一段**\n\nAfter.\n'
	anchor := anchor_for(text, '同一段')!
	assert anchor.locate(text + '\n' + text) == none
}

fn test_review_two_people_exchange_and_accept_preserves_bold() {
	base := os.join_path(os.temp_dir(), 'vmd-review-test-${os.getpid()}')
	os.mkdir_all(os.join_path(base, 'alice'))!
	os.mkdir_all(os.join_path(base, 'bob'))!
	defer { os.rmdir_all(base) or {} }
	alice := os.join_path(base, 'alice', 'notes.md')
	bob := os.join_path(base, 'bob', 'notes.md')
	source := '# Release\n\nWe **support desktop** first.\n'
	os.write_file(alice, source)!
	os.cp(alice, bob)!

	store := JsonReviewStore{}
	anchor := anchor_for(source, 'support desktop')!
	mut incoming := store.load(bob)!
	incoming.entries << ReviewEntry{ id: 'comment', author: 'Bob', kind: .comment, anchor: anchor, message: 'Name the platform.' }
	incoming.entries << ReviewEntry{ id: 'change', author: 'Bob', kind: .replacement, anchor: anchor, replacement: 'support macOS' }
	store.save(bob, incoming)!
	assert os.read_file(bob)! == source
	os.cp(store.path(bob), store.path(alice))!

	assert store.load(alice)!.entries[0].anchor.locate(source) != none
	accept_review(store, alice, vmarkdown.read_markdown_file(alice)!, 'change')!
	clean := os.read_file(alice)!
	assert clean == '# Release\n\nWe **support macOS** first.\n'
	assert build_preview(clean)!.doc.text.contains('We support macOS first.')
	updated := store.load(alice)!.entries
	relocated := updated[0].anchor.locate(clean) or { panic('comment lost its anchor') }
	assert clean[relocated.start..relocated.end] == 'support macOS'
	assert updated[1].state == .accepted
	os.cp(store.path(alice), store.path(bob))!
	assert store.load(bob)!.entries[1].state == .accepted
}

fn test_acceptance_rebases_overlapping_annotations_but_leaves_competing_changes_pending() {
	before := 'Review 旧标题 and the rest.'
	accepted := 'Review 新标题 🙂 and the rest.'
	applied := ReviewEntry{
		kind:        .replacement
		anchor:      anchor_for(before, '旧标题')!
		replacement: '新标题 🙂'
	}
	mut entries := [
		ReviewEntry{ kind: .comment, anchor: anchor_for(before, '标题 and')! },
		ReviewEntry{ kind: .underline, anchor: anchor_for(before, 'Review 旧')! },
		ReviewEntry{ kind: .replacement, anchor: anchor_for(before, '旧标题')!, replacement: '其他标题' },
	]
	rebase_pending_review_anchors(mut entries, applied, accepted)
	assert entries[0].anchor.exact == '新标题 🙂 and'
	assert entries[1].anchor.exact == 'Review 新标题 🙂'
	assert entries[2].anchor.locate(accepted) == none
	assert entries[2].state == .pending
}

fn test_review_overlapping_edit_blocks_acceptance() {
	path := os.join_path(os.temp_dir(), 'vmd-review-conflict-${os.getpid()}.md')
	store := JsonReviewStore{}
	defer {
		os.rm(path) or {}
		os.rm(store.path(path)) or {}
	}
	source := 'We **support desktop** first.'
	edited := 'We **support Linux** first.'
	anchor := anchor_for(source, 'support desktop')!
	os.write_file(path, edited)!
	mut data := store.load(path)!
	data.entries << ReviewEntry{ id: 'change', kind: .replacement, anchor: anchor, replacement: 'support macOS' }
	store.save(path, data)!
	mut failed := false
	accept_review(store, path, vmarkdown.read_markdown_file(path)!, 'change') or {
		assert err.msg() == tr(.review_conflict)
		failed = true
	}
	assert failed
	assert os.read_file(path)! == edited
	assert store.load(path)!.entries[0].state == .pending
}

fn test_review_deletion_persists_without_rewriting_the_document() {
	path := os.join_path(os.temp_dir(), 'vmd-review-delete-${os.getpid()}.md')
	store := JsonReviewStore{}
	defer {
		os.rm(path) or {}
		os.rm(store.path(path)) or {}
	}
	source := 'Keep the accepted Markdown.'
	os.write_file(path, source)!
	anchor := anchor_for(source, 'accepted Markdown')!
	mut snapshot := store.load(path)!
	for kind in [ReviewKind.comment, .replacement, .underline, .block_mark] {
		snapshot.entries << ReviewEntry{ id: kind.str(), kind: kind, anchor: anchor }
	}
	snapshot.entries << ReviewEntry{ id: 'accepted', kind: .replacement, state: .accepted, anchor: anchor }
	snapshot.entries << ReviewEntry{ id: 'applying', kind: .replacement, state: .applying, anchor: anchor }
	store.save(path, snapshot)!
	for entry in snapshot.entries.filter(it.state != .applying) {
		delete_review_entry(store, path, entry.id)!
		assert store.load(path)!.entries.all(it.id != entry.id)
	}
	if _ := delete_review_entry(store, path, 'applying') {
		assert false, 'In-progress replacement was deleted'
	}
	assert store.load(path)!.entries.map(it.id) == ['applying']
	assert os.read_file(path)! == source
}

fn test_review_reply_persists_under_its_parent_and_can_be_removed() {
	path := os.join_path(os.temp_dir(), 'vmd-review-reply-${os.getpid()}.md')
	store := JsonReviewStore{}
	defer {
		os.rm(path) or {}
		os.rm(store.path(path)) or {}
	}
	source := 'Keep the accepted Markdown.'
	os.write_file(path, source)!
	anchor := anchor_for(source, 'accepted Markdown')!
	mut snapshot := store.load(path)!
	snapshot.entries = [
		ReviewEntry{ id: 'comment', kind: .comment, anchor: anchor, message: 'Check this.' },
		ReviewEntry{ id: 'revision', kind: .replacement, anchor: anchor, replacement: 'original Markdown' },
	]
	store.save(path, snapshot)!
	answer := ReviewReply{ id: 'answer', author: 'Bob', text: 'Looks good.' }
	add_review_reply(store, path, 'comment', answer)!
	add_review_reply(store, path, 'revision', answer)!
	reject_review(store, path, 'revision')!
	saved := store.load(path)!
	assert saved.entries.len == 2
	assert saved.entries.all(it.replies == [answer])
	assert saved.entries[1].state == .rejected
	delete_review_reply(store, path, 'comment', answer.id)!
	snapshot = store.load(path)!
	assert snapshot.entries[0].replies.len == 0
	assert snapshot.entries[1].replies == [answer]
	assert os.read_file(path)! == source
}
