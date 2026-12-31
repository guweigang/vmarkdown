module main

$if desktop_ui_test ? {
	import json2
	import math
	import os
	import ui

	fn C.vmd_test_save_recovered_workspace(voidptr, &char, &char) bool

	fn interrupt_draft_recovery(fixture TabSaveRetryCase, view ReadOnlySaveView, moment string) {
		folder := os.dir(fixture.locked_path)
		os.write_file(os.join_path(folder, 'view.json'), json2.encode(view)) or { panic(err) }
		if moment == 'idle' {
			wait_for_recovery_checkpoint(view, 30)
			return
		}
		window := unsafe { desktop }
		assert window.recovery.path != ''
		names := window.documents[1..].map(it.title())
		detail := '以「Keep.md」为基准，关闭其他标签页（共 3 个）。以下文档有未保存的更改。\n\n' +
			names.join('\n')
		action := ui.tab_bar_tab_action(tabs_id, window.documents[0].id)
		C.vmd_test_save_close_menu(ui.native_window_handle(), action.str, detail.str,
			fixture.second_path.str, unsafe { nil }, false, c'', false, c'')
		panic('The application did not stop during the batch')
	}

	fn wait_for_recovery_checkpoint(view ReadOnlySaveView, tries int) {
		window := unsafe { desktop }
		assert tries > 0 && window.recovery.path != ''
		if tab := window.recovery.last.tabs[3] {
			saved_view := if tab.mode == .source {
				math.abs(tab.editor_y - view.scroll) <= 2 && tab.selection == view.selection
			} else {
				math.abs(tab.preview_y - view.scroll) <= 2 && ?ui.TextViewRange(tab.passage) == view.rendered
			}
			if saved_view && os.is_file(window.recovery.path) {
				C.vmd_test_interrupt_recovery(false)
				panic('The application did not stop after checkpointing the drafts')
			}
		}
		after_native_test(fn [view, tries] () { wait_for_recovery_checkpoint(view, tries - 1) })
	}

	fn check_restored_draft_session() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_restored_draft_session)
			return
		}
		mut window := unsafe { desktop }
		window.preferences.language = .chinese
		window.install_menus()
		assert window.documents.len == 4 && window.active == 3
		assert os.file_name(window.documents[0].path) == 'Keep.md'
		folder := os.dir(window.documents[0].path)
		view := json2.decode[ReadOnlySaveView](os.read_file(os.join_path(folder, 'view.json')) or { panic(err) }) or { panic(err) }
		locked := window.current()
		assert locked.read_only && locked.dirty() && locked.status == .draft_recovered
		assert locked.paged == (os.getenv('VMD_TEST_DRAFT_RECOVERY_PAGED') == '1')
		draft := read_only_save_fixture().replace('采购报价单原文', '待保存的采购报价单')
		assert_dirty_tab_state(locked, draft)
		actual := read_only_save_view(locked)
		assert actual.scroll_id == view.scroll_id && math.abs(actual.scroll - view.scroll) <= 2, 'expected ${view}, got ${actual}'
		assert actual.rendered == view.rendered && actual.selection == view.selection
		moment := os.getenv('VMD_TEST_DRAFT_RECOVERY_EXPECT')
		conflict := os.getenv('VMD_TEST_DRAFT_RECOVERY_CONFLICT') == '1'
		locked_path := os.join_path(folder, '只读报价单.md')
		if conflict {
			assert locked.path == '' && locked.title().contains('只读报价单.md')
			assert (os.read_file(locked_path) or { panic(err) }) == '外部进程改写后的磁盘原文。\n'
		} else {
			assert locked.path == locked_path
			assert (os.read_file(locked_path) or { panic(err) }) == read_only_save_fixture()
		}
		first := window.documents[1]
		assert first.dirty() == (moment == 'idle')
		first_expected := if moment == 'idle' {
			'第一份草稿。\n'
		} else {
			'第一份已保存后的外部更新。\n'
		}
		assert_dirty_tab_state(first, first_expected)
		second := window.documents[2]
		assert second.dirty() == (moment != 'rename')
		assert_dirty_tab_state(second, '第二份草稿。\n')
		second_path := os.join_path(folder, '第二份另存.md')
		if moment == 'rename' {
			assert second.path == second_path
			assert (os.read_file(second_path) or { panic(err) }) == second.source
		} else {
			assert second.path == '' && !os.exists(second_path)
		}
		pending := window.dirty_close_targets([0, 1, 2, 3])
		assert pending == match moment {
			'idle' { [1, 2, 3] }
			'batch', 'publish' { [2, 3] }
			else { [3] }
		}
		println('PASS: Reopening restores only unsaved drafts and their read-only view. Saved disk content stays authoritative.')
		detail := if pending.len == 1 {
			tr(.save_close_single_details).replace('{name}', window.tab_close_name(pending[0]))
		} else {
			tr(.discard_window_details).replace('{names}', pending.map(window.tab_close_name(it)).join('\n'))
		}
		handle := ui.native_window_handle()
		if conflict {
			C.vmd_test_workspace_close_prompt(handle, true, detail.str, tr(.discard_and_close).str)
		} else if second.path == '' {
			C.vmd_test_save_recovered_workspace(handle, detail.str, second_path.str)
		} else {
			C.vmd_test_save_recovered_workspace(handle, detail.str, unsafe { nil })
		}
		panic('Quitting after recovering the drafts did not finish')
	}
}
