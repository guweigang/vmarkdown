module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_save_close_menu(voidptr, &char, &char, &char, &char, bool, &char, bool, &char) bool
	fn C.vmd_test_save_responses_active() bool
	fn C.vmd_test_save_destination() &char
	fn C.vmd_test_cancel_actual_save_panel(voidptr, &char, &char, &char) bool

	fn check_native_tab_save_close() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_native_tab_save_close)
			return
		}
		mut window := unsafe { desktop }
		window.preferences.language = .chinese
		folder := os.dir(window.current().path)
		locked := os.getenv('VMD_TEST_READ_ONLY_BATCH_CLOSE') == '1'
		named := os.join_path(folder, '已命名.md')
		os.write_file(named, '磁盘上的原文。\n') or { panic(err) }
		window.open_tab(named) or { panic(err) }
		mut report := window.current()
		report.source = '已命名文档的草稿。\n'
		report.update_preview() or { panic(err) }
		report.read_only = locked
		for draft in ['第一份未命名草稿。', '第二份未命名草稿。'] {
			window.new_tab()
			mut app := window.current()
			app.source = draft
			app.update_preview() or { panic(err) }
		}
		window.restore_active()
		if locked {
			C.vmd_test_document_width(ui.native_window_handle(), 1180)
			mut active := window.current()
			active.source = read_only_save_fixture().replace('原文', '草稿') + '\n末段原文。\n'
			active.update_preview() or { panic(err) }
			on_action('read-only')
			after_native_test(fn () {
				mut active := (unsafe { desktop }).current()
				position_read_only_draft(mut active)
				ui.scroll_to_horizontal_offset(ui.tab_bar_scroll_id(tabs_id), 0)
				after_native_test(fn () { verify_save_close_stage(0) })
			})
			return
		}
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			app.set_source_caret(app.source.len)
			app.prepare_visual_editor()
			app.refresh_visual_at_scroll()
			app.restore_visual_selection()
			after_native_test(fn () {
				app := (unsafe { desktop }).current()
				editor := native_text_view(app.visual_id()) or { panic('missing draft editor') }
				assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c' ')
				after_native_test(fn () {
					app := (unsafe { desktop }).current()
					assert app.visual.pending_lines > 0
					ui.scroll_to_horizontal_offset(ui.tab_bar_scroll_id(tabs_id), 0)
					after_native_test(fn () { verify_save_close_stage(0) })
				})
			})
		})
	}

	fn verify_save_close_stage(stage int) {
		window := unsafe { desktop }
		app := window.current()
		ids := window.documents.map(it.id)
		sources := window.documents.map(it.source)
		pending := app.visual.pending_lines
		live := if app.read_only { app.source } else { ui.text(app.visual_id()) }
		view := if app.read_only { ?ReadOnlySaveView(read_only_save_view(app)) } else { none }
		if before := view {
			assert before.scroll > 0 && before.rendered != none
		}
		named := window.documents[1].path
		folder := os.dir(named)
		saved := '磁盘上的原文。\n'
		external := '外部编辑，不能覆盖。\n'
		if stage == 1 {
			os.write_file(named, external) or { panic(err) }
		}
		gone := if stage == 2 { os.join_path(folder, '保存目录消失') } else { '' }
		if gone != '' { os.mkdir_all(gone) or { panic(err) } }
		first := os.join_path(if gone != '' { gone } else { folder }, '第一份-${stage}.md')
		second := os.join_path(folder, '第二份-${stage}.md')
		first_title := window.documents[2].title()
		second_title := window.documents[3].title()
		dirty_names := if stage >= 3 { [first_title, second_title] } else { ['已命名.md', first_title, second_title] }
		note := '以「Keep.md」为基准，关闭其他标签页（共 3 个）。以下文档有未保存的更改。\n\n' + dirty_names.join('\n')
		failed_name := if stage == 1 { '已命名.md' } else if stage in [2, 3] { first_title } else { '' }
		action := ui.tab_bar_tab_action(tabs_id, ids[0])
		actual_panel := os.getenv('VMD_TEST_NATIVE_SAVE_PANEL') == '1'
		if before := view {
			if stage == 0 {
				assert C.vmd_test_tab_close_menu(ui.native_window_handle(), action.str, c'关闭其他标签页',
					note.str, c'取消')
				anchor := 2
				anchor_action := ui.tab_bar_tab_action(tabs_id, ids[anchor])
				for scope in [TabCloseScope.left, .right] {
					targets := window.tab_close_targets(anchor, scope)
					detail := window.tab_close_details(anchor, scope, targets.len, window.dirty_close_targets(targets))
					assert C.vmd_test_tab_close_menu(ui.native_window_handle(), anchor_action.str,
						tr(scope.label()).str, detail.str, tr(.cancel).str)
					assert window.current().id == ids.last() && window.documents.map(it.id) == ids
					assert read_only_save_view(window.current()) == before
					assert_dirty_tab_state(window.current(), live)
				}
			}
		}
		if actual_panel {
			assert C.vmd_test_cancel_actual_save_panel(ui.native_window_handle(), action.str, note.str,
				first.str), 'The second native Save As panel did not open'
		} else {
			assert C.vmd_test_save_close_menu(ui.native_window_handle(), action.str, note.str, first.str, second.str,
				stage == 0, gone.str, stage == 3, failed_name.str), 'Batch Save and Close failed at stage ${stage}'
		}
		after_native_test(fn [stage, actual_panel, ids, sources, pending, live, named, saved, external, first, second, view] () {
			window := unsafe { desktop }
			disk := os.read_file(named) or { panic(err) }
			if stage < 4 {
				assert window.documents.map(it.id) == ids && window.current().id == ids.last()
				assert window.documents.map(it.source) == sources
				assert window.documents[2].path == '' && window.documents[3].path == ''
				assert window.current().visual.pending_lines == pending
				if before := view {
					assert read_only_save_view(window.current()) == before
					assert_dirty_tab_state(window.current(), live)
					assert window.documents.map(it.read_only) == [false, true, false, true]
					assert_dirty_tab_state(window.documents[1], sources[1])
				} else {
					assert ui.text(window.current().visual_id()) == live
				}
				assert !os.exists(second)
				if stage == 3 {
					assert os.read_file(first) or { panic(err) } == '另一程序刚创建的文件。\n'
				} else {
					assert !os.exists(first)
				}
				assert disk == [saved, external, sources[1], sources[1]][stage]
				assert window.documents[1].dirty() == (stage < 2)
				if stage == 1 { os.write_file(named, saved) or { panic(err) } }
			} else {
				assert window.documents.len == 1 && window.current().id == ids[0]
				assert !window.current().read_only
				assert disk == sources[1]
				assert os.read_file(first) or { panic(err) } == sources[2]
				assert os.read_file(second) or { panic(err) } == live
			}
			if actual_panel {
				println('PASS: Cancelling the native Save As panel keeps every tab and draft and writes no files.')
				exit(0)
			}
			println('PASS: Save and Close stage ${stage}: required tabs, live draft, and exact disk contents.')
			if stage == 4 { exit(0) }
			verify_save_close_stage(stage + 1)
		})
	}
}
