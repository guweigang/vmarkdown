module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_tab_close_menu(voidptr, &char, &char, &char, &char) bool

	fn check_native_tab_close() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_tab_close)
			return
		}
		mut window := unsafe { desktop }
		folder := os.dir(window.current().path)
		window.preferences.language = .chinese
		for index in 1 .. 18 {
			// Two open documents share a basename but have different contents.
			dir := os.join_path(folder, 'Project${index}')
			os.mkdir_all(dir) or { panic(err) }
			filename := if index in [2, 6] { '报价单.md' } else { '文档${index}.md' }
			path := os.join_path(dir, filename)
			text := if index == 8 { '核对${index}号资料。\n\n'.repeat(105) } else { '项目 ${index} 的已保存正文。\n' }
			os.write_file(path, text) or { panic(err) }
			window.open_tab(path) or { panic(err) }
			if index in [2, 6, 9, 13] {
				mut doc := window.current()
				doc.source += '\n仅在编辑器内的草稿 ${index}。\n'
				doc.update_preview() or { panic(err) }
			}
		}
		C.vmd_test_document_width(handle, 550)
		window.activate_tab(8)
		mut active := window.current()
		active.switch_mode(.edit)
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			start := app.source.index('。') or { panic('missing punctuation') }
			app.set_source_caret(start + '。'.len + '核对8号资料。\n\n'.len * 45)
			app.prepare_visual_editor()
			app.refresh_visual_at_scroll()
			app.restore_visual_selection()
			app.reveal_visual_caret()
			after_native_test(fn () {
				app := (unsafe { desktop }).current()
				editor := native_text_view(app.visual_id()) or { panic('missing live editor') }
				assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c' ')
				after_native_test(fn () {
					app := (unsafe { desktop }).current()
					assert app.visual.pending_lines > 0, 'fixture must have a live edit outside the Markdown model'
					test_tab_close_scope(-2)
				})
			})
		})
	}

	fn test_tab_close_scope(stage int) {
		window := unsafe { desktop }
		anchor := if stage < 0 { 8 } else { [8, 10, 5, 10, 10, 10][stage] }
		config := window.tab_config(ui.bounds().width, desktop_theme())
		layout := ui.tab_bar_layout(config) or { panic(err) }
		tab := layout.tabs[anchor]
		ui.scroll_to_horizontal_offset(ui.tab_bar_scroll_id(tabs_id), tab.x)
		after_native_test(fn [stage, anchor] () { verify_tab_close_scope(stage, anchor) })
	}

	fn verify_tab_close_scope(stage int, anchor int) {
		window := unsafe { desktop }
		app := window.current()
		before_id := app.id
		before_sources := window.documents.map(it.source)
		before_ids := window.documents.map(it.id)
		before_names := window.documents.map(it.path)
		before_disk := window.documents.map(it.original.text)
		before_pending := app.visual.pending_lines
		editor_id := app.visual_id()
		live := ui.text(editor_id)
		caret := desktop_text_selection(editor_id, live)
		tab_scroll := ui.tab_bar_scroll_id(tabs_id)
		body_scroll := ui.text_view_scroll_id(preview_id)
		x := ui.scroll_horizontal_offset(tab_scroll)
		y := ui.scroll_offset(body_scroll)
		assert x > 0 && y > 0
		mut label := tr(.close_tab)
		mut action := ui.tab_bar_tab_action(tabs_id, window.documents[anchor].id)
		mut note := '「文档8.md」有未保存的更改。'
		if stage == -1 {
			action = ''
			names := [before_names[2], before_names[6], '文档8.md', '文档9.md', '文档13.md']
			note = '以下文档有未保存的更改。\n\n' + names.join('\n')
		} else if stage >= 0 {
			label = ['关闭其他标签页', '关闭左侧标签页', '关闭右侧标签页', '关闭右侧标签页', '关闭右侧标签页', '关闭左侧标签页'][stage]
			scoped := [[2, 6, 9, 13], [2, 6, 8, 9], [6, 8, 9, 13], [13], [13], [2, 6, 8, 9]][stage]
			count := [17, 10, 12, 7, 7, 10][stage]
			names := scoped.map(if it in [2, 6] { before_names[it] } else { os.file_name(before_names[it]) })
			note = '以「${window.documents[anchor].title()}」为基准，${label}（共 ${count} 个）。以下文档有未保存的更改。\n\n' + names.join('\n')
		}
		confirm := stage >= 4
		matched := C.vmd_test_tab_close_menu(ui.native_window_handle(), action.str, label.str, note.str,
			if confirm { c'丢弃并关闭' } else { c'取消' })
		after_native_test(fn [stage, matched, confirm, before_id, before_ids, before_sources, before_names, before_disk, before_pending, live, caret, editor_id, x, y, tab_scroll, body_scroll] () {
			window := unsafe { desktop }
			app := window.current()
			if stage < 5 {
				kept := if confirm { 11 } else { before_ids.len }
				assert window.documents.map(it.id) == before_ids[..kept] && app.id == before_id
				assert window.documents.map(it.source) == before_sources[..kept], 'Batch close changed Markdown that should be kept'
				assert app.visual.pending_lines == before_pending && ui.text(editor_id) == live
				assert ui.focused_text_area_id() == editor_id
				assert desktop_text_selection(editor_id, live) == caret
				assert ui.scroll_offset(body_scroll) == y
				if !confirm { assert ui.scroll_horizontal_offset(tab_scroll) == x }
			} else {
				assert window.documents.map(it.id) == before_ids[10..] && app.id == before_ids[10]
				for i in 0 .. window.documents.len { assert window.documents[i].source == before_sources[10 + i] }
			}
			for i, name in before_names {
				disk := os.read_file(name) or { panic(err) }
				assert disk == before_disk[i], 'Closing tabs changed the saved file ${name}'
			}
			assert matched, 'Unexpected prompt for stage ${stage}'
			println('PASS: Native tab context menu stage ${stage}, accurate prompt and ${if confirm { "exact close" } else { "cancel preserves draft, focus and both scroll positions" }}.')
			if stage == 5 {
				verify_confirm_close_other_tabs()
				return
			}
			test_tab_close_scope(stage + 1)
		})
	}

	fn verify_confirm_close_other_tabs() {
		mut window := unsafe { desktop }
		kept := window.current().id
		source := window.current().source
		folder := os.dir(os.dir(window.current().path))
		dirty_path := os.join_path(folder, 'Project2', '报价单.md')
		window.open_tab(dirty_path) or { panic(err) }
		mut dirty := window.current()
		saved := dirty.original.text
		dirty.source += '\n第二次未保存的报价。\n'
		dirty.update_preview() or { panic(err) }
		window.open_tab(os.join_path(folder, 'Project11', '文档11.md')) or { panic(err) }
		window.restore_active()
		after_native_test(fn [kept, source, dirty_path, saved] () {
			ui.scroll_to_horizontal_offset(ui.tab_bar_scroll_id(tabs_id), 0)
			after_native_test(fn [kept, source, dirty_path, saved] () {
				note := '以「文档10.md」为基准，关闭其他标签页（共 2 个）。以下文档有未保存的更改。\n\n报价单.md'
				action := ui.tab_bar_tab_action(tabs_id, kept)
				assert C.vmd_test_tab_close_menu(ui.native_window_handle(), action.str, c'关闭其他标签页', note.str, c'丢弃并关闭')
				after_native_test(fn [kept, source, dirty_path, saved] () {
					window := unsafe { desktop }
					assert window.documents.len == 1 && window.current().id == kept
					assert window.current().source == source
					assert os.read_file(dirty_path) or { panic(err) } == saved
					println('PASS: Confirming Close Other Tabs keeps the clicked tab and discards only the listed draft.')
					exit(0)
				})
			})
		})
	}
}
