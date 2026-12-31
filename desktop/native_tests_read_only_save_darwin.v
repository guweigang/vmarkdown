module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_tab_close_shortcut(voidptr, &char, &char) bool
	fn C.vmd_test_save_untitled_shortcut(voidptr, &char) bool
	fn C.vmd_test_save_close_shortcut_failure(voidptr, &char, &char) bool

	struct ReadOnlySaveView {
		scroll_id string
		scroll    f64
		rendered  ?ui.TextViewRange
		selection ui.TextSelection
	}

	fn read_only_save_view(app &Desktop) ReadOnlySaveView {
		assert app.read_only
		id := if app.mode == .source {
			ui.code_editor_scroll_id(app.editor_id())
		} else {
			ui.text_view_scroll_id(preview_id)
		}
		return ReadOnlySaveView{
			scroll_id: id
			scroll:    ui.scroll_offset(id)
			rendered:  app.rendered_selection()
			selection: if app.mode == .source {
				desktop_text_selection(app.editor_text_id(), app.source)
			} else {
				ui.TextSelection{}
			}
		}
	}

	fn read_only_save_fixture() string {
		return '采购报价单原文。\n\n' + '中文说明与 `SUM(B2:B3)`。\n\n'.repeat(65) +
			'末段原文。\n'
	}

	fn position_read_only_draft(mut app Desktop) {
		first := app.source.index('末段原文') or { panic('Missing fixture marker') }
		if app.mode == .source {
			app.set_source_selection(first, first + '末段'.len)
			app.apply_editor_selection()
			app.reveal_editor_caret()
		} else {
			offset := app.preview.doc.text.index('末段原文') or { panic('Missing rendered marker') }
			app.visual.selection = VisualSelection{ anchor: offset, end: offset + '末段'.len }
			ui.refresh()
			app.jump(ui.TextViewRange{ start: offset, end: offset + '末段'.len })
		}
	}

	fn check_read_only_save_close() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_read_only_save_close)
			return
		}
		mut window := unsafe { desktop }
		window.preferences.language = .chinese
		folder := os.dir(window.current().path)
		path := os.join_path(folder, '采购报价单.md')
		saved := read_only_save_fixture()
		draft := saved.replace('采购报价单原文', '采购报价单已有草稿')
		os.write_file(path, saved) or { panic(err) }
		window.open_tab(path) or { panic(err) }
		mut app := window.current()
		app.source = draft
		app.update_preview() or { panic(err) }
		window.restore_active()
		if os.getenv('VMD_TEST_READ_ONLY_SOURCE') == '1' { on_action('source') }
		on_action('read-only')
		after_native_test(fn [saved, draft, path] () {
			mut app := (unsafe { desktop }).current()
			position_read_only_draft(mut app)
			after_native_test(fn [saved, draft, path] () {
				verify_read_only_save_shortcuts(saved, draft, path)
			})
		})
	}

	fn verify_read_only_save_shortcuts(saved string, draft string, path string) {
		mut window := unsafe { desktop }
		app := window.current()
		assert app.mode == (if os.getenv('VMD_TEST_READ_ONLY_SOURCE') == '1' {
			DesktopMode.source
		} else {
			DesktopMode.edit
		})
		id := app.id
		handle := ui.native_window_handle()
		view := read_only_save_view(app)
		assert view.scroll > 0
		assert view.rendered != none || !view.selection.collapsed()
		detail := tr(.save_close_single_details).replace('{name}', app.title())
		assert C.vmd_test_tab_close_shortcut(handle, detail.str, tr(.cancel).str)
		assert window.current().id == id && window.documents.len == 2
		assert read_only_save_view(app) == view
		assert_dirty_tab_state(app, draft)
		conflict := '文件被另一程序修改。\n'
		os.write_file(path, conflict) or { panic(err) }
		C.vmd_test_press_command(handle, c's', 1)
		assert app.status == .save_failed, app.status_text()
		assert read_only_save_view(app) == view, 'Save conflict moved the view from ${view} to ${read_only_save_view(app)}'
		assert C.vmd_test_save_close_shortcut_failure(handle, detail.str, app.title().str)
		assert window.current().id == id && window.documents.len == 2
		assert read_only_save_view(app) == view, 'Save and Close conflict moved the view from ${view} to ${read_only_save_view(app)}'
		assert_dirty_tab_state(app, draft)
		assert (os.read_file(path) or { panic(err) }) == conflict
		os.write_file(path, saved) or { panic(err) }
		window.activate_tab(0)
		assert !window.current().read_only
		window.activate_tab(1)
		after_native_test(fn [id, path, draft, view] () {
			window := unsafe { desktop }
			app := window.current()
			assert app.id == id && read_only_save_view(app) == view, 'Restoring ${id}: expected ${view}, got ${read_only_save_view(app)}'
			C.vmd_test_press_command(ui.native_window_handle(), c's', 1)
			assert app.status == .saved && !app.dirty()
			assert read_only_save_view(app) == view
			assert_dirty_tab_state(app, draft)
			assert (os.read_file(path) or { panic(err) }) == draft
			C.vmd_test_press_command(ui.native_window_handle(), c'w', 13)
			assert window.documents.len == 1 && !window.current().read_only
			check_read_only_untitled_save(draft, os.dir(path))
		})
	}

	fn check_read_only_untitled_save(draft string, folder string) {
		mut window := unsafe { desktop }
		window.new_tab()
		mut app := window.current()
		app.source = draft
		app.update_preview() or { panic(err) }
		window.restore_active()
		if os.getenv('VMD_TEST_READ_ONLY_SOURCE') == '1' { on_action('source') }
		on_action('read-only')
		after_native_test(fn [draft, folder] () {
			mut app := (unsafe { desktop }).current()
			position_read_only_draft(mut app)
			// Finish the native selection change before scrolling away from it.
			// Otherwise the deferred caret reveal can run inside the Save As test.
			if app.mode == .source {
				ui.text_area_set_selection(app.editor_text_id(), 0, 2)
			}
			after_native_test(fn [draft, folder] () {
				window := unsafe { desktop }
				mut app := window.current()
				if app.mode == .source {
					ui.scroll_to_offset(ui.code_editor_scroll_id(app.editor_id()), 80)
				}
				view := read_only_save_view(app)
				assert view.scroll > 0
				if app.mode == .source {
					assert view.scroll == 80 && view.selection.anchor == 0 && view.selection.caret == 2
				}
				path := os.join_path(folder, '另存只读草稿.md')
				assert C.vmd_test_save_untitled_shortcut(ui.native_window_handle(), unsafe { nil })
				assert app.path == ''
				assert read_only_save_view(app) == view, 'Canceling Save As moved the view from ${view} to ${read_only_save_view(app)}'
				assert_dirty_tab_state(app, draft)
				assert C.vmd_test_save_untitled_shortcut(ui.native_window_handle(), path.str)
				after_native_test(fn [draft, path, view] () {
					app := (unsafe { desktop }).current()
					assert app.path == path && app.status == .saved && !app.dirty()
					assert read_only_save_view(app) == view, 'Save As moved the view from ${view} to ${read_only_save_view(app)}'
					assert_dirty_tab_state(app, draft)
					assert (os.read_file(path) or { panic(err) }) == draft
					mut doc := (unsafe { desktop }).current()
					on_action('read-only')
					next_draft := draft.replace('已有草稿', '第二份草稿')
					doc.source = next_draft
					doc.update_preview() or { panic(err) }
					ui.refresh()
					on_action('read-only')
					detail := tr(.save_close_single_details).replace('{name}', doc.title())
					assert C.vmd_test_tab_close_shortcut(ui.native_window_handle(), detail.str, tr(.save_and_close).str)
					assert (unsafe { desktop }).documents.len == 1
					assert !(unsafe { desktop }).current().read_only
					assert (os.read_file(path) or { panic(err) }) == next_draft
					println('PASS: Read-only Command-S and Command-W preserve drafts, selection, scroll and per-tab state through cancellation, conflicts and successful saves.')
					exit(0)
				})
			})
		})
	}
}
