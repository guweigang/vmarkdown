module main

import encoding.utf8
import json2
import os
import time
import ui

const plugin_language_delay = u64(170_000_000)

struct PluginLanguageRequest {
	script   string
	caret    int = -1
	revision u64
	stop     bool
}

struct PluginLanguageReply {
	request PluginLanguageRequest
	result  PluginLanguageResult
	error   string
}

struct PluginLanguageDelivery {
	requests chan PluginLanguageRequest = chan PluginLanguageRequest{cap: 2}
	replies  chan PluginLanguageReply   = chan PluginLanguageReply{cap: 1}
}

const plugin_language_delivery = &PluginLanguageDelivery{}

fn (mut window DesktopWindow) queue_plugin_language(complete bool) {
	mut language := &window.plugin_language
	language.revision++
	language.completions = []
	language.diagnostics = []
	language.active = 0
	language.error = ''
	language.complete = complete
	language.changed_at = time.sys_mono_now()
	language.pending = window.plugin_studio.open && !window.plugin_studio.path.ends_with('.js')
		&& window.plugin_studio.text.len <= 128 * 1024
	if language.pending && !language.timer {
		language.timer = true
		C.dispatch_after_f(C.dispatch_time(0, i64(plugin_language_delay)), C.dispatch_get_main_queue(),
			unsafe { nil }, flush_plugin_language)
	}
}

fn flush_plugin_language(_ voidptr) {
	mut window := unsafe { desktop }
	mut language := &window.plugin_language
	language.timer = false
	if !language.pending || language.running || !window.plugin_studio.open { return }
	elapsed := time.sys_mono_now() - language.changed_at
	if elapsed < plugin_language_delay {
		language.timer = true
		C.dispatch_after_f(C.dispatch_time(0, i64(plugin_language_delay - elapsed)), C.dispatch_get_main_queue(),
			unsafe { nil }, flush_plugin_language)
		return
	}
	if !language.started {
		language.started = true
		spawn plugin_language_worker()
	}
	id := ui.code_editor_text_id(plugin_studio_editor)
	language.running = true
	language.pending = false
	caret := if language.complete && ui.focused_text_area_id() == id
		&& ui.text_area_selection_length(id) == 0 && !visual_has_marked_text() {
		native_caret := ui.text_area_caret(id)
		position := ui.code_editor_selection_from_native(window.plugin_studio.text, native_caret, 0)
		runes := window.plugin_studio.text.runes()
		previous := runes[position.caret - 1] or { rune(0) }
		if previous in [`.`, `_`, `$`] || utf8.is_letter(previous) || utf8.is_number(previous) || previous > 127 {
			native_caret
		} else {
			-1
		}
	} else {
		-1
	}
	plugin_language_delivery.requests <- PluginLanguageRequest{
		script:   window.plugin_studio.text
		caret:    caret
		revision: language.revision
	}
}

fn (mut window DesktopWindow) stop_plugin_language() {
	window.queue_plugin_language(false)
	if !window.plugin_language.started { return }
	select {
		plugin_language_delivery.requests <- PluginLanguageRequest{ stop: true } {
		}
		else {
		}
	}
}

fn plugin_language_worker() {
	mut process := &os.Process(unsafe { nil })
	for {
		select {
			request := <-plugin_language_delivery.requests {
				if request.stop {
					if process != unsafe { nil } {
						close_plugin_language_process(mut process)
						process = unsafe { nil }
					}
					continue
				}
				if process == unsafe { nil } {
					process = start_plugin_language_process() or {
						deliver_plugin_language(PluginLanguageReply{ request: request, error: err.msg() })
						continue
					}
				}
				result := read_plugin_language(mut process, request) or {
					close_plugin_language_process(mut process)
					process = unsafe { nil }
					deliver_plugin_language(PluginLanguageReply{ request: request, error: err.msg() })
					continue
				}
				deliver_plugin_language(PluginLanguageReply{ request: request, result: result })
			}
			15 * time.second {
				if process != unsafe { nil } {
					close_plugin_language_process(mut process)
					process = unsafe { nil }
				}
			}
		}
	}
}

fn start_plugin_language_process() !&os.Process {
	helper := os.join_path(os.dir(os.executable()), 'vmarkdown-script')
	if !os.is_file(helper) {
		return error('The vjsx helper is missing from the application bundle.')
	}
	mut process := os.new_process(helper)
	process.set_args(['language'])
	process.set_redirect_stdio()
	process.run()
	if C.fcntl(process.stdio_fd[0], C.F_SETNOSIGPIPE, 1) == -1 {
		close_plugin_language_process(mut process)
		return error('Could not open the TypeScript service input pipe.')
	}
	return process
}

fn close_plugin_language_process(mut process os.Process) {
	if process.is_alive() { process.signal_kill() }
	process.wait()
	process.close()
}

fn read_plugin_language(mut process os.Process, request PluginLanguageRequest) !PluginLanguageResult {
	process.stdin_write(json2.encode(request) + '\n')
	mut response := ''
	start := time.sys_mono_now()
	for time.sys_mono_now() - start < u64(8 * time.second) {
		response += process.stdout_read()
		if response.contains('\n') {
			reply := json2.decode[DesktopScriptResponse](response.all_before('\n'))!
			if reply.error != '' { return error(reply.error) }
			return json2.decode[PluginLanguageResult](reply.result)
		}
		if response.len > 256 * 1024 || !process.is_alive() { break }
		time.sleep(8 * time.millisecond)
	}
	return error('The TypeScript service did not finish its request.')
}

fn deliver_plugin_language(reply PluginLanguageReply) {
	plugin_language_delivery.replies <- reply
	C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, receive_plugin_language)
}

fn receive_plugin_language(_ voidptr) {
	reply := <-plugin_language_delivery.replies
	mut window := unsafe { desktop }
	mut language := &window.plugin_language
	language.running = false
	if window.plugin_studio.open && reply.request.revision == language.revision {
		language.error = reply.error
		language.diagnostics = reply.result.diagnostics
		id := ui.code_editor_text_id(plugin_studio_editor)
		if language.complete && !window.script_busy && reply.request.caret >= 0 && ui.focused_text_area_id() == id
			&& ui.text_area_caret(id) == reply.request.caret && ui.text_area_selection_length(id) == 0
			&& !visual_has_marked_text() {
			language.caret = reply.request.caret
			language.completions = reply.result.completions
		}
		if ui.focused_text_area_id() != id || !visual_has_marked_text() {
			ui.refresh()
		}
	}
	if language.pending && !language.timer {
		flush_plugin_language(unsafe { nil })
	}
}

fn validate_plugin_completion(_ voidptr) {
	mut window := unsafe { desktop }
	if !window.plugin_studio.open || window.plugin_language.completions.len == 0 { return }
	id := ui.code_editor_text_id(plugin_studio_editor)
	if ui.text_area_caret(id) != window.plugin_language.caret || ui.text_area_selection_length(id) != 0 {
		window.plugin_language.completions = []
		window.plugin_language.complete = false
		ui.request_refresh()
	}
}

fn (window &DesktopWindow) plugin_editor_diagnostics() []ui.CodeDiagnostic {
	mut diagnostics := []ui.CodeDiagnostic{cap: window.plugin_language.diagnostics.len}
	for item in window.plugin_language.diagnostics {
		range := ui.code_editor_selection_from_native(window.plugin_studio.text, item.start, item.length)
		diagnostics << ui.CodeDiagnostic{
			start:    range.anchor
			end:      range.caret
			severity: .error
			message:  item.message
			source:   'TS${item.code}'
		}
	}
	return diagnostics
}

fn (window &DesktopWindow) plugin_completion_config(frame ui.Rect) ui.CodeCompletionConfig {
	editor := window.plugin_studio_editor_config(frame)
	caret := ui.code_editor_selection_from_native(editor.text, window.plugin_language.caret, 0)
	return ui.CodeCompletionConfig{
		editor:        ui.CodeEditorConfig{ ...editor, selection: caret }
		origin:        editor.frame
		window:        frame
		scroll_offset: ui.scroll_offset(ui.code_editor_scroll_id(plugin_studio_editor))
		items:         window.plugin_language.completions.map(ui.CodeCompletionItem{
			label:  it.name
			detail: it.kind
			kind:   if it.kind == 'method' {
				.method
			} else if it.kind == 'property' {
				.field
			} else {
				.text
			}
		})
		state:         ui.CodeCompletionState{
			open:   window.plugin_language.completions.len > 0 && !window.script_busy
			active: window.plugin_language.active
		}
	}
}

fn (mut window DesktopWindow) handle_plugin_completion_key(key ui.KeyCode) bool {
	id := ui.code_editor_text_id(plugin_studio_editor)
	if ui.focused_text_area_id() != id { return false }
	if key == .escape && window.plugin_language.completions.len == 0 && window.plugin_language.complete
		&& (window.plugin_language.running || window.plugin_language.pending) {
		// A late reply for the same snapshot should not reopen a dismissed list.
		window.plugin_language.complete = false
		return true
	}
	if window.plugin_language.completions.len == 0 { return false }
	if ui.text_area_caret(id) != window.plugin_language.caret || ui.text_area_selection_length(id) != 0 {
		validate_plugin_completion(unsafe { nil })
		return false
	}
	config := window.plugin_completion_config(ui.bounds())
	step := ui.code_completion_key(config, ui.KeyEvent{ code: key }) or { return false }
	window.use_plugin_completion(step)
	return true
}

fn (mut window DesktopWindow) use_plugin_completion(step ui.CodeCompletionStep) {
	if !step.accepted {
		window.plugin_language.active = step.state.active
		if !step.state.open {
			window.plugin_language.completions = []
			window.plugin_language.complete = false
		}
		ui.refresh()
		return
	}
	id := ui.code_editor_text_id(plugin_studio_editor)
	caret := window.plugin_language.caret
	items := window.plugin_language.completions
	window.plugin_language.completions = []
	window.plugin_language.complete = false
	if ui.text(id) != window.plugin_studio.text || ui.text_area_caret(id) != caret
		|| ui.text_area_selection_length(id) != 0 || visual_has_marked_text() {
		ui.refresh()
		return
	}
	for item in items {
		if item.name == step.item.label {
			// Use the replacement span from TypeScript, including any
			// suffix after the caret, and AppKit's native undo manager.
			ui.text_area_set_selection(id, item.start, item.length)
			ui.insert_text_area_text(id, item.text)
			window.capture_plugin_draft()
			window.queue_plugin_language(false)
			break
		}
	}
	ui.refresh()
}

fn (window &DesktopWindow) jump_to_type_error(index int) {
	item := window.plugin_language.diagnostics[index] or { return }
	id := ui.code_editor_text_id(plugin_studio_editor)
	ui.focus(id)
	ui.text_area_set_selection(id, item.start, item.length)
}

fn (window &DesktopWindow) append_plugin_type_errors(mut children []ui.Element, top f64, width f64, theme ui.ComponentTheme) f64 {
	language := window.plugin_language
	if language.error == '' && language.diagnostics.len == 0 { return top }
	children << ui.label('studio-type-errors', tr(.plugin_type_errors), ui.rect(12, top, width, 23),
		ui.TextStyle{ size: 13, bold: true, color: theme.foreground })
	mut y := top + 26
	if language.error != '' {
		children << ui.with_tooltip(ui.label('studio-type-service-error', language.error,
			ui.rect(12, y, width, 42), ui.TextStyle{ color: theme.danger, size: 12, lines: 2 }),
			language.error)
		return y + 50
	}
	for index, item in language.diagnostics {
		detail := 'L${item.line} · TS${item.code} · ${item.message}'
		children << ui.with_tooltip(semantic_settings_button('plugin-studio:type-error:${index}', detail,
			ui.rect(12, y, width, 27), false, !window.script_busy, theme), detail)
		y += 31
	}
	return y + 12
}
