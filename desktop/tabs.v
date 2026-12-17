module main

import math
import os
import ui
import vmarkdown

const tabs_id = 'documents'
const workspace_more_x = 51.0
const search_button_inset = 50.0
const new_tab_inset = search_button_inset + toolbar_control_size + 6
const tab_bar_leading = 104.0

enum TabCloseScope {
	tab
	others
	left
	right
}

@[heap]
struct DesktopWindow {
mut:
	local_plugins         []InstalledDesktopPlugin
	plugin_studio         DesktopPluginStudio
	plugin_language       PluginLanguageState
	script_busy           bool
	web_verification_url  string
	documents             []&Desktop
	active                int = -1
	tab_clock             u64
	next_id               int
	untitled              int
	preferences           DesktopPreferences
	about_open            bool
	settings_open         bool
	settings_model        string
	settings_error        string
	empty                 &Desktop = &Desktop{}
	remote_images         RemoteImages
	mermaid_renderer      MermaidRenderer
	highlight_loaded      bool
	highlight_context     voidptr
	code_highlights       map[string][]CodeColorSpan
	code_highlight_budget CacheBudget
	directory             DirectoryPane
	review_store          ReviewStore = JsonReviewStore{}
	review_author         string
	review_author_open    bool
	review_author_focus   string
	recent_files          []string
	pending_selection     ?DesktopTextSelection
	table_pointer         ?TableMenuPointer
	search                WorkspaceSearchPane
	edit_chrome_pending   bool
	edit_chrome           EditChromeChanges
}

fn (mut window DesktopWindow) new_tab() {
	if window.documents.len >= desktop_tab_limit {
		window.current().set_status(.document_tab_limit, '')
		return
	}
	window.untitled++
	window.documents << &Desktop{
		id:              'file-${window.next_id}'
		untitled_number: window.untitled
		mode:            .edit
	}
	window.next_id++
	window.active = window.documents.len - 1
	window.trim_background_documents()
}

fn (window &DesktopWindow) current() &Desktop {
	if window.active >= 0 {
		return window.documents[window.active]
	}
	return window.empty
}

fn (mut window DesktopWindow) open_tab(path string) ! {
	absolute := os.real_path(path)
	for i, document in window.documents {
		if document.path == absolute {
			window.active = i
			window.remember_recent_file(absolute)
			return
		}
	}
	if window.documents.len >= desktop_tab_limit {
		return error(tr(.document_tab_limit))
	}
	original := read_desktop_document(absolute)!
	if window.open_text_bytes() + original.text.len > desktop_open_text_bytes {
		return error(tr(.document_buffer_limit))
	}
	mut document := &Desktop{ id: 'file-${window.next_id}' }
	document.load_document(absolute, original)!
	window.load_review_entries(mut document) or {
		document.set_status(.review_load_failed, err.msg())
	}
	window.next_id++
	window.documents << document
	window.active = window.documents.len - 1
	window.remember_recent_file(absolute)
	window.trim_background_documents()
}

fn (mut window DesktopWindow) close_tab(index int) {
	window.documents.delete(index)
	if window.active > index || window.active == window.documents.len {
		window.active--
	}
}

fn (window &DesktopWindow) tab_config(width f64, theme ui.ComponentTheme) ui.TabBarConfig {
	mut items := []ui.TabBarItem{cap: window.documents.len}
	for document in window.documents {
		name := document.title()
		icon := $if windows { 'doc' } $else { '' }
		dirty := document.dirty()
		state := if dirty { tr(.unsaved_tab) } else { '' }
		caption := if dirty { '${name} — ${state}' } else { name }
		path := if document.path == '' { name } else { document.path }
		items << ui.TabBarItem{
			id:                  document.id
			label:               name
			icon:                icon
			badge:               state
			badge_tone:          .warning
			tooltip:             if dirty { '${path}\n${state}' } else { path }
			accessibility_label: caption
			closable:            true
		}
	}
	variant := $if windows { ui.TabVariant.tab } $else { ui.TabVariant.pill }
	height := ui.tab_bar_height(variant, .medium)
	y := $if windows { header_height - height } $else { (header_height - height) / 2 }
	return ui.TabBarConfig{
		id:            tabs_id
		frame:         ui.rect(tab_bar_leading, y,
			math.max(0, width - new_tab_inset - tab_bar_leading - 10), height)
		items:         items
		state:         ui.TabBarState{ selected: window.current().id }
		theme:         ui.ComponentTheme{ ...theme, primary: theme.background, primary_foreground: theme.foreground }
		variant:       variant
		min_tab_width: 115
		max_tab_width: 205
		fill:          $if windows { false } $else { true }
		animate:       false
	}
}

fn (window &DesktopWindow) tab_header(width f64, theme ui.ComponentTheme) ui.Element {
	config := window.tab_config(width, theme)
	center := config.frame.y + config.frame.height / 2
	control_height := math.min(toolbar_control_size, 2 * math.min(center, header_height - center))
	control_y := center - control_height / 2
	shown := window.directory_width(width) > 0
	files_label := tr(if shown {
		.hide_files
	} else if window.directory.root == '' {
		.open_directory
	} else {
		.show_files
	})
	mut controls := [
		toolbar_glass('workspace', 12, 78, header_height),
		toolbar_glass('new-tab', width - new_tab_inset, toolbar_control_size, header_height),
		toolbar_glass('workspace-search', width - search_button_inset, toolbar_control_size,
			header_height),
		toolbar_icon_at('toggle-directory', files_label, 'sidebar.left',
			ui.rect(13, control_y, toolbar_control_size, control_height), toolbar_symbol_size, shown, theme),
		toolbar_icon_at('workspace-more', tr(.workspace_more), 'ellipsis',
			ui.rect(workspace_more_x, control_y, toolbar_control_size, control_height), toolbar_symbol_size, false, theme),
		toolbar_icon_at('new-tab', tr(.new_tab), 'plus',
			ui.rect(width - new_tab_inset, control_y, toolbar_control_size, control_height), toolbar_symbol_size, false, theme),
		toolbar_icon_at('workspace-search-open', tr(.workspace_search), 'magnifyingglass',
			ui.rect(width - search_button_inset, control_y, toolbar_control_size, control_height),
			toolbar_symbol_size, window.search.visible, theme),
	]
	if bar := ui.tab_bar(config) {
		$if windows {
			controls << window.windows_tab_menus(bar)
		} $else {
			tab_rail := ui.rect(config.frame.x - 3, (header_height - 40) / 2, config.frame.width + 6, 40)
			controls << control_glass('tab-rail', tab_rail, theme)
			controls << tint_glass_tab_selection(bar, theme.foreground)
		}
	}
	surface := $if windows { theme.muted } $else { theme.background }
	return ui.view('document-header', ui.rect(0, 0, width, header_height),
		ui.BoxStyle{ bg: surface, border_bottom: 1, border_color: theme.border }, controls)
}

// Keep the selected pill readable while showing the glass beneath it.
fn tint_glass_tab_selection(bar ui.Element, tint u32) ui.Element {
	mut slots := bar.children.clone()
	for i, slot in slots {
		if slot.key != 'strip' {
			continue
		}
		mut tabs := slot.children.clone()
		for j, tab in tabs {
			if tab.key.starts_with('indicator:') {
				tabs[j] = ui.Element{ ...tab, box: ui.BoxStyle{ ...tab.box, bg: tint, opacity: 0.12 } }
				break
			}
		}
		slots[i] = ui.Element{ ...slot, children: tabs }
		break
	}
	return ui.Element{ ...bar, children: slots }
}

fn (mut window DesktopWindow) save_untitled(mut app Desktop) ! {
	paths := ui.save_file_dialog(
		title:    tr(.save_markdown)
		filename: app.title() + '.md'
		filters:  [ui.FileDialogFilter{ name: 'Markdown', extensions: ['md', 'markdown'] }]
	)
	if paths.len == 0 {
		return
	}
	path := os.real_path(paths[0])
	for document in window.documents {
		if document.path == path {
			return error(tr(.already_open))
		}
	}
	if os.exists(path) {
		original := vmarkdown.read_markdown_file(path)!
		vmarkdown.save_markdown_file_if_unchanged(path, original, app.source)!
	} else {
		mut file := os.open_file(path, 'wx')!
		defer { file.close() }
		file.write_string(app.source)!
	}
	app.original = vmarkdown.read_markdown_file(path)!
	app.path = path
	window.remember_recent_file(path)
	app.set_status(.saved, '')
	window.directory.refresh_parent(path)
	window.restore_active()
}

fn (mut window DesktopWindow) restore_active() {
	window.trim_background_documents()
	mut app := window.current()
	if app.mode != .source {
		app.resume_document_preview() or {
			app.mode = .source
			app.set_status(.preview_failed, err.msg())
		}
	}
	previous_root := window.directory.root
	window.directory.follow_file(window.directory.file_location(app))
	if previous_root != window.directory.root && window.directory.shown {
		window.make_room_for_directory(mut app, ui.bounds().width)
	}
	window.install_menus()
	$if macos {
		app.update_window_document()
	}
	app.source_highlight = none
	if app.mode == .edit && app.visual.selection.range() == none && app.search_highlight == none {
		app.prepare_visual_editor()
	}
	ui.refresh()
	schedule_idle_memory_release()
	if previous_root != window.directory.root && window.directory.shown {
		ui.scroll_to_offset(ui.tree_view_scroll_id(directory_tree_id), 0)
	}
	if app.id.len == 0 {
		set_desktop_window_title(app_name)
		return
	}
	set_desktop_window_title(app.title() + ' — ' + app_name)
	app.restore_sidebar_scroll()
	if app.mode == .source {
		app.restore_editor()
	} else {
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
		if app.mode == .edit {
			app.restore_visual_selection()
		}
	}
	config := window.tab_config(ui.bounds().width, desktop_theme())
	if offset := ui.tab_bar_reveal_offset(config, app.id) {
		ui.scroll_to_horizontal_offset(ui.tab_bar_scroll_id(tabs_id), offset)
	}
	window.reveal_directory_selection()
}

fn (mut window DesktopWindow) handle_tab_action(action string) bool {
	config := window.tab_config(ui.bounds().width, desktop_theme())
	step := ui.tab_bar_update(config, action) or { return false }
	for i, document in window.documents {
		if document.id == step.closed {
			window.confirm_close(i)
			return true
		}
		if step.selected && document.id == step.state.selected {
			window.activate_tab(i)
			return true
		}
	}
	return true
}

fn (mut window DesktopWindow) activate_tab(index int) {
	mut previous := window.current()
	previous.capture_view()
	window.active = index
	window.restore_active()
}

fn (mut window DesktopWindow) cycle_tab(direction int) {
	count := window.documents.len
	if count > 1 {
		window.activate_tab((window.active + count + direction) % count)
	}
}

fn (window &DesktopWindow) unsaved_document_titles() []string {
	return window.documents.filter(it.dirty()).map(it.title())
}

fn confirm_workspace_close() bool {
	mut window := unsafe { desktop }
	$if macos {
		if window.plugin_studio.open {
			window.capture_plugin_draft()
		}
		if window.plugin_studio.text != window.plugin_studio.saved_text
			&& !confirm_discard(tr(.plugin_studio_discard), '') {
			return false
		}
	}
	if !window.plugin_studio.open {
		mut app := window.current()
		app.capture_view()
	}
	names := window.unsaved_document_titles()
	if names.len == 0 {
		return true
	}
	detail := if names.len == 1 {
		tr(.discard_details).replace('{name}', names[0])
	} else {
		tr(.discard_window_details).replace('{names}', names.join('\n'))
	}
	return confirm_discard(tr(.discard_question), detail)
}

fn (mut window DesktopWindow) confirm_close(index int) {
	window.confirm_close_tabs(index, .tab)
}

fn (window &DesktopWindow) tab_close_targets(anchor int, scope TabCloseScope) []int {
	indices := []int{len: window.documents.len, init: index}
	return match scope {
		.tab { [anchor] }
		.others { indices.filter(it != anchor) }
		.left { indices[..anchor] }
		.right { indices[anchor + 1..] }
	}
}

fn (mut window DesktopWindow) confirm_close_tabs(index int, scope TabCloseScope) {
	targets := window.tab_close_targets(index, scope)
	if targets.len == 0 {
		return
	}
	mut previous := window.current()
	previous.capture_view()
	names := targets.map(window.documents[it]).filter(it.dirty()).map(it.title())
	if names.len > 0 {
		detail := if names.len == 1 {
			tr(.discard_details).replace('{name}', names[0])
		} else {
			tr(.discard_window_details).replace('{names}', names.join('\n'))
		}
		if !confirm_discard(tr(.discard_question), detail) {
			return
		}
	}
	window.close_tabs(targets, index)
	window.restore_active()
}

fn (mut window DesktopWindow) close_tabs(targets []int, anchor int) {
	if anchor !in targets && window.active in targets {
		window.active = anchor
	}
	for i in targets.reverse() {
		window.close_tab(i)
	}
}
