module main

import os
import rand
import ui

fn test_review_project_transfers_are_exclusive() ! {
	tmp := os.join_path(os.temp_dir(), rand.uuid_v4())
	defer { os.rmdir_all(tmp) or {} }
	doc := rand.uuid_v4()
	round := rand.uuid_v4()
	src := os.join_path(tmp, 'history')
	dest := os.join_path(tmp, 'project')
	path := os.join_path(tmp, 'report.mdocx')
	a := NativeBook{ round_id: round, text: '采购报告' }
	current := NativeBook{ history_id: doc, text: '本地采购报告' }
	share := version_add(src, '分享', round, '首轮', '', a.encode()!)!
	data := current.encode()!
	os.write_file_array(path, data)!
	version_add(src, '合并前', round, '财务', '', data)!
	transfer_project(path, data, src, dest)!
	if _ := transfer_project(path, data, src, dest) {
		assert false
	}
	old := os.join_path(dest, 'History')
	rows := version_events(old)!
	assert rows.len == 2
	next := os.join_path(tmp, 'moved')
	transfer_attach(old, next, doc, rows)!
	assert version_read(next, share)! == a
	if _ := transfer_attach(old, next, doc, rows) {
		assert false
	}
	bad := os.join_path(tmp, 'bad')
	if _ := transfer_attach(old, bad, rand.uuid_v4(), rows) {
		assert false
	}
	assert !os.exists(bad)
	os.write_file(version_file(old, share.digest)!, 'broken')!
	if _ := transfer_attach(old, bad, doc, rows) {
		assert false
	}
	assert !os.exists(bad)
	assert os.read_bytes(path)! == data
}

fn test_grouped_file_shortcuts() ! {
	mut w := DesktopWindow{}
	w.new_tab()
	menus := w.document_menus()
	assert menus[0].items[2].id == 'open'
	assert menus[0].items.all(it.id != 'ai-inline')
	assert document_menu_key(menus, ui.KeyEvent{ cmd: true, code: ._1 })? == 'edit'
	assert document_menu_key(menus, ui.KeyEvent{ cmd: true, code: .k })? == 'ai-inline'
	assert document_menu_key(menus, ui.KeyEvent{ cmd: true, code: .s })? == 'save'
}
