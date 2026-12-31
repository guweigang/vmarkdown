module main

import ui

fn C.vmd_code_navigation(int, int)
fn C.vmd_code_current(int) bool
fn C.vmd_code_cancel() bool
fn C.vmd_code_finish(&char, int, int)

fn (mut window DesktopWindow) handle_studio_navigation(action string) bool {
	if action !in ['plugin-studio:definition', 'plugin-studio:signature', 'plugin-studio:back'] {
		return false
	}
	id := ui.code_editor_text_id(plugin_studio_editor)
	ui.focus(id)
	if action == 'plugin-studio:back' {
		C.vmd_code_cancel()
		if window.plugin_studio.returns.len == 0 { return true }
		point := window.plugin_studio.returns.pop()
		ui.text_area_set_selection(id, point.location, point.length)
		window.reveal_plugin_range(point.location, point.length)
		$if studio_sci ? { C.mdx_scroll(int(point.y), false) } $else {
			ui.scroll_to_offset(ui.code_editor_scroll_id(plugin_studio_editor), point.y)
		}
		if !window.studio_wrap {
			$if studio_sci ? { C.mdx_scroll(int(point.x), true) } $else {
				ui.scroll_to_horizontal_offset(ui.code_editor_hscroll_id(plugin_studio_editor), point.x)
			}
		}
	} else {
		C.vmd_code_navigation(if action.ends_with(':signature') { 2 } else { 3 }, ui.text_area_caret(id))
	}
	return true
}

// The native timer retries only while the shared worker is occupied. Never
// replace a foreground formatting request or change the completion position.
fn studio_navigate(position int, kind int, ticket int) bool {
	mut window := unsafe { desktop }
	mut language := &window.plugin_language
	studio := window.plugin_studio
	id := ui.code_editor_text_id(plugin_studio_editor)
	if !studio.open || !studio_is_key() || window.script_busy || visual_has_marked_text()
		|| ui.text(id) != studio.text || (kind == 1 && (ui.focused_text_area_id() != id
		|| ui.text_area_selection_length(id) != 0 || ui.text_area_caret(id) != position || language.completions.len > 0)) {
		C.vmd_code_cancel()
		return true
	}
	if studio.text.len > 128 * 1024 {
		C.vmd_code_finish(tr(.plugin_studio_limit).str, 0, 0)
		return true
	}
	if language.pending || language.running { return false }
	if !language.started {
		language.started = true
		spawn plugin_language_worker()
	}
	if kind != 1 && language.completions.len > 0 {
		language.completions = []
		ui.request_refresh()
	}
	language.running = true
	plugin_language_delivery.requests <- PluginLanguageRequest{
		navigation:    ticket
		definition:    kind == 3
		signature:     kind != 3
		explicit_help: kind != 1
		javascript:    studio.path.ends_with('.js')
		script:        studio.text
		caret:         position
		revision:      language.revision
	}
	return true
}

fn (mut window DesktopWindow) finish_navigation(reply PluginLanguageReply) {
	req := reply.request
	if !C.vmd_code_current(req.navigation) { return }
	id := ui.code_editor_text_id(plugin_studio_editor)
	if !window.plugin_studio.open || window.plugin_language.revision != req.revision
		|| window.script_busy || visual_has_marked_text() || ui.text(id) != req.script
		|| (req.signature && ui.text_area_caret(id) != req.caret) {
		C.vmd_code_cancel()
		return
	}
	result := reply.result
	if reply.error != '' {
		if req.explicit_help {
			C.vmd_code_finish(reply.error.str, 0, 0)
		} else {
			C.vmd_code_cancel()
		}
		return
	}
	if req.signature {
		if result.info == '' && req.explicit_help {
			C.vmd_code_finish(tr(.studio_missing_signature).str, 0, 0)
		} else {
			C.vmd_code_finish(result.info.str, result.position, result.length)
		}
		return
	}
	if result.position < 0 || result.length <= 0 {
		message := if result.info == '' { tr(.studio_missing_definition) } else { result.info }
		C.vmd_code_finish(message.str, 0, 0)
		return
	}
	C.vmd_code_cancel()
	mut studio := &window.plugin_studio
	if studio.returns.len >= 64 { studio.returns.delete(0) }
	studio.returns << StudioReturnPoint{
		location: ui.text_area_caret(id)
		length:   ui.text_area_selection_length(id)
		x:        studio_first_offset(true)
		y:        studio_first_offset(false)
	}
	ui.focus(id)
	ui.text_area_set_selection(id, result.position, result.length)
	window.reveal_plugin_range(result.position, result.length)
}
