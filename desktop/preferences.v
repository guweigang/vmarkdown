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
	prefs := window.preferences
	has_document := window.documents.len > 0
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
				ui.MenuItem{ id: 'edit', title: tr(.edit), shortcut: primary + '1', enabled: has_document },
				ui.MenuItem{ id: 'preview', title: tr(.read_mode), shortcut: primary + '2', enabled: has_document },
				ui.MenuItem{ id: 'source', title: tr(.source), shortcut: primary + '3', enabled: has_document },
				ui.MenuItem{ separator: true },
				ui.MenuItem{ id: 'workspace-search', title: tr(.workspace_search), shortcut: primary + 'shift+f' },
				ui.MenuItem{ id: 'toggle-directory', title: tr(.toggle_files) },
				ui.MenuItem{
					id:      'show-file-in-tree'
					title:   tr(.show_file_in_tree)
					enabled: window.can_show_file_in_tree(window.current())
				},
				ui.MenuItem{ id: 'toggle-sidebar', title: tr(.toggle_sidebar), enabled: has_document },
				ui.MenuItem{ id: 'show-outline', title: tr(.show_outline), enabled: has_document },
				ui.MenuItem{ id: 'back', title: tr(.back_to_reference), shortcut: primary + '[', enabled: has_document },
				ui.MenuItem{ separator: true },
				ui.MenuItem{ id: 'tab-next', title: tr(.next_tab), shortcut: 'ctrl+tab', enabled: has_multiple_tabs },
				ui.MenuItem{ id: 'tab-previous', title: tr(.previous_tab), shortcut: 'ctrl+shift+tab', enabled: has_multiple_tabs },
			]
		},
		ui.Menu{
			title: tr(.review_title)
			items: [
				ui.MenuItem{ id: 'review:show', title: tr(.review_show) },
				ui.MenuItem{ id: 'review:track', title: tr(.review_tracking), checked: window.current().review.tracking },
				ui.MenuItem{ id: 'review:comment', title: tr(.review_comment), shortcut: primary + 'alt+m' },
				ui.MenuItem{ id: 'review:suggest', title: tr(.review_suggest), shortcut: primary + 'alt+r' },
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
		menus[0].items.insert(2, window.web_import_menu_items())
		help_index := menus.len - 1
		help := menus[help_index]
		mut items := help.items.clone()
		items << ui.MenuItem{ id: 'download-cli', title: tr(.download_cli) }
		menus[help_index] = ui.Menu{ ...help, items: items }
		menus.insert(menus.len - 1, ui.Menu{ title: tr(.plugins), items: window.plugin_menu_items() })
	}
	return menus
}

fn (window &DesktopWindow) install_menus() {
	ui.set_menu_bar(window.document_menus())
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
