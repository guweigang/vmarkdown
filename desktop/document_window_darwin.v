module main

import macos
import ui

#flag darwin -framework CoreGraphics
#include "@VMODROOT/desktop/document_window_darwin.m"

fn C.vmd_document_toolbar_inset(voidptr) f64
fn C.vmd_document_full_screen(voidptr) bool

fn document_navigation_x() f64 {
	return if C.vmd_document_full_screen(ui.native_window_handle()) { header_edge_inset } else { 95.0 }
}

fn C.vmd_configure_document_window(voidptr, f64, f64, f64, voidptr, fn ())
fn C.vmd_insert_edit_menu(macos.Id, fn () bool, fn () bool, fn () bool, fn (int, bool) bool)
fn C.vmd_localize_app_menu(&char, &char, &char, &char, &char)
fn C.vmd_update_toolbar_glass(voidptr)
fn C.vmd_update_review_glass(voidptr)
fn C.vmd_run_workspace_menu(voidptr, macos.Id, f64, f64) i64
fn C.vmd_forward_text_key_down(voidptr) bool
fn C.vmd_focus_document_preview(voidptr)
fn C.vmd_reveal_workspace_index(&char)
fn C.vmd_observe_document_keys(voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr, voidptr)
fn C.vmd_observe_table_pointer(voidptr, voidptr)
fn C.vmd_observe_tab_context_clicks(voidptr, voidptr)
fn C.vmd_run_tab_context_menu(voidptr, macos.Id) i64

fn reveal_workspace_index_in_finder(path string) {
	C.vmd_reveal_workspace_index(&char(path.str))
}

fn C.vmd_preview_resize(voidptr, f64, f64) bool

fn preview_document_resize() bool {
	mut window := unsafe { desktop }
	app := window.current()
	margin := if app.paged { app.sheets.x } else { -1.0 }
	if !C.vmd_preview_resize(ui.native_window_handle(), footer_height, margin) {
		return false
	}
	bounds := ui.bounds()
	theme := desktop_theme()
	ui.refresh_element('document-header', window.tab_header(bounds.width, theme))
	ui.refresh_element('document-footer', app.footer(0, bounds.height - footer_height,
		bounds.width, theme))
	return true
}

fn configure_document_window() {
	ui.on_resize_preview(preview_document_resize)
	C.vmd_configure_document_window(ui.native_window_handle(), 550, 330, header_height,
		voidptr(confirm_workspace_close), ui.refresh)
	C.vmd_observe_table_pointer(ui.native_window_handle(), voidptr(update_table_pointer))
	observe_editor_keys(ui.native_window_handle())
}

fn observe_editor_keys(handle voidptr) {
	// Route by the window that owns the event, even during a key-window change.
	search_handler := if handle == C.vmd_studio_window() {
		voidptr(handle_studio_navigation_key)
	} else {
		voidptr(handle_workspace_search_key)
	}
	C.vmd_observe_document_keys(handle, voidptr(move_macos_between_blocks),
		voidptr(handle_review_shortcut), voidptr(handle_slash_key), voidptr(handle_selection_format_shortcut),
		voidptr(cycle_macos_tab), voidptr(run_preview_task_history), voidptr(can_run_preview_task_history),
		search_handler, voidptr(run_desktop_edit_history), voidptr(desktop_edit_history_state),
		voidptr(handle_document_typing))
}

// AppKit can deliver Command-Return to the field editor before menu dispatch.
fn handle_document_typing(key int) bool {
	if key != 13 || studio_is_key() { return handle_plugin_typing(key) }
	app := (unsafe { desktop }).current()
	if app.id == '' || app.read_only || app.mode == .preview || ui.focused_text_area_id() !in [app.visual_id(), app.editor_text_id()] {
		return false
	}
	on_action('paper:break')
	return true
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
	if studio_is_key() {
		mut window := unsafe { desktop }
		window.cycle_script(backward)
		return true
	}
	return run_document_menu_key(ui.KeyEvent{ code: .tab, ctrl: true, shift: backward })
}

fn handle_native_text_shortcut(event ui.KeyEvent) {
	if event.cmd && run_document_menu_key(event) {
		ui.consume_key()
		return
	}
	if event.cmd && !event.ctrl && !event.alt
		&& event.code in [.left, .right, .up, .down, .backspace, .delete] {
		if C.vmd_forward_text_key_down(active_native_window()) {
			ui.consume_key()
		}
	}
}

fn update_review_glass(_ voidptr) {
	C.vmd_update_review_glass(ui.native_window_handle())
}

fn update_toolbar_glass(_ voidptr) {
	C.vmd_update_toolbar_glass(ui.native_window_handle())
	if (unsafe { desktop }).plugin_studio.open { C.vmd_update_toolbar_glass(C.vmd_studio_window()) }
}

fn (mut window DesktopWindow) queue_tab_reveal() {
	if !window.tab_reveal_pending {
		window.tab_reveal_pending = true
		C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, reveal_tab_after_refresh)
	}
}

fn reveal_tab_after_refresh(_ voidptr) {
	mut window := unsafe { desktop }
	window.tab_reveal_pending = false
	if !window.settings_open && !window.about_open {
		window.reveal_active_tab()
	}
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
	C.vmd_insert_edit_menu(menu, can_edit_passage, can_copy_document_selection, can_paste_table_selection, handle_passage_edit_shortcut)
}

fn (window &DesktopWindow) workspace_menu_items() []ui.MenuItem {
	mut commands := [
		ui.MenuItem{ id: 'open', title: tr(.open) },
		window.recent_files_menu(),
		ui.MenuItem{ id: 'open-directory', title: tr(.open_directory) },
		ui.MenuItem{ separator: true },
		ui.MenuItem{ id: 'show-outline', title: tr(.show_outline), enabled: window.documents.len > 0 },
		ui.MenuItem{ id: 'review:show', title: tr(.review_show), enabled: window.documents.len > 0 },
		ui.MenuItem{ separator: true },
		ui.MenuItem{ id: 'settings', title: tr(.settings) },
	]
	commands.insert(3, window.web_import_menu_items())
	return commands
}

fn show_workspace_menu(_ voidptr) {
	window := unsafe { desktop }
	menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
	defer { macos.release(menu) }
	mut actions := []string{}
	append_native_menu_commands(menu, window.workspace_menu_items(), mut actions)
	selected := C.vmd_run_workspace_menu(ui.native_window_handle(), menu, workspace_more_x,
		C.vmd_document_toolbar_inset(ui.native_window_handle()) + (header_height + toolbar_control_size) / 2 + 3)
	if selected > 0 && selected <= actions.len {
		on_action(actions[selected - 1])
	}
}

fn observe_tab_context_clicks() {
	C.vmd_observe_tab_context_clicks(ui.native_window_handle(), voidptr(show_tab_context_menu))
}

fn show_tab_context_menu(event voidptr, identifier macos.Id) bool {
	action := macos.utf8_string(identifier)
	if action.starts_with('inspector:select:object:image:') || action.starts_with('object:image:')
		|| action.starts_with('inspector:object:image:') || action.starts_with(image_move_prefix + 'object:image:') {
		mut window := unsafe { desktop }
		app := window.current()
		if !app.editing_surface() || app.review.tracking || visual_has_marked_text() || app.visual.pending_lines > 0 { return true }
		image := 'object:image:' + action.all_after('object:image:')
		zh := window.preferences.chinese()
		entries := [
			ui.MenuItem{id: 'inspector:' + image, title: if zh { '图片格式' } else { 'Format Image' }},
			ui.MenuItem{id: image, title: if zh { '大小、替换与题注…' } else { 'Size, Replace and Caption…' }},
		]
		menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
		defer { macos.release(menu) }
		mut ids := []string{}
		append_native_menu_commands(menu, entries, mut ids)
		id, src := app.id, app.source
		selected := C.vmd_run_tab_context_menu(event, menu)
		if selected > 0 && selected <= ids.len && window.current().id == id && app.source == src
			&& app.editing_surface() && !app.review.tracking && !visual_has_marked_text() {
			on_action(ids[selected - 1])
		}
		return true
	}
	if action.starts_with('table:axis:') || action.starts_with('table:insert:') || action.starts_with('size:')
		|| action.starts_with('table:fill-handle:')
		|| action == ui.text_view_scroll_id(preview_id) {
		mut window := unsafe { desktop }
		if window.table_context(event, action) { return true }
		if action == ui.text_view_scroll_id(preview_id) { return window.document_context(event) }
	}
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
		mut commands := []ui.MenuItem{}
		for scope in scopes {
			if scope == .others {
				commands << ui.MenuItem{ separator: true }
			}
			commands << ui.MenuItem{
				id:      scope.str()
				title:   tr(scope.label())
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
		if command.checked { macos.msg_void_u64(native, 'setState:', 1) }
		macos.msg_void_bool(native, 'setEnabled:', command.enabled)
		macos.msg_void1(menu, 'addItem:', native)
		macos.release(native)
	}
}

$if gcboehm ? {
	fn C.vmd_seconds_since_input() f64
	fn C.vmd_schedule_memory_release(fn ())

	fn desktop_input_is_idle() bool {
		return C.vmd_seconds_since_input() >= 2.0 && !visual_has_marked_text()
	}

	fn defer_desktop_memory_release(callback fn ()) {
		C.vmd_schedule_memory_release(callback)
	}
}
