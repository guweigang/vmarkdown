module main

import os
import ui

fn test_document_budget_rebuilds_evicted_preview_without_dropping_edits() {
	mut window := DesktopWindow{}
	for i in 0 .. 6 {
		window.new_tab()
		mut app := window.current()
		app.source = '# Draft ${i}\n\nStill here.'
		app.update_preview()!
		app.set_source_caret(app.source.len)
		app.visual.metrics = VisualFieldMetrics{ glyphs: [VisualGlyph{}] }
		app.sheets = SheetLayout{ width: 650 }
		app.chapter_drag = ChapterDrag{ source: app.source }
		app.mode_focus_pending = app.editor_selection
	}
	assert window.documents.filter(!it.preview_suspended).len == desktop_warm_previews + 1
	mut first := window.documents[0]
	assert first.preview_suspended
	assert first.visual.metrics.glyphs.len == 0 && first.sheets.width == 0
	assert first.chapter_drag == none && first.mode_focus_pending == none
	assert window.current().visual.metrics.glyphs.len == 1
	assert first.preview.doc.text == ''
	assert first.dirty()
	assert first.source_caret() == first.source.len
	first.resume_document_preview()!
	assert first.preview.doc.text.contains('Still here.')
	assert first.source_caret() == first.source.len
	assert first.dirty()
	for _ in 0 .. desktop_tab_limit {
		window.new_tab()
	}
	assert window.documents.len == desktop_tab_limit
	assert first in window.documents
}

fn test_directory_budget_discards_old_branches_and_reloads_the_selected_path() {
	root := os.join_path(os.temp_dir(), 'vmd-tree-budget-${os.getpid()}')
	os.mkdir_all(root)!
	defer { os.rmdir_all(root) or {} }
	mut pane := DirectoryPane{}
	for i in 0 .. directory_branch_limit + 4 {
		folder := os.join_path(root, 'Folder ${i}')
		os.mkdir(folder)!
		os.write_file(os.join_path(folder, 'Notes.md'), '# Notes')!
	}
	first := os.real_path(os.join_path(root, 'Folder 0'))
	last := os.real_path(os.join_path(root, 'Folder ${directory_branch_limit + 3}'))
	pane.open(root)!
	for i in 0 .. directory_branch_limit + 4 {
		folder := os.real_path(os.join_path(root, 'Folder ${i}'))
		pane.apply(ui.TreeViewStep{ expand: folder, load: folder })!
	}
	assert pane.loaded_branches.len == directory_branch_limit
	dropped := ui.tree_view_find(pane.nodes, first)?
	assert dropped.has_children
	assert !dropped.expanded
	assert dropped.children.len == 0
	pane.apply(ui.TreeViewStep{ collapse: last })!
	assert pane.loaded_branches.len == directory_branch_limit - 1
	file := os.join_path(first, 'Notes.md')
	pane.select_file(file)
	assert ui.tree_view_find(pane.nodes, file)?.selected
}

fn test_cache_budget_evicts_least_recently_used_keys_and_history_uses_a_byte_limit() {
	mut cache := CacheBudget{}
	assert cache.touch('one', 2, 3, 6) == []
	assert cache.touch('two', 2, 3, 6) == []
	assert cache.touch('one', 2, 3, 6) == []
	assert cache.touch('three', 3, 3, 6) == ['two']
	assert cache.bytes == 5
	assert retained_history_start([3 * 1024 * 1024, 2 * 1024 * 1024, 1024]) == 1
	assert retained_history_start([desktop_undo_bytes + 1]) == 1
}

fn test_directory_scan_has_a_bounded_prefix() {
	root := os.join_path(os.temp_dir(), 'vmd-bounded-directory-${os.getpid()}')
	os.mkdir_all(root)!
	defer { os.rmdir_all(root) or {} }
	for i in 0 .. 12 {
		os.write_file(os.join_path(root, 'File ${i}.md'), '')!
	}
	names, more := bounded_directory_names(root, 4)!
	assert names.len == 4
	assert more
}

fn test_oversized_markdown_is_rejected_before_building_a_preview() {
	path := os.join_path(os.temp_dir(), 'vmd-oversized-${os.getpid()}.md')
	defer { os.rm(path) or {} }
	mut file := os.create(path)!
	file.seek(desktop_document_bytes, .start)!
	file.write_string('x')!
	file.close()
	if _ := read_desktop_document(path) {
		assert false
	} else {
		assert err.msg() == tr(.document_size_limit)
	}
}

fn build_and_discard_previews(source string) ! {
	for _ in 0 .. 18 {
		result := build_preview(source)!
		assert result.structure.nodes.len > 1000
	}
}

fn test_discarded_previews_release_ast_visitor_state() {
	mut source := '# Memory test\n\n'
	for i in 0 .. 400 {
		source += '## Section ${i}\n\nParagraph with inline `code`.\n\n- First item\n- Second item\n\n'
	}
	build_and_discard_previews(source)!
	gc_collect()
	warm := gc_heap_usage()
	for _ in 0 .. 3 {
		build_and_discard_previews(source)!
	}
	gc_collect()
	final := gc_heap_usage()
	if warm.heap_size > 0 {
		assert final.heap_size - final.free_bytes <= warm.heap_size - warm.free_bytes + 2 * 1024 * 1024
	}
}

fn test_bounded_document_open_accepts_an_empty_markdown_file() {
	path := os.join_path(os.temp_dir(), 'vmd-empty-${os.getpid()}.md')
	os.write_file(path, '')!
	defer { os.rm(path) or {} }
	mut window := DesktopWindow{}
	window.open_tab(path)!
	assert window.documents.len == 1
	assert window.current().source == ''
	assert !window.current().dirty()
}
