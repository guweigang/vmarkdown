module main

import json2

fn test_plugin_manifest_declares_stable_ids_and_distinct_commands() ! {
	script := '// vmarkdown-plugin: {"apiVersion":3,"id":"vendor.links","name":"Links","commands":[{"id":"count","name":"Count","reads":["markdown.ast"],"queries":{"links":{"kinds":["link"]}}},{"id":"organize","name":"Organize","writes":["document.edit"]}]}'
	manifest := desktop_plugin_manifest(script)!
	assert manifest.id == 'vendor.links'
	assert manifest.commands.map(it.id) == ['count', 'organize']
	assert manifest.commands[0].writes.len == 0
	assert manifest.commands[1].writes == ['document.edit']
	for invalid in [
		'function run() {}',
		script.replace('"apiVersion":3', '"apiVersion":2'),
		script.replace('"id":"vendor.links"', '"id":"../links"'),
		script.replace('"id":"organize"', '"id":"count"'),
		script.replace('"document.edit"', '"network"'),
	] {
		if _ := desktop_plugin_manifest(invalid) {
			assert false, 'An invalid plugin manifest was accepted.'
		}
	}
}

fn test_plugin_ast_queries_use_kind_and_document_or_selection_byte_ranges() ! {
	source := '# 中文\n\n[First](https://example.org)\n\n[Second](https://example.net)\n'
	first := source.index('First') or { panic('missing First') }
	second := source.index('Second') or { panic('missing Second') }
	queries := {
		'first':    DesktopPluginQuery{ kinds: ['link'], range: DesktopPluginRange{ start: first, end: second } }
		'selected': DesktopPluginQuery{ kinds: ['link'], scope: 'selection' }
		'headings': DesktopPluginQuery{ kinds: ['heading'] }
	}
	selection := DesktopPluginSelection{ start: second, end: source.len, text: source[second..] }
	ast := desktop_plugin_ast(source, queries, selection)!
	assert ast.version == 1
	assert ast.queries['first'].map(it.start) == [first]
	assert ast.queries['selected'].map(it.start) == [second]
	assert ast.queries['headings'].len == 1
	command := DesktopPluginCommand{ id: 'test', name: 'Test', reads: ['markdown.ast'], queries: queries }
	context := json2.decode[map[string]json2.Any](desktop_plugin_context(command, source, selection, 'token', map[string]string{})!)!
	assert 'ast' in context && 'snapshot' in context && 'source' !in context && 'selection' !in context
	assert desktop_plugin_ast(source, queries, none)!.queries['selected'].len == 0
	if _ := desktop_plugin_ast(source, {
		'invalid': DesktopPluginQuery{ range: DesktopPluginRange{ start: 3, end: source.len } }
	}, none) {
		assert false, 'A query splitting a UTF-8 character was accepted.'
	}
}

fn test_plugin_edit_result_requires_capability_and_exact_snapshot() ! {
	read_only := DesktopPluginCommand{ id: 'reader', name: 'Read' }
	writer := DesktopPluginCommand{ id: 'writer', name: 'Write', writes: ['document.edit'] }
	assert desktop_plugin_outcome(read_only, '{"message":"Done"}', 'current')!.message == 'Done'
	raw := '{"snapshot":"current","edits":[{"start":0,"end":0,"text":"# New"}]}'
	assert desktop_plugin_outcome(writer, raw, 'current')!.edits[0].text == '# New'
	if _ := desktop_plugin_outcome(read_only, raw, 'current') {
		assert false, 'A read-only command returned edits.'
	}
	if _ := desktop_plugin_outcome(writer, raw, 'stale') {
		assert false, 'A stale snapshot was accepted.'
	}
}

fn test_plugin_batch_rejects_overlap_and_preserves_document_and_history() ! {
	mut app := Desktop{ mode: .edit, source: '中文 and second\n' }
	original := app.source
	for invalid in [
		DesktopPluginPatch{ start: 3, end: 7, text: 'overlap' },
		DesktopPluginPatch{ start: 1, end: 3, text: 'split UTF-8' },
		DesktopPluginPatch{ start: 50, end: 51, text: 'out of bounds' },
	] {
		mut rejected := false
		app.apply_desktop_plugin_patches([
			DesktopPluginPatch{ start: 0, end: 6, text: 'Updated' },
			invalid,
		]) or {
			rejected = true
		}
		assert rejected && app.source == original && app.visual.history.undo.len == 0
	}
	app.apply_desktop_plugin_patches([
		DesktopPluginPatch{ start: 11, end: 17, text: 'third' },
		DesktopPluginPatch{ start: 0, end: 6, text: 'Updated' },
	])!
	assert app.source == 'Updated and third\n'
	assert app.visual.history.undo.len == 1
	app.undo_visual_edit(false)!
	assert app.source == original
}

fn test_plugin_run_failure_preserves_source_locations_and_details() {
	ts := plugin_run_failure('/tmp/Links.ts', 'Organize',
		'plugin.ts:6: Error: Failed\n    at run (vmarkdown-plugin.js:2:13)')
	assert ts.summary == 'Error: Failed'
	assert ts.location(ts.file) == '/tmp/Links.ts:6'
	assert ts.detail.contains('at run')
	syntax := plugin_run_failure('/tmp/Links.ts', 'Organize', 'Error: plugin.ts:9:4: Type expected.')
	assert syntax.line == 9 && syntax.summary == 'Type expected.'
	js := plugin_run_failure('/tmp/Links.js', 'Organize',
		'Error: Failed\n    at run (vmarkdown-plugin.js:5:10)')
	assert js.location(js.file) == '/tmp/Links.js:5'
	unmapped := plugin_run_failure('/tmp/Links.ts', 'Organize',
		'Error: Failed\n    at run (vmarkdown-plugin.js:5:10)')
	assert unmapped.location(unmapped.file) == '/tmp/Links.ts'
}
