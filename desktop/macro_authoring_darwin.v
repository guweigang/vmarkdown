module main

import ui
import json2

fn C.vmd_edit_macro_steps(&char, bool, int) &char

fn C.vmd_record_macro(voidptr, &char, bool, voidptr)
fn C.vmd_record_format(&char, &char)
fn C.vmd_macro_properties(&char, &char, bool, int) &char

fn finish_recording(name &char, actions &char) bool {
	mut window := unsafe { desktop }
	if window.script_busy || visual_has_marked_text() || window.settings_open || window.about_open {
		ui.alert(tr(.macro_record), tr(.studio_conflict))
		return false
	}
	steps := json2.decode[[]MacroStep](unsafe { cstring_to_vstring(actions) }, strict: true) or {
		ui.alert(tr(.macro_steps), err.msg())
		return false
	}
	code := new_visual_macro(unsafe { cstring_to_vstring(name) }, MacroPlan{ version: visual_plan_version(steps), message: tr(.macro_empty), steps: steps }) or {
		ui.alert(tr(.macro_record), err.msg())
		return false
	}
	window.add_script(DesktopPluginStudio{ text: code, command: 'play' })
	return true
}

fn (mut window DesktopWindow) edit_macro_properties() {
	window.capture_plugin_draft()
	studio := window.plugin_studio
	manifest := studio.valid_manifest() or {
		ui.alert(tr(.macro_properties), err.msg())
		return
	}
	command := studio.selected_command(manifest.commands) or { return }
	if !command.automation { return }
	mut occupied := 0
	for plugin in window.local_plugins {
		if plugin.manifest.id == manifest.id { continue }
		for item in plugin.manifest.commands {
			if item.shortcut != '' { occupied |= 1 << (item.shortcut[item.shortcut.len - 1] - `0`) }
		}
	}
	for item in manifest.commands {
		if item.id != command.id && item.shortcut != '' {
			occupied |= 1 << (item.shortcut[item.shortcut.len - 1] - `0`)
		}
	}
	before := studio.text
	start := (before.index(desktop_plugin_manifest_prefix) or { return }) + desktop_plugin_manifest_prefix.len
	end := before.all_before('\n').trim_right('\r').len
	value := C.vmd_macro_properties(before[start..end].str, command.id.str, window.preferences.chinese(), occupied)
	if value == unsafe { nil } || window.plugin_studio.number != studio.number { return }
	after := before[..start] + ' ' + unsafe { cstring_to_vstring(value) } + before[end..]
	updated := DesktopPluginStudio{ text: after }.valid_manifest() or {
		ui.alert(tr(.macro_properties), err.msg())
		return
	}
	check_macro_shortcuts(updated, window.local_plugins) or {
		ui.alert(tr(.macro_properties), err.msg())
		return
	}
	ui.focus(ui.code_editor_text_id(plugin_studio_editor))
	window.apply_plugin_edit(before, ui.code_edit_between(before, after))
	ui.refresh()
}

fn (mut window DesktopWindow) edit_visual_steps(row int) {
	window.capture_plugin_draft()
	number := window.plugin_studio.number
	before := window.plugin_studio.text
	plan := editable_plan(before) or {
		ui.alert(tr(.macro_steps), tr(.macro_steps_unavailable))
		return
	}
	data := json2.encode(plan.steps)
	result := C.vmd_edit_macro_steps(data.str, window.preferences.chinese(), row)
	if result == unsafe { nil } || window.plugin_studio.number != number { return }
	steps := json2.decode[[]MacroStep](unsafe { cstring_to_vstring(result) }, strict: true) or {
		ui.alert(tr(.macro_steps), err.msg())
		return
	}
	if steps == plan.steps { return }
	if steps.len == 0 || macro_headings(steps) != macro_headings(plan.steps) { return }
	body := MacroPlan{ ...plan, version: visual_plan_version(steps), steps: steps }.body() or {
		ui.alert(tr(.macro_steps), err.msg())
		return
	}
	after := before.all_before('\n') + '\n' + body
	DesktopPluginStudio{ text: after }.valid_manifest() or {
		ui.alert(tr(.macro_steps), err.msg())
		return
	}
	ui.focus(ui.code_editor_text_id(plugin_studio_editor))
	window.apply_plugin_edit(before, ui.code_edit_between(before, after))
	ui.refresh()
}

fn C.vmd_prompt_inputs(&char, &char, bool) &char

fn (window &DesktopWindow) macro_answers(code string, command DesktopPluginCommand) ?map[string]string {
	if !command.automation || !code.contains(macro_plan_prefix) { return map[string]string{} }
	plan := editable_plan(code) or { return map[string]string{} }
	fields := plan.steps.filter(it.action == 'input')
	if fields.len == 0 { return map[string]string{} }
	schema := json2.encode(fields)
	raw := C.vmd_prompt_inputs(command.name.str, schema.str, window.preferences.chinese())
	if raw == unsafe { nil } { return none }
	return json2.decode[map[string]string](unsafe { cstring_to_vstring(raw) }, strict: true) or { return none }
}
