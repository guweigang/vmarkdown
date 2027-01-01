module main

import macos
import os
import ui

fn C.vmd_studio_window() voidptr
fn C.vmd_studio_key() bool
fn C.vmd_studio_create(voidptr) voidptr
fn C.vmd_studio_select(int)
fn C.vmd_studio_forget(int)
fn C.vmd_studio_title(&char, bool)
fn C.vmd_studio_return(voidptr, bool)

fn studio_is_key() bool {
	return C.vmd_studio_key()
}

fn active_native_window() voidptr {
	return if studio_is_key() { C.vmd_studio_window() } else { ui.native_window_handle() }
}

fn studio_bounds() ui.Rect {
	content := macos.msg_id(macos.Id(C.vmd_studio_window()), 'contentView')
	frame := macos.msg_rect(content, 'bounds')
	return ui.rect(0, 0, frame.width, frame.height)
}

// The native event monitor already excludes marked text.
fn handle_studio_navigation_key(key ui.KeyCode) bool {
	mut window := unsafe { desktop }
	if key == .escape && C.vmd_code_cancel() { return true }
	if key == .escape && !window.script_busy && window.plugin_studio.search.open {
		window.apply_plugin_search(ui.code_search_close(window.plugin_studio_editor_config(studio_bounds())))
		return true
	}
	if window.handle_plugin_completion_key(key) { return true }
	$if studio_sci ? {
		if C.mdx_focused() && key == .enter { return window.run_plugin_editor_command(.newline) }
	}
	if key == .escape && !window.script_busy {
		return window.handle_plugin_studio('plugin-studio:close')
	}
	return false
}

fn studio_window_event(event int) {
	mut window := unsafe { desktop }
	if event == 0 {
		window.handle_plugin_studio('plugin-studio:close')
	} else {
		if event == 1 { window.install_menus() }
		ui.request_refresh()
	}
}

fn (tab &DesktopPluginStudio) caption() string {
	return if tab.path == '' {
		'${tr(.studio_untitled)} ${tab.number}.ts'
	} else {
		os.file_name(tab.path)
	}
}

fn (window &DesktopWindow) script_tabs() []DesktopPluginStudio {
	mut tabs := window.studio_parked.clone()
	if window.plugin_studio.number != 0 { tabs << window.plugin_studio }
	tabs.sort(a.number < b.number)
	return tabs
}

fn (window &DesktopWindow) studio_dirty_names() []string {
	return window.script_tabs().filter(it.saved_text != it.text).map(it.caption())
}

fn (window &DesktopWindow) render_studio_window(theme ui.ComponentTheme) {
	studio := window.plugin_studio
	if studio.number == 0 && window.studio_serial == 0 { return }
	mut parked := map[string]bool{}
	for tab in window.studio_parked { parked['aux-${tab.number}'] = true }
	if !studio.open {
		if studio.number > 0 { parked['aux-${studio.number}'] = true }
		ui.set_auxiliary_content(unsafe { nil }, '', parked, ui.Element{}, studio_did_mount)
		return
	}
	title := studio.caption() + ' — Plugin Studio'
	C.vmd_studio_title(title.str, studio.text != studio.saved_text)
	root := macos.msg_id(macos.Id(C.vmd_studio_window()), 'contentView')
	ui.set_auxiliary_content(voidptr(root), 'aux-${studio.number}', parked,
		window.plugin_studio_view(studio_bounds(), theme), studio_did_mount)
}

// set_auxiliary_content only declares a tree. Read the new TextKit container
// after reconciliation, including on the very first frame and after resizing.
fn studio_did_mount() {
	window := unsafe { desktop }
	studio := window.plugin_studio
	$if studio_sci ? {
		window.mount_scintilla()
		return
	}
	if editor := native_text_view(ui.code_editor_text_id(plugin_studio_editor)) {
		studio_sync_layout(voidptr(editor), studio, window.studio_wrap)
		studio_paint_brackets(voidptr(editor), studio)
	}
}

fn (mut window DesktopWindow) show_script() {
	if C.vmd_studio_window() == unsafe { nil } {
		observe_editor_keys(C.vmd_studio_create(voidptr(studio_window_event)))
	}
	window.plugin_studio.open = true
	window.plugin_studio.selection_pending = false
	C.vmd_studio_select(window.plugin_studio.number)
	window.install_menus()
	window.queue_plugin_language(false)
	ui.refresh()
	ui.focus(ui.code_editor_text_id(plugin_studio_editor))
}

fn (mut window DesktopWindow) park_script() {
	if window.plugin_studio.number == 0 { return }
	if window.plugin_studio.open { window.capture_plugin_draft() }
	window.studio_parked << window.plugin_studio
}

fn (mut window DesktopWindow) add_script(tab DesktopPluginStudio) {
	window.park_script()
	window.studio_serial++
	window.plugin_studio = DesktopPluginStudio{ ...tab, number: window.studio_serial }
	window.show_script()
	reset_plugin_editor()
}

fn (mut window DesktopWindow) select_script(number int) {
	if window.plugin_studio.number == number {
		window.show_script()
		return
	}
	for i, tab in window.studio_parked {
		if tab.number != number { continue }
		window.studio_parked.delete(i)
		window.park_script()
		window.plugin_studio = tab
		window.show_script()
		return
	}
}

fn (mut window DesktopWindow) cycle_script(backward bool) {
	if window.script_busy || visual_has_marked_text() { return }
	tabs := window.script_tabs()
	for i, tab in tabs {
		if tab.number == window.plugin_studio.number {
			window.select_script(tabs[(i + if backward { tabs.len - 1 } else { 1 }) % tabs.len].number)
			return
		}
	}
}

fn (mut window DesktopWindow) close_script(number int) {
	window.capture_plugin_draft()
	for tab in window.script_tabs() {
		if tab.number != number { continue }
		if tab.text != tab.saved_text && !confirm_discard(tr(.plugin_studio_discard), tab.caption()) {
			return
		}
		if number == window.plugin_studio.number {
			if window.studio_parked.len == 0 {
				window.close_plugin_studio()
				window.plugin_studio = DesktopPluginStudio{}
			} else {
				window.plugin_studio = window.studio_parked.pop()
				window.show_script()
			}
		} else {
			window.studio_parked = window.studio_parked.filter(it.number != number)
		}
		ui.refresh()
		C.vmd_studio_forget(number)
		return
	}
}

fn (window &DesktopWindow) script_tab_config(width f64, theme ui.ComponentTheme) ui.TabBarConfig {
	mut items := []ui.TabBarItem{}
	for tab in window.script_tabs() {
		items << ui.TabBarItem{
			id:       tab.number.str()
			label:    if tab.text != tab.saved_text { '● ' } else { '' } + tab.caption()
			tooltip:  if tab.path == '' { tab.caption() } else { tab.path }
			closable: true
		}
	}
	return ui.TabBarConfig{
		id:            'plugin-studio-tabs'
		frame:         ui.rect(18, 65, width - 36, ui.tab_bar_height(.tab, .medium))
		items:         items
		state:         ui.TabBarState{ selected: window.plugin_studio.number.str() }
		variant:       .tab
		min_tab_width: 120
		max_tab_width: 220
		theme:         theme
		animate:       false
	}
}

fn (mut window DesktopWindow) bind_script_document() {
	mut app := window.current()
	if app.id == '' || window.settings_open || window.about_open { return }
	app.capture_view()
	window.plugin_studio.target = app.id
	window.plugin_studio.target_source = app.source
	window.plugin_studio.selection = desktop_plugin_selection(app)
	window.plugin_studio.sample = false
	window.clear_plugin_trial()
}

fn (mut window DesktopWindow) handle_studio_tools(action string) bool {
	mut studio := &window.plugin_studio
	if action.starts_with('plugin-studio-tabs') {
		if step := ui.tab_bar_update(window.script_tab_config(studio_bounds().width, desktop_theme()), action) {
			if step.closed != '' {
				window.close_script(step.closed.int())
			} else if step.selected {
				window.select_script(step.state.selected.int())
			}
		}
		return true
	}
	if action.starts_with('plugin-studio:pane:') {
		studio.pane = action.all_after('plugin-studio:pane:')
		studio.panel_hidden = false
		if studio.pane == 'scripts' { window.local_plugins = desktop_plugin_files() }
	} else if action.starts_with('plugin-studio:file:') {
		plugin := window.local_plugins[action.all_after('plugin-studio:file:').int()] or { return true }
		window.load_plugin_draft(plugin.path) or { ui.alert(tr(.plugin_run_failed), err.msg()) }
	} else if action.starts_with('plugin-studio:tab:') {
		window.select_script(action.all_after('plugin-studio:tab:').int())
	} else if action.starts_with('plugin-studio:copy:') {
		which := action.all_after('plugin-studio:copy:')
		value := match which {
			'console' { studio.log_lines.join('\n') }
			'types' { studio_declarations.to_string() }
			else { (studio.snippets()[which.int()] or { return true }).code }
		}
		if !ui.set_clipboard_text(value) { ui.alert(tr(.copy_failed), '') }
	} else if action == 'plugin-studio:clear' {
		studio.log_lines = []
	} else if action == 'plugin-studio:folder' {
		root := desktop_plugin_directory()
		os.mkdir_all(root, mode: 0o700) or {
			ui.alert(tr(.plugin_run_failed), err.msg())
			return true
		}
		reveal_workspace_index_in_finder(root)
	} else if action == 'plugin-studio:install' {
		if window.local_plugins.any(it.path == studio.path) {
			window.save_plugin_draft(false)
			return true
		}
		window.capture_plugin_draft()
		if manifest := studio.valid_manifest() {
			if manifest.functions.len > 0 {
				window.install_studio_formula()
				return true
			}
		}
		if studio.path == '' || studio.saved_text != studio.text { window.save_plugin_draft(false) }
		if studio.path == '' || studio.saved_text != studio.text || studio.error != '' {
			return true
		}
		if os.read_file(studio.path) or { '' } != studio.text {
			ui.alert(tr(.plugin_run_failed), tr(.studio_conflict))
			return true
		}
		install_desktop_plugin(studio.path) or {
			ui.alert(tr(.plugin_run_failed), err.msg())
			return true
		}
		window.reload_block_plugins()
		window.install_menus()
	} else {
		return false
	}
	ui.refresh()
	return true
}

struct StudioExample {
	requires string
	code     string
}

const studio_macro_examples = [
	StudioExample{'document.text + document.edit', 'const n = ctx.document.replaceAll("旧称", "新称");\nreturn "替换数：" + n;'},
	StudioExample{'document.text + document.edit', 'for (const h of ctx.document.headings) {\n  if (h.canSetLevel && h.level < 6) h.setLevel(h.level + 1);\n}'},
	StudioExample{'document.selection + document.edit', 'const s = ctx.selection;\nif (s) s.replace(s.text.toUpperCase());'},
	StudioExample{'document.text + review.write', 'for (const r of ctx.document.find("登陆")) {\n  r.suggest("登录");\n}'},
	StudioExample{'document.text + document.edit', 'for (const table of ctx.document.tables) {\n  const cell = table.cell(1, 1);\n  if (cell.text === "Owner") cell.replace("负责人");\n}'},
]

fn (studio &DesktopPluginStudio) is_macro() bool {
	manifest := studio.valid_manifest() or { return false }
	command := studio.selected_command(manifest.commands) or { return false }
	return command.automation
}

fn (studio &DesktopPluginStudio) snippets() []StudioExample {
	return if studio.is_macro() { studio_macro_examples } else { studio_examples }
}

const studio_examples = [
	StudioExample{'document.selection', 'const text = context.selection?.text ?? "";\nconsole.log(text);\nreturn { message: text };'},
	StudioExample{'document.objects   ·   objectKinds', 'const items = context.objects?.items ?? [];\nreturn { message: items.map(o => o.line + " · " + o.label).join("\\n") };'},
 StudioExample{'markdown.ast   ·   queries.links', 'const links = context.ast?.queries.links ?? [];\nreturn { message: String(links.length) };'},
	StudioExample{'document.selection + document.edit', 'const s = context.selection;\nif (!s) return {};\nconst text = s.text.toUpperCase();\nreturn { snapshot: context.snapshot,\n  edits: [{ start: s.start, end: s.end, text }] };'},
]

const studio_declarations = $embed_file('plugin-sdk/markdocx.d.ts')

fn (window &DesktopWindow) studio_tools_panel(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	studio := window.plugin_studio
	width := frame.width - 28
	mut content := []ui.Element{}
	mut y := 12.0
	style := ui.TextStyle{ size: 12, color: theme.foreground }
	heading := ui.TextStyle{ size: 14, bold: true, color: theme.foreground }
	match studio.pane {
		'scripts' {
			content << ui.label('', tr(.studio_opened), ui.rect(12, y, width, 24), heading)
			y += 30
			for tab in window.script_tabs() {
				label := if tab.text != tab.saved_text { '● ' } else { '' } + tab.caption()
				content << ui.with_tooltip(workspace_search_mode_button('plugin-studio:tab:' + tab.number.str(),
					label, ui.rect(12, y, width, 28), tab.number == studio.number, theme), tab.path)
				y += 32
			}
			content << semantic_settings_button('plugin-studio:formula', tr(.studio_formula),
				ui.rect(12, y, width, 30), false, !window.script_busy, theme)
			y += 37
			installed := window.local_plugins.any(it.path == studio.path)
			content << semantic_settings_button('plugin-studio:install', if installed {
				tr(.save)
			} else {
				tr(.studio_install)
			}, ui.rect(12, y, width, 30), true, !window.script_busy, theme)
			y += 49
			content << ui.label('', tr(.studio_installed), ui.rect(12, y, width, 24), heading)
			y += 30
			for i, plugin in window.local_plugins {
				content << ui.with_tooltip(semantic_settings_button('plugin-studio:file:' + i.str(), plugin.manifest.name,
					ui.rect(12, y, width, 28), false, true, theme), plugin.path)
				y += 33
			}
			content << semantic_settings_button('plugin-studio:folder', tr(.studio_folder), ui.rect(12, y + 8, width, 30), false, true, theme)
		}
		'api' {
			content << ui.label('', 'MarkDocX   ·   API v3', ui.rect(12, y, width, 26), heading)
			help := if studio.is_macro() { tr(.studio_macro_api) } else { tr(.studio_api) }
			y = append_plugin_message_lines(mut content, help, ui.rect(12, y + 32, width, 0), style, 18) + 12
			content << ui.label('', if studio.is_macro() {
				tr(.studio_macro_snippet)
			} else {
				tr(.studio_snippet)
			}, ui.rect(12, y, width, 24), heading)
			y += 32
			for i, example in studio.snippets() {
				content << semantic_settings_button('plugin-studio:copy:' + i.str(), tr(.studio_copy), ui.rect(12 + width - 65, y, 65, 26), false, true, theme)
				y = append_plugin_message_lines(mut content, example.requires, ui.rect(12, y + 5, width - 70, 0), ui.TextStyle{ ...style, bold: true }, 18) + 9
				for line in example.code.split_into_lines() {
					y = append_plugin_message_lines(mut content, line, ui.rect(12, y, width, 0), style, 17)
				}
				y += 18
			}
			content << ui.label('', tr(.studio_types), ui.rect(12, y, width - 70, 26), heading)
			content << semantic_settings_button('plugin-studio:copy:types', tr(.studio_copy), ui.rect(12 + width - 65, y, 65, 26), false, true, theme)
			y += 36
			for line in studio_declarations.to_string().split_into_lines() {
				if line == '' {
					y += 10
					continue
				}
				bold := line.contains('interface ') || line.contains('type ') || line.starts_with('declare ')
				y = append_plugin_message_lines(mut content, line, ui.rect(12, y, width, 0), if bold {
					heading
				} else {
					style
				}, 18)
			}
		}
		else {
			content << ui.label('', tr(.studio_console), ui.rect(12, y, width - 168, 28), heading)
			content << semantic_settings_button('plugin-studio:copy:console', tr(.studio_copy), ui.rect(12 + width - 162, y, 78, 28), false, studio.log_lines.len > 0, theme)
			content << semantic_settings_button('plugin-studio:clear', tr(.studio_clear), ui.rect(12 + width - 78, y, 78, 28), false, true, theme)
			y += 42
			if studio.log_lines.len == 0 {
				content << ui.label('', tr(.studio_empty), ui.rect(12, y, width, 40), style)
			}
			for line in studio.log_lines {
				y = append_plugin_message_lines(mut content, line, ui.rect(12, y, width, 0),
					if line.starts_with('!') {
						ui.TextStyle{ ...style, color: theme.danger }
					} else {
						style
					}, 18) + 10
			}
		}
	}
	return ui.scroll('studio-tools-' + studio.pane, frame, theme.muted, content)
}
