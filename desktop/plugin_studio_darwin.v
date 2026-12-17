module main

import math
import os
import rand
import ui

const plugin_studio_editor = 'plugin-studio-editor'
const plugin_studio_sample = '# Links\n\n[Project   notes](https://example.org)\n\n[Next   steps](https://example.net)\n'
const plugin_studio_template = $embed_file('../examples/plugins/链接工具.ts')

fn (mut window DesktopWindow) handle_plugin_studio(action string) bool {
	if action == 'plugin:studio' {
		if !window.plugin_studio.open && !window.script_busy && !window.settings_open && !window.about_open {
			mut app := window.current()
			app.capture_view()
			if window.plugin_studio.text == '' && window.plugin_studio.saved_text == '' {
				window.new_plugin_draft()
			}
			window.plugin_studio.selection = desktop_plugin_selection(app)
			window.plugin_studio.open = true
			window.install_menus()
			ui.refresh()
			ui.focus(ui.code_editor_text_id(plugin_studio_editor))
			window.queue_plugin_language(false)
		}
		return true
	}
	if !window.plugin_studio.open {
		return false
	}
	if action == ui.code_editor_text_id(plugin_studio_editor) {
		if !visual_has_marked_text() && window.capture_plugin_draft() {
			ui.refresh()
		}
		return true
	}
	if window.script_busy {
		return true
	}
	match action {
		'plugin-studio:close', 'close' {
			window.capture_plugin_draft()
			window.close_plugin_studio()
		}
		'plugin-studio:new' {
			if window.replace_plugin_draft() {
				window.new_plugin_draft()
				window.queue_plugin_language(false)
				ui.refresh()
			}
		}
		'plugin-studio:open' { window.open_plugin_draft() }
		'plugin-studio:save', 'save' { window.save_plugin_draft() }
		'plugin-studio:sample', 'plugin-studio:current' {
			window.plugin_studio.sample = action.ends_with(':sample')
			window.clear_plugin_trial()
			ui.refresh()
		}
		'plugin-studio:run' { window.begin_plugin_studio_run() }
		'plugin-studio:apply' { window.apply_plugin_trial() }
		'plugin-studio:jump' { window.jump_to_plugin_diagnostic() }
		'plugin-studio:error-details' {
			if failure := window.plugin_studio.failure {
				show_plugin_failure(failure, false)
			}
		}
		'plugin-studio:error-close' {
			window.clear_plugin_trial()
			ui.refresh()
		}
		else {
			if action.starts_with('plugin-studio:type-error:') {
				index := action.all_after('plugin-studio:type-error:').int()
				window.jump_to_type_error(index)
			}
			if action.starts_with('plugin-studio-editor:') {
				config := window.plugin_completion_config(ui.bounds())
				if step := ui.code_completion_update(config, action) {
					window.use_plugin_completion(step)
				}
			}
			if action.starts_with('plugin-studio:command:') {
				window.plugin_studio.command = action.all_after('plugin-studio:command:')
				window.clear_plugin_trial()
				ui.refresh()
			}
		}
	}
	return true
}

fn (mut window DesktopWindow) capture_plugin_draft() bool {
	text := ui.text(ui.code_editor_text_id(plugin_studio_editor))
	if text == window.plugin_studio.text {
		return false
	}
	refresh := text.all_before('\n') != window.plugin_studio.text.all_before('\n')
		|| window.plugin_studio.test != none || window.plugin_studio.error != ''
		|| window.plugin_studio.text == window.plugin_studio.saved_text
		|| window.plugin_language.diagnostics.len > 0 || window.plugin_language.completions.len > 0
	window.plugin_studio.text = text
	window.clear_plugin_trial()
	window.queue_plugin_language(true)
	return refresh
}

fn (mut window DesktopWindow) clear_plugin_trial() {
	window.plugin_studio.test = none
	window.plugin_studio.error = ''
	window.plugin_studio.line = 0
	window.plugin_studio.failure = none
}

fn (mut window DesktopWindow) new_plugin_draft() {
	template := plugin_studio_template.to_string().replace_once('"id":"org.vmarkdown.links"',
		'"id":"local.plugin.' + rand.uuid_v4() + '"')
	window.plugin_studio = DesktopPluginStudio{
		selection:  window.plugin_studio.selection
		open:       true
		text:       template
		saved_text: template
		command:    'count'
	}
}

fn (mut window DesktopWindow) close_plugin_studio() {
	window.plugin_studio.open = false
	window.stop_plugin_language()
	window.clear_plugin_trial()
	window.restore_active()
}

fn (mut window DesktopWindow) replace_plugin_draft() bool {
	if window.plugin_studio.open {
		window.capture_plugin_draft()
	}
	return window.plugin_studio.text == window.plugin_studio.saved_text
		|| confirm_discard(tr(.plugin_studio_discard), '')
}

fn (mut window DesktopWindow) open_plugin_draft() {
	if !window.replace_plugin_draft() { return }
	path := ui.open_file_dialog(
		title:   tr(.plugin_studio_open)
		filters: [ui.FileDialogFilter{
			name:       'TypeScript / JavaScript'
			extensions: [
				'ts',
				'js',
			]
		}]
	)[0] or { return }
	window.load_plugin_draft(path) or {
		window.plugin_studio.error = err.msg()
		ui.refresh()
	}
}

fn (mut window DesktopWindow) load_plugin_draft(path string) ! {
	if !is_desktop_plugin(path) {
		return error(tr(.plugin_studio_bad_file))
	}
	text := os.read_file(path)!
	window.plugin_studio = DesktopPluginStudio{ open: true, text: text, saved_text: text, path: path, selection: window.plugin_studio.selection }
	window.queue_plugin_language(false)
	ui.refresh()
}

fn (mut window DesktopWindow) open_installed_plugin_error(failure PluginRunFailure) {
	if window.script_busy || !window.replace_plugin_draft() { return }
	mut app := window.current()
	app.capture_view()
	selection := desktop_plugin_selection(app)
	window.load_plugin_draft(failure.file) or {
		ui.alert(tr(.plugin_run_failed), err.msg())
		return
	}
	window.plugin_studio.selection = selection
	window.install_menus()
	window.jump_to_plugin_line(failure.line)
}

fn (mut window DesktopWindow) save_plugin_draft() {
	window.capture_plugin_draft()
	text := window.plugin_studio.text
	ext := if window.plugin_studio.path.ends_with('.js') { 'js' } else { 'ts' }
	path := ui.save_file_dialog(
		title:    tr(.plugin_studio_save)
		filename: if window.plugin_studio.path == '' {
			'plugin.ts'
		} else {
			os.file_name(window.plugin_studio.path)
		}
		filters:  [ui.FileDialogFilter{ name: ext, extensions: [ext] }]
	)[0] or { return }
	if os.file_ext(path) != '.' + ext {
		window.plugin_studio.error = tr(.plugin_studio_bad_file)
		ui.refresh()
		return
	}
	write_plugin_draft(path, text) or {
		window.plugin_studio.error = err.msg()
		ui.refresh()
		return
	}
	window.plugin_studio.path = path
	window.plugin_studio.saved_text = text
	window.queue_plugin_language(false)
	window.local_plugins = desktop_plugin_files()
	window.install_menus()
	ui.refresh()
}

fn write_plugin_draft(path string, text string) ! {
	temporary := os.join_path(os.dir(path), '.vmarkdown-plugin-' + rand.uuid_v4())
	defer { os.rm(temporary) or {} }
	mut file := os.open_file(temporary, 'wx', 0o600)!
	if _ := file.write_string(text) {
		file.close()
	} else {
		file.close()
		return err
	}
	os.rename(temporary, path)!
}

fn (studio &DesktopPluginStudio) selected_command(commands []DesktopPluginCommand) ?DesktopPluginCommand {
	for command in commands {
		if command.id == studio.command {
			return command
		}
	}
	return commands[0]
}

fn (mut window DesktopWindow) begin_plugin_studio_run() {
	window.capture_plugin_draft()
	window.clear_plugin_trial()
	window.plugin_language.completions = []
	studio := window.plugin_studio
	manifest := studio.valid_manifest() or {
		window.plugin_studio.error = err.msg()
		ui.refresh()
		return
	}
	command := studio.selected_command(manifest.commands) or { return }
	app := window.current()
	if !studio.sample && app.id == '' { return }
	before := if studio.sample { plugin_studio_sample } else { app.source }
	if before.len > desktop_script_limit {
		window.plugin_studio.error = tr(.plugin_document_too_large)
		ui.refresh()
		return
	}
	// Capture selection before opening the studio. The overlay has no
	// document text view from which to read a fresh native selection.
	selection := if studio.sample { none } else { studio.selection }
	job := DesktopScriptResult{
		studio:         true
		plugin_file:    studio.path
		plugin_command: command.name
		origin:         if studio.sample { '' } else { app.id }
		path:           app.path
		before:         before
	}
	window.script_busy = true
	ui.refresh()
	spawn run_plugin_studio_trial(job, studio.text, !studio.path.ends_with('.js'), manifest,
		command.id, selection)
}

fn (studio &DesktopPluginStudio) valid_manifest() !DesktopPluginManifest {
	if studio.text.len > 128 * 1024 {
		return error(tr(.plugin_studio_limit))
	}
	return desktop_plugin_manifest(studio.text)
}

fn run_plugin_studio_trial(job DesktopScriptResult, script string, typescript bool, manifest DesktopPluginManifest, command string, selection ?DesktopPluginSelection) {
	outcome := evaluate_desktop_plugin(script, typescript, manifest, command, job.before, selection) or {
		post_desktop_script(DesktopScriptResult{ ...job, error: err.msg() })
		return
	}
	desktop_plugin_apply_to_text(job.before, outcome.edits) or {
		post_desktop_script(DesktopScriptResult{ ...job, error: err.msg() })
		return
	}
	post_desktop_script(DesktopScriptResult{ ...job, outcome: outcome })
}

fn (mut window DesktopWindow) finish_plugin_studio_run(result DesktopScriptResult) {
	if !window.plugin_studio.open { return }
	if result.error != '' {
		window.plugin_studio.error = result.error
		failure := plugin_run_failure(result.plugin_file, result.plugin_command, result.error)
		window.plugin_studio.failure = failure
		window.plugin_studio.line = failure.line
	} else {
		window.plugin_studio.test = DesktopPluginTrial{
			origin:  result.origin
			path:    result.path
			before:  result.before
			outcome: result.outcome
		}
	}
	ui.refresh()
}

fn (window &DesktopWindow) can_apply_plugin_trial(trial DesktopPluginTrial) bool {
	app := window.current()
	return trial.origin != '' && trial.origin == app.id && trial.path == app.path
		&& trial.before == app.source && !app.review.tracking && trial.outcome.edits.len > 0
}

fn (mut window DesktopWindow) apply_plugin_trial() {
	window.capture_plugin_draft()
	trial := window.plugin_studio.test or { return }
	if !window.can_apply_plugin_trial(trial) { return }
	mut app := window.current()
	app.apply_desktop_plugin_patches(trial.outcome.edits) or {
		window.plugin_studio.error = err.msg()
		ui.refresh()
		return
	}
	window.close_plugin_studio()
	app.sync_visual_editor_text()
	app.restore_visual_selection()
}

fn (window &DesktopWindow) jump_to_plugin_diagnostic() {
	window.jump_to_plugin_line(window.plugin_studio.line)
}

fn (window &DesktopWindow) jump_to_plugin_line(line int) {
	studio := window.plugin_studio
	if line < 1 { return }
	lines := studio.text.split('\n')
	if line > lines.len { return }
	offset := ui.code_offset(studio.text, line - 1, 0)
	selection := ui.TextSelection{ anchor: offset, caret: offset + lines[line - 1].runes().len }
	location, length := ui.code_editor_selection_to_native(studio.text, selection)
	id := ui.code_editor_text_id(plugin_studio_editor)
	ui.focus(id)
	ui.text_area_set_selection(id, location, length)
}

fn (window &DesktopWindow) plugin_studio_editor_config(frame ui.Rect) ui.CodeEditorConfig {
	studio := window.plugin_studio
	id := ui.code_editor_text_id(plugin_studio_editor)
	width := math.max(120.0, frame.width - math.min(360.0, frame.width * 0.42) - 44)
	return ui.CodeEditorConfig{
		id:           plugin_studio_editor
		frame:        ui.rect(16, 121, width, math.max(40, frame.height - 137 - window.plugin_studio_error_height()))
		text:         studio.text
		selection:    if ui.focused_text_area_id() == id {
			desktop_text_selection(id, studio.text)
		} else {
			ui.TextSelection{}
		}
		language:     if studio.path.ends_with('.js') { .javascript } else { .typescript }
		theme:        ui.code_editor_theme(desktop_is_dark())
		soft_wrap:    true
		read_only:    window.script_busy
		current_line: false
		diagnostics:  window.plugin_editor_diagnostics()
		label:        tr(.plugin_studio_title)
	}
}

fn (window &DesktopWindow) plugin_studio_error_height() f64 {
	return if window.plugin_studio.failure != none { plugin_error_bar_height } else { 0 }
}

fn (window &DesktopWindow) plugin_studio_view(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	studio := window.plugin_studio
	config := window.plugin_studio_editor_config(frame)
	left := config.frame.width
	side := math.min(360.0, frame.width * 0.42)
	top := 98.0
	editor := ui.code_editor(config) or {
		ui.label('studio-editor-error', err.msg(), config.frame, ui.TextStyle{ color: theme.danger })
	}
	path := if studio.path == '' { tr(.plugin_studio_draft) } else { studio.path }
	dirty := if studio.text != studio.saved_text && studio.path != '' { '  •' } else { '' }
	mut children := [
		ui.label('studio-title', tr(.plugin_studio_title), ui.rect(16, 14, frame.width - 136, 34),
			ui.TextStyle{ size: 23, bold: true, color: theme.foreground }),
		semantic_settings_button('plugin-studio:close', tr(.settings_close),
			ui.rect(frame.width - 96, 15, 80, 30), false, !window.script_busy, theme),
		semantic_settings_button('plugin-studio:new', tr(.plugin_studio_new),
			ui.rect(16, 56, 132, 29), false, !window.script_busy, theme),
		semantic_settings_button('plugin-studio:open', tr(.plugin_studio_open),
			ui.rect(154, 56, 115, 29), false, !window.script_busy, theme),
		semantic_settings_button('plugin-studio:save', tr(.plugin_studio_save),
			ui.rect(275, 56, 120, 29), false, !window.script_busy, theme),
		ui.with_tooltip(ui.label('studio-path', path + dirty, ui.rect(16, top, left, 20),
			ui.TextStyle{ size: 12, color: theme.muted_foreground }), path),
		editor,
		window.plugin_studio_panel(ui.rect(left + 30, top, side, math.max(55, frame.height - top - 16 - window.plugin_studio_error_height())),
			theme),
	]
	if failure := studio.failure {
		children << plugin_failure_bar(failure, ui.rect(0, frame.height - plugin_error_bar_height,
			frame.width, plugin_error_bar_height), 'plugin-studio:', studio.line > 0, theme)
	}
	if window.plugin_language.completions.len > 0 {
		if completion := ui.code_completion(window.plugin_completion_config(frame)) {
			children << completion
		}
	}
	return ui.view('plugin-studio', frame, ui.BoxStyle{ bg: theme.background }, children)
}

fn (window &DesktopWindow) plugin_studio_panel(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	studio := window.plugin_studio
	width := math.max(70, frame.width - 24)
	mut y := 12.0
	half := (width - 6) / 2
	mut content := [
		semantic_settings_button('plugin-studio:sample', tr(.plugin_studio_sample),
			ui.rect(12, y, half, 29), studio.sample, !window.script_busy, theme),
		semantic_settings_button('plugin-studio:current', tr(.plugin_studio_current),
			ui.rect(18 + half, y, half, 29), !studio.sample,
			!window.script_busy && window.current().id != '', theme),
	]
	y += 41
	commands := if manifest := studio.valid_manifest() {
		manifest.commands
	} else {
		[]DesktopPluginCommand{}
	}
	if selected := studio.selected_command(commands) {
		for command in commands {
			content << semantic_settings_button('plugin-studio:command:' + command.id, command.name,
				ui.rect(12, y, width, 28), selected.id == command.id, !window.script_busy, theme)
			y += 32
		}
	}
	content << semantic_settings_button('plugin-studio:run',
		if window.script_busy { tr(.plugin_running) } else { tr(.plugin_studio_run) },
		ui.rect(12, y + 3, width, 30), true, !window.script_busy, theme)
	y += 46
	y = window.append_plugin_type_errors(mut content, y, width, theme)
	if studio.error != '' && studio.failure == none {
		content << ui.label('studio-diagnostic', studio.error, ui.rect(12, y, width, 100),
			ui.TextStyle{ size: 12, lines: 5, valign: .top, color: theme.danger })
	} else if trial := studio.test {
		content << ui.label('studio-result', tr(.plugin_studio_result), ui.rect(12, y, width, 23),
			ui.TextStyle{ size: 14, bold: true, color: theme.foreground })
		y += 26
		message := if trial.outcome.message != '' {
			trial.outcome.message.limit(240)
		} else if trial.outcome.edits.len == 0 {
			tr(.plugin_studio_no_edits)
		} else {
			''
		}
		if message != '' {
			content << ui.with_tooltip(ui.label('studio-message', message, ui.rect(12, y, width, 26),
				ui.TextStyle{ size: 12, color: theme.foreground }), message)
			y += 32
		}
		if trial.outcome.edits.len > 0 {
			if window.can_apply_plugin_trial(trial) {
				content << semantic_settings_button('plugin-studio:apply', tr(.plugin_studio_apply),
					ui.rect(12, y, width, 32), true, !window.script_busy, theme)
				y += 39
			} else if trial.origin != '' {
				hint := if window.current().review.tracking {
					tr(.plugin_studio_track)
				} else {
					tr(.plugin_document_changed)
				}
				content << ui.label('studio-apply-status', hint, ui.rect(12, y, width, 36),
					ui.TextStyle{ color: theme.muted_foreground, size: 12, lines: 2 })
				y += 42
			}
			for index, patch in trial.outcome.edits {
				removed := trial.before[patch.start..patch.end]
				diff := review_card_diff(removed, patch.text, ui.rect(12, y, width, 52), theme,
					desktop_is_dark())
				content << ui.Element{ ...diff, key: 'studio-diff-${index}' }
				y += 58
			}
		}
	}
	return ui.scroll('studio-panel', frame, theme.muted, content)
}
