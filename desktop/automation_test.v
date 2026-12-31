module main

import json2
import os
import vmarkdown

fn test_macro_model_distinguishes_markdown_content_and_source_markers() ! {
	s := '# **标题🙂**\r\n\r\n**正文** [链接](https://example.org) `登陆`\r\n\r\n| Owner | 数量 |\r\n| --- | --- |\r\n| **甲** |   |\r\n\r\n`![](fake)` ![](real)\r\n\r\n~~~v\r\n## ignored\r\n~~~\r\n'
	nodes := macro_model(s)!
	h := nodes.filter(it.kind == 'heading')
	assert h.len == 1 && h[0].marker == 0 && h[0].label == '标题🙂'
	assert s[h[0].start..h[0].end] == '**标题🙂**'
	assert nodes.filter(it.kind == 'text').all(!s[it.start..it.end].contains('登陆'))
	assert nodes.filter(it.kind == 'paragraph').any(s[it.start..it.end].starts_with('**正文**'))
	table := nodes.filter(it.kind == 'table')[0]
	assert table.rows.len == 2
	assert s[table.rows[1][0].start..table.rows[1][0].end] == '**甲**'
	assert table.rows[1][1].start == table.rows[1][1].end && s[table.rows[1][1].start] == `|`
	image := nodes.filter(it.kind == 'image')[0]
	assert image.start == (s.index('![](real)') or { -1 })
	assert image.url == 'real' && image.label == ''
	assert nodes.filter(it.kind == 'link')[0].url == 'https://example.org'
	assert nodes.filter(it.kind == 'code_block')[0].label == 'v'
}

fn test_macro_permissions_are_checked_by_the_host() ! {
	cmd := DesktopPluginCommand{ id: 'example', name: 'Example', automation: true, reads: ['document.selection'], writes: ['review.write'] }
	raw := desktop_plugin_context(cmd, 'private text', DesktopPluginSelection{ start: 8, end: 12, text: 'text' }, 'token', map[string]string{})!
	allowed := json2.decode[map[string]json2.Any](raw)!
	assert 'source' !in allowed && 'model' !in allowed && !raw.contains('private')
	review := '{"reviews":[{"kind":"comment","start":0,"end":1,"text":"Why?"}],"snapshot":"token"}'
	assert desktop_plugin_outcome(cmd, review, 'token')!.reviews.len == 1
	for command in [DesktopPluginCommand{ ...cmd, writes: [] },
		DesktopPluginCommand{ ...cmd, automation: false }] {
		if _ := desktop_plugin_outcome(command, review, 'token') {
			assert false
		}
	}
	if _ := desktop_plugin_outcome(cmd, review, 'different') {
		assert false
	}
	mixed := review.replace('{"reviews"', '{"edits":[{"start":0,"end":1,"text":"a"}],"reviews"')
	if _ := desktop_plugin_outcome(DesktopPluginCommand{
		...cmd
		writes: [
			'review.write',
			'document.edit',
		]
	}, mixed, 'token') {
		assert false
	}
}

fn test_macro_review_batch_persists_and_accepts_only_on_request() ! {
	root := os.join_path(os.temp_dir(), 'vmd-macro-${os.getpid()}')
	os.mkdir(root)!
	defer { os.rmdir_all(root) or {} }
	path := os.join_path(root, '稿件.md')
	source := '登陆🙂\n'
	os.write_file(path, source)!
	window := DesktopWindow{ review_author: 'Editor' }
	app := Desktop{ source: source, path: path, original: vmarkdown.read_markdown_file(path)! }
	comment := MacroReview{ kind: 'comment', start: 6, end: 10, text: 'Check' }
	change := MacroReview{ kind: 'replacement', start: 0, end: 6, text: '登录' }
	if _ := window.save_macro_reviews(app, [comment, MacroReview{ ...change, end: 2 }]) {
		assert false
	}
	assert !os.exists(path + review_sidecar_suffix)
	os.write_file(path, 'external')!
	if _ := window.save_macro_reviews(app, [comment]) {
		assert false
	}
	assert !os.exists(path + review_sidecar_suffix)
	os.write_file(path, source)!
	window.save_macro_reviews(app, [comment, change])!
	store := window.review_store
	loaded := store.load(path)!
	assert loaded.entries.len == 2 && loaded.entries[0].author == 'Editor'
	assert loaded.entries[0].anchor.exact == '🙂'
	assert os.read_file(path)! == source
	accept_review(store, path, app.original, loaded.entries[1].id)!
	assert os.read_file(path)! == '登录🙂\n'
}

fn test_host_parity() ! {
 src:='<cite>\n\n# 采购报告🙂\n\n</cite>\n\n~~~\n# 假标题\n~~~\n'
 headings:=build_preview(src)!.headings
 macro_nodes:=macro_model(src)!.filter(it.kind=='heading')
 ast:=desktop_plugin_ast(src,{'h':DesktopPluginQuery{kinds:['heading']}},none)!
 assert headings.len==1 && ast.queries['h'].len==1 && macro_nodes.len==1
 assert headings[0].label==macro_nodes[0].label
 assert headings[0].source_offset==ast.queries['h'][0].start
}
