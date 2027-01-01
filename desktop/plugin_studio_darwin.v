module main

import json2
import math
import os
import rand
import ui
import vmarkdown

const plugin_studio_editor = 'plugin-studio-editor'
const plugin_studio_tab_size = 2
const plugin_studio_sample = '# Links\n\n[Project   notes](https://example.org)\n\n[Next   steps](https://example.net)\n'
const studio_formula_template = $embed_file('../examples/plugins/阶梯折扣.ts')
const studio_macro_template = $embed_file('../examples/plugins/文档宏.ts')
const plugin_studio_template = $embed_file('../examples/plugins/链接工具.ts')

fn (mut window DesktopWindow) handle_plugin_studio(action string) bool {
	if action in ['plugin-studio:templates', 'plugin:workbench'] {
		if !window.script_busy && !window.settings_open && !window.about_open && !visual_has_marked_text() {
			if action == 'plugin:workbench' {
				window.show_macro_workbench() or { ui.alert(tr(.macro_workbench), err.msg()) }
			} else {
				window.show_macro_templates()
			}
		}
		return true
	}
	if action == 'plugin-studio:record' {
		if !window.script_busy && !window.settings_open && !window.about_open && !visual_has_marked_text() {
			C.vmd_record_macro(ui.native_window_handle(), window.current().id.str, window.preferences.chinese(), voidptr(finish_recording))
		}
		return true
	}
	if action in ['plugin:studio', 'plugin:formula'] {
		if !window.script_busy && !window.settings_open && !window.about_open {
			mut app := window.current()
			app.capture_view()
			if action == 'plugin:formula' {
				window.new_formula_draft()
			} else if window.plugin_studio.number == 0 {
				window.new_plugin_draft()
			} else {
				window.show_script()
			}
		}
		return true
	}
	if !window.plugin_studio.open || (!action.starts_with('plugin-studio') && !(studio_is_key() && action in ['close','save'])) {
		return false
	}
	if action == 'plugin-studio:formula-input' {
		window.plugin_studio.formula_input = ui.text(action)
		return true
	}
	if action == ui.code_editor_text_id(plugin_studio_editor) {
		if !visual_has_marked_text() && window.capture_plugin_draft() {
			ui.refresh()
		}
		return true
	}
	if window.script_busy || visual_has_marked_text() { return true }
	if window.handle_studio_navigation(action) { return true }
	if window.handle_studio_display(action) { return true }
	if window.handle_studio_tools(action) { return true }
	if window.handle_plugin_search(action) { return true }
	if command := plugin_editor_command(action) {
		window.run_plugin_editor_command(command)
		return true
	}
	match action {
		'plugin-studio:save-template' {
			window.save_macro_template() or { ui.alert(tr(.macro_save_template), err.msg()) }
		}
		'plugin-studio:close', 'close' {
			window.capture_plugin_draft()
			window.close_plugin_studio()
		}
		'plugin-studio:steps' { window.edit_visual_steps(0) }
		'plugin-studio:properties' { window.edit_macro_properties() }
		'plugin-studio:macro' {
			template := studio_macro_template.to_string().replace_once('"id":"app.markdocx.macro"',
				'"id":"local.macro.' + rand.uuid_v4() + '"')
			window.add_script(DesktopPluginStudio{text:template,saved_text:template,command:'demote'})
		}
		'plugin-studio:formula' { window.new_formula_draft() }
		'plugin-studio:formula-install' { window.install_studio_formula() }
		'plugin-studio:new' { window.new_plugin_draft() }
		'plugin-studio:close-tab' { window.close_script(window.plugin_studio.number) }
		'plugin-studio:open' { window.open_plugin_draft() }
		'plugin-studio:save', 'save', 'plugin-studio:save-as' { window.save_plugin_draft(action.ends_with(':save-as')) }
		'plugin-studio:format', 'plugin-studio:inspect' {
			inspect := action.ends_with(':inspect')
			if inspect { window.plugin_studio.panel_hidden = false; window.plugin_studio.pane = '' }
			window.request_plugin_tool(inspect)
			ui.refresh()
		}
		'plugin-studio:panel' {
			window.plugin_studio.panel_hidden = !window.plugin_studio.panel_hidden
			ui.refresh()
			ui.focus(ui.code_editor_text_id(plugin_studio_editor))
		}
		'plugin-studio:sample', 'plugin-studio:current' {
			if action.ends_with(':sample') { window.plugin_studio.sample = true } else { window.bind_script_document() }
			window.clear_plugin_trial()
			ui.refresh()
		}
		'plugin-studio:run', 'plugin-studio:debug' { window.begin_plugin_studio_run(action.ends_with(':debug')) }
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
				config := window.plugin_completion_config(studio_bounds())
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
	refresh := window.plugin_studio.folds.len > 0 || text.all_before('\n') != window.plugin_studio.text.all_before('\n')
		|| window.plugin_studio.test != none || window.plugin_studio.error != ''
		|| window.plugin_studio.text == window.plugin_studio.saved_text || text == window.plugin_studio.saved_text
		|| window.plugin_language.diagnostics.len > 0 || window.plugin_language.completions.len > 0
		|| window.plugin_language.info != ''
	window.plugin_studio.folds.clear()
	window.plugin_studio.returns.clear()
	C.vmd_code_cancel()
	window.plugin_studio.text = text
	if window.plugin_studio.search.open {
		window.plugin_studio.search = ui.CodeSearchState{ ...window.plugin_studio.search, current: -1 }
	}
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

fn (mut window DesktopWindow) new_formula_draft() {
	template := studio_formula_template.to_string().replace_once('"id":"app.markdocx.tiered-discount"',
		'"id":"local.formula.' + rand.uuid_v4() + '"')
	window.add_script(DesktopPluginStudio{ text: template, saved_text: template })
}

fn (mut window DesktopWindow) new_plugin_draft() {
	mut template := plugin_studio_template.to_string().replace_once('"id":"app.markdocx.links"',
		'"id":"local.plugin.' + rand.uuid_v4() + '"')
	if !window.preferences.chinese() {
		template = template.replace_each(['链接工具', 'Link Tools', '统计链接', 'Count Links',
			'已整理链接：', 'Links organized: ', '整理链接', 'Organize Links', '链接数：', 'Links: '])
	}
	window.add_script(DesktopPluginStudio{ text: template, saved_text: template, command: 'count' })
}

fn (mut window DesktopWindow) close_plugin_studio() {
	window.plugin_studio.open = false
	window.stop_plugin_language()
	C.vmd_studio_return(ui.native_window_handle(),true)
	window.install_menus()
	ui.refresh()
}

fn (mut window DesktopWindow) open_plugin_draft() {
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
		window.plugin_studio.panel_hidden = false
		window.plugin_studio.pane = ''
		window.plugin_studio.error = err.msg()
		ui.refresh()
	}
}

fn (mut window DesktopWindow) load_plugin_draft(path string) ! {
	for tab in window.script_tabs() {
		if tab.path != '' && os.real_path(tab.path) == os.real_path(path) {
			window.select_script(tab.number)
			return
		}
	}
	if !is_desktop_plugin(path) {
		return error(tr(.plugin_studio_bad_file))
	}
	text := os.read_file(path)!
	vmarkdown.decode_markdown_bytes(text.bytes(), 'utf-8')!
	window.add_script(DesktopPluginStudio{ text: text, saved_text: text, path: path })
}

fn (mut window DesktopWindow) open_installed_plugin_error(failure PluginRunFailure) {
	if window.script_busy { return }
	window.load_plugin_draft(failure.file) or {
		ui.alert(tr(.plugin_run_failed), err.msg())
		return
	}
	window.plugin_studio.pane = ''
	window.jump_to_plugin_line(failure.line)
}

fn (mut window DesktopWindow) save_plugin_draft(save_as bool) {
	window.capture_plugin_draft()
	studio := window.plugin_studio
	ext := if studio.path.ends_with('.js') { 'js' } else { 'ts' }
	mut path := studio.path
	if path == '' || save_as {
		path = ui.save_file_dialog(
			title: tr(.plugin_studio_save)
			filename: if studio.path == '' { 'plugin.ts' } else { os.file_name(studio.path) }
			filters: [ui.FileDialogFilter{ name: ext, extensions: [ext] }]
		)[0] or { return }
	}
	if os.file_ext(path) != '.' + ext {
		window.plugin_studio.panel_hidden = false
		window.plugin_studio.pane = ''
		window.plugin_studio.error = tr(.plugin_studio_bad_file)
		ui.refresh()
		return
	}
	if window.studio_parked.any(it.path != '' && os.real_path(it.path) == os.real_path(path)) {
		ui.alert(tr(.plugin_run_failed),tr(.studio_conflict))
		return
	}
	if window.local_plugins.any(os.real_path(it.path) == os.real_path(path)) {
		if manifest := studio.valid_manifest() {
			check_macro_shortcuts(manifest, window.local_plugins) or {
				ui.alert(tr(.macro_properties), err.msg())
				return
			}
			check_formula_conflict(manifest, window.local_plugins) or {
				ui.alert(tr(.studio_formula), err.msg())
				return
			}
		}
	}
	studio.write_draft(path) or {
		window.plugin_studio.failure = none
		window.plugin_studio.panel_hidden = false
		window.plugin_studio.pane = ''
		window.plugin_studio.error = err.msg()
		ui.refresh()
		return
	}
	window.plugin_studio.path = path
	window.plugin_studio.saved_text = studio.text
	window.clear_plugin_trial()
	window.queue_plugin_language(false)
	window.reload_block_plugins()
	window.install_menus()
	ui.refresh()
}

fn (studio &DesktopPluginStudio) write_draft(path string) ! {
	if studio.text.len > 128 * 1024 { return error(tr(.plugin_studio_limit)) }
	same := studio.path != '' && os.real_path(path) == os.real_path(studio.path)
	if !same && !os.exists(path) {
		vmarkdown.create_file_exclusive(path, studio.text.bytes())!
		return
	}
	// Keep the exact bytes (including a BOM) as the conflict baseline.
	before := if same { studio.saved_text } else { os.read_file(path)! }
	if same && (!os.is_file(path) || os.read_file(path)! != before) {
		return error(tr(.studio_conflict))
	}
	if before == studio.text { return }
	original := vmarkdown.decode_markdown_bytes(before.bytes(), 'utf-8')!
	// The editor already includes any UTF-8 BOM as part of its buffer.
	vmarkdown.save_markdown_file_if_unchanged(path, vmarkdown.MarkdownFile{ ...original, bom: false }, studio.text)!
}

fn (studio &DesktopPluginStudio) selected_command(commands []DesktopPluginCommand) ?DesktopPluginCommand {
	for command in commands {
		if command.id == studio.command {
			return command
		}
	}
	return commands[0] or { return none }
}

fn (mut window DesktopWindow) begin_plugin_studio_run(debugging bool) {
	window.plugin_studio.panel_hidden = false
	window.plugin_studio.pane = ''
	window.plugin_language.info = ''
	window.capture_plugin_draft()
	window.clear_plugin_trial()
	window.plugin_language.completions = []
	studio := window.plugin_studio
	manifest := studio.valid_manifest() or {
		mut lines := ['! ' + err.msg().limit(500)]
		lines << studio.log_lines[..math.min(99, studio.log_lines.len)]
		window.plugin_studio.log_lines = lines
		window.plugin_studio.error = err.msg()
		ui.refresh()
		return
	}
	if decl := manifest.functions[0] {
		window.script_busy = true
		ui.refresh()
		job := DesktopScriptResult{ studio: true, plugin_file: studio.path, plugin_command: decl.name }
		spawn run_studio_formula(job, studio.text, !studio.path.ends_with('.js'), decl, studio.formula_input)
		return
	}
	command := studio.selected_command(manifest.commands) or { return }
	mut app := window.current()
	if !studio.sample {
		if !window.settings_open && !window.about_open { app.capture_view() }
		if window.settings_open || window.about_open || app.id == '' || app.id != studio.target || studio.target_source != app.source {
			window.plugin_studio.error = tr(.studio_rebind)
			ui.refresh()
			return
		}
	}
	before := if studio.sample { plugin_studio_sample } else { app.source }
	if before.len > desktop_script_limit {
		window.plugin_studio.panel_hidden = false
		window.plugin_studio.pane = ''
		window.plugin_studio.error = tr(.plugin_document_too_large)
		ui.refresh()
		return
	}
	// The sample has a synthetic selection. Never borrow text from the live editor.
	mut selection := studio.selection
	if studio.sample {
		selection = none
		if command.automation && 'document.selection' in command.reads {
			text := 'Project   notes'
			start := before.index(text) or { return }
			selection = DesktopPluginSelection{ start: start, end: start + text.len, text: text }
		}
	}
	mut executable := studio.text
	if debugging {
		plan := editable_plan(studio.text) or {
			window.plugin_studio.error = tr(.macro_steps_unavailable)
			ui.refresh()
			return
		}
		executable = plan.compile_body(true) or {
			window.plugin_studio.error = err.msg()
			ui.refresh()
			return
		}
	}
	answers := window.macro_answers(studio.text,command) or { ui.refresh() return }
	job := DesktopScriptResult{
		debug_source: if debugging { studio.text } else { '' }
		debug_tab: studio.number
		studio:         true
		plugin_file:    studio.path
		plugin_command: command.name
		origin:         if studio.sample { '' } else { app.id }
		path:           app.path
		before:         before
	}
	window.script_busy = true
	ui.refresh()
	spawn run_plugin_studio_trial(job, executable, debugging || !studio.path.ends_with('.js'), manifest,
		command.id, selection, answers)
}

fn (studio &DesktopPluginStudio) valid_manifest() !DesktopPluginManifest {
	if studio.text.len > 128 * 1024 {
		return error(tr(.plugin_studio_limit))
	}
	return desktop_plugin_manifest(studio.text)
}

fn run_plugin_studio_trial(job DesktopScriptResult, script string, typescript bool, manifest DesktopPluginManifest, command string, selection ?DesktopPluginSelection, answers map[string]string) {
	mut logs := []string{}
	outcome := evaluate_desktop_plugin(script, typescript, manifest, command, job.before, selection, answers, mut logs) or {
		post_desktop_script(DesktopScriptResult{ ...job, logs: logs, error: err.msg() })
		return
	}
	desktop_plugin_apply_to_text(job.before, outcome.edits) or {
		post_desktop_script(DesktopScriptResult{ ...job, logs: logs, error: err.msg() })
		return
	}
	if job.debug_source != '' {
		trace := json2.decode[MacroTrace](outcome.message, strict:true) or {
			post_desktop_script(DesktopScriptResult{ ...job, error: tr(.plugin_invalid) })
			return
		}
		post_desktop_script(DesktopScriptResult{ ...job, trace:trace, outcome:DesktopPluginOutcome{...outcome,message:''} })
		return
	}
	post_plugin_result(DesktopScriptResult{ ...job, logs: logs, outcome: outcome })
}

fn (mut window DesktopWindow) finish_plugin_studio_run(result DesktopScriptResult) {
	if !window.plugin_studio.open { return }
	if result.debug_source != '' {
		window.show_macro_trace(result)
		return
	}
	mut lines := ['› ' + result.plugin_command]
	lines << result.logs
	if result.error != '' {
		lines << '! ' + result.error.all_before('\n').limit(500)
	} else {
		lines << '✓ ' + result.outcome.message.limit(500) + '  ·  edits: ' + result.outcome.edits.len.str() + '  ·  review: ' + result.outcome.reviews.len.str()
	}
	lines << window.plugin_studio.log_lines
	window.plugin_studio.log_lines = lines[..math.min(lines.len, 100)].clone()
	if result.error == '' && result.outcome.slides.len > 0 {
		active := window.current()
		if result.origin != '' && (active.id != result.origin || active.path != result.path || active.source != result.before) {
			window.plugin_studio.error = tr(.studio_conflict)
			return
		}
		mut views := active.block_views.clone()
		if result.origin == '' { views.clear() }
		show_presentation(result.before, views, result.outcome.slides, result.outcome.render, result.slide_images, window.preferences.chinese()) or {
			window.plugin_studio.error = err.msg()
		}
	}
	if result.error != '' {
		window.plugin_studio.panel_hidden = false
		window.plugin_studio.pane = ''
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
	return !window.settings_open && !window.about_open && trial.origin != '' && trial.origin == app.id && trial.path == app.path
		&& trial.before == app.source && !app.review.tracking && (trial.outcome.edits.len > 0
			|| (trial.outcome.reviews.len > 0 && app.path != '' && !app.dirty() && app.review.projection == none))
}

fn (mut window DesktopWindow) apply_plugin_trial() {
	window.capture_plugin_draft()
	trial := window.plugin_studio.test or { return }
	mut app := window.current()
	if !window.settings_open && !window.about_open { app.capture_view() }
	if !window.can_apply_plugin_trial(trial) { ui.refresh(); return }
	window.apply_plugin_outcome(mut app,trial.outcome) or {
		window.plugin_studio.panel_hidden = false
		window.plugin_studio.pane = ''
		window.plugin_studio.error = err.msg()
		ui.refresh()
		return
	}
	window.clear_plugin_trial()
	C.vmd_studio_return(ui.native_window_handle(),false)
	window.install_menus()
	ui.refresh()
	app.sync_visual_editor_text()
	app.restore_visual_selection()
}

fn (mut window DesktopWindow) jump_to_plugin_diagnostic() {
	window.jump_to_plugin_line(window.plugin_studio.line)
}

fn (mut window DesktopWindow) jump_to_plugin_line(line int) {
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
	window.reveal_plugin_range(location, length)
}

fn (mut window DesktopWindow) reveal_plugin_range(location int, length int) {
	$if studio_sci ? {
		C.mdx_reveal(location, length)
		return
	}
	if window.plugin_studio.folds.len > 0 {
		window.plugin_studio.folds.clear()
		ui.refresh()
	}
	if editor := native_text_view(ui.code_editor_text_id(plugin_studio_editor)) {
		C.vmd_code_reveal(voidptr(editor), location, length)
		return
	}
	config := window.plugin_studio_editor_config(studio_bounds())
	selection := ui.code_editor_selection_from_native(config.text, location, length)
	for request in ui.code_editor_reveal(config, ui.CodeRange{ start: selection.anchor, end: selection.caret }) {
		rect := request.rect
		ui.scroll_to_rect(request.id, rect.x, rect.y, rect.width, rect.height)
	}
}

fn studio_search_height(state ui.CodeSearchState) f64 {
	if !state.open { return 0 }
	_, height := ui.code_search_bar_size(state, true, .small)
	return height + 4
}

fn (window &DesktopWindow) plugin_studio_editor_config(frame ui.Rect) ui.CodeEditorConfig {
	studio := window.plugin_studio
	id := ui.code_editor_text_id(plugin_studio_editor)
	reserved := if studio.panel_hidden { 40.0 } else { math.min(360.0, frame.width * 0.42) + 44 }
	width := math.max(120.0, frame.width - reserved)
	bar := studio_search_height(studio.search)
	return ui.CodeEditorConfig{
		id:           plugin_studio_editor
		frame:        ui.rect(20, 131 + bar, width, math.max(40, frame.height - 172 - bar))
		text:         studio.text
		selection:    if ui.focused_text_area_id() == id {
			desktop_text_selection(id, studio.text)
		} else {
			ui.TextSelection{}
		}
		language:     if studio.path.ends_with('.js') { .javascript } else { .typescript }
		theme:        ui.code_editor_theme(desktop_is_dark())
		// Keep source lines and the native editor in the same vertical
		// layout, including long plugin declarations and diagnostic spans.
		tab_size:     plugin_studio_tab_size
		// Keep one horizontal scroll container so toggling wrap never replaces
		// the NSTextView. TextKit supplies the actual visual line fragments.
		folding:      true
		soft_wrap:    false
		read_only:    window.script_busy
		current_line: true
		search: studio.search
		search_bar: false
		focused: ui.focused_text_area_id() == id
		diagnostics:  window.plugin_editor_diagnostics()
		label:        tr(.plugin_studio_title)
	}
}

fn plugin_studio_card(theme ui.ComponentTheme) ui.BoxStyle {
	return ui.BoxStyle{
		bg:            theme.background
		radius:        8
		border_color:  theme.border
		border_top:    1
		border_bottom: 1
		border_left:   1
		border_right:  1
	}
}

fn plugin_studio_toolbar_button(id string, title string, symbol string, frame ui.Rect, compact bool, enabled bool, theme ui.ComponentTheme) ui.Element {
	color := if enabled { theme.foreground } else { theme.muted_foreground }
	icon_x := if compact { (frame.width - 16) / 2 } else { 13.0 }
	mut content := [
		ui.Element{
			...ui.image('', 'symbol:${symbol}', ui.rect(icon_x, (frame.height - 16) / 2, 16, 16))
			text_style: ui.TextStyle{ color: color }
		},
	]
	if !compact {
		content << ui.label('', title, ui.rect(36, 0, frame.width - 49, frame.height),
			ui.TextStyle{ size: 13, color: color })
	}
	return ui.with_tooltip(ui.Element{
		...ui.button_view(id, frame, ui.BoxStyle{ transparent: true, radius: frame.height / 2 }, content)
		enabled: enabled
		accessibility_label: title
	}, title)
}

fn (window &DesktopWindow) plugin_studio_view(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	studio := window.plugin_studio
	config := window.plugin_studio_editor_config(frame)
	left := config.frame.width
	side := math.min(360.0, frame.width * 0.42)
	top := 108.0
	editor := studio_surface(config, studio.folds, window.studio_wrap, theme)
	path := if studio.path == '' { tr(.plugin_studio_draft) } else { studio.path }
	dirty := if studio.text != studio.saved_text { '●  ' } else { '' }
	titles := [tr(.macro_templates), tr(.macro_record), tr(.macro_properties), tr(.studio_macro), tr(.plugin_studio_new), tr(.plugin_studio_open), tr(.save)]
	full_widths := titles.map(math.ceil(ui.measure_text_width(it, ui.TextStyle{ size: 13 })) + 53)
	mut full_width := 0.0
	for w in full_widths { full_width += w }
	title_width := ui.measure_text_width(tr(.plugin_studio_title), ui.TextStyle{ size: 18, bold: true })
	compact := frame.width < full_width + title_width + 122
	widths := if compact { []f64{len:titles.len,init:44.0} } else { full_widths }
	group_width := if compact { 44.0 * titles.len } else { full_width }
	close_frame := ui.rect(frame.width - 58, 14, 38, 38)
	group_x := close_frame.x - 12 - group_width - 10
	macro_width := widths[0] + widths[1] + widths[2] + widths[3]
	close_control := toolbar_icon_at('plugin-studio:close', tr(.plugin_studio_close), 'xmark',
		close_frame, 15, false, theme)
	mut children := [
		ui.label('studio-title', tr(.plugin_studio_title), ui.rect(20, 14, group_x - 34, 38),
			ui.TextStyle{ size: 18, bold: true, color: theme.foreground }),
		control_glass('plugin-studio-macros', ui.rect(group_x, 14, macro_width, 38), theme),
		control_glass('plugin-studio-files', ui.rect(group_x + macro_width + 10, 14, group_width - macro_width, 38), theme),
		control_glass('plugin-studio-close', close_frame, theme),
		ui.Element{
			...close_control
			children: close_control.children.map(if it.id == 'plugin-studio:close' {
				ui.Element{ ...it, enabled: !window.script_busy }
			} else {
				it
			})
		},
		ui.view('studio-toolbar-divider', ui.rect(0, 61, frame.width, 1),
			ui.BoxStyle{ bg: theme.border }, []),
	]
	mut x := group_x
	for i, title in titles {
		if i == 4 {
			x += 10
		} else if i > 0 {
			children << ui.view('', ui.rect(x, 25, 1, 16), ui.BoxStyle{ bg: theme.border }, [])
		}
		children << plugin_studio_toolbar_button(['plugin-studio:templates', 'plugin-studio:record', 'plugin-studio:properties', 'plugin-studio:macro', 'plugin-studio:new', 'plugin-studio:open',
			'plugin-studio:save'][i], title, ['square.grid.2x2', 'record.circle', 'slider.horizontal.3', 'wand.and.stars', 'doc.badge.plus', 'folder', 'square.and.arrow.down'][i],
			ui.rect(x, 14, widths[i], 38), compact, !window.script_busy && (i != 2 || studio.is_macro()), theme)
		x += widths[i]
	}
	if tabs := ui.tab_bar(window.script_tab_config(frame.width, theme)) { children << tabs }
	children << ui.with_tooltip(ui.label('studio-path', dirty + if studio.path == '' { path } else { os.file_name(path) }, ui.rect(20, top, left - 164, 20),
		ui.TextStyle{ size: 12, color: theme.muted_foreground }), path)
	children << plugin_studio_toolbar_button('plugin-studio:wrap', tr(.studio_wrap) + '  ⌥Z', 'text.line.first.and.arrowtriangle.forward',
		ui.rect(20 + left - 160, top - 4, 30, 26), true, !window.script_busy,
		if window.studio_wrap { ui.ComponentTheme{ ...theme, foreground: theme.primary } } else { theme })
	children << plugin_studio_toolbar_button('plugin-studio:find', tr(.studio_find) + '  ⌘F', 'magnifyingglass',
		ui.rect(20 + left - 128, top - 4, 30, 26), true, !window.script_busy, theme)
	children << plugin_studio_toolbar_button('plugin-studio:format', tr(.studio_format) + '  ⇧⌥F', 'text.alignleft',
		ui.rect(20 + left - 96, top - 4, 30, 26), true, !window.script_busy, theme)
	children << plugin_studio_toolbar_button('plugin-studio:inspect', tr(.studio_info) + '  ⌃⌘I', 'info.circle',
		ui.rect(20 + left - 64, top - 4, 30, 26), true, !window.script_busy, theme)
	children << plugin_studio_toolbar_button('plugin-studio:panel', tr(.studio_panel) + '  ⌥⌘0', 'sidebar.right',
		ui.rect(20 + left - 32, top - 4, 30, 26), true, !window.script_busy, theme)
	children << editor
	// Keep the toolbar off the first source lines. On narrow windows the
	// search fields can span both columns without covering the run controls.
	bar := studio_search_height(studio.search)
	wide_search := left < 440 && studio.search.open
	if studio.search.open {
		search_width := if wide_search { frame.width - 40 } else { left }
		if search := ui.code_search_bar(ui.CodeSearchBarConfig{
			chinese: window.preferences.chinese()
			id: plugin_studio_editor
			frame: ui.rect(20, 131, search_width, bar - 4)
			state: studio.search
			matches: ui.code_search_matches(studio.text, studio.search).len
			error: ui.code_search_error(studio.search)
			theme: theme
		}) { children << search }
	}
	position := ui.code_position(studio.text, config.selection.caret)
	language := if studio.path.ends_with('.js') { 'JavaScript' } else { 'TypeScript' }
	status := '${language}    UTF-8    ${position.line + 1}:${position.column + 1}'
	children << ui.label('studio-position', status, ui.rect(21, frame.height - 36, left - 2, 22),
		ui.TextStyle{ size: 11, color: theme.muted_foreground })
	panel_top := if wide_search { 131 + bar } else { top }
	if !studio.panel_hidden {
		panel := ui.rect(left + 28, panel_top + 36, side,math.max(55,frame.height - panel_top - 56))
		for i, mode in ['', 'scripts', 'api', 'console'] {
			label := [tr(.plugin_studio_run),tr(.studio_scripts),'API',tr(.studio_console)][i]
			children << workspace_search_mode_button('plugin-studio:pane:' + mode,label,
				ui.rect(panel.x + i * side / 4,panel_top - 4,side / 4,30),studio.pane == mode,theme)
		}
		if studio.pane == '' {
			children << window.plugin_studio_panel(panel, theme)
		} else {
			children << window.studio_tools_panel(panel,theme)
		}
	}
	if window.plugin_language.completions.len > 0 {
		if completion := ui.code_completion(studio_completion_position(window.plugin_completion_config(frame))) {
			children << completion
		}
	}
	return ui.view('plugin-studio', frame, ui.BoxStyle{ bg: theme.background }, children)
}

fn (window &DesktopWindow) plugin_studio_panel(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	studio := window.plugin_studio
	if manifest := studio.valid_manifest() {
		if decl := manifest.functions[0] {
			return window.studio_formula_panel(frame, decl, theme)
		}
	}
	width := math.max(70, frame.width - 28)
	mut y := 14.0
	half := (width - 6) / 2
	mut content := [
		ui.view('', ui.rect(12, y, width, 29), ui.BoxStyle{ bg: theme.background, radius: 15 }, []),
		ui.Element{
			...workspace_search_mode_button('plugin-studio:sample', tr(.plugin_studio_sample),
				ui.rect(13, y + 1, half, 27), studio.sample, theme)
			enabled: !window.script_busy
		},
		ui.Element{
			...workspace_search_mode_button('plugin-studio:current', tr(.plugin_studio_current),
				ui.rect(17 + half, y + 1, half, 27), !studio.sample, theme)
			enabled: !window.script_busy && window.current().id != ''
		},
	]
	y += 41
	if !studio.sample {
		app := window.current()
		bound := app.id == studio.target && app.source == studio.target_source
		content << ui.label('studio-target', if bound { app.title() } else { tr(.studio_rebind) },
			ui.rect(12,y,width,34),ui.TextStyle{size:12,lines:2,color:if bound { theme.foreground } else { theme.danger }})
		y += 38
	}
	commands := if manifest := studio.valid_manifest() {
		manifest.commands
	} else {
		[]DesktopPluginCommand{}
	}
	if selected := studio.selected_command(commands) {
		if selected.automation && studio.text.contains(macro_plan_prefix) {
			content << semantic_settings_button('plugin-studio:steps', tr(.macro_steps),
				ui.rect(12, y, half, 30), false, !window.script_busy, theme)
			content << semantic_settings_button('plugin-studio:debug', tr(.macro_debug),
				ui.rect(18 + half, y, half, 30), false, !window.script_busy, theme)
			y += 38
			content << semantic_settings_button('plugin-studio:save-template', tr(.macro_save_template),
				ui.rect(12, y, width, 30), false, !window.script_busy, theme)
			y += 38
		}
		if studio.sample && selected.automation && 'document.selection' in selected.reads {
			content << ui.label('studio-sample-selection', tr(.macro_sample_selection),
				ui.rect(12, y, width, 20), ui.TextStyle{ size: 12, color: theme.muted_foreground })
			y += 26
		}
		content << ui.label('', tr(.plugin_studio_command), ui.rect(12, y, width, 18),
			ui.TextStyle{ size: 11, bold: true, color: theme.muted_foreground })
		y += 22
		for command in commands {
			active := selected.id == command.id
			content << ui.Element{
				...ui.button_view('plugin-studio:command:' + command.id, ui.rect(12, y, width, 27),
					ui.BoxStyle{ bg: theme.foreground, opacity: 0.08, radius: 6, transparent: !active }, [
						ui.label('', command.name, ui.rect(10, 0, width - 38, 27),
							ui.TextStyle{ size: 12, color: theme.foreground, bold: active }),
						ui.label('', if active { '✓' } else { '' }, ui.rect(width - 26, 0, 18, 27),
							ui.TextStyle{ size: 12, bold: true, color: theme.primary, align: .center }),
					])
				enabled: !window.script_busy
				accessibility_label: command.name
			}
			y += 29
		}
	}
	content << semantic_settings_button('plugin-studio:run',
		if window.script_busy { tr(.plugin_running) } else { tr(.plugin_studio_run) },
		ui.rect(12, y + 3, 100, 30), true, !window.script_busy, theme)
	content << ui.label('studio-run-key', '⌘ ↩', ui.rect(122, y + 3, width - 110, 30),
		ui.TextStyle{ size: 12, color: theme.muted_foreground })
	y += 48
	content << ui.view('', ui.rect(12, y, width, 1), ui.BoxStyle{ bg: theme.border }, [])
	y += 12
	if window.plugin_language.info != '' {
		y = append_plugin_message_lines(mut content, window.plugin_language.info,
			ui.rect(12, y, width, 0), ui.TextStyle{ size: 13, color: theme.foreground }, 18) + 12
	}
	if failure := studio.failure {
		y = append_plugin_runtime_error(mut content, failure, y, width, theme)
	}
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
		} else if trial.outcome.edits.len == 0 && trial.outcome.reviews.len == 0 {
			tr(.plugin_studio_no_edits)
		} else {
			''
		}
		if message != '' {
			content << ui.with_tooltip(ui.label('studio-message', message, ui.rect(12, y, width, 26),
				ui.TextStyle{ size: 12, color: theme.foreground }), message)
			y += 32
		}
		if trial.outcome.edits.len > 0 || trial.outcome.reviews.len > 0 {
			if window.can_apply_plugin_trial(trial) {
				content << semantic_settings_button('plugin-studio:apply', if trial.outcome.reviews.len > 0 { tr(.studio_submit_review) } else { tr(.plugin_studio_apply) },
					ui.rect(12, y, width, 32), true, !window.script_busy, theme)
				y += 39
			} else if trial.origin != '' {
				hint := if window.current().review.tracking {
					tr(.plugin_studio_track)
				} else if trial.outcome.reviews.len > 0 && (window.current().dirty() || window.current().path == '') {
					tr(.review_save_first)
				} else {
					tr(.plugin_document_changed)
				}
				content << ui.label('studio-apply-status', hint, ui.rect(12, y, width, 36),
					ui.TextStyle{ color: theme.muted_foreground, size: 12, lines: 2 })
				y += 42
			}
			for review in trial.outcome.reviews {
				title := if review.kind == 'comment' { tr(.review_comment) } else { tr(.review_suggest) }
				quote := trial.before[review.start..review.end].limit(120)
				y = append_plugin_message_lines(mut content, title + ' · ' + quote, ui.rect(12,y,width,0), ui.TextStyle{size:12,bold:true,color:theme.foreground},17)+3
				y = append_plugin_message_lines(mut content,review.text.limit(240),ui.rect(12,y,width,0),ui.TextStyle{size:12,color:theme.foreground},17)+12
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
