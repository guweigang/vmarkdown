module main

import encoding.base64
import os
import ui

const recent_file_limit = 12
const recent_file_action = 'recent-file:'

fn (mut window DesktopWindow) remember_recent_file(path string) {
	if window.recent_files.len > 0 && window.recent_files[0] == path {
		return
	}
	mut paths := [path]
	for entry in window.recent_files {
		if entry != path && paths.len < recent_file_limit {
			paths << entry
		}
	}
	window.recent_files = paths
	if ui.native_window_handle() != unsafe { nil } {
		save_recent_files(paths)
	}
}

fn (window &DesktopWindow) recent_files_menu() ui.MenuItem {
	mut names := map[string]int{}
	for path in window.recent_files {
		names[os.file_name(path)]++
	}
	mut items := []ui.MenuItem{cap: window.recent_files.len + 2}
	for path in window.recent_files {
		name := os.file_name(path)
		items << ui.MenuItem{
			id:    recent_file_action + base64.encode_str(path)
			title: if names[name] > 1 { '${name} — ${os.dir(path)}' } else { name }
		}
	}
	if items.len > 0 {
		items << ui.MenuItem{ separator: true }
		items << ui.MenuItem{ id: 'clear-recent-files', title: tr(.clear_recent_files) }
	}
	return ui.MenuItem{
		title:   tr(.open_recent_files)
		enabled: items.len > 0
		items:   items
	}
}

fn (mut window DesktopWindow) handle_recent_file_action(action string) bool {
	if action == 'clear-recent-files' {
		window.recent_files.clear()
		save_recent_files(window.recent_files)
		window.install_menus()
		return true
	}
	if !action.starts_with(recent_file_action) {
		return false
	}
	path := base64.decode_str(action[recent_file_action.len..])
	if path !in window.recent_files {
		return true
	}
	if !os.is_file(path) {
		window.recent_files = window.recent_files.filter(it != path)
		save_recent_files(window.recent_files)
		window.install_menus()
		ui.alert(tr(.open_failed), path)
		return true
	}
	mut leaving := window.current()
	leaving.capture_view()
	window.open_tab(path) or {
		ui.alert(tr(.open_failed), err.msg())
		return true
	}
	window.restore_active()
	return true
}
