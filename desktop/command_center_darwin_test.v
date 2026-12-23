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
	for width in [550.0, 740.0, 1200.0] {
		header := window.tab_header(width, desktop_theme())
		materials := header.children.filter(it.id.starts_with('toolbar-glass-'))
		assert materials.map(it.id) == ['toolbar-glass-workspace', 'toolbar-glass-document-tools',
			'toolbar-glass-tab-tools', 'toolbar-glass-commands', 'toolbar-glass-tab-rail']
		assert materials.all(it.key != '')
		tab_rail := materials.last().frame
		mut previous_right := tab_rail.x + tab_rail.width
		for i, actions in [['inspector:show', 'style:show'], ['new-tab', 'workspace-search-open'], ['commands']] {
			group := materials[i + 1].frame
			assert previous_right < group.x
			previous_right = group.x
			for action in actions {
				button := header.children.filter(it.children.any(it.id == action))[0].frame
				assert button.x >= previous_right && button.x + button.width <= group.x + group.width
				assert button.y == group.y && button.height == group.height
				previous_right = button.x + button.width
			}
		}
		assert !header.children.any(it.children.any(it.id == 'plugin:workbench'))
	}
	window.close_tab(0)
	empty_header := window.tab_header(550, desktop_theme())
	assert empty_header.children.filter(it.id.starts_with('toolbar-glass-') && it.id != 'toolbar-glass-tab-rail').map(it.id) ==
		['toolbar-glass-workspace', 'toolbar-glass-tab-tools', 'toolbar-glass-commands']
}
