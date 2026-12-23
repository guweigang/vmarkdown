module main

import os
import rand

fn test_shelf_roundtrip_and_conflict() ! {
	path := os.join_path(os.temp_dir(), rand.uuid_v4() + '.json')
	defer { os.rm(path) or {} }
	mut shelf, original := read_shelf(path)!
	items := macro_templates(true)
	assert items.map(it.key) == macro_templates(false).map(it.key)
	code := items[0].draft('Select')!
	plan := editable_plan(code)!
	shelf.add_template(' Report ', plan, false)!
	if _ := shelf.add_template('report', plan, false) {
		assert false
	}
	shelf.favorites << shelf.templates[0].key
	shelf.write(path, original)!
	saved, baseline := read_shelf(path)!
	assert saved == shelf
	copy := new_visual_macro(saved.templates[0].name, saved.templates[0].plan)!
	assert editable_plan(copy)! == plan
	assert desktop_plugin_manifest(copy)!.id != desktop_plugin_manifest(code)!.id
	os.write_file(path, 'broken')!
	if _ := shelf.write(path, baseline) {
		assert false
	}
	assert os.read_file(path)! == 'broken'
	if _, _ := read_shelf(path) {
		assert false
	}
}

fn test_batch_permissions_and_snapshot() ! {
	cmd := desktop_plugin_manifest(macro_templates(true).last().draft('Select')!)!.commands[0]
	assert cmd.batch_capable()
	assert !(DesktopPluginCommand{ ...cmd, automation: false }).batch_capable()
	assert !(DesktopPluginCommand{ ...cmd, reads: ['document.selection'] }).batch_capable()
	assert !(DesktopPluginCommand{ ...cmd, writes: ['document.edit', 'review.write'] }).batch_capable()
	$if macos {
		mut app := Desktop{ id: 'one', source: '# 文档' }
		row := MacroBatchItem{ id: app.id, before: app.source }
		assert app.matches_batch(row)
		app.review.tracking = true
		assert !app.matches_batch(row)
		app.review.tracking = false
		app.source += ' changed'
		assert !app.matches_batch(row)
	}
}
