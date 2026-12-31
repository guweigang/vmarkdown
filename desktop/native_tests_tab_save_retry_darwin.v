module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_workspace_close_prompt(voidptr, bool, &char, &char) bool
	fn C.vmd_test_workspace_close_conflict(voidptr, bool, &char, &char, &char) bool
	fn C.vmd_test_finish_workspace_close(voidptr, bool, &char, voidptr)
	fn C.vmd_test_document_window_visible(voidptr) bool

	struct TabSaveRetryCase {
		first_path  string
		second_path string
		locked_path string
		last_path   string
		saved       string
		draft       string
	}

	fn check_native_tab_save_retry() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_native_tab_save_retry)
			return
		}
		mut window := unsafe { desktop }
		window.preferences.language = .chinese
		C.vmd_test_document_width(ui.native_window_handle(), 1180)
		folder := os.dir(window.current().path)
		saved := read_only_save_fixture()
		draft := saved.replace('采购报价单原文', '待保存的采购报价单')
		fixture := TabSaveRetryCase{
			first_path:  os.join_path(folder, '第一份.md')
			second_path: os.join_path(folder, '第二份另存.md')
			locked_path: os.join_path(folder, '只读报价单.md')
			last_path:   if os.getenv('VMD_TEST_RETRY_BACKGROUND') == '1' {
				os.join_path(folder, '队尾草稿.md')
			} else {
				''
			}
			saved:       saved
			draft:       draft
		}
		os.write_file(fixture.first_path, '第一份原文。\n') or { panic(err) }
		window.open_tab(fixture.first_path) or { panic(err) }
		mut first := window.current()
		first.source = '第一份草稿。\n'
		first.update_preview() or { panic(err) }
		window.new_tab()
		mut second := window.current()
		second.source = '第二份草稿。\n'
		second.update_preview() or { panic(err) }
		os.write_file(fixture.locked_path, saved) or { panic(err) }
		window.open_tab(fixture.locked_path) or { panic(err) }
		mut locked := window.current()
		locked.source = draft
		locked.update_preview() or { panic(err) }
		window.restore_active()
		if os.getenv('VMD_TEST_DRAFT_RECOVERY_PAGED') == '1' {
			window.page_action('paper:toggle') or { panic(err) }
		}
		if os.getenv('VMD_TEST_READ_ONLY_SOURCE') == '1' {
			on_action('source')
		}
		on_action('read-only')
		after_native_test(fn [fixture] () {
			mut locked := (unsafe { desktop }).current()
			if locked.mode == .source {
				// Do not start a second scroll to the end of the file first.
				ui.text_area_set_selection(locked.editor_text_id(), 7, 3)
				ui.scroll_to_offset(ui.code_editor_scroll_id(locked.editor_id()), 110)
			} else {
				position_read_only_draft(mut locked)
			}
			after_native_test(fn [fixture] () {
				wait_for_retry_view(fixture, read_only_save_view((unsafe { desktop }).current()), 8)
			})
		})
	}

	// AppKit may snap an off-screen source selection to a line boundary during
	// initial layout. Require a stable nonzero baseline before any close action.
	fn wait_for_retry_view(fixture TabSaveRetryCase, prior ReadOnlySaveView, left int) {
		after_native_test(fn [fixture, prior, left] () {
			current := read_only_save_view((unsafe { desktop }).current())
			assert current.selection == prior.selection && current.rendered == prior.rendered
			if current.scroll != prior.scroll {
				assert left > 0, 'Source scroll did not settle before close'
				wait_for_retry_view(fixture, current, left - 1)
				return
			}
			verify_tab_save_retry_failure(fixture)
		})
	}

	fn verify_tab_save_retry_failure(fixture TabSaveRetryCase) {
		mut window := unsafe { desktop }
		view := read_only_save_view(window.current())
		assert view.scroll > 0 && (view.rendered != none || !view.selection.collapsed())
		if interrupt := os.getenv_opt('VMD_TEST_DRAFT_RECOVERY_INTERRUPT') {
			interrupt_draft_recovery(fixture, view, interrupt)
			return
		}
		if fixture.last_path != '' {
			window.current().capture_view()
			os.write_file(fixture.last_path, '队尾原文。\n') or { panic(err) }
			window.open_tab(fixture.last_path) or { panic(err) }
			mut last := window.current()
			last.source = '队尾草稿。\n'
			last.update_preview() or { panic(err) }
			window.restore_active()
		}
		ids := window.documents.map(it.id)
		active := window.current().id
		conflict := '外部修改了报价单。\n'
		os.write_file(fixture.locked_path, conflict) or { panic(err) }
		after_native_test(fn [fixture, view, ids, active, conflict] () {
			window := unsafe { desktop }
			handle := ui.native_window_handle()
			names := window.documents[1..].map(it.title())
			closing := os.getenv('VMD_TEST_WORKSPACE_CLOSE')
			detail := if closing == '' {
				'以「Keep.md」为基准，关闭其他标签页（共 ${names.len} 个）。以下文档有未保存的更改。\n\n'
			} else {
				'以下文档有未保存的更改。\n\n'
			}
			initial := detail + names.join('\n')
			action := ui.tab_bar_tab_action(tabs_id, ids[0])
			if closing == '' {
				assert C.vmd_test_save_close_menu(handle, action.str, initial.str, fixture.second_path.str,
					unsafe { nil }, false, c'', false, names[2].str)
			} else {
				assert C.vmd_test_workspace_close_prompt(handle, closing == 'quit', initial.str, c'取消')
				assert C.vmd_test_document_window_visible(handle)
				assert window.documents.map(it.id) == ids && window.current().id == active
				assert window.documents[1..].all(it.dirty())
				assert (os.read_file(fixture.first_path) or { panic(err) }) == '第一份原文。\n'
				assert (os.read_file(fixture.locked_path) or { panic(err) }) == conflict
				assert !os.exists(fixture.second_path)
				if fixture.last_path == '' {
					assert read_only_save_view(window.current()) == view, 'expected ${view}, got ${read_only_save_view(window.current())}'
				}
				assert C.vmd_test_workspace_close_conflict(handle, closing == 'quit', initial.str,
					fixture.second_path.str, names[2].str)
				assert C.vmd_test_document_window_visible(handle)
			}
			assert window.documents.map(it.id) == ids && window.current().id == active
			assert window.documents[2].path == fixture.second_path
			assert_dirty_tab_state(window.documents[1], '第一份草稿。\n')
			assert_dirty_tab_state(window.documents[2], '第二份草稿。\n')
			assert !window.documents[1].dirty() && !window.documents[2].dirty()
			assert_dirty_tab_state(window.documents[3], fixture.draft)
			assert window.documents[3].dirty() && window.documents[3].read_only
			assert (os.read_file(fixture.first_path) or { panic(err) }) == '第一份草稿。\n'
			assert (os.read_file(fixture.second_path) or { panic(err) }) == '第二份草稿。\n'
			assert (os.read_file(fixture.locked_path) or { panic(err) }) == conflict
			verify_tab_save_retry_view(fixture, view, detail, ids[0])
		})
	}

	fn verify_tab_save_retry_view(fixture TabSaveRetryCase, view ReadOnlySaveView, detail string, keep string) {
		mut window := unsafe { desktop }
		if fixture.last_path != '' {
			assert !window.current().read_only
			assert_dirty_tab_state(window.current(), '队尾草稿。\n')
			assert (os.read_file(fixture.last_path) or { panic(err) }) == '队尾原文。\n'
			window.activate_tab(3)
		}
		after_native_test(fn [fixture, view, detail, keep] () {
			window := unsafe { desktop }
			assert window.current().path == fixture.locked_path
			assert read_only_save_view(window.current()) == view, 'expected ${view}, got ${read_only_save_view(window.current())}'
			os.write_file(fixture.locked_path, fixture.saved) or { panic(err) }
			// An external edit to a tab already saved must neither reappear in
			// the prompt nor be overwritten. Check the other file's mtime too.
			later_edit := '第一份已保存，随后由其他程序修改。\n'
			os.write_file(fixture.first_path, later_edit) or { panic(err) }
			os.utime(fixture.second_path, 1_700_000_000, 1_700_000_000) or { panic(err) }
			stamp := os.file_last_mod_unix(fixture.second_path)
			pending := if fixture.last_path == '' {
				'只读报价单.md'
			} else {
				'只读报价单.md\n队尾草稿.md'
			}
			closing := os.getenv('VMD_TEST_WORKSPACE_CLOSE')
			if closing != '' {
				detail_retry := if fixture.last_path == '' {
					'「只读报价单.md」有未保存的更改。'
				} else {
					detail + pending
				}
				C.vmd_test_finish_workspace_close(ui.native_window_handle(), closing == 'quit',
					detail_retry.str, voidptr(verify_workspace_close_retry_disk))
				// Closing the last window schedules AppKit termination for the next loop.
				after_native_test(fn () {
					panic('The window close or quit did not terminate the application')
				})
				return
			}
			action := ui.tab_bar_tab_action(tabs_id, keep)
			assert C.vmd_test_save_close_menu(ui.native_window_handle(), action.str, (detail + pending).str,
				unsafe { nil }, unsafe { nil }, false, c'', false, c'')
			assert window.documents.len == 1 && window.current().id == keep && !window.current().read_only
			assert (os.read_file(fixture.first_path) or { panic(err) }) == later_edit
			assert (os.read_file(fixture.second_path) or { panic(err) }) == '第二份草稿。\n'
			assert os.file_last_mod_unix(fixture.second_path) == stamp
			assert (os.read_file(fixture.locked_path) or { panic(err) }) == fixture.draft
			if fixture.last_path != '' {
				assert (os.read_file(fixture.last_path) or { panic(err) }) == '队尾草稿。\n'
			}
			println('PASS: Save and Close retry prompts only for remaining drafts, keeps the conflicting read-only selection and scroll, and does not rewrite saved tabs.')
			exit(0)
		})
	}

	fn verify_workspace_close_retry_disk() {
		window := unsafe { desktop }
		assert window.documents.all(!it.dirty())
		folder := os.dir(window.documents[0].path)
		first := os.join_path(folder, '第一份.md')
		second := os.join_path(folder, '第二份另存.md')
		locked := os.join_path(folder, '只读报价单.md')
		last := os.join_path(folder, '队尾草稿.md')
		assert (os.read_file(first) or { panic(err) }) == '第一份已保存，随后由其他程序修改。\n'
		assert (os.read_file(second) or { panic(err) }) == '第二份草稿。\n'
		assert os.file_last_mod_unix(second) == 1_700_000_000
		assert (os.read_file(locked) or { panic(err) }) ==
			read_only_save_fixture().replace('采购报价单原文', '待保存的采购报价单')
		if os.getenv('VMD_TEST_RETRY_BACKGROUND') == '1' {
			assert (os.read_file(last) or { panic(err) }) == '队尾草稿。\n'
		}
		os.write_file(os.join_path(folder, 'exit-verified'), 'saved\n') or { panic(err) }
		println('PASS: Native close/quit stayed open on conflict, preserved the read-only draft and view, and exited after saving only the remaining drafts.')
	}
}
