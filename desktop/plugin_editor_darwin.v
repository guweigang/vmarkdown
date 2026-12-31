module main

import ui
import macos

// Studio owns the menu while its window has keyboard focus. AppKit
// supplies the standard Edit menu (including native undo and redo).
fn (window &DesktopWindow) plugin_editor_menus() []ui.Menu {
	return [
		ui.Menu{
			title: tr(.file)
			items: [
				ui.MenuItem{ id: 'plugin-studio:new', title: tr(.plugin_studio_new), shortcut: 'cmd+n' },
				ui.MenuItem{ id: 'plugin-studio:templates', title: tr(.macro_templates) },
				ui.MenuItem{ id: 'plugin-studio:record', title: tr(.macro_record) },
				ui.MenuItem{ id: 'plugin-studio:save-template', title: tr(.macro_save_template), enabled: window.plugin_studio.is_macro() },
				ui.MenuItem{ id: 'plugin-studio:steps', title: tr(.macro_steps), enabled: window.plugin_studio.is_macro() },
				ui.MenuItem{ id: 'plugin-studio:properties', title: tr(.macro_properties), enabled: window.plugin_studio.is_macro() },
				ui.MenuItem{ id: 'plugin-studio:macro', title: tr(.studio_macro), shortcut: 'cmd+shift+n' },
				ui.MenuItem{ id: 'plugin-studio:open', title: tr(.plugin_studio_open), shortcut: 'cmd+o' },
				ui.MenuItem{ id: 'plugin-studio:save', title: tr(.save), shortcut: 'cmd+s' },
				ui.MenuItem{ id: 'plugin-studio:save-as', title: tr(.plugin_studio_save), shortcut: 'cmd+shift+s' },
				ui.MenuItem{ id: 'plugin-studio:close-tab', title: tr(.studio_close_tab), shortcut: 'cmd+w' },
				ui.MenuItem{ id: 'plugin-studio:close', title: tr(.plugin_studio_close), shortcut: 'cmd+shift+w' },
			]
		},
		ui.Menu{
			title: tr(.studio_code)
			items: [
				ui.MenuItem{ id: 'plugin-studio:debug', title: tr(.macro_debug), enabled: window.plugin_studio.is_macro() },
				ui.MenuItem{ id: 'plugin-studio:run', title: tr(.plugin_studio_run), shortcut: 'cmd+return' },
				ui.MenuItem{ id: 'plugin-studio:wrap', title: tr(.studio_wrap), shortcut: 'alt+z', checked: window.studio_wrap },
				ui.MenuItem{ id: 'plugin-studio:expand', title: tr(.studio_expand) },
				ui.MenuItem{ id: 'plugin-studio:format', title: tr(.studio_format), shortcut: 'alt+shift+f' },
				ui.MenuItem{ id: 'plugin-studio:signature', title: tr(.studio_signature), shortcut: 'cmd+alt+p' },
				ui.MenuItem{ id: 'plugin-studio:definition', title: tr(.studio_definition), shortcut: 'cmd+ctrl+j' },
				ui.MenuItem{ id: 'plugin-studio:back', title: tr(.studio_back), shortcut: 'cmd+ctrl+b' },
				ui.MenuItem{ id: 'plugin-studio:inspect', title: tr(.studio_info), shortcut: 'cmd+ctrl+i' },
				ui.MenuItem{ id: 'plugin-studio:panel', title: tr(.studio_panel), shortcut: 'cmd+alt+0' },
				ui.MenuItem{ id: 'plugin-studio:comment', title: tr(.studio_comment), shortcut: 'cmd+/' },
				ui.MenuItem{ id: 'plugin-studio:indent', title: tr(.studio_indent), shortcut: 'cmd+]' },
				ui.MenuItem{ id: 'plugin-studio:outdent', title: tr(.studio_outdent), shortcut: 'cmd+[' },
				ui.MenuItem{ id: 'plugin-studio:duplicate', title: tr(.studio_duplicate), shortcut: 'cmd+shift+d' },
				ui.MenuItem{ id: 'plugin-studio:line', title: tr(.studio_line), shortcut: 'cmd+l' },
			]
		},
		ui.Menu{
			title: tr(.studio_find)
			items: [
				ui.MenuItem{ id: 'plugin-studio:find', title: tr(.studio_find), shortcut: 'cmd+f' },
				ui.MenuItem{ id: 'plugin-studio:replace', title: tr(.studio_replace), shortcut: 'cmd+alt+f' },
				ui.MenuItem{ id: 'plugin-studio:next', title: tr(.studio_next), shortcut: 'cmd+g' },
				ui.MenuItem{ id: 'plugin-studio:previous', title: tr(.studio_previous), shortcut: 'cmd+shift+g' },
			]
		},
	]
}

fn plugin_editor_command(action string) ?ui.CodeCommand {
	return match action {
		'plugin-studio:comment' { .toggle_comment }
		'plugin-studio:indent' { .indent }
		'plugin-studio:outdent' { .outdent }
		'plugin-studio:duplicate' { .duplicate_lines }
		'plugin-studio:line' { .select_line }
		'plugin-studio:find' { .find }
		'plugin-studio:replace' { .find_replace }
		'plugin-studio:next' { .find_next }
		'plugin-studio:previous' { .find_previous }
		else { none }
	}
}

fn (mut window DesktopWindow) apply_plugin_edit(before string, edit ui.CodeEdit) {
	id := ui.code_editor_text_id(plugin_studio_editor)
	if window.script_busy || visual_has_marked_text() || ui.text(id) != before { return }
	native := ui.code_edit_native(before, edit)
	if edit.changes_text() {
		if editor := native_text_view(id) { macos.msg_void(editor, 'breakUndoCoalescing') }
		ui.text_area_set_selection(id, native.location, native.length)
		ui.insert_text_area_text(id, native.insert)
		if editor := native_text_view(id) { macos.msg_void(editor, 'breakUndoCoalescing') }
	}
	ui.text_area_set_selection(id, native.select_location, native.select_length)
	window.capture_plugin_draft()
	window.plugin_language.complete = false
	window.plugin_language.completions = []
	ui.request_refresh()
}

fn (mut window DesktopWindow) handle_plugin_editor_key(key string) bool {
	if !window.plugin_studio.open || visual_has_marked_text() { return false }
	command := ui.code_editor_text_command(plugin_studio_editor, key) or { return false }
	return window.run_plugin_editor_command(command)
}

fn (mut window DesktopWindow) run_plugin_editor_command(command ui.CodeCommand) bool {
	if window.script_busy || visual_has_marked_text() { return false }
	window.capture_plugin_draft()
	config := window.plugin_studio_editor_config(studio_bounds())
	if step := ui.code_search_command(config, command) {
		window.apply_plugin_search(step)
		return true
	}
	if ui.focused_text_area_id() != ui.code_editor_text_id(plugin_studio_editor) { return false }
	edit := ui.code_editor_command(config, command) or { return command == .outdent }
	window.apply_plugin_edit(config.text, edit)
	return true
}

// Compose the entire pair before inserting it so undo never leaves half a pair.
fn plugin_pair_edit(config ui.CodeEditorConfig, ch rune) ?ui.CodeEdit {
	start, end := config.selection.ordered()
	runes := config.text.runes()
	if start < 0 || end > runes.len { return none }
	typed := runes[..start].string() + ch.str() + runes[end..].string()
	post := ui.code_editor_after_input(config, typed, ui.TextSelection{start + 1, start + 1}) or { return none }
	return ui.CodeEdit{ ...ui.code_edit_between(config.text, post.text), selection: post.selection }
}

fn handle_plugin_typing(key int) bool {
	mut window := unsafe { desktop }
	if !studio_is_key() { return false }
	if key == 13 {
		return window.handle_plugin_studio('plugin-studio:run')
	}
	if !window.plugin_studio.open || window.script_busy || visual_has_marked_text()
		|| ui.focused_text_area_id() != ui.code_editor_text_id(plugin_studio_editor) {
		return false
	}
	window.capture_plugin_draft()
	config := window.plugin_studio_editor_config(studio_bounds())
	edit := plugin_pair_edit(config, rune(key)) or { return false }
	window.apply_plugin_edit(config.text, edit)
	return true
}

fn (mut window DesktopWindow) apply_plugin_search(step ui.CodeSearchStep) {
	mut studio := &window.plugin_studio
	window.plugin_language.complete = false
	window.plugin_language.completions = []
	if edit := step.edit { window.apply_plugin_edit(studio.text, edit) }
	studio.search = step.state
	ui.refresh()
	if step.focus != '' { ui.focus(step.focus) }
	if step.reveal || step.select {
		matches := ui.code_search_matches(studio.text, step.state)
		found := matches[step.state.current] or { return }
		location, length := ui.code_editor_selection_to_native(studio.text, ui.TextSelection{found.start, found.end})
		if step.select || !step.state.open {
			ui.text_area_set_selection(ui.code_editor_text_id(plugin_studio_editor), location, length)
		}
		window.reveal_plugin_range(location, length)
	}
}

fn (mut window DesktopWindow) handle_plugin_search(action string) bool {
	if !window.plugin_studio.search.open || !action.starts_with(plugin_studio_editor + ':component:search:') {
		return false
	}
	value := if action in [ui.code_search_field_id(plugin_studio_editor),
		ui.code_search_replace_field_id(plugin_studio_editor)] {
		ui.text(action)
	} else {
		''
	}
	if step := ui.code_search_update(window.plugin_studio_editor_config(studio_bounds()), action, value) {
		window.apply_plugin_search(step)
	}
	return true
}

// Coalesce TextKit selection notifications, including those sent by refresh.
fn update_plugin_position(_ voidptr) {
	mut window := unsafe { desktop }
	mut studio := &window.plugin_studio
	studio.selection_pending = false
	id := ui.code_editor_text_id(plugin_studio_editor)
	if !studio.open || ui.focused_text_area_id() != id || visual_has_marked_text() { return }
	caret := ui.text_area_caret(id)
	length := ui.text_area_selection_length(id)
	if caret != studio.caret || length != studio.selection_length {
		studio.caret = caret
		studio.selection_length = length
		if length == 0 && caret > 0 && !window.script_busy
			&& studio.text.len <= 128 * 1024 && studio.text.contains('(') {
			C.vmd_code_navigation(1, caret)
		} else {
			C.vmd_code_cancel()
		}
		window.plugin_language.info = ''
		ui.request_refresh()
	}
}

// A keyed AppKit text view can survive switching scripts. Its ranges and
// undo entries are only valid for the script they were recorded against.
fn reset_plugin_editor() {
	$if studio_sci ? { C.mdx_reset()
		return }
	id := ui.code_editor_text_id(plugin_studio_editor)
	if editor := native_text_view(id) {
		macos.msg_void(macos.msg_id(editor, 'undoManager'), 'removeAllActions')
		ui.text_area_set_caret(id, 0)
	}
}
