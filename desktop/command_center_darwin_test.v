module main

import ui

fn test_command_shortcuts_and_aliases() {
	mut window := DesktopWindow{}
	window.new_tab()
	menus := window.document_menus()
	mut ids := []string{}
	mut rows := []QuickCommand{}
	for menu in menus { collect_commands(menu.title, menu.items, mut rows, mut ids) }
	assert 'commands' !in ids
	assert rows.any(it.search.contains('段落') && it.search.contains('paragraph'))
	assert rows.any(it.search.contains('Excel') && it.search.contains('导入'))
	for i, key in [ui.KeyCode.s, .p, .t] {
		assert document_menu_key(menus, ui.KeyEvent{ cmd: true, alt: true, code: key })? == [
			'style:show',
			'paper:paragraph',
			'grid:edit',
		][i]
	}
	assert document_menu_key(menus, ui.KeyEvent{ cmd: true, shift: true, code: .p })? == 'commands'
	for width in [550.0, 639.0, 640.0, 690.0, 740.0, 1200.0] {
		header := window.tab_header(width, desktop_theme())
		assert header.frame.height == header_height
		assert !header.children.any(it.id == tabs_id)
		groups := header.children.filter(it.id.starts_with('toolbar-glass-'))
		assert groups.all(it.key != '' && it.frame.y + it.frame.height/2 == 26 && it.frame.height == toolbar_control_size)
		title := header.children.filter(it.id == 'document-title')[0].frame
		assert title.width > 80
		assert title.y + title.height / 2 == 26
		assert groups[0].frame.x + groups[0].frame.width / 2 == 114
		for i, group in groups {
			assert group.frame.x >= 0 && group.frame.x + group.frame.width <= width
			for next in groups[i+1..] {
				assert group.frame.x+group.frame.width < next.frame.x || next.frame.x+next.frame.width < group.frame.x
			}
			if i > 0 { assert title.x + title.width < group.frame.x }
		}
		assert header.children.any(it.children.any(it.id == 'chrome:view'))
		assert header.children.any(it.children.any(it.id == 'chrome:table')) == (width >= 740)
		assert !header.children.any(it.children.any(it.id == 'plugin:workbench'))
	}
	window.new_tab()
	assert window.tab_header(550,desktop_theme()).frame.height == header_height + tab_row_height
	window.close_tab(1)
	assert window.tab_header(550,desktop_theme()).frame.height == header_height
	window.close_tab(0)
	assert window.tab_header(550,desktop_theme()).children.any(it.children.any(it.id == 'chrome:open'))
}

fn test_view_and_toolbar_use_the_same_inspector_commands() {
	mut window:=DesktopWindow{}
	window.new_tab()
	mut app:=window.current()
	app.sidebar_visible=true
	for tab in [SidebarTab.properties,.styles,.review,.agent,.versions] {
		app.sidebar_tab=tab
		menu:=window.document_menus()[1].items
		popup:=window.toolbar_menu('chrome:view')
		for entry in window.inspector_items() {
			if entry.separator {continue}
			for items in [menu,popup] {
				matches:=items.filter(it.id==entry.id)
				assert matches.len==1
				assert matches[0].title==entry.title && matches[0].checked==entry.checked
			}
		}
		assert window.inspector_items().filter(it.checked).len==1
	}
	app.read_only=true
	assert window.formatting_items().all(it.separator || !it.enabled)
}

fn test_delivery_paths_follow_language_and_document_type() {
	mut window := DesktopWindow{}
	window.new_tab()
	mut app := window.current()
	for language in [DesktopLanguage.chinese, .english] {
		window.preferences.language = language
		for path in ['采购评估.md', '采购评估.mdocx'] {
			app.path = path
			share := window.toolbar_menu('chrome:share').filter(!it.separator)
			file := window.document_menus()[0].items
			for command in share {
				mut same := file.filter(it.id == command.id)
				for submenu in file {
					same << submenu.items.filter(it.id == command.id)
				}
				assert same.len == 1, command.id
				assert same[0].title == command.title && same[0].enabled == command.enabled
			}
			assert share.any(it.id == 'native-share') == native_path(path)
			assert share.any(it.id == 'markdown-export') == native_path(path)
			assert share[0].title == if language == .chinese { '创建分享链接…' } else { 'Create Share Link…' }
			app.review.tracking = true
			assert window.toolbar_menu('chrome:share').all(it.id !in ['native-save', 'native-share', 'markdown-export'] || !it.enabled)
			app.review.tracking = false
		}
	}
	app.read_only = true
	assert !window.toolbar_menu('chrome:more').any(it.items.any(it.id == 'chrome:table'))
}
