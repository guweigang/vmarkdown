module main

import os

fn test_document_data_permissions() ! {
	script := os.read_file(os.join_path(@VMODROOT, 'examples', 'plugins', '文稿数据自动化.js'))!
	manifest := desktop_plugin_manifest(script)!
	for command in manifest.commands {
		assert DocumentCall{ tool: 'document_data', operation: command.id }.valid()
		ctx := desktop_plugin_context(command, 'private-column', none, 'session', {})!
		assert !ctx.contains('private-column')
		raw := '{"snapshot":"session","dataRequest":"${command.id}"}'
		assert desktop_plugin_outcome(command, raw, 'session')!.data_request == command.id
		if _ := desktop_plugin_outcome(DesktopPluginCommand{ id: 'test', name: 'Test' }, raw, 'session') {
			assert false
		}
		if _ := desktop_plugin_outcome(command, raw, 'stale') {
			assert false
		}
		for bad in [raw.replace(command.id, 'apply'), raw.replace('}', ',"path":"/tmp/data"}'),
			raw.replace('}', ',"edits":[]}')] {
			if _ := desktop_plugin_outcome(command, bad, 'session') {
				assert false
			}
		}
	}
	for invalid in [
		script.replace('"document.data"', '"document.data","document.text"'),
		script.replace('"writes":[]', '"writes":["document.edit"]'),
	] {
		if _ := desktop_plugin_manifest(invalid) {
			assert false
		}
	}
	assert !DocumentCall{ tool: 'document_data', operation: 'refresh', query: 'path' }.valid()
}
