module main

import ui

enum DesktopLanguage {
	system
	english
	chinese
}

struct DesktopPreferences {
mut:
	appearance           ui.ComponentThemeMode = .system
	language             DesktopLanguage
	system_language      DesktopLanguage = .english
	review_author        string
	following_appearance bool
}

fn (prefs &DesktopPreferences) dark() bool {
	system := if prefs.appearance == .system {
		ui.system_appearance()
	} else {
		ui.SystemAppearance.unknown
	}
	return ui.component_theme_mode_is_dark(prefs.appearance, system)
}

fn (prefs &DesktopPreferences) chinese() bool {
	return prefs.language == .chinese || (prefs.language == .system && prefs.system_language == .chinese)
}

fn (mut prefs DesktopPreferences) follow_appearance() {
	$if !windows {
		if prefs.appearance != .system || prefs.following_appearance {
			return
		}
		prefs.following_appearance = true
		// vlang/ui repaints after each timer callback.
		ui.after(2.0, fn () {
			mut window := unsafe { desktop }
			window.preferences.following_appearance = false
			window.preferences.follow_appearance()
		})
	}
}

fn (window &DesktopWindow) document_menus() []ui.Menu {
	$if macos {
		if studio_is_key() { return window.plugin_editor_menus() }
	}
	prefs := window.preferences
	has_document := window.documents.len > 0
	app := window.current()
	pane_visible := has_document && app.sidebar_visible
	has_multiple_tabs := window.documents.len > 1
	primary := if desktop_uses_appkit { 'cmd+' } else { 'ctrl+' }
	mut menus := [
		ui.Menu{
			title: tr(.file)
			items: [
				ui.MenuItem{ id: 'new-tab', title: tr(.new_tab), shortcut: primary + 't' },
				ui.MenuItem{ id: 'open', title: tr(.open), shortcut: primary + 'o' },
				window.recent_files_menu(),
				ui.MenuItem{ id: 'open-directory', title: tr(.open_directory), shortcut: primary + 'shift+o' },
				ui.MenuItem{ id: 'save', title: tr(.save), shortcut: primary + 's', enabled: has_document },
				ui.MenuItem{ id: 'close', title: tr(.close_tab), shortcut: primary + 'w', enabled: has_document },
			]
		},
		ui.Menu{
			title: tr(.view)
			items: [
				ui.MenuItem{ id: 'edit', checked: has_document && app.mode == .edit, title: tr(.edit), shortcut: primary + '1', enabled: has_document },
				ui.MenuItem{ id: 'read-only', checked: has_document && app.read_only, title: tr(.read_only_mode), shortcut: primary + '2', enabled: has_document },
				ui.MenuItem{ id: 'source', checked: has_document && app.mode == .source, title: tr(.source), shortcut: primary + '3', enabled: has_document },
				ui.MenuItem{ separator: true },
				ui.MenuItem{ id: 'workspace-search', title: tr(.workspace_search), shortcut: primary + 'shift+f' },
				ui.MenuItem{ id: 'toggle-directory', title: tr(.toggle_files) },
				ui.MenuItem{
					id:      'show-file-in-tree'
					title:   tr(.show_file_in_tree)
					enabled: window.can_show_file_in_tree(window.current())
				},
				ui.MenuItem{ id: 'toggle-sidebar', checked: pane_visible, title: tr(.toggle_sidebar), enabled: has_document },
				ui.MenuItem{ id: 'show-outline', checked: pane_visible && app.sidebar_tab == .outline, title: tr(.show_outline), enabled: has_document },
				ui.MenuItem{ id: 'back', title: tr(.back_to_reference), shortcut: primary + '[', enabled: has_document },
				ui.MenuItem{ separator: true },
				ui.MenuItem{ id: 'tab-next', title: tr(.next_tab), shortcut: 'ctrl+tab', enabled: has_multiple_tabs },
				ui.MenuItem{ id: 'tab-previous', title: tr(.previous_tab), shortcut: 'ctrl+shift+tab', enabled: has_multiple_tabs },
			]
		},
		ui.Menu{
			title: tr(.review_title)
			items: [
				ui.MenuItem{ id: 'review:show', enabled: has_document, checked: pane_visible && app.sidebar_tab == .review, title: tr(.review_show) },
				ui.MenuItem{ id: 'review:track', enabled: app.path != '', title: tr(.review_tracking), checked: window.current().review.tracking },
				ui.MenuItem{ id: 'review:comment', enabled: app.path != '', title: tr(.review_comment), shortcut: primary + 'alt+m' },
				ui.MenuItem{ id: 'review:suggest', enabled: app.path != '', title: tr(.review_suggest), shortcut: primary + 'alt+r' },
				ui.MenuItem{ id: 'review:author', title: tr(.review_author), enabled: $if linux { false } $else { true } },
				ui.MenuItem{ separator: true },
				ui.MenuItem{ id: 'review:reload', title: tr(.review_reload), enabled: window.current().path != '' },
			]
		},
		ui.Menu{
			title: tr(.appearance)
			items: [
				ui.MenuItem{ id: 'appearance:system', title: tr(.system), checked: prefs.appearance == .system },
				ui.MenuItem{ id: 'appearance:light', title: tr(.light), checked: prefs.appearance == .light },
				ui.MenuItem{ id: 'appearance:dark', title: tr(.dark), checked: prefs.appearance == .dark },
			]
		},
		ui.Menu{
			title: tr(.language)
			items: [
				ui.MenuItem{ id: 'language:system', title: tr(.system), checked: prefs.language == .system },
				ui.MenuItem{ id: 'language:english', title: 'English', checked: prefs.language == .english },
				ui.MenuItem{ id: 'language:chinese', title: '简体中文', checked: prefs.language == .chinese },
			]
		},
		ui.Menu{
			title: tr(.help)
			items: [
				ui.MenuItem{ id: 'about', title: tr(.about) },
				ui.MenuItem{ id: 'settings', title: tr(.settings), shortcut: primary + ',' },
			]
		},
	]
	$if macos {
		menus[1].items.insert(3, ui.MenuItem{ id: 'object:edit', title: tr(.local_objects), shortcut: 'cmd+alt+e', enabled: has_document && !window.current().review.tracking })
		menus[1].items.insert(4, ui.MenuItem{ id: 'paper:break', title: tr(.insert_page_break), shortcut: 'cmd+return', enabled: has_document })
		menus[1].items.insert(5, ui.MenuItem{ id: 'paper:toggle', checked: window.current().paged && window.current().mode != .source, title: tr(.paged_preview), shortcut: 'cmd+4', enabled: has_document })
		menus[1].items.insert(6,window.paper_view_menu())
		menus[1].items.insert(9,window.professional_menu())
		menus[1].items.insert(9,ui.MenuItem{id:'grid:edit',title:if window.preferences.chinese(){'表格属性与数据…'}else{'Table & Data…'},shortcut:grid_shortcut,enabled:has_document && window.current().mode==.edit && !window.current().review.tracking})
		menus[1].items.insert(10, ui.MenuItem{ id: 'grid:diagnostics', title: tr(.formula_diagnostics), enabled: app.active_grid_failure() != none })
		menus[1].items.insert(9, ui.MenuItem{ id: 'inspector:show', title: property_title(), shortcut: inspector_shortcut, checked: pane_visible && app.sidebar_tab == .properties, enabled: has_document })
		menus[1].items.insert(0,ui.MenuItem{id:'commands',title:command_title(prefs.chinese()),shortcut:command_shortcut})
		menus[0].items.insert(menus[0].items.len, ui.MenuItem{ separator: true })
		menus[0].items.insert(menus[0].items.len, ui.MenuItem{ id: 'paper:docx', title: if prefs.chinese() { '导出 Word 文档…' } else { 'Export Word Document…' }, enabled: has_document })
		menus[0].items.insert(menus[0].items.len, ui.MenuItem{ id: 'paper:show', title: tr(.page_layout), shortcut: 'cmd+p', enabled: has_document })
		menus[0].items.insert(2, window.web_import_menu_items())
		menus[0].items.insert(1,ui.MenuItem{id:'grid:import',title:if window.preferences.chinese(){'导入电子表格…'}else{'Import Spreadsheet…'},enabled:true})
		menus[0].items.insert(1,ui.MenuItem{id:'style:templates',title:if window.preferences.chinese(){'从模板新建…'}else{'New from Template…'},enabled:true})
		for i, menu in menus {
			if menu.title == tr(.review_title) { menus[i].items.insert(menu.items.len-1,review_display_menu(window.current())) }
		}
		help_index := menus.len - 1
		help := menus[help_index]
		mut items := help.items.clone()
		items << ui.MenuItem{ id: 'download-cli', title: tr(.download_cli) }
		menus[help_index] = ui.Menu{ ...help, items: items }
		menus.insert(2, window.structure_menu())
		menus.insert(menus.len - 1, ui.Menu{ title: tr(.plugins), items: window.plugin_menu_items() })
	}
	return menus
}

fn (window &DesktopWindow) install_menus() {
	mut menus := window.document_menus()
	$if macos {
		// Keep View at its final index while AppKit installs the menu bar.
		menus.insert(1, ui.Menu{ title: tr(.edit) })
	}
	ui.set_menu_bar(menus)
	$if macos {
		install_native_edit_menu()
		localize_app_menu()
	} $else $if windows {
		C.vmd_windows_style_menu(ui.native_window_handle(), window.preferences.dark())
	}
}

fn (mut window DesktopWindow) handle_preferences(action string) bool {
	match action {
		'appearance:system' { window.preferences.appearance = .system }
		'appearance:light' { window.preferences.appearance = .light }
		'appearance:dark' { window.preferences.appearance = .dark }
		'language:system' { window.preferences.language = .system }
		'language:english' { window.preferences.language = .english }
		'language:chinese' { window.preferences.language = .chinese }
		else { return false }
	}
	mut app := window.current()
	app.capture_view()
	save_desktop_preferences(window.preferences)
	$if macos {
		apply_window_appearance(window.preferences.appearance)
	} $else $if windows {
		apply_windows_appearance(window.preferences.dark())
	}
	window.preferences.follow_appearance()
	if window.about_open || window.settings_open {
		window.install_menus()
		ui.refresh()
		return true
	}
	window.restore_active()
	return true
}
