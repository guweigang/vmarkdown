module main

$if desktop_ui_test ? {
	import ui
	import os

	fn C.vmd_test_footer_bounds(voidptr) bool

	fn inspector_press(id string) {
		assert C.vmd_test_press_search_result(ui.native_window_handle(), id.str), id
		ui.refresh()
	}

	fn inspector_snapshot(name string) {
		ui.refresh()
		assert C.vmd_test_footer_bounds(ui.native_window_handle()), name
		if folder := os.getenv_opt('VMD_INSPECTOR_SHOTS') {
			assert C.vmd_test_snapshot(ui.native_window_handle(), os.join_path(folder, name + '.png').str)
		}
		println('PASS inspector ' + name)
	}

	fn check_object_inspector() {
		C.vmd_test_document_size(ui.native_window_handle(), 1170, 760)
		after_native_test(check_grid_inspector)
	}

	fn check_grid_inspector() {
		mut window := unsafe { desktop }
		mut app := window.current()
		before := app.source
		window.navigate(.outline)
		assert app.navigation == .outline && app.sidebar_visible
		assert app.focus_table_position(before.index('85.00') or { panic('quote') })
		ui.refresh()
		assert app.properties(true).detail == 'grid:edit'
		inspector_press('inspector:panel:shade:2')
		assert app.source != before
		assert app.cell_properties(true)[0][1] == 'C2'
		inspector_snapshot('table')
		inspector_press('inspector:tab:grid:1')
		inspector_snapshot('cell')
		inspector_press('inspector:tab:grid:2')
		inspector_press('inspector:panel:height:2')
		inspector_snapshot('rows')
		app.undo_visual_edit(false) or { panic(err) }
		app.undo_visual_edit(false) or { panic(err) }
		assert app.source == before
		place_native_test_caret(mut app, before.index('建议') or { panic('body') })
		assert app.properties(true).detail == 'paper:paragraph'
		inspector_snapshot('paragraph')
		assert !app.inspect_spacing
		inspector_press('inspector:spacing')
		assert app.inspect_spacing && app.source == before
		inspector_snapshot('spacing')
		inspector_press('inspector:link:style:show')
		inspector_press('style:capture')
		assert app.source.contains(book_prefix)
		inspector_snapshot('styles')
		inspector_press('inspector:back')
		assert app.sidebar_tab == .properties
		inspector_press('inspector:document')
		inspector_press('inspector:panel:margin:1')
		assert app.paged && app.sheets.options.margins[0] == '12.7'
		inspector_snapshot('document')
		window.navigate(.pages)
		assert app.navigation == .pages
		inspector_press('inspector:tab:paper:1')
		inspector_snapshot('sections')
		inspector_press('inspector:show')
		window.activate_tab(0)
		after_native_test(check_picture_inspector)
	}

	fn check_picture_inspector() {
		mut window := unsafe { desktop }
		mut app := window.current()
		before := app.source
		assert !app.inspect_document && app.inspect_grid_page == 0
		assert !app.inspect_spacing
		for panel in [SidebarTab.review, .agent, .versions] {
			app.select_sidebar_tab(panel)
			ui.refresh()
			box := app.content_frame(ui.bounds())
			picture := app.reader_display_layout(box).items.filter(it.kind == .image)[0]
			inspector_press('inspector:select:' + image_control_id(picture))
			assert app.sidebar_visible && app.sidebar_tab == panel && app.source == before
			inspector_snapshot('pinned-' + panel.str())
		}
		inspector_press('inspector:show')
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		item := layout.items.filter(it.kind == .image)[0]
		inspector_press('inspector:select:' + image_control_id(item))
		assert app.properties(true).detail == 'image-edit'
		inspector_press('inspector:panel:smaller')
		assert app.source != before
		inspector_snapshot('image')
		inspector_press('inspector:tab:image:2')
		inspector_press('inspector:panel:wrap:1')
		assert (app.visual.inspected_image or { panic('missing') }).wrap == 'left'
		inspector_snapshot('wrap')
		C.vmd_test_document_size(ui.native_window_handle(), 550, 660)
		after_native_test(check_compact_inspector)
	}

	fn check_compact_inspector() {
		mut window := unsafe { desktop }
		app := window.current()
		if !app.sidebar_visible { inspector_press('inspector:show') }
		assert app.sidebar_visible && app.sidebar_tab == .properties
		inspector_snapshot('compact')
		println('PASS: native object inspector')
		exit(0)
	}
}
