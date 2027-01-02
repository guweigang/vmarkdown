module main

import ui

// The menu bar and the title-bar View menu must agree even with two tabs.
fn (window &DesktopWindow) inspector_items() []ui.MenuItem {
	app := window.current()
	zh := window.preferences.chinese()
	has := app.id != ''
	shown := has && app.sidebar_visible
	return [
		ui.MenuItem{ id: 'inspector:show', title: if zh { '格式' } else { 'Format' }, shortcut: inspector_shortcut, checked: shown && app.sidebar_tab == .properties && !app.inspect_document, enabled: has },
		ui.MenuItem{ id: 'inspector:document', title: if zh { '文稿' } else { 'Document' }, checked: shown && app.sidebar_tab == .properties && app.inspect_document && app.inspect_paper_page!=2, enabled: has },
		ui.MenuItem{ id: 'inspector:data', title: if zh {'文稿数据'}else{'Document Data'}, checked: shown && app.sidebar_tab==.properties && app.inspect_document && app.inspect_paper_page==2, enabled:has },
		ui.MenuItem{ id: 'style:show', title: pane_title(zh), shortcut: styles_shortcut, checked: shown && app.sidebar_tab == .styles, enabled: has },
		ui.MenuItem{ separator: true },
		ui.MenuItem{ id: 'review:show', title: tr(.review_title), checked: shown && app.sidebar_tab == .review, enabled: has },
		ui.MenuItem{ id: 'agent:show', title: if zh { 'AI 助手' } else { 'AI Assistant' }, checked: shown && app.sidebar_tab == .agent, enabled: has },
		ui.MenuItem{
			id:      'chrome:versions'
			title:   if zh {
				'版本历史'
			} else {
				'Version History'
			}
			checked: shown && app.sidebar_tab == .versions
			enabled: has
		},
	]
}

fn (window &DesktopWindow) view_items(base []ui.MenuItem) []ui.MenuItem {
	app := window.current()
	zh := window.preferences.chinese()
	has := app.id != ''
	sep := ui.MenuItem{ separator: true }
	mut items := [
		ui.MenuItem{ id: 'commands', title: command_title(zh), shortcut: command_shortcut },
		sep,
	]
	items << base.filter(it.id in ['edit', 'read-only', 'source'])
	items << ui.MenuItem{ id: 'paper:toggle', checked: app.paged && app.mode != .source, title: tr(.paged_preview), shortcut: 'cmd+4', enabled: has }
	items << window.paper_view_menu()
	items << window.professional_menu().filter(it.id == 'paper:ruler')
	items << sep
	items << ui.MenuItem{ id: 'toggle-directory', title: if zh { '文件树' } else { 'Files' }, checked: window.directory_width(ui.bounds().width) > 0 }
	items << ui.MenuItem{
		id:      'chrome:pages'
		title:   if zh {
			'页面缩略图'
		} else {
			'Page Thumbnails'
		}
		checked: app.navigation == .pages && app.navigation_width(ui.bounds().width) > 0
		enabled: has
	}
	items << ui.MenuItem{ id: 'show-outline', title: tr(.outline), checked: app.navigation == .outline && app.navigation_width(ui.bounds().width) > 0, enabled: has }
	items << ui.MenuItem{ id: 'chrome:only', title: if zh { '仅文稿' } else { 'Document Only' }, checked: has && !app.sidebar_visible && window.left_width(ui.bounds().width) == 0, enabled: has }
	items << sep
	items << window.inspector_items()
	items << base.filter(it.id == 'toggle-sidebar')
	items << sep
	items << base.filter(it.id in ['workspace-search', 'show-file-in-tree', 'back', 'tab-next',
		'tab-previous'])
	return items
}

fn (window &DesktopWindow) formatting_items() []ui.MenuItem {
	app := window.current()
	zh := window.preferences.chinese()
	edit := app.id != '' && app.mode == .edit && !app.read_only && !app.review.tracking
	mut items := window.professional_menu().filter(it.id !in ['style:show', 'paper:ruler'])
	for i, item in items { items[i] = ui.MenuItem{ ...item, enabled: item.enabled && edit } }
	items << ui.MenuItem{ id: 'paper:break', title: tr(.insert_page_break), shortcut: 'cmd+return', enabled: edit }
	items << ui.MenuItem{ separator: true }
	items << ui.MenuItem{ id: 'object:edit', title: tr(.local_objects), shortcut: 'cmd+alt+e', enabled: edit }
	items << ui.MenuItem{
		id:       'grid:edit'
		title:    if zh {
			'表格属性与数据…'
		} else {
			'Table & Data…'
		}
		shortcut: grid_shortcut
		enabled:  edit
	}
	items << ui.MenuItem{ id: 'grid:diagnostics', title: tr(.formula_diagnostics), enabled: app.active_grid_failure() != none && !app.read_only }
	return items
}
