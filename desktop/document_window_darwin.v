module main

import macos
import ui

#flag darwin -framework CoreGraphics
#include "@VMODROOT/desktop/document_window_darwin.m"

fn C.vmd_configure_document_window(voidptr, f64, f64, voidptr)
fn C.vmd_insert_edit_menu(macos.Id)
fn C.vmd_localize_app_menu(&char, &char, &char)
fn C.vmd_update_toolbar_glass(voidptr)
fn C.vmd_update_review_glass(voidptr)
fn C.vmd_run_workspace_menu(voidptr, macos.Id, f64, f64) i64
fn C.vmd_forward_text_key_down(voidptr) bool
fn C.vmd_focus_document_preview(voidptr)
fn C.vmd_observe_document_keys(voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr)
fn C.vmd_observe_table_pointer(voidptr, voidptr)
fn C.vmd_observe_tab_context_clicks(voidptr, voidptr)
fn C.vmd_run_tab_context_menu(voidptr, macos.Id) i64

fn configure_document_window() {
	C.vmd_configure_document_window(ui.native_window_handle(), 550, 330,
		voidptr(confirm_workspace_close))
	C.vmd_observe_table_pointer(ui.native_window_handle(), voidptr(update_table_pointer))
	C.vmd_observe_document_keys(ui.native_window_handle(), voidptr(move_macos_between_blocks),
		voidptr(handle_review_shortcut), voidptr(handle_slash_key), voidptr(handle_selection_format_shortcut),
		voidptr(cycle_macos_tab), voidptr(run_preview_task_history), voidptr(can_run_preview_task_history),
		voidptr(handle_workspace_search_key), voidptr(run_desktop_edit_history), voidptr(desktop_edit_history_state))
}

fn move_macos_between_blocks(direction i32, vertical bool) bool {
	return move_visual_between_blocks(int(direction), vertical)
}

fn can_run_preview_task_history(redo bool) bool {
	return unsafe { desktop }.current().can_undo_preview_task(redo)
}

fn focus_document_preview() {
	window := macos.Id(ui.native_window_handle())
	content := macos.msg_id(window, 'contentView')
	if view := find_native_view(content, ui.text_view_scroll_id(preview_id), false) {
		C.vmd_focus_document_preview(voidptr(view))
	}
}

fn cycle_macos_tab(backward bool) bool {
	return run_document_menu_key(ui.KeyEvent{ code: .tab, ctrl: true, shift: backward })
}

fn handle_native_text_shortcut(event ui.KeyEvent) {
	if event.cmd && run_document_menu_key(event) {
		ui.consume_key()
		return
	}
	if event.cmd && !event.ctrl && !event.alt
		&& event.code in [.left, .right, .up, .down, .backspace, .delete] {
		if C.vmd_forward_text_key_down(ui.native_window_handle()) {
			ui.consume_key()
		}
	}
}

fn update_review_glass(_ voidptr) {
	C.vmd_update_review_glass(ui.native_window_handle())
}

fn update_toolbar_glass(_ voidptr) {
	C.vmd_update_toolbar_glass(ui.native_window_handle())
}

fn update_window_edited(edited bool) {
	window := macos.Id(ui.native_window_handle())
	if window != unsafe { nil } && macos.msg_bool(window, 'isDocumentEdited') != edited {
		macos.msg_void_bool(window, 'setDocumentEdited:', edited)
	}
}

fn (app &Desktop) update_window_document() {
	window := macos.Id(ui.native_window_handle())
	if window == unsafe { nil } {
		return
	}
	url := if app.path == '' {
		macos.Id(unsafe { nil })
	} else {
		macos.msg_id1(macos.get_class('NSURL'), 'fileURLWithPath:', macos.nsstring(app.path))
	}
	macos.msg_void1(window, 'setRepresentedURL:', url)
}

struct NativeEditCommand {
	title    UiText
	selector string
	key      string
}

fn install_native_edit_menu() {
	menu := macos.msg_id1(macos.alloc('NSMenu'), 'initWithTitle:', macos.nsstring(tr(.edit)))
	defer { macos.release(menu) }
	for i, command in [
		NativeEditCommand{.undo, 'undo:', 'z'},
		NativeEditCommand{.redo, 'redo:', 'z'},
		NativeEditCommand{.cut, 'cut:', 'x'},
		NativeEditCommand{.selection_copy, 'copy:', 'c'},
		NativeEditCommand{.paste, 'paste:', 'v'},
		NativeEditCommand{.select_all, 'selectAll:', 'a'},
	] {
		if i == 2 || i == 5 {
			macos.msg_void1(menu, 'addItem:', macos.msg_id(macos.get_class('NSMenuItem'), 'separatorItem'))
		}
		item := macos.msg_id3(macos.alloc('NSMenuItem'), 'initWithTitle:action:keyEquivalent:',
			macos.nsstring(tr(command.title)), macos.Id(voidptr(macos.sel(command.selector))),
			macos.nsstring(command.key))
		if command.title == .redo {
			macos.msg_void_u64(item, 'setKeyEquivalentModifierMask:', (u64(1) << 20) | (u64(1) << 17))
		}
		macos.msg_void1(menu, 'addItem:', item)
		macos.release(item)
	}
	C.vmd_insert_edit_menu(menu)
}

fn show_workspace_menu(_ voidptr) {
	window := unsafe { desktop }
	menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
	defer { macos.release(menu) }
	commands := [
		ui.MenuItem{ id: 'open', title: tr(.open) },
		window.recent_files_menu(),
		ui.MenuItem{ id: 'open-directory', title: tr(.open_directory) },
		ui.MenuItem{ separator: true },
		ui.MenuItem{ id: 'show-outline', title: tr(.show_outline), enabled: window.documents.len > 0 },
		ui.MenuItem{ id: 'review:show', title: tr(.review_show), enabled: window.documents.len > 0 },
	]
	mut actions := []string{}
	append_native_menu_commands(menu, commands, mut actions)
	selected := C.vmd_run_workspace_menu(ui.native_window_handle(), menu, workspace_more_x,
		(header_height + toolbar_control_size) / 2 + 3)
	if selected > 0 && selected <= actions.len {
		on_action(actions[selected - 1])
	}
}

fn observe_tab_context_clicks() {
	C.vmd_observe_tab_context_clicks(ui.native_window_handle(), voidptr(show_tab_context_menu))
}

fn show_tab_context_menu(event voidptr, identifier macos.Id) bool {
	action := macos.utf8_string(identifier)
	ui.component_action_part(tabs_id, action) or { return false }
	mut window := unsafe { desktop }
	for index, document in window.documents {
		if action != ui.tab_bar_tab_action(tabs_id, document.id)
			&& action != ui.tab_bar_close_action(tabs_id, document.id) {
			continue
		}
		menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
		defer { macos.release(menu) }
		scopes := [TabCloseScope.tab, .others, .left, .right]
		labels := [UiText.close_tab, .close_other_tabs, .close_tabs_left, .close_tabs_right]
		mut commands := []ui.MenuItem{}
		for i, scope in scopes {
			if scope == .others {
				commands << ui.MenuItem{ separator: true }
			}
			commands << ui.MenuItem{
				id:      scope.str()
				title:   tr(labels[i])
				enabled: window.tab_close_targets(index, scope).len > 0
			}
		}
		if window.can_show_file_in_tree(document) {
			commands << ui.MenuItem{ separator: true }
			commands << ui.MenuItem{ id: 'show-file-in-tree', title: tr(.show_file_in_tree) }
		}
		mut actions := []string{}
		append_native_menu_commands(menu, commands, mut actions)
		selected := C.vmd_run_tab_context_menu(event, menu)
		if selected > 0 && selected <= actions.len {
			for current_index, current in window.documents {
				if current.id == document.id {
					if actions[selected - 1] == 'show-file-in-tree' {
						window.activate_tab(current_index)
						window.show_file_in_tree()
					} else {
						window.confirm_close_tabs(current_index, scopes[selected - 1])
					}
					break
				}
			}
		}
		return true
	}
	return false
}

fn append_native_menu_commands(menu macos.Id, commands []ui.MenuItem, mut actions []string) {
	for command in commands {
		if command.separator {
			item := macos.msg_id(macos.get_class('NSMenuItem'), 'separatorItem')
			macos.msg_void1(menu, 'addItem:', item)
			continue
		}
		native := macos.msg_id3(macos.alloc('NSMenuItem'), 'initWithTitle:action:keyEquivalent:',
			macos.nsstring(command.title), macos.Id(unsafe { nil }), macos.nsstring(''))
		if command.items.len > 0 {
			submenu := macos.msg_id1(macos.alloc('NSMenu'), 'initWithTitle:', macos.nsstring(command.title))
			append_native_menu_commands(submenu, command.items, mut actions)
			macos.msg_void1(native, 'setSubmenu:', submenu)
			macos.release(submenu)
		} else {
			actions << command.id
			macos.msg_void_u64(native, 'setTag:', u64(actions.len))
		}
		macos.msg_void_bool(native, 'setEnabled:', command.enabled)
		macos.msg_void1(menu, 'addItem:', native)
		macos.release(native)
	}
}

$if gcboehm ? {
	fn C.vmd_seconds_since_input() f64
	fn C.vmd_schedule_memory_release(fn ())
	fn C.GC_gcollect_and_unmap()

	const desktop_idle_release_bytes = 160 * 1024 * 1024

	fn release_idle_memory() {
		collect_idle_memory(false)
	}

	fn release_remaining_idle_memory() {
		collect_idle_memory(true)
	}

	fn collect_idle_memory(second_pass bool) {
		heap := gc_heap_usage()
		if ui.native_window_handle() == unsafe { nil }
			|| (!second_pass && heap.heap_size < desktop_idle_release_bytes)
			|| (second_pass && heap.free_bytes < 64 * 1024 * 1024) {
			return
		}
		if C.vmd_seconds_since_input() < 2.0 || visual_has_marked_text()
			|| unsafe { desktop }.current().visual.pending_lines > 0 {
			C.vmd_schedule_memory_release(if second_pass {
				release_remaining_idle_memory
			} else {
				release_idle_memory
			})
			return
		}
		// A full collection can stop the UI thread. Return spare heap pages only
		// after the user pauses, outside the native drawing and input callbacks.
		C.GC_gcollect_and_unmap()
		if !second_pass && gc_heap_usage().free_bytes >= 64 * 1024 * 1024 {
			C.vmd_schedule_memory_release(release_remaining_idle_memory)
		}
	}
}
