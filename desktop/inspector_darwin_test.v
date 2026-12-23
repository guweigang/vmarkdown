module main

import ui

fn test_property_context_and_responsive_toolbar() ! {
	mut window := DesktopWindow{}
	window.new_tab()
	mut app := window.current()
	app.source = '正文内容\n\n| 数量 | 金额 |\n| --- | --- |\n| 3 | 2400 |'
	app.update_preview()!
	app.visual.active = 0
	assert app.properties(true).detail == 'paper:paragraph'
	assert app.properties(false).title == 'Paragraph'
	theme := desktop_theme()
	for width in [550.0, 819.0, 820.0, 1100.0] {
		rail := window.tab_config(width, theme).frame
		for mode in [DesktopMode.preview, .source, .edit] {
			app.mode = mode
			assert window.tab_config(width, theme).frame == rail
			assert window.tab_header(width, theme).children.all(it.id != 'context-tools')
		}
	}
	app.visual.selection = VisualSelection{ anchor: 0, end: '正文'.len }
	assert app.properties(true).tools.any(it.id == 'format:bold')
	app.visual.selection = VisualSelection{}
	assert app.focus_table_position(app.source.index('2400')?)
	assert app.properties(true).detail == 'grid:edit'
	assert app.cell_properties(true)[0][1] == 'B2'
	app.review.tracking = true
	assert app.properties(true).detail == 'review:show'
	assert app.properties(true).tools.len == 0
	app.review.tracking = false
	app.mode = .source
	assert app.properties(false).detail == 'edit'
	assert document_menu_key(window.document_menus(), ui.KeyEvent{ cmd: true, alt: true, code: .i })? == 'inspector:show'
}
