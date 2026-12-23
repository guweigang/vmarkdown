module main

import ui
import json2

fn C.vmd_macro_library(&char, bool) int
fn C.vmd_macro_trace(&char, &char, bool) int

fn (mut window DesktopWindow) show_macro_templates() {
	zh := window.preferences.chinese()
	items := macro_templates(zh)
	data := json2.encode(items)
	index := C.vmd_macro_library(data.str, zh)
	item := items[index] or { return }
	code := item.draft(tr(.macro_empty)) or {
		ui.alert(tr(.macro_templates), err.msg())
		return
	}
	window.add_script(DesktopPluginStudio{ text: code, command: 'play' })
}

fn (mut window DesktopWindow) show_macro_trace(result DesktopScriptResult) {
	studio := window.plugin_studio
	if studio.number != result.debug_tab || studio.text != result.debug_source { return }
	defer { ui.refresh() }
	if result.error != '' {
		window.plugin_studio.error = result.error
		return
	}
	plan := editable_plan(studio.text) or { return }
	trace := result.trace
	if trace.failure == 'selection' {
		window.plugin_studio.error = tr(.macro_empty)
		return
	}
	if !trace.frames.any(it.status != 'variable') {
		window.plugin_studio.error = if trace.failure != '' {
			trace.failure
		} else {
			tr(.macro_no_headings)
		}
		return
	}
	if trace.failure != '' {
		window.plugin_studio.error = trace.failure
	} else {
		window.plugin_studio.test = DesktopPluginTrial{ origin: result.origin, path: result.path, before: result.before, outcome: result.outcome }
	}
	data := json2.encode(trace)
	steps := json2.encode(plan.steps)
	row := C.vmd_macro_trace(steps.str, data.str, window.preferences.chinese())
	if row >= 0 && row < plan.steps.len && window.plugin_studio.number == studio.number {
		window.edit_visual_steps(row)
	}
}
