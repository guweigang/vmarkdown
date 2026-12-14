module main

$if desktop_ui_test ? {
	import macos
	import os
	import ui

	#flag -framework ApplicationServices

	#include "@VMODROOT/desktop/tests/welcome_open.m"
	#include "@VMODROOT/desktop/tests/language_switch.m"
	#include "@VMODROOT/desktop/tests/edit_save.m"

	fn C.vmd_test_open_welcome(voidptr, &char, &char) bool
	fn C.vmd_test_has_document_tab(voidptr, &char, &char) bool
	fn C.vmd_test_select_language(bool) bool
	fn C.vmd_test_mode_labels(voidptr, bool) bool
	fn C.vmd_test_view_command(&char, &char) bool
	fn C.vmd_test_click_mode(voidptr, &char) bool
	fn C.vmd_test_press_command(voidptr, &char, u16)
	fn C.vmd_test_insert_text(voidptr, macos.Id, &char) bool
	fn C.vmd_test_press_text_key(voidptr, &char, u16, bool)
	fn C.vmd_test_search_shortcut(voidptr)
	fn C.vmd_test_type_search(voidptr, &char) bool
	fn C.vmd_test_press_search_result(voidptr, &char) bool
	fn C.vmd_test_search_chrome(voidptr) bool
	fn C.vmd_test_search_highlights(voidptr, u32) bool
	fn C.vmd_test_after(f64, fn ())

	struct NativeTestTimer {
	mut:
		callback fn () = unsafe { nil }
	}

	const native_test_timer = &NativeTestTimer{}
	const native_saved_text = '已修改，版本 0.3.0. Done.'

	fn after_native_test(callback fn ()) {
		mut timer := unsafe { native_test_timer }
		timer.callback = callback
		C.vmd_test_after(0.1, run_native_test_callback)
	}

	fn run_native_test_callback() {
		timer := unsafe { native_test_timer }
		timer.callback()
	}

	fn run_macos_ui_test() {
		if os.getenv('VMD_TEST_CASE') == 'language' {
			after_native_test(fn () {
				assert C.vmd_test_select_language(false), 'Could not set the initial language to Simplified Chinese.'
				after_native_test(fn () {
					switch_test_language(true)
				})
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-save' {
			after_native_test(check_native_edit_save)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'nested-list' {
			after_native_test(check_native_nested_list)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'move-list' {
			after_native_test(check_native_move_list)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'file-tree' {
			after_native_test(check_native_workspace_tree)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'workspace-search' {
			after_native_test(check_native_workspace_search)
			return
		}
		run_welcome_open_test()
	}

	fn check_native_workspace_search() {
		window := unsafe { desktop }
		assert window.directory.workspace
		assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-open')
		after_native_test(fn () {
			verify_native_search_chrome(50)
		})
	}

	fn verify_native_search_chrome(tries int) {
		window := unsafe { desktop }
		assert window.search.visible, 'The toolbar search button did not open search.'
		handle := ui.native_window_handle()
		if !C.vmd_test_search_chrome(handle) {
			assert tries > 0, 'The search field must center its text and the close button must have glass.'
			after_native_test(fn [tries] () {
				verify_native_search_chrome(tries - 1)
			})
			return
		}
		assert C.vmd_test_press_search_result(handle, c'workspace-search-close')
		assert !window.search.visible
		check_native_search_modes()
	}

	fn check_native_search_modes() {
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'source')
		after_native_test(fn () {
			mut app := unsafe { desktop }.current()
			id := app.editor_text_id()
			editor := native_text_view(id) or { panic('missing native source editor') }
			ui.text_area_set_selection(id, 0, app.source.runes().len)
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor,
				c'# Draft\n\n未保存匹配，匹配')
			assert app.dirty()
			C.vmd_test_search_shortcut(ui.native_window_handle())
			after_native_test(fn () {
				assert (unsafe { desktop }).search.visible, 'Command-Shift-F did not open the search pane.'
				assert C.vmd_test_type_search(ui.native_window_handle(), c'匹配')
				after_native_test(fn () {
					verify_native_search_hits(80)
				})
			})
		})
	}

	fn verify_native_search_hits(tries int) {
		mut window := unsafe { desktop }
		if window.search.running || window.search.query == '' {
			assert tries > 0, 'The search results did not arrive.'
			after_native_test(fn [tries] () {
				verify_native_search_hits(tries - 1)
			})
			return
		}
		hits := window.search.result.hits
		assert window.search.result.detail == ''
		assert hits.len == 3
		assert hits[0].label == 'Draft.md' && hits[1].label == 'Draft.md'
		assert hits[0].text == '未保存匹配，匹配'
		assert hits[2].label == 'Saved 中文.md' && hits[2].text == '磁盘匹配'
		window.handle_preferences('appearance:light')
		after_native_test(fn () {
			assert C.vmd_test_search_highlights(ui.native_window_handle(), 0xffe391)
			mut window := unsafe { desktop }
			window.handle_preferences('appearance:dark')
			after_native_test(check_native_dark_search_highlights)
		})
	}

	fn check_native_dark_search_highlights() {
		assert C.vmd_test_search_highlights(ui.native_window_handle(), 0x665020)
		println('PASS: Search results highlight both UTF-8 matches in the native light and dark palettes.')
		window := unsafe { desktop }
		C.vmd_test_press_text_key(ui.native_window_handle(), c'\x1b', 53, false)
		assert !window.search.visible && window.current().mode == .source
		C.vmd_test_search_shortcut(ui.native_window_handle())
		after_native_test(fn () {
			open_native_source_search_hit(80)
		})
	}

	fn open_native_source_search_hit(tries int) {
		window := unsafe { desktop }
		if window.search.running || window.search.result.hits.len < 3 {
			assert tries > 0, 'The search did not return after reopening with the keyboard.'
			after_native_test(fn [tries] () {
				open_native_source_search_hit(tries - 1)
			})
			return
		}
		assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-hit:1')
		after_native_test(fn () {
			window := unsafe { desktop }
			app := window.current()
			assert !window.search.visible && app.mode == .source && app.dirty()
			assert app.editor_selection.anchor == '# Draft\n\n未保存匹配，'.runes().len
			assert app.editor_selection.caret == app.editor_selection.anchor + 2
			assert os.read_file(app.path) or { panic(err) } == '# Draft\n\n磁盘匹配\n'
			assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
			C.vmd_test_search_shortcut(ui.native_window_handle())
			after_native_test(fn () {
				open_native_edit_search_hit(80)
			})
		})
	}

	fn open_native_edit_search_hit(tries int) {
		window := unsafe { desktop }
		if window.search.running || window.search.result.hits.len < 3 {
			assert tries > 0, 'The retained Edit search did not return its matches.'
			after_native_test(fn [tries] () {
				open_native_edit_search_hit(tries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		assert window.search.selected == 1
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x80', 126, false)
		assert window.search.selected == 0
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		C.vmd_test_press_text_key(handle, c'\r', 36, false)
		after_native_test(fn () {
			window := unsafe { desktop }
			app := window.current()
			assert !window.search.visible && app.mode == .edit && app.dirty()
			range := app.search_highlight or { panic('missing Edit highlight') }
			assert app.preview.doc.text[range.start..range.end] == '匹配'
			assert app.editor_selection.anchor == '# Draft\n\n未保存匹配，'.runes().len
			assert desktop_text_selection(app.visual_id(), app.visual_text()) == ui.TextSelection{6, 8}
			assert C.vmd_test_click_mode(ui.native_window_handle(), c'preview')
			C.vmd_test_search_shortcut(ui.native_window_handle())
			after_native_test(fn () {
				open_native_disk_search_hit(80)
			})
		})
	}

	fn open_native_disk_search_hit(tries int) {
		window := unsafe { desktop }
		if window.search.running || window.search.result.hits.len < 3 {
			assert tries > 0, 'The retained search did not return the saved document.'
			after_native_test(fn [tries] () {
				open_native_disk_search_hit(tries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		assert window.search.selected == 2
		C.vmd_test_press_text_key(handle, c'\x03', 76, false)
		after_native_test(fn () {
			window := unsafe { desktop }
			app := window.current()
			assert app.title() == 'Saved 中文.md' && app.mode == .preview
			range := app.search_highlight or { panic('missing Read highlight') }
			assert app.preview.doc.text[range.start..range.end] == '匹配'
			assert app.editor_selection.anchor == app.source.all_before('匹配').runes().len
			assert app.editor_selection.caret == app.editor_selection.anchor + 2
			assert window.documents.len == 2
			assert ui.scroll_offset(ui.text_view_scroll_id(preview_id)) > 0
			println('PASS: Workspace search accepts arrows, Return, keypad Enter and Escape, preserves Source, Edit and Read, and reveals the highlighted hit.')
			C.vmd_test_search_shortcut(ui.native_window_handle())
			after_native_test(fn () {
				assert C.vmd_test_type_search(ui.native_window_handle(), c'队列')
				after_native_test(fn () {
					verify_native_search_scroll(80)
				})
			})
		})
	}

	fn verify_native_search_scroll(tries int) {
		window := unsafe { desktop }
		if window.search.result.hits.len < 90 {
			assert tries > 0, 'The long search result list did not load.'
			after_native_test(fn [tries] () {
				verify_native_search_scroll(tries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		for _ in 0 .. 50 {
			C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		}
		after_native_test(fn () {
			window := unsafe { desktop }
			assert window.search.selected == 50 && ui.scroll_offset(workspace_results_id) > 0
			assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-hit:50')
			assert !window.search.visible && window.current().title() == 'Queue.md'
			assert window.current().mode == .preview
			assert window.current().search_highlight != none
			println('PASS: The search result list scrolls to and opens a hit beyond the initially mounted rows.')
			exit(0)
		})
	}

	fn run_welcome_open_test() {
		after_native_test(fn () {
			window := unsafe { desktop }
			assert window.documents.len == 1 && window.current().path == ''
			C.vmd_test_press_command(ui.native_window_handle(), c'w', 13)
			after_native_test(check_native_standalone_tree)
		})
	}

	fn check_native_standalone_tree() {
		path := os.real_path(os.getenv('VMD_TEST_MARKDOWN'))
		assert os.is_file(path)
		window := unsafe { desktop }
		assert window.documents.len == 0
		assert C.vmd_test_open_welcome(ui.native_window_handle(), &char(os.dir(path).str),
			&char(os.file_name(path).str))
		after_native_test(fn [path] () {
			opened := unsafe { desktop }
			assert opened.documents.len == 1
			app := opened.current()
			assert app.path == path
			assert app.title() == os.file_name(path)
			assert app.preview.doc.text.contains('The native file picker opened this Markdown document.')
			assert opened.directory.root == os.dir(path)
			assert !opened.directory.workspace && opened.directory.shown
			assert ui.tree_view_selected_ids(opened.directory.nodes) == [path]
			tab := ui.tab_bar_tab_action(tabs_id, app.id)
			assert C.vmd_test_has_document_tab(ui.native_window_handle(), &char(tab.str),
				&char(app.title().str))
			println('PASS: Welcome Open activated the document tab and highlighted its file in the containing folder.')
			exit(0)
		})
	}

	fn check_native_workspace_tree() {
		window := unsafe { desktop }
		root := os.real_path(os.args[1])
		outside := os.real_path(os.args[4])
		assert window.current().path == outside
		assert window.directory.root == root && window.directory.workspace
		assert ui.tree_view_selected_ids(window.directory.nodes).len == 0
		assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
		after_native_test(fn [root, outside] () {
			check_native_workspace_tabs(root, outside)
		})
	}

	fn check_native_workspace_tabs(root string, outside string) {
		window := unsafe { desktop }
		nested := os.real_path(os.args[2])
		assert window.current().path == nested
		assert window.directory.root == root
		assert ui.tree_view_selected_ids(window.directory.nodes) == [nested]
		mut parent := os.dir(nested)
		for parent != root {
			node := ui.tree_view_find(window.directory.nodes, parent) or { panic('missing ancestor: ${parent}') }
			assert node.expanded
			parent = os.dir(parent)
		}
		scroll := ui.tree_view_scroll_id(directory_tree_id)
		assert ui.scroll_offset(scroll) > 0
		id := ui.tree_view_row_action(directory_tree_id, nested)
		native_window := macos.Id(ui.native_window_handle())
		content := macos.msg_id(native_window, 'contentView')
		assert find_native_view(content, id, false) != none
		assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
		assert window.current().path == os.real_path(os.args[3])
		assert window.directory.root == root
		assert ui.tree_view_selected_ids(window.directory.nodes) == [window.current().path]
		assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
		assert window.current().path == outside
		assert window.directory.root == root
		assert ui.tree_view_selected_ids(window.directory.nodes).len == 0
		assert C.vmd_test_view_command(c'Show in File Tree', c'在目录树中显示')
		assert window.directory.root == os.dir(outside)
		assert ui.tree_view_selected_ids(window.directory.nodes) == [outside]
		println('PASS: Native tab switches reveal unloaded workspace folders and preserve the root until Show in File Tree.')
		exit(0)
	}

	fn switch_test_language(english bool) {
		assert C.vmd_test_select_language(english), 'Could not select the language from the macOS menu.'
		// Give AppKit a turn to apply the new footer after the menu action.
		after_native_test(fn [english] () {
			check_native_language_switch(english)
			if english {
				switch_test_language(false)
			} else {
				exit(0)
			}
		})
	}

	fn check_native_language_switch(english bool) {
		handle := ui.native_window_handle()
		assert C.vmd_test_mode_labels(handle, english), 'The footer and View menu must show the same localized mode names.'
		// Start somewhere other than Read so the shortcut has to switch modes.
		mode := if english { 'source' } else { 'edit' }
		assert C.vmd_test_click_mode(handle, &char(mode.str))
		window := unsafe { desktop }
		assert window.current().mode == if english { DesktopMode.source } else { DesktopMode.edit }
		C.vmd_test_press_command(handle, c'2', 19)
		assert window.current().mode == .preview, 'Command-2 must enter Read mode.'
		language := if english { 'English' } else { 'Simplified Chinese' }
		println('PASS: ${language} footer, View menu and Command-2.')
	}
	fn check_native_edit_save() {
		handle := ui.native_window_handle()
		mut window := unsafe { desktop }
		mut app := window.current()
		path := app.path
		original := os.read_file(path) or { panic(err) }
		assert app.mode == .preview
		assert app.preview.doc.text.contains('Footnote detail')
		assert app.preview.doc.text.contains('Table cell')
		println('Native edit regression: opening rendered Edit.')

		// Enter rendered Edit at the end of a paragraph that contains Chinese
		// and a non-BMP rune. This also exercises the source caret conversion.
		text := '中文写作🙂'
		start := original.index(text) or { panic('missing mixed-document fixture text') }
		caret := start + text.len
		app.set_source_caret(caret)
		assert C.vmd_test_click_mode(handle, c'edit')
		assert app.mode == .edit
		assert app.visual_text() == text
		assert app.source_caret() == caret
		after_native_test(fn [path, original, caret] () {
			check_native_rendered_edit(path, original, caret, 50)
		})
	}

	fn check_native_rendered_edit(path string, original string, caret int, retries int) {
		handle := ui.native_window_handle()
		window := unsafe { desktop }
		app := window.current()
		editor := native_text_view(app.visual_id())
		selection := desktop_text_selection(app.visual_id(), app.visual_text())
		if editor == none || selection.caret != app.visual_text().runes().len {
			assert retries > 0, 'Rendered editor did not restore the caret. Window: ${ui.bounds()}; editor mounted: ${editor != none}; caret: ${selection.caret}'
			after_native_test(fn [path, original, caret, retries] () {
				check_native_rendered_edit(path, original, caret, retries - 1)
			})
			return
		}
		assert C.vmd_test_insert_text(handle, editor or { panic('missing rendered editor') },
			c'字')
		assert app.source == original[..caret] + '字' + original[caret..]
		assert app.source_caret() == caret + '字'.len
		after_native_test(fn [path, original, caret] () {
			check_native_paragraph_undo(path, original, caret)
		})
	}

	fn check_native_paragraph_undo(path string, original string, caret int) {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		editor := native_text_view(app.visual_id()) or { panic('missing rendered editor before undo') }
		manager := macos.msg_id(editor, 'undoManager')
		assert macos.msg_bool(manager, 'canUndo'), 'Rendered editor has no native undo action.'
		assert macos.msg_id(macos.Id(handle), 'firstResponder') == editor
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == original, 'Undo left the paragraph as ${app.visual_text()}. Native text is ${ui.text(app.visual_id())}.'
		assert app.source_caret() == caret, 'Undo put the caret at ${app.source_caret()} instead of ${caret}.'
		assert app.visual_text() == '中文写作🙂'
		field := native_text_view(app.visual_id()) or { panic('missing rendered editor') }
		assert C.vmd_test_insert_text(handle, field, &char(native_saved_text.str))
		after := original[..caret] + native_saved_text + original[caret..]
		assert app.source == after
		assert app.dirty()
		assert os.read_file(path) or { panic(err) } == original
		println('Native edit regression: checking Source and undo.')

		assert C.vmd_test_click_mode(handle, c'source')
		after_native_test(fn [path, original, after, caret] () {
			check_native_source_save(path, original, after, caret, 50)
		})
	}

	fn check_native_source_save(path string, original string, after string, caret int, retries int) {
		handle := ui.native_window_handle()
		window := unsafe { desktop }
		app := window.current()
		assert app.mode == .source
		assert app.source_caret() == caret + native_saved_text.len
		editor := native_text_view(app.editor_text_id())
		selection := desktop_text_selection(app.editor_text_id(), app.source)
		if editor == none || selection.caret != app.editor_selection.caret {
			assert retries > 0, 'Source editor did not restore the caret. Window: ${ui.bounds()}; editor mounted: ${editor != none}; caret: ${selection.caret}'
			after_native_test(fn [path, original, after, caret, retries] () {
				check_native_source_save(path, original, after, caret, retries - 1)
			})
			return
		}
		field := editor or { panic('missing source editor') }
		undo := macos.msg_id(field, 'undoManager')
		assert undo != unsafe { nil } && undo != macos.msg_id(macos.Id(handle), 'undoManager')
		assert !macos.msg_bool(undo, 'canUndo'), 'A new source editor must not inherit undo actions from Edit.'
		assert C.vmd_test_insert_text(handle, field, c'A')
		assert app.source == original[..caret] + native_saved_text + 'A' + original[caret..]
		// AppKit closes its event's undo group before a separate keyboard event.
		after_native_test(fn [path, after] () {
			check_native_undo_and_save(path, after)
		})
	}

	fn check_native_undo_and_save(path string, after string) {
		handle := ui.native_window_handle()
		mut window := unsafe { desktop }
		app := window.current()
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == after
		C.vmd_test_press_command(handle, c'2', 19)
		assert app.mode == .preview
		assert app.preview.doc.text.contains('中文写作🙂' + native_saved_text)
		C.vmd_test_press_command(handle, c's', 1)
		assert !app.dirty()
		assert os.read_file(path) or { panic(err) } == after

		C.vmd_test_press_command(handle, c'w', 13)
		assert window.documents.len == 0
		window.open_tab(path) or { panic(err) }
		window.restore_active()
		reopened := window.current()
		assert reopened.source == after
		assert reopened.preview.doc.text.contains('中文写作🙂' + native_saved_text)
		assert !reopened.dirty()
		println('PASS: Native rendered Edit, Source caret, undo, Read, save and reopen.')
		exit(0)
	}

	fn check_native_nested_list() {
		mut app := unsafe { desktop }.current()
		assert app.source == '- Parent'
		app.set_source_caret(app.source.len)
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		after_native_test(fn () {
			advance_native_nested_list(0, 50)
		})
	}

	fn advance_native_nested_list(step int, retries int) {
		handle := ui.native_window_handle()
		app := unsafe { desktop }.current()
		id := app.visual_id()
		if ui.focused_text_area_id() != id {
			assert retries > 0, 'The nested list editor did not receive keyboard focus.'
			after_native_test(fn [step, retries] () {
				advance_native_nested_list(step, retries - 1)
			})
			return
		}
		match step {
			1 { C.vmd_test_press_text_key(handle, c'\t', 48, false) }
			2, 6 {
				editor := native_text_view(id) or { panic('missing rendered list editor') }
				assert C.vmd_test_insert_text(handle, editor, if step == 2 {
					c'Child'
				} else {
					c'Body'
				})
			}
			else { C.vmd_test_press_text_key(handle, c'\r', 36, false) }
		}
		expected := [
			'- Parent\n- ',
			'- Parent\n  - ',
			'- Parent\n  - Child',
			'- Parent\n  - Child\n  - ',
			'- Parent\n  - Child\n- ',
			'- Parent\n  - Child\n\n',
			'- Parent\n  - Child\n\nBody',
		]
		assert app.source == expected[step]
		if step == expected.len - 1 {
			println('PASS: Native Return and Tab nest list items and leave each level in turn.')
			exit(0)
		}
		after_native_test(fn [step] () {
			advance_native_nested_list(step + 1, 50)
		})
	}

	fn check_native_move_list() {
		mut app := unsafe { desktop }.current()
		caret := (app.source.index('Move') or { panic('missing list fixture') }) + 2
		app.set_source_caret(caret)
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		after_native_test(fn () {
			move_native_list(false, 50)
		})
	}

	fn move_native_list(outdent bool, retries int) {
		app := unsafe { desktop }.current()
		if ui.focused_text_area_id() != app.visual_id() {
			assert retries > 0, 'The populated list item did not receive keyboard focus.'
			after_native_test(fn [outdent, retries] () {
				move_native_list(outdent, retries - 1)
			})
			return
		}
		assert app.visual_text() == 'Move'
		assert desktop_text_selection(app.visual_id(), 'Move').caret == 2
		C.vmd_test_press_text_key(ui.native_window_handle(), c'\t', 48, outdent)
		assert app.source == if outdent {
			'- Parent\n- Move\n  - Child\n'
		} else {
			'- Parent\n  - Move\n    - Child\n'
		}
		assert app.visual_text() == 'Move'
		if outdent {
			println('PASS: Native Tab and Shift+Tab move a populated list item with its children.')
			exit(0)
		}
		after_native_test(fn () {
			move_native_list(true, 50)
		})
	}
}
