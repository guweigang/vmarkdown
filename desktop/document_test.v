module main

import os
import ui

fn test_recent_files_keep_latest_first_and_disambiguate_matching_names() {
	mut window := DesktopWindow{}
	assert !window.recent_files_menu().enabled
	for i in 0 .. (recent_file_limit + 2) {
		window.remember_recent_file('/fixture/${i}/Notes.md')
	}
	assert window.recent_files.len == recent_file_limit
	assert window.recent_files.last() == '/fixture/2/Notes.md'
	window.remember_recent_file('/fixture/4/Notes.md')
	assert window.recent_files[0] == '/fixture/4/Notes.md'
	assert window.recent_files.filter(it == '/fixture/4/Notes.md').len == 1
	menu := window.recent_files_menu()
	assert menu.items[0].title == 'Notes.md — /fixture/4'
	assert menu.items.last().id == 'clear-recent-files'
}

fn test_desktop_markdown_links_resolve_relative_to_the_linking_document() {
	document := '/workspace/docs/index.md'
	assert local_markdown_link('./Reference%20Guide.MD#setup', document)? == os.norm_path('/workspace/docs/Reference Guide.MD')
	assert local_markdown_link('../README.md', document)? == os.norm_path('/workspace/README.md')
	assert local_markdown_link('/other/%E4%B8%AD%E6%96%87.markdown', document)? == os.norm_path('/other/中文.markdown')
	assert local_markdown_link('file://localhost/other/a%23b.md', '')? == os.norm_path('/other/a#b.md')
	assert local_markdown_link('file:///other/Guide.md', '')? == os.norm_path('/other/Guide.md')
	assert local_markdown_link('file://README.md', document)? == os.norm_path('/workspace/docs/README.md')
	assert local_markdown_link('file://articles/Reference%20Guide.MD#setup', document)? == os.norm_path('/workspace/docs/articles/Reference Guide.MD')
	assert local_markdown_link('file://../README.md', document)? == os.norm_path('/workspace/README.md')
	assert local_markdown_link('FILE://./docs.v2/chapter.md', document)? == os.norm_path('/workspace/docs/docs.v2/chapter.md')

	for href in ['https://example.com/README.md', '//example.com/README.md',
		'file://example.com/README.md', 'file://%2f%2fhost/README.md', 'file://host:123/README.md',
		'file://user@host/README.md', 'file://docs/%00bad.md', '#fn-1', './image.png', './bad%00.md'] {
		assert local_markdown_link(href, document) == none
	}
	assert local_markdown_link('./README.md', '') == none
	assert local_markdown_link('file://README.md', '') == none
}

fn test_windows_markdown_links_resolve_local_drive_paths() {
	$if windows {
		document := 'C:/workspace/docs/index.md'
		target := os.norm_path('D:/Reference Guide.md')
		assert local_markdown_link('file:///D:/Reference%20Guide.md#setup', document)? == target
		assert local_markdown_link('file://localhost/D:/Reference%20Guide.md', document)? == target
		assert local_markdown_link('D:/Reference%20Guide.md#setup', document)? == target
		assert local_markdown_link('file://remote/D:/Reference%20Guide.md', document) == none
	}
}

fn test_desktop_document_width_tracks_window_and_outline() {
	mut app := Desktop{}
	assert app.document_width(1080) < 1080
	assert app.document_width(1440) - 2 * reader_inset(app.document_width(1440)) > 850
	app.sidebar_visible = false
	assert app.document_width(1080) == 1080
	assert app.document_width(1440) == 1440
}

fn test_desktop_outline_and_repeated_footnote_targets() {
	source := '# 中文 **标题**\n\nFirst[^note].\n\n## Again\n\nSecond[^note].\n\n## Again\n\n[^note]: Footnote body.\n'
	preview := build_preview(source)!
	assert preview.headings.map(it.label) == ['中文 标题', 'Again', 'Again']
	assert preview.headings.map(it.level) == [1, 2, 2]
	assert preview.headings[1].range.start < preview.headings[2].range.start
	note := preview.anchors['#fn-1']
	first := preview.anchors['#fnref-1-1']
	second := preview.anchors['#fnref-1-2']
	assert first.end <= second.start
	assert second.end <= note.start
	assert preview.doc.text[note.start..note.end].contains('Footnote body.')
	assert preview.doc.links.filter(it == '#fn-1').len == 2
	assert preview.doc.links.contains('#fnref-1-1')
	assert preview.doc.links.contains('#fnref-1-2')
}

fn test_desktop_renders_quotes_and_github_extensions_by_default() {
	source := '> Quoted text\n>\n> > Nested quote\n\n> [!NOTE]\n> Useful information\n\n- [x] Ready\n\n| Status |\n| --- |\n| ~~Draft~~ |\n\nhttps://example.com'
	html := desktop_preview_html(source)!.html
	assert html.count('<blockquote>') == 2
	assert html.contains('class="admonition-note"')
	assert html.contains('<input')
	assert html.contains('<table>')
	assert html.contains('<del>Draft</del>')
	preview := build_preview(source)!
	assert preview.doc.text.contains('Quoted text')
	assert preview.doc.text.contains('Nested quote')
	assert preview.doc.text.contains('Useful information')
	assert !preview.doc.text.contains('[!NOTE]')
	assert preview.doc.links.contains('https://example.com')
}

fn test_desktop_outline_maps_repeated_headings_to_utf8_source() {
	source := '# 第一节 🙂\n\n## Repeat\n\n##\n\n```md\n## Not a heading\n```\n\nRepeat\n------\n'
	preview := build_preview(source)!
	assert preview.headings.map(it.label) == ['第一节 🙂', 'Repeat', 'Repeat']
	first := preview.headings[1].source_offset
	last := preview.headings[2].source_offset
	first_expected := source.index('Repeat') or { -1 }
	last_expected := source.last_index('Repeat') or { -1 }
	assert first == first_expected
	assert last == last_expected
	caret := source[..last].runes().len
	assert caret < last
	location, length := ui.code_editor_selection_to_native(source,
		ui.TextSelection{ anchor: caret, caret: caret })
	assert location == caret + 1
	assert length == 0
}

fn test_desktop_new_tabs_are_distinct_and_editable() {
	mut window := DesktopWindow{}
	window.new_tab()
	mut first := window.current()
	assert first.title() == 'Untitled'
	assert first.mode == .edit
	first.mode = .source
	assert !first.dirty()
	first.source = '# Draft'
	first.sync_source_outline()
	window.new_tab()
	second := window.current()
	assert second.id != first.id
	assert second.title() == 'Untitled 2'
	assert second.source == ''
	assert first.dirty()
	assert first.headings()[0].label == 'Draft'
}

fn test_desktop_open_update_and_save() {
	directory := os.join_path(os.temp_dir(), 'vmarkdown-desktop-test-${os.getpid()}')
	os.mkdir(directory)!
	path := os.join_path(directory, 'example.md')
	defer {
		os.rm(path) or {}
		os.rmdir(directory) or {}
	}
	os.write_file(path, '# Initial\n')!
	mut app := Desktop{}
	app.open_document(path)!
	assert app.preview.headings[0].label == 'Initial'
	app.source = '# 中文修改\n'
	app.mode = .source
	app.update_preview()!
	assert app.mode == .source
	assert app.dirty()
	assert app.preview.headings[0].label == '中文修改'
	assert os.read_file(path)! == '# Initial\n'
	app.save_document()!
	assert !app.dirty()
	assert os.read_file(path)! == '# 中文修改\n'
}

fn test_desktop_tabs_keep_unsaved_source_and_reuse_an_open_path() {
	directory := os.join_path(os.temp_dir(), 'vmarkdown-tab-test-${os.getpid()}')
	os.mkdir(directory)!
	first := os.join_path(directory, 'first.md')
	second := os.join_path(directory, 'second.md')
	defer {
		os.rm(first) or {}
		os.rm(second) or {}
		os.rmdir(directory) or {}
	}
	os.write_file(first, '# First\n')!
	os.write_file(second, '# Second\n')!
	mut window := DesktopWindow{}
	window.open_tab(first)!
	mut document := window.current()
	document.source = '# Unsaved **text**\n'
	document.mode = .source
	window.open_tab(second)!
	assert window.current().source == '# Second\n'
	window.open_tab(first)!
	assert window.documents.len == 2
	assert window.current().mode == .source
	assert window.current().source == '# Unsaved **text**\n'
	assert window.current().plain_text()! == 'Unsaved text'
	assert os.read_file(first)! == '# First\n'
	window.close_tab(window.active)
	assert window.current().source == '# Second\n'
}

fn test_desktop_batch_tab_close_uses_the_clicked_tab_as_anchor() {
	mut window := DesktopWindow{}
	for _ in 0 .. 4 {
		window.new_tab()
	}
	anchor := 1
	assert window.tab_close_targets(anchor, .tab) == [1]
	assert window.tab_close_targets(anchor, .others) == [0, 2, 3]
	assert window.tab_close_targets(anchor, .left) == [0]
	assert window.tab_close_targets(anchor, .right) == [2, 3]
	assert window.tab_close_targets(0, .left).len == 0
	assert window.tab_close_targets(3, .right).len == 0

	active := window.current().id
	window.close_tabs(window.tab_close_targets(anchor, .left), anchor)
	assert window.current().id == active
	kept := window.documents[0].id
	window.close_tabs(window.tab_close_targets(0, .others), 0)
	assert window.documents.len == 1
	assert window.current().id == kept
	assert window.tab_close_targets(0, .others).len == 0
}

fn test_desktop_tab_badge_follows_unsaved_changes() {
	mut window := DesktopWindow{}
	window.new_tab()
	mut document := window.current()
	theme := desktop_theme()
	assert window.tab_config(1080, theme).items[0].badge == ''
	document.source = 'Unsaved Markdown'
	tab := window.tab_config(1080, theme).items[0]
	expected := $if macos { document_tab_dirty_badge } $else { tr(.unsaved_tab) }
	assert tab.badge == expected
	assert tab.accessibility_label.contains(tr(.unsaved_tab))
	assert tab.tooltip.contains(tr(.unsaved_tab))
	document.source = ''
	assert window.tab_config(1080, theme).items[0].badge == ''
}

fn test_source_highlight_offsets_cover_cjk_and_utf16_surrogate_pairs() {
	assert source_utf16_offsets('a中📌z') == [u64(0), 1, 2, 4, 5]
}
