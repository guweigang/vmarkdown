module main

import os
import ui
import vmarkdown

fn test_preview_tasks_map_the_exact_mark_in_nested_lists_and_skip_literal_markers() {
	source := '\uFEFF# 中文\r\n\r\nText <cite>scope</cite>.[^note]\r\n\r\n- [ ] 同名\r\n  - [X] 同名\r\n- [x] 同名\r\n\r\n> 3. [ ] 引用\r\n\r\n```md\r\n- [ ] code\r\n```\r\n\r\n[^note]:\r\n    - [ ] 脚注\r\n'
	preview := build_preview(source)!
	expected_marks := [
		(source.index('[X] 同名') or { panic('missing task fixture marker') }) + 1,
		(source.index('[ ] 同名') or { panic('missing task fixture marker') }) + 1,
		(source.index('[x] 同名') or { panic('missing task fixture marker') }) + 1,
		(source.index('[ ] 引用') or { panic('missing task fixture marker') }) + 1,
	]
	assert preview.task_marks == expected_marks, preview.doc.source
	mut app := Desktop{ source: source, preview: preview, mode: .preview }
	layout := ui.text_view_layout(preview.doc, width: 400)
	projected := app.preview_task_layout(layout)
	boxes := projected.items.filter(it.kind == .check)
	assert boxes.map(it.alt) == preview.task_marks.map(preview_task_action + it.str())
	assert boxes.map(it.checked) == [true, false, true, false]
	content := ui.rich_text_view(id: 'task-test', frame: ui.rect(0, 0, 400, 800), layout: projected)!
	controls := wire_preview_task_boxes(content, projected).children.filter(it.id.starts_with(preview_task_action))
	assert controls.len == 4
	assert controls.all(it.button_behavior && it.accessibility_role == 'checkbox')
	window := DesktopWindow{}
	window.toggle_preview_task(mut app, preview.task_marks[0])!
	assert app.source == source.replace('[X] 同名', '[ ] 同名')
	assert app.dirty()
	window.toggle_preview_task(mut app, preview.task_marks[1])!
	assert app.source == source.replace('  - [X] 同名', '  - [ ] 同名').replace('\r\n- [ ] 同名', '\r\n- [x] 同名')
	window.undo_preview_task(mut app, false)!
	assert app.source == source.replace('[X] 同名', '[ ] 同名')
	window.undo_preview_task(mut app, false)!
	assert app.source == source
	window.undo_preview_task(mut app, true)!
	assert app.source == source.replace('[X] 同名', '[ ] 同名')
}

fn test_preview_task_tracks_and_undoes_before_accepting_through_review_store() {
	path := os.join_path(os.temp_dir(), 'vmd-preview-tasks-${os.getpid()}.md')
	defer {
		os.rm(path) or {}
		os.rm(path + review_sidecar_suffix) or {}
	}
	source := '# 检查\n\n- [ ] 待完成\n- [X] 已完成\n'
	os.write_file(path, source)!
	store := JsonReviewStore{}
	mut window := DesktopWindow{ review_store: store, review_author: 'Alice' }
	window.open_tab(path)!
	mut app := window.current()
	app.mode = .preview
	app.review.tracking = true
	app.review.author = window.author_name()
	first := (source.index('[ ]') or { panic('missing task fixture marker') }) + 1
	second := (source.index('[X]') or { panic('missing task fixture marker') }) + 1
	window.toggle_preview_task(mut app, first)!
	assert app.source == source
	assert os.read_file(path)! == source
	assert !app.dirty()
	assert app.has_saved_suggestions()
	assert app.review.entries.len == 1
	assert app.review.entries[0].state == .pending
	assert app.review.entries[0].anchor.start == first
	assert app.review.entries[0].anchor.exact == ' '
	assert app.review.entries[0].replacement == 'x'
	assert app.preview_task_projection().source.contains('[x] 待完成')
	window.toggle_preview_task(mut app, second)!
	assert app.preview_task_projection().source.contains('[ ] 已完成')
	window.toggle_preview_task(mut app, second)!
	assert app.review.entries.len == 1
	assert app.preview_task_projection().source.contains('[X] 已完成')
	window.undo_preview_task(mut app, false)!
	assert app.review.entries.len == 2
	window.undo_preview_task(mut app, false)!
	window.undo_preview_task(mut app, false)!
	assert app.review.entries.len == 0
	window.undo_preview_task(mut app, true)!
	assert app.review.entries.len == 1
	accept_review(store, path, vmarkdown.read_markdown_file(path)!, app.review.entries[0].id)!
	window.load_review_entries(mut app)!
	app.update_review_document(vmarkdown.read_markdown_file(path)!)!
	assert app.review.entries[0].state == .accepted
	assert app.source == source.replace('[ ] 待完成', '[x] 待完成')
	assert os.read_file(path)! == app.source
	assert !app.dirty()
	assert !app.can_undo_preview_task(false)
}

fn test_shared_editor_task_uses_the_document_undo_history_and_respects_read_only() {
	source := '- [ ] 待完成\n'
	mut app := Desktop{ source: source, preview: build_preview(source)!, mode: .edit }
	window := DesktopWindow{}
	offset := app.preview.task_marks[0]
	window.toggle_preview_task(mut app, offset)!
	assert app.source == '- [x] 待完成\n'
	app.read_only = true
	window.toggle_preview_task(mut app, offset)!
	assert app.source == '- [x] 待完成\n'
	app.read_only = false
	app.undo_visual_edit(false)!
	assert app.source == source
}
