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
				ui.MenuItem{ id: 'show-outline', checked: if desktop_uses_appkit {app.navigation==.outline && app.navigation_width(ui.bounds().width)>0}else{pane_visible && app.sidebar_tab == .outline}, title: tr(.show_outline), enabled: has_document },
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
		menus[1] = ui.Menu{title:tr(.view), items:window.view_items(menus[1].items)}
		// Keep the common file commands together, regardless of document type.
		zh := prefs.chinese()
		divider := ui.MenuItem{ separator: true }
		mut file := menus[0].items.clone()
		file.insert(1, ui.MenuItem{id:'style:templates',title:if window.preferences.chinese(){'从模板新建…'}else{'New from Template…'},enabled:true})
		file.insert(5, divider)
		if native_path(app.path) {file.insert(7,app.delivery_item('markdown-export', zh))}
		file.insert(7, app.delivery_item('native-save', zh))
		file << divider
		mut imports := [
			ui.MenuItem{id:'import-word',title:if prefs.chinese(){'导入 Word 文档…'}else{'Import Word Document…'},enabled:true},
			ui.MenuItem{id:'grid:import',title:if window.preferences.chinese(){'导入电子表格…'}else{'Import Spreadsheet…'},enabled:true}
		]
		imports << window.web_import_menu_items()
		file << ui.MenuItem{title:if zh {'导入'}else{'Import'},items:imports}
		file << app.delivery_item('paper:docx', zh)
        file << ui.MenuItem{title: if zh {'设为默认打开应用'}else{'Set as Default Editor'},items:[
            ui.MenuItem{id:'default-md', title:'Markdown (.md)…',enabled:true},
            ui.MenuItem{id:'default-mdx', title:'MDX (.mdx)…',enabled:true},
        ]}
		mut review_items := app.link_items(zh)
		review_items << divider
		if has_document && native_path(app.path) {
			review_items << [
				app.delivery_item('native-share', zh),
			ui.MenuItem{ id: 'native-compare', title: if prefs.chinese() { '比较回传稿…' } else { 'Compare Returned MarkDocX Document…' }, enabled: !app.read_only && !app.review.tracking },
			ui.MenuItem{ id:'native-history',title:if prefs.chinese(){'比较与恢复版本…'}else{'Version Manager…'},enabled:!app.review.tracking },
				ui.MenuItem{id:'native-backup',title:if zh {'备份审阅项目…'}else{'Back Up Review Project…'},enabled:!app.review.tracking},
				divider,
			]
		}
		review_items << ui.MenuItem{id:'compare-word',title:if prefs.chinese(){'比较并合并 Word 回传稿…'}else{'Compare and Merge Returned Word Document…'},enabled:has_document && !app.read_only}
		file << ui.MenuItem{title:if zh {'分享与审阅'}else{'Share and Review'},items:review_items}
		file << ui.MenuItem{title:if zh {'AI 工具'}else{'AI Tools'},items:[
			ui.MenuItem{ id: 'agent:show', title: if prefs.chinese() { 'AI 助手' } else { 'AI Assistant' }, enabled: has_document },
			ui.MenuItem{ id: 'ai-inline', title: if prefs.chinese() { 'AI 原位编辑…' } else { 'AI Inline Edit…' }, shortcut: 'cmd+k', enabled: has_document && app.mode == .edit && !app.read_only && !app.review.tracking },
			ui.MenuItem{ id: 'ai-polish', title: if prefs.chinese() { 'AI 全文润色…' } else { 'AI Polish Document…' }, enabled: has_document && app.mode == .edit && !app.read_only && !app.review.tracking },
			divider,
			ui.MenuItem{ id: 'ai-check', title: if prefs.chinese() { 'AI 智能审校…' } else { 'AI Check Quotes and Terms…' }, enabled: has_document && app.mode == .edit && !app.read_only && !app.review.tracking },
			ui.MenuItem{ id: 'proof-center', title: if prefs.chinese() { 'AI 专业审校中心…' } else { 'AI Proofreading Center…' }, enabled: has_document && app.mode == .edit && !app.read_only && !app.review.tracking },
			ui.MenuItem{ id: 'workbench', title: if prefs.chinese() { '智能文档工作台…' } else { 'Intelligent Document Workbench…' }, enabled: has_document },
			divider,
			ui.MenuItem{ id: 'agent:settings', title: if prefs.chinese() { '模型配置中心…' } else { 'Model Settings…' }, enabled: true }
		]}
		file << divider
		file << app.delivery_item('paper:show', zh)
		file.insert(8, ui.MenuItem{id:'inspector:form:open',title:if zh {'用当前文稿生成…'}else{'Generate from Current Document…'},enabled:has_document && app.editing_surface() && !app.review.tracking})
		file.insert(9, ui.MenuItem{id:'inspector:design:library',title:if zh {'个人模板库…'}else{'Personal Templates…'},enabled:true})
		menus[0] = ui.Menu{title:tr(.file),items:file}
		for i, menu in menus {
			if menu.title == tr(.review_title) { menus[i].items.insert(menu.items.len-1,review_display_menu(window.current())) }
		}
		help_index := menus.len - 1
		help := menus[help_index]
		mut items := help.items.clone()
		items << ui.MenuItem{ id: 'download-cli', title: tr(.download_cli) }
		menus[help_index] = ui.Menu{ ...help, items: items }
		menus.insert(2, ui.Menu{title:if zh {'格式'}else{'Format'}, items:window.formatting_items()})
		menus.insert(3, window.structure_menu())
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
