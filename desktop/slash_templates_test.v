module main

fn test_slash_detects_standalone_input_and_preserves_literal_slashes() {
	mut app := Desktop{ source: '- 列表\n\n/', mode: .edit }
	app.update_preview()!
	app.set_source_caret(app.source.len)
	app.visual.active = 1
	app.update_slash_edit('- 列表\n\n', true)
	menu := app.slash_menu?
	assert menu.position == app.source.len - 1
	app.return_from_slash_group(menu)
	assert app.slash_menu == none
	assert app.source == '- 列表\n\n/'

	app.source = 'example.com/'
	app.update_preview()!
	app.set_source_caret(app.source.len)
	app.visual.active = 0
	app.update_slash_edit('example.com', true)
	assert app.slash_menu == none
}

fn test_snippet_offsets_follow_utf8_replacements_and_keep_crlf() {
	prefix := '# 标题\r\n\r\n'
	template, mut snippet := expand_slash_template('[{text}]({url})\n', prefix.len, '\r\n', true)
	before := prefix + template
	assert before == prefix + '[正文](https://example.com)\r\n'
	first := snippet.fields[0]
	assert before[first.start..first.end] == '正文'
	after := before[..first.start] + '页面🙂' + before[first.end..]
	assert snippet.rebase(before, after)
	label := snippet.fields[0]
	url := snippet.fields[1]
	assert after[label.start..label.end] == '页面🙂'
	assert after[url.start..url.end] == 'https://example.com'
	assert !snippet.rebase(after, 'changed ' + after)
}

fn test_slash_menu_is_compact_and_groups_templates_by_element_type() {
	root := SlashMenu{}
	assert root.labels(true) == ['标题', '列表', '行内元素', '区块']
	assert slash_menu_width(root.labels(true), '') < 160
	// Headless Windows measures with the system fallback font.
	max_width := $if windows { 220 } $else { 180 }
	assert slash_menu_width(root.labels(false), '') < max_width
	assert SlashMenu{ group: 2 }.labels(true).filter(it in ['链接', '图片']).len == 2
	assert SlashMenu{ group: 3 }.labels(true).contains('表格')
}

fn test_slash_search_matches_both_languages_and_ranks_exact_matches() {
	assert SlashMenu{ query: '表' }.labels(true)[0] == '表格'
	assert SlashMenu{ query: '表格' }.labels(false) == ['Table']
	assert SlashMenu{ query: 'TABLE' }.labels(true) == ['表格']
	assert SlashMenu{ query: 'code block' }.labels(false)[0] == 'Code block'
	assert SlashMenu{ query: 'zzz' }.length() == 0
}

fn test_slash_query_tracks_committed_bytes_and_leaves_the_rest_of_the_document_alone() {
	prefix := '# 测试\n\n'
	suffix := '\n\n原文'
	mut app := Desktop{ mode: .edit }
	for text in ['/', '/表', '/表格', '/表'] {
		before := app.source
		app.source = prefix + text + suffix
		app.update_preview()!
		app.visual.active = 1
		app.set_source_caret(prefix.len + text.len)
		previous := if before == '' { prefix + suffix } else { before }
		app.update_slash_edit(previous, true)
		menu := app.slash_menu?
		assert app.source[menu.position..menu.end] == text
		assert menu.query == text[1..]
		assert app.source[menu.end..] == suffix
	}
	app.slash_menu = none
	before := app.source
	app.source = prefix + '/表格原文' + suffix
	app.update_preview()!
	app.visual.active = 1
	app.set_source_caret(app.source.len - suffix.len)
	app.update_slash_edit(before, true)
	assert app.slash_menu == none
}
