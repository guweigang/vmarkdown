module main

$if desktop_ui_test ? {
	import macos
	import os
	import ui
	import vmarkdown

	#flag -framework ApplicationServices

	#include "@VMODROOT/desktop/tests/welcome_open.m"
	#include "@VMODROOT/desktop/tests/language_switch.m"
	#include "@VMODROOT/desktop/tests/edit_save.m"
	#include "@VMODROOT/desktop/tests/web_import_dialog.m"

	fn C.vmd_test_open_welcome(voidptr, &char, &char) bool
	fn C.vmd_test_choose_semantic_model(voidptr, &char, &char) bool
	fn C.vmd_test_has_index_progress(voidptr) bool
	fn C.vmd_test_has_document_tab(voidptr, &char, &char) bool
	fn C.vmd_test_select_language(bool) bool
	fn C.vmd_test_download_cli(bool) bool
	fn C.vmd_test_download_model(voidptr, bool) bool
	fn C.vmd_test_open_about(bool) bool
	fn C.vmd_test_about_contents(voidptr, &char, &char) bool
	fn C.vmd_test_mode_labels(voidptr, bool) bool
	fn C.vmd_test_schedule_web_import_input(&char)
	fn C.vmd_test_long_web_import_scrolls() bool
	fn C.vmd_test_schedule_plugin_error_details(&char, &char)
	fn C.vmd_test_plugin_error_details_matched() bool
	fn C.vmd_test_schedule_plugin_source_click(&char, bool)
	fn C.vmd_test_plugin_source_prompt_seen() bool
	fn C.vmd_test_run_plugin(&char) bool
	fn C.vmd_test_click_studio_button(voidptr, &char) bool
	fn C.vmd_test_view_command(&char, &char) bool
	fn C.vmd_test_click_mode(voidptr, &char) bool
	fn C.vmd_test_press_command(voidptr, &char, u16)
	fn C.vmd_test_press_command_key(voidptr, &char, u16, bool)
	fn C.vmd_test_insert_text(voidptr, macos.Id, &char) bool
	fn C.vmd_test_mark_text(macos.Id, &char) bool
	fn C.vmd_test_baseline_delta(voidptr, &char, &char) f64
	fn C.vmd_test_copy_code(voidptr, &char, &char) bool
	fn C.vmd_test_press_text_key(voidptr, &char, u16, bool)
	fn C.vmd_test_has_struck_text(macos.Id, &char, u32) bool
	fn C.vmd_test_search_shortcut(voidptr)
	fn C.vmd_test_type_search(voidptr, &char) bool
	fn C.vmd_test_press_search_result(voidptr, &char) bool
	fn C.vmd_test_search_chrome(voidptr) bool
	fn C.vmd_test_search_highlights(voidptr, u32) bool
	fn C.vmd_test_search_result_has_no_tooltip(voidptr) bool
	fn C.vmd_test_document_search_highlight(voidptr, &char, u32) bool
	fn C.vmd_test_after(f64, fn ())
	fn C.vmd_test_double_click_tree_row(voidptr, &char) bool
	fn C.vmd_test_click_document_point(voidptr, f64, f64)
	fn C.vmd_test_activation_pixel_changes(voidptr, &char, bool, f64, f64, f64, f64) int
	fn C.vmd_test_mixed_inline_code_alignment(voidptr) bool
	fn C.vmd_test_click_rendered_glyph(macos.Id, f64, f64, u64) bool
	fn C.vmd_test_check_rendered_glyph(macos.Id, f64, f64, u64) bool
	fn C.vmd_test_selection_center(macos.Id, &char, f64) f64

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
		if os.getenv('VMD_TEST_CASE') == 'desktop-scripts' {
			after_native_test(check_native_desktop_scripts)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'memory-budget' {
			after_native_test(start_native_memory_test)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'about' {
			after_native_test(check_native_about)
			return
		}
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
		if os.getenv('VMD_TEST_CASE') == 'edit-chrome' {
			after_native_test(check_native_edit_chrome)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'tracked-deletion' {
			after_native_test(check_native_tracked_deletion)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-history' {
			after_native_test(check_native_edit_history)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-row-hit' {
			after_native_test(fn () {
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
				after_native_test(fn () { click_native_edit_row('Second', true) })
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-activation-paint' {
			after_native_test(fn () {
				assert C.vmd_test_mixed_inline_code_alignment(ui.native_window_handle())
				check_native_reader_refresh_paint()
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
				after_native_test(fn () { check_native_activation_paint('Plain row') })
			})
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'inline-code-baseline' {
			after_native_test(fn () {
				mut app := (unsafe { desktop }).current()
				heading := app.preview.headings.filter(it.label == 'Writing your own app.php')[0] or {
					panic('Missing code heading')
				}
				app.jump(heading.range)
				after_native_test(check_native_inline_code_baseline)
			})
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'copy-code' {
			after_native_test(check_native_copy_code)
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'reader-scroll' {
			after_native_test(check_native_reader_scroll)
			return
		}
		if os.getenv('VMD_TEST_CASE') in ['heading-tab', 'indented-code'] {
			after_native_test(check_native_block_keys)
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'block-edit' {
			after_native_test(fn () {
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
				after_native_test(fn () { advance_native_block_edit(0, 50) })
			})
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
		if os.getenv('VMD_TEST_CASE') == 'tree-double-click' {
			after_native_test(check_native_tree_double_click)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'file-tree' {
			after_native_test(check_native_workspace_tree)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'workspace-semantic' {
			after_native_test(check_native_workspace_semantic)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'workspace-search' {
			after_native_test(check_native_workspace_search)
			return
		}
		run_welcome_open_test()
	}

	fn check_native_about() {
		handle := ui.native_window_handle()
		assert C.vmd_test_select_language(true)
		assert C.vmd_test_click_mode(handle, c'source')
		after_native_test(fn () {
			app := (unsafe { desktop }).current()
			editor := native_text_view(app.editor_text_id()) or { panic('missing Source editor') }
			ui.text_area_set_caret(app.editor_text_id(), 0)
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c'Draft ')
			assert app.dirty()
			assert C.vmd_test_open_about(true)
			after_native_test(fn () {
				window := unsafe { desktop }
				assert window.about_open
				handle := ui.native_window_handle()
				version := 'Version ${vmarkdown.version}'
				date := about_release_date(false)
				assert C.vmd_test_about_contents(handle, version.str, date.str), 'Expected About with ${version} and ${date}.'
				assert C.vmd_test_select_language(false)
				after_native_test(fn () {
					window := unsafe { desktop }
					assert window.about_open && C.vmd_test_open_about(false)
					handle := ui.native_window_handle()
					version := '版本 ${vmarkdown.version}'
					date := about_release_date(true)
					assert C.vmd_test_about_contents(handle, version.str, date.str), 'Expected About with ${version} and ${date}.'
					C.vmd_test_press_text_key(handle, c'\x1b', 53, false)
					after_native_test(fn () {
						window := unsafe { desktop }
						app := window.current()
						assert !window.about_open && app.mode == .source && app.dirty()
						assert app.source == 'Draft Original\n'
						assert ui.text(app.editor_text_id()) == app.source
						println('PASS: Native About menu, branding and copyright in both languages, with unsaved Source restored.')
						exit(0)
					})
				})
			})
		})
	}

	fn check_native_inline_code_baseline() {
		handle := ui.native_window_handle()
		delta := C.vmd_test_baseline_delta(handle, c'Writing your own', c'app.php')
		assert delta <= 1.5, 'Inline code and heading text must share the visible baseline.'
		println('PASS: Native inline code and heading baseline.')
		exit(0)
	}

	fn check_native_copy_code() {
		handle := ui.native_window_handle()
		mut app := (unsafe { desktop }).current()
		assert app.uses_reader_pages()
		assert C.vmd_test_copy_code(handle, c'document:component:code:0:copy', c'first()')
		assert (app.copied_code_block or { -1 }) == 0
		title := app.preview.headings.filter(it.label == 'Second snippet')[0] or { panic('Missing snippet heading') }
		app.jump(title.range)
		after_native_test(fn () {
			handle := ui.native_window_handle()
			mut app := (unsafe { desktop }).current()
			assert app.uses_reader_pages()
			assert C.vmd_test_copy_code(handle, c'document:component:code:1:copy', c'if ready {\n\tsecond()\n}')
			assert (app.copied_code_block or { -1 }) == 1
			assert C.vmd_test_click_mode(handle, c'edit')
			title := app.preview.headings.filter(it.label == 'Second snippet')[0] or { panic('Missing snippet heading in Edit') }
			app.jump(title.range)
			after_native_test(fn () {
				handle := ui.native_window_handle()
				app := (unsafe { desktop }).current()
				assert app.mode == .edit
				assert C.vmd_test_copy_code(handle, c'document:component:code:1:copy', c'if ready {\n\tsecond()\n}')
				assert (app.copied_code_block or { -1 }) == 1
				println('PASS: Native code copy clicks in Read and Edit, including a later page and tab indentation.')
				exit(0)
			})
		})
	}

	fn check_native_tracked_deletion() {
		mut window := unsafe { desktop }
		assert window.review_action('review:track')
		mut app := window.current()
		assert app.review.tracking && app.mode == .edit
		app.set_source_caret('Keep x'.len)
		app.prepare_visual_editor()
		ui.refresh()
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			app.restore_visual_selection()
			assert ui.focused_text_area_id() == app.visual_id()
			C.vmd_test_press_text_key(ui.native_window_handle(), c'\x7f', 51, false)
			after_native_test(fn () {
				mut app := (unsafe { desktop }).current()
				assert app.review.tracking && app.mode == .edit
				assert app.source == 'Keep x.\n'
				assert os.read_file(app.path) or { panic(err) } == 'Keep x.\n'
				entry := app.review.entries[0]
				assert entry.anchor.exact == 'x' && entry.replacement == '' && entry.state == .pending
				assert app.source_caret() == 'Keep '.len
				editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
				assert C.vmd_test_has_struck_text(editor, c'x', review_deletion_accent(desktop_is_dark()))
				C.vmd_test_press_text_key(ui.native_window_handle(), c'\x7f', 51, false)
				after_native_test(fn () {
					app := (unsafe { desktop }).current()
					assert app.review.entries[0].anchor.exact == ' x'
					assert app.source == 'Keep x.\n' && app.source_caret() == 'Keep'.len
					editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
					assert C.vmd_test_has_struck_text(editor, c'x', review_deletion_accent(desktop_is_dark()))
					C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
					after_native_test(check_native_tracked_deletion_shortcuts)
				})
			})
		})
	}

	fn check_native_tracked_deletion_shortcuts() {
		app := (unsafe { desktop }).current()
		assert app.review.entries[0].anchor.exact == 'x'
		C.vmd_test_press_command_key(ui.native_window_handle(), c'Z', 6, true)
		after_native_test(fn () {
			app := (unsafe { desktop }).current()
			assert app.review.entries[0].anchor.exact == ' x', 'Command-Shift-Z should redo the tracked deletion.'
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			after_native_test(fn () {
				app := (unsafe { desktop }).current()
				assert app.review.entries[0].anchor.exact == 'x'
				C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
				after_native_test(fn () {
					app := (unsafe { desktop }).current()
					assert app.review.entries.len == 0, 'Undoing the last tracked deletion should clear the pending revision.'
					assert app.source == 'Keep x.\n'
					C.vmd_test_press_command_key(ui.native_window_handle(), c'Z', 6, true)
					after_native_test(check_native_tracked_deletion_undo)
				})
			})
		})
	}

	fn check_native_tracked_deletion_undo() {
		mut window := unsafe { desktop }
		mut app := window.current()
		assert app.review.entries[0].anchor.exact == 'x'
		app.set_source_caret('Keep x.'.len)
		app.restore_visual_selection()
		editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
		assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c' New')
		after_native_test(fn () {
			mut window := unsafe { desktop }
			mut app := window.current()
			assert app.review.tracking && app.source == 'Keep x. New\n'
			assert app.source_caret() == 'Keep x. New'.len
			editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
			assert C.vmd_test_has_struck_text(editor, c'x', review_deletion_accent(desktop_is_dark()))
			assert !C.vmd_test_has_struck_text(editor, c'New', review_deletion_accent(desktop_is_dark()))
			assert os.read_file(app.path) or { panic(err) } == 'Keep x.\n'
			id := app.review.entries[0].id
			window.perform_review_action(mut app, 'review:accept:${id}') or { panic(err) }
			assert os.read_file(app.path) or { panic(err) } == 'Keep .\n'
			assert app.source == 'Keep . New\n'
			println('PASS: Native tracked deletion stays struck through across Backspace, undo and continued typing until accepted.')
			exit(0)
		})
	}

	fn check_native_reader_refresh_paint() {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text.trim_space() == 'Mixed')[0] or {
			panic('Missing mixed paragraph')
		}
		line := layout.lines[item.line].frame
		handle := ui.native_window_handle()
		inset := frame.x + reader_inset(frame.width)
		assert C.vmd_test_activation_pixel_changes(handle, c'Read mode', true,
			inset + line.x, frame.y + line.y, line.width, line.height) == 0
		for _ in 0 .. 3 {
			ui.refresh()
			assert C.vmd_test_activation_pixel_changes(handle, c'Read mode', false, 0, 0, 0, 0) == 0
		}
	}

	fn check_native_activation_paint(text string) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text.trim_space() == text)[0] or {
			panic('Missing fixture run ${text}')
		}
		if text == 'Wrap target' {
			index := visual_navigation_block(app.preview.visual_blocks, item) or { panic('Missing wrapped block') }
			assert layout.lines[item.line].rendered_start > app.preview.visual_blocks[index].range.start
		}
		line := layout.lines[item.line]
		handle := ui.native_window_handle()
		scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		inset := frame.x + reader_inset(frame.width)
		y := frame.y + line.frame.y - scroll
		assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), true,
			inset + line.frame.x - 4, y, line.frame.width + 8, line.frame.height) == 0
		x := inset + item.text_x + item.advance / 2
		C.vmd_test_click_document_point(handle, x, y + line.frame.height / 2)
		assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), false, 0, 0, 0, 0) == 0
		after_native_test(fn [text, scroll, line] () {
			app := (unsafe { desktop }).current()
			assert app.visual_text().contains(text) && ui.focused_text_area_id() == app.visual_id()
			assert ui.scroll_offset(ui.text_view_scroll_id(preview_id)) == scroll
			assert C.vmd_test_activation_pixel_changes(ui.native_window_handle(), &char(text.str), false, 0, 0, 0, 0) == 0
			if text == 'Mixed' {
				assert C.vmd_test_mixed_inline_code_alignment(ui.native_window_handle())
				glyph := app.visual.metrics.glyphs.filter(it.start == 'Mixed '.len)[0] or {
					panic('Missing inline code insertion position')
				}
				row := app.visual.metrics.caret_rows[glyph.row]
				editor := native_text_view(app.visual_id()) or { panic('missing visual editor') }
				x := glyph.left + 0.25
				y := row.top + row.height / 2
				index := u64(glyph.start)
				assert C.vmd_test_click_rendered_glyph(editor, x, y, index)
				after_native_test(fn [x, y, index] () {
					current := (unsafe { desktop }).current()
					view := native_text_view(current.visual_id()) or { panic('missing visual editor') }
					assert C.vmd_test_check_rendered_glyph(view, x, y, index)
					check_native_activation_paint('混合中文 workflow 保持文字对齐。')
				})
				return
			}
			if text in ['Plain row', 'Wrap target'] {
				editor := native_text_view(app.visual_id()) or { panic('missing visual editor') }
				baseline := line.baseline - macos.msg_rect(editor, 'frame').y
				assert C.vmd_test_selection_center(editor, &char(text.str), baseline) <= 1.0
			}
			next := match text {
				'Plain row' { 'First' }
				'First' { 'Plain baseline workflow with a couple of words.' }
				'Plain baseline workflow with a couple of words.' { 'Mixed' }
				'混合中文 workflow 保持文字对齐。' { 'Heading freeze' }
				'Heading freeze' { 'Wrap target' }
				else { '' }
			}
			if next != '' {
				after_native_test(fn [next] () { check_native_activation_paint(next) })
				return
			}
			println('PASS: Rendered blocks keep their glyphs during activation.')
			println('PASS: Selection paint centers on both plain and wrapped text.')
			after_native_test(fn () { check_native_idle_paint(0) })
		})
	}

	fn check_native_idle_paint(index int) {
		rows := ['Plain row', 'Mixed', 'Heading freeze', 'Wrap target', 'return code_idle_probe',
			'List refresh', 'Quote refresh', 'Body cell']
		text := rows[index]
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text.trim_space() == text)[0] or {
			panic('Missing fixture run ${text}')
		}
		line := layout.lines[item.line].frame
		block_index := visual_navigation_block(app.preview.visual_blocks, item) or {
			panic('Missing editable block for ${text}')
		}
		block := app.preview.visual_blocks[block_index]
		app.set_source_caret(block.source_position_after_boundary(item.rendered_start))
		app.visual.active = block_index
		app.refresh_visual_at_scroll()
		scroll_id := ui.text_view_scroll_id(preview_id)
		ui.scroll_to_rect(scroll_id, item.text_x, line.y, item.advance, line.height)
		app.restore_visual_selection()
		after_native_test(fn [index, rows, text, frame, line, scroll_id] () {
			app := (unsafe { desktop }).current()
			assert app.visual_text().contains(text) && ui.focused_text_area_id() == app.visual_id()
			handle := ui.native_window_handle()
			x := frame.x + reader_inset(frame.width) + line.x
			y := frame.y + line.y - ui.scroll_offset(scroll_id)
			assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), true,
				x, y, line.width, line.height) == 0
			// Sample before the asynchronous editor bind. A redraw must not
			// briefly hide the glyphs held by the active editor.
			for _ in 0 .. 3 {
				ui.refresh()
				assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), false,
					0, 0, 0, 0) == 0
			}
			if index + 1 < rows.len {
				after_native_test(fn [index] () { check_native_idle_paint(index + 1) })
				return
			}
			println('PASS: Paragraphs, headings, lists, quotes, tables and fenced code stay visible during editor refreshes.')
			exit(0)
		})
	}

	fn click_native_edit_row(text string, right bool) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text == text)[0] or {
			panic('Missing test row ${text}')
		}
		line := layout.lines[item.line].frame
		x := if right { frame.x + frame.width - 30 } else { frame.x + 12 }
		y := frame.y + line.y + line.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		C.vmd_test_click_document_point(ui.native_window_handle(), x, y)
		after_native_test(fn [text, right] () {
			app := (unsafe { desktop }).current()
			assert app.visual_text() == text, 'Clicking beside the text should activate ${text}.'
			assert ui.focused_text_area_id() == app.visual_id()
			start := app.source.index(text) or { panic('Missing fixture text') }
			caret := if right { text.len } else { 0 }
			assert app.source_caret() == start + caret
			assert desktop_text_selection(app.visual_id(), text) == ui.TextSelection{caret, caret}
			if right {
				click_native_edit_row('Third', false)
				return
			}
			println('PASS: Native Edit places the caret at either end when clicking beside text on an inactive row.')
			exit(0)
		})
	}

	fn check_native_desktop_scripts() {
		mut window := unsafe { desktop }
		assert window.workspace_menu_items().any(it.id == 'import-web' && it.enabled)
		assert !window.workspace_menu_items().any(it.id == 'import-web-browser')
		long_url := 'https://example.org/article?token=' + 'a%2Fbc-123_'.repeat(250) + '&lang=zh#end'
		C.vmd_test_schedule_web_import_input(long_url.str)
		entered_url := web_import_prompt() or { panic('Return did not submit the URL dialog.') }
		assert entered_url == long_url, 'Expected to submit the exact URL after clicking and typing.'
		assert C.vmd_test_long_web_import_scrolls()
		println('PASS: Clicking focuses the native URL field, which wraps and scrolls long URLs and submits them byte for byte.')
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		examples := os.join_path(os.dir(os.dir(os.executable())), 'Resources', 'plugins')
		install_desktop_plugin(os.join_path(examples, '生成目录.js')) or { panic(err) }
		fixture_dir := os.getenv_opt('VMD_TEST_PLUGINS') or { panic('A test plugin directory is required.') }
		renamed_script := os.join_path(os.dir(fixture_dir), 'renamed-link-tool.ts')
		os.cp(os.join_path(examples, '链接工具.ts'), renamed_script) or { panic(err) }
		install_desktop_plugin(renamed_script) or { panic(err) }
		assert os.is_file(os.join_path(fixture_dir, 'org.vmarkdown.links.ts'))
		legacy_path := os.join_path(fixture_dir, 'legacy-fixture.js')
		os.write_file(legacy_path, 'function run() { return { start: 0, end: 0, text: "Unexpected edit" }; }') or { panic(err) }
		window.local_plugins = desktop_plugin_files()
		window.install_menus()
		original := window.current().source
		assert !C.vmd_test_run_plugin(c'legacy-fixture')
		assert window.local_plugins.len == 2
		items := window.plugin_menu_items()
		links := items.filter(it.title == '链接工具')
		assert links.len == 1
		assert links[0].items.map(it.id) == [
			'plugin:run:org.vmarkdown.links:count',
			'plugin:run:org.vmarkdown.links:organize',
		]
		check_native_declared_plugin(original)
	}

	fn check_native_declared_plugin(original string) {
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		assert C.vmd_test_run_plugin(c'生成目录')
		wait_for_toc(original)
	}

	fn wait_for_toc(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_toc(original)
				return
			}
			app := window.current()
			assert app.source.ends_with(original), app.status_text()
			assert app.source.contains('- [中文目录](#%E4%B8%AD%E6%96%87%E7%9B%AE%E5%BD%95)')
			assert app.source.contains('  - [Details](#details)')
			assert app.source.contains('  - [Details](#details-1)')
			assert !app.source.contains('[Not a heading]')
			assert app.mode == .edit && app.dirty() && app.visual.history.undo.len == 1
			assert '#details-1' in app.preview.doc.links
			window.navigate_url('#details-1')
			assert app.source_caret() == app.preview.headings.last().source_offset
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert app.source == original && !app.dirty()
			assert app.visual.history.undo.len == 0
			println('PASS: Installed JavaScript plugin generated links from the Markdown AST and one native Command-Z restored the document.')
			assert C.vmd_test_run_plugin(c'统计链接')
			wait_for_link_count(original)
		})
	}

	fn wait_for_link_count(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_link_count(original)
				return
			}
			app := window.current()
			assert app.source == original && !app.dirty() && app.visual.history.undo.len == 0
			assert app.status == .plugin_message && app.status_detail == '链接数：2', app.status_text()
			assert C.vmd_test_run_plugin(c'整理链接')
			wait_for_link_organization(original)
		})
	}

	fn wait_for_link_organization(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_link_organization(original)
				return
			}
			app := window.current()
			expected := original.replace('[中文   链接]', '[中文 链接]').replace('[Second   link]', '[Second link]')
			assert app.status == .plugin_message && app.status_detail == '已整理链接：2', app.status_text()
			assert app.source == expected && app.dirty() && app.visual.history.undo.len == 1
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert app.source == original && !app.dirty() && app.visual.history.undo.len == 0
			println('PASS: One installed TypeScript plugin counted links and normalized two labels in one edit, restored by one Command-Z.')
			second := os.getenv('VMD_TEST_PLUGIN_SECOND_FILE')
			window.open_tab(second) or { panic(err) }
			window.restore_active()
			assert window.current().mode == .preview
			assert C.vmd_test_run_plugin(c'统计链接')
			wait_for_second_file_link_count(original)
		})
	}

	fn wait_for_second_file_link_count(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_second_file_link_count(original)
				return
			}
			app := window.current()
			assert app.mode == .preview && !app.dirty()
			assert app.status == .plugin_message && app.status_detail == '链接数：1', app.status_text()
			assert C.vmd_test_run_plugin(c'整理链接')
			wait_for_second_file_organization(original, app.source)
		})
	}

	fn wait_for_second_file_organization(original string, second string) {
		after_native_test(fn [original, second] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_second_file_organization(original, second)
				return
			}
			app := window.current()
			assert app.mode == .edit && app.source == second.replace('One   link', 'One link')
			assert app.visual.history.undo.len == 1 && window.documents[0].source == original
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert app.source == second && !app.dirty()
			window.activate_tab(0)
			assert window.current().source == original
			window.confirm_close(1)
			println('PASS: Both installed commands work in a newly opened Read tab. One Command-Z restores only that file.')
			check_native_plugin_studio(original)
		})
	}

	fn click_studio_button(action string) {
		assert C.vmd_test_click_studio_button(ui.native_window_handle(), action.str), action
	}

	fn check_native_plugin_studio(original string) {
		assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
		window := unsafe { desktop }
		assert window.plugin_studio.open
		template := window.plugin_studio.text
		assert template.contains('VMarkdown.AstContext')
		probe := template.replace_once('  const {', '  context.ast.queries.l;\n  const {')
		editor := ui.code_editor_text_id(plugin_studio_editor)
		ui.set_text(editor, probe)
		prefix := probe.all_before('context.ast.queries.l;') + 'context.ast.queries.l'
		offset := prefix.runes().len
		location, _ := ui.code_editor_selection_to_native(probe, ui.TextSelection{offset, offset})
		ui.text_area_set_selection(editor, location, 0)
		on_action(editor)
		C.vmd_test_press_text_key(ui.native_window_handle(), c'i', 34, false)
		assert ui.text(editor).contains('context.ast.queries.li;')
		wait_for_studio_completion(original, template)
	}

	fn wait_for_studio_completion(original string, template string) {
		after_native_test(fn [original, template] () {
			window := unsafe { desktop }
			language := window.plugin_language
			if language.pending || language.running || language.timer {
				wait_for_studio_completion(original, template)
				return
			}
			assert language.error == '', language.error
			assert language.completions.any(it.name == 'links')
			config := window.plugin_completion_config(ui.bounds())
			assert ui.code_completion_items(config).first().label == 'links'
			C.vmd_test_press_text_key(ui.native_window_handle(), c'\t', 48, false)
			editor := ui.code_editor_text_id(plugin_studio_editor)
			assert ui.text(editor).contains('context.ast.queries.links;')
			assert window.plugin_language.completions.len == 0
			assert window.current().source == original
			println('PASS: AppKit typing triggered host API completion and Tab inserted the AST query name.')
			with_error := template.replace_once('  const {', '  const invalid: number = context.snapshot;\n  const {')
			ui.set_text(editor, with_error)
			on_action(editor)
			wait_for_studio_type_error(original, template)
		})
	}

	fn wait_for_studio_type_error(original string, template string) {
		after_native_test(fn [original, template] () {
			window := unsafe { desktop }
			language := window.plugin_language
			if language.pending || language.running || language.timer {
				wait_for_studio_type_error(original, template)
				return
			}
			assert language.error == '', language.error
			assert language.diagnostics.len == 1
			assert language.diagnostics[0].code == 2322
			click_studio_button('plugin-studio:type-error:0')
			editor := ui.code_editor_text_id(plugin_studio_editor)
			source := window.plugin_studio.text
			selection := desktop_text_selection(editor, source)
			assert source.runes()[selection.anchor..selection.caret].string() == 'invalid'
			assert window.current().source == original
			println('PASS: A semantic TypeScript error on a host field selected its exact source range.')
			ui.set_text(editor, template)
			on_action(editor)
			click_studio_button('plugin-studio:run')
			wait_for_studio_sample(original)
		})
	}

	fn wait_for_studio_sample(original string) {
		after_native_test(fn [original] () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_studio_sample(original)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			assert trial.origin == '' && trial.outcome.message == '链接数：2'
			assert trial.outcome.edits.len == 0 && window.current().source == original
			assert !C.vmd_test_click_studio_button(ui.native_window_handle(), c'plugin-studio:apply')
			click_studio_button('plugin-studio:current')
			click_studio_button('plugin-studio:command:organize')
			click_studio_button('plugin-studio:run')
			wait_for_studio_preview(original)
		})
	}

	fn wait_for_studio_preview(original string) {
		after_native_test(fn [original] () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_studio_preview(original)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			app := window.current()
			assert trial.origin == app.id && trial.outcome.edits.len == 2
			assert window.current().source == original && !app.dirty()
			click_studio_button('plugin-studio:apply')
			assert !window.plugin_studio.open && app.dirty() && app.visual.history.undo.len == 1
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert app.source == original && !app.dirty()
			println('PASS: TypeScript plugin development ran a sample, previewed two edits, applied once and undid once.')
			assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
			editor := ui.code_editor_text_id(plugin_studio_editor)
			header := window.plugin_studio.text.all_before('\n')
			source := header + '\ntype Word = string;\nfunction run(command: Word) {\n  throw new Error("test failure");\n}\n'
			ui.set_text(editor, source)
			on_action(editor)
			click_studio_button('plugin-studio:run')
			wait_for_studio_diagnostic(original)
		})
	}

	fn wait_for_studio_diagnostic(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_studio_diagnostic(original)
				return
			}
			studio := window.plugin_studio
			assert studio.line == 4 && studio.error.contains('test failure'), studio.error
			failure := studio.failure or { panic('Missing Studio runtime error.') }
			assert failure.summary == 'Error: test failure'
			draft_location := failure.location(tr(.plugin_studio_draft))
			C.vmd_test_schedule_plugin_error_details(draft_location.str, c'test failure')
			click_studio_button('plugin-studio:error-details')
			assert C.vmd_test_plugin_error_details_matched()
			click_studio_button('plugin-studio:jump')
			editor := ui.code_editor_text_id(plugin_studio_editor)
			selection := desktop_text_selection(editor, studio.text)
			assert selection.anchor == studio.text.split('\n')[..3].join('\n').runes().len + 1
			assert window.current().source == original
			click_studio_button('plugin-studio:close')
			println('PASS: Studio shows the original TypeScript line in error details and can jump to it.')
			check_installed_plugin_error(original)
		})
	}

	fn check_installed_plugin_error(original string) {
		mut window := unsafe { desktop }
		root := desktop_plugin_directory()
		path := os.join_path(root, 'failure-fixture.ts')
		os.write_file(path, '// vmarkdown-plugin: {"apiVersion":3,"id":"vmd.failure","name":"Failure fixture","commands":[{"id":"fail","name":"Force plugin error"}]}\ntype Command = string;\nfunction run(command: Command) {\n  throw new Error("installed failure");\n}\n') or { panic(err) }
		window.local_plugins = desktop_plugin_files()
		window.install_menus()
		assert C.vmd_test_run_plugin(c'Force plugin error')
		wait_for_installed_plugin_error(original, path)
	}

	fn wait_for_installed_plugin_error(original string, path string) {
		after_native_test(fn [original, path] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_installed_plugin_error(original, path)
				return
			}
			app := window.current()
			failure := app.plugin_failure or { panic('Missing installed plugin error.') }
			assert failure.file == path && failure.line == 4 && failure.command == 'Force plugin error'
			assert failure.summary == 'Error: installed failure' && app.source == original
			location := failure.location(path)
			C.vmd_test_schedule_plugin_error_details(location.str, c'installed failure')
			click_studio_button('plugin:error-details')
			assert C.vmd_test_plugin_error_details_matched()
			draft := window.plugin_studio.text
			assert draft != window.plugin_studio.saved_text
			C.vmd_test_schedule_plugin_source_click(location.str, false)
			click_studio_button('plugin:error-details')
			assert C.vmd_test_plugin_source_prompt_seen()
			assert !window.plugin_studio.open && window.plugin_studio.text == draft
			C.vmd_test_schedule_plugin_source_click(location.str, true)
			click_studio_button('plugin:error-details')
			assert C.vmd_test_plugin_source_prompt_seen()
			studio := window.plugin_studio
			assert studio.open && studio.path == path
			assert studio.text == os.read_file(path) or { panic(err) }
			editor := ui.code_editor_text_id(plugin_studio_editor)
			selection := desktop_text_selection(editor, studio.text)
			assert studio.text.runes()[selection.anchor..selection.caret].string() == '  throw new Error("installed failure");'
			assert app.source == original && !app.dirty()
			click_studio_button('plugin-studio:close')
			click_studio_button('plugin:error-close')
			assert app.plugin_failure == none
			println('PASS: Clicking the installed TypeScript error location preserves a cancelled draft, then opens the plugin at its mapped source line.')
			window.begin_web_import(os.getenv('VMD_TEST_VERIFICATION_URL'))
			wait_for_web_verification()
		})
	}

	fn wait_for_web_verification() {
		after_native_test(fn () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_web_verification()
				return
			}
			assert window.documents.len == 1
			assert window.current().status == .import_web_verification
			assert window.web_verification_url == os.getenv('VMD_TEST_VERIFICATION_URL')
			assert window.document_menus()[0].items.any(it.id == 'import-web-browser')
			assert window.workspace_menu_items().any(it.id == 'import-web-browser')
			println('PASS: HTTP 200 verification page offered a browser fallback without opening a Markdown tab.')
			window.begin_web_import(os.getenv('VMD_TEST_IMPORT_URL'))
			wait_for_web_import()
		})
	}

	fn wait_for_web_import() {
		after_native_test(fn () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_web_import()
				return
			}
			app := window.current()
			assert window.documents.len == 2, app.status_text()
			assert window.web_verification_url == ''
			assert app.mode == .edit && app.dirty() && app.path == ''
			assert app.title() == 'QuickJS Article'
			assert app.source.contains('## Notes') && app.source.contains('[relative reference](')
			assert app.source.contains('127.0.0.1:') && app.source.contains('/more)')
			assert !app.source.contains('Navigation') && !app.source.contains('<article>')
			println('PASS: A local HTTP article went through Defuddle in vjsx and opened as an unsaved editable tab.')
			url := os.getenv('VMD_TEST_IMAGE_URL')
			assert url in app.preview.image_urls, app.source
			assert url in window.remote_images.requested && window.remote_images.in_flight > 0
			assert url !in app.images
			os.write_file(os.getenv('VMD_TEST_IMAGE_GATE'), '') or { panic(err) }
			wait_for_remote_image(url)
		})
	}

	fn wait_for_remote_image(url string) {
		after_native_test(fn [url] () {
			window := unsafe { desktop }
			if url !in window.remote_images.completed {
				wait_for_remote_image(url)
				return
			}
			mut app := window.current()
			image := app.images[url] or { panic('The downloaded image is missing from the editor.') }
			assert image.width == 128 && image.height == 64
			layout := app.preview_layout(800)
			pictures := layout.items.filter(it.kind == .image && it.path == image.path)
			assert pictures.len > 0
			println('PASS: Remote image loaded in the background with the shared headers and appeared in the editor.')
			exit(0)
		})
	}

	fn check_native_edit_history() {
		handle := ui.native_window_handle()
		assert C.vmd_test_click_mode(handle, c'edit')
		mut app := (unsafe { desktop }).current()
		assert app.mode == .edit && !app.review.tracking && app.source == '- First'
		app.set_source_caret(app.source.len)
		app.prepare_visual_editor()
		ui.refresh()
		after_native_test(fn () {
			handle := ui.native_window_handle()
			app := (unsafe { desktop }).current()
			app.restore_visual_selection()
			C.vmd_test_press_text_key(handle, c'\r', 36, false)
			after_native_test(fn () {
				handle := ui.native_window_handle()
				app := (unsafe { desktop }).current()
				assert app.source == '- First\n- ' && app.current_blank() != none
				editor := native_text_view(app.visual_id()) or { panic('missing empty list item') }
				assert C.vmd_test_insert_text(handle, editor, c'中文🙂')
				after_native_test(check_native_edit_history_shortcuts)
			})
		})
	}

	fn check_native_edit_history_shortcuts() {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		assert app.source == '- First\n- 中文🙂'
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == '- First\n- ' && app.current_blank() != none
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == '- First' && app.source_caret() == '- First'.len
		C.vmd_test_press_command_key(handle, c'Z', 6, true)
		assert app.source == '- First\n- ' && app.current_blank() != none
		C.vmd_test_press_command_key(handle, c'Z', 6, true)
		assert app.source == '- First\n- 中文🙂' && app.source_caret() == app.source.len
		assert os.read_file(app.path) or { panic(err) } == '- First'
		println('PASS: Native Command-Z and Command-Shift-Z undo and redo ordinary Edit across list continuation and Unicode input.')
		exit(0)
	}

	fn check_native_edit_chrome() {
		handle := ui.native_window_handle()
		mut app := (unsafe { desktop }).current()
		assert ui.text('status') == app.footer_status()
		app.set_source_caret('# Heading'.len)
		assert C.vmd_test_click_mode(handle, c'edit')
		after_native_test(fn () {
			window := unsafe { desktop }
			app := window.current()
			id := app.visual_id()
			editor := native_text_view(id) or { panic('missing heading editor') }
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c'字')
			assert app.visual_text() == 'Heading字'
			assert app.source_caret() == '# Heading字'.len
			assert window.edit_chrome_pending && window.edit_chrome.outline
			after_native_test(fn () { check_native_edit_chrome_update(20) })
		})
	}

	fn check_native_edit_chrome_update(retries int) {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		view := macos.msg_id(macos.Id(handle), 'contentView')
		heading := find_native_view(view, 'heading:0', false) or { panic('missing outline row') }
		if macos.utf8_string(macos.msg_id(heading, 'accessibilityLabel')) != 'Heading字'
			|| ui.text('status') != tr(.unsaved) {
			assert retries > 0, 'The deferred outline or unsaved indicator did not update.'
			after_native_test(fn [retries] () { check_native_edit_chrome_update(retries - 1) })
			return
		}
		C.vmd_test_press_text_key(handle, c'\r', 36, false)
		after_native_test(fn () {
			handle := ui.native_window_handle()
			app := (unsafe { desktop }).current()
			editor := native_text_view(app.visual_id()) or { panic('missing paragraph editor') }
			assert C.vmd_test_insert_text(handle, editor, c'正文')
			assert app.source.starts_with('# Heading字\n\n正文')
			assert app.visual_text() == '正文'
			assert app.source_caret() == '# Heading字\n\n正文'.len
			assert app.visual.metrics.caret_rows.len == 1
			after_native_test(check_native_wrapped_paragraph)
		})
	}

	fn check_native_wrapped_paragraph() {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		editor := native_text_view(app.visual_id()) or { panic('missing paragraph editor after insertion') }
		tail := ' wrapped prose'.repeat(24)
		assert C.vmd_test_insert_text(handle, editor, &char(tail.str))
		assert app.visual_text() == '正文' + tail
		assert app.visual.metrics.caret_rows.len > 1
		assert app.source_caret() == '# Heading字\n\n正文'.len + tail.len
		assert app.source.ends_with('\n\nBody.\n')
		println('PASS: Native edit updates the heading and footer, then types and wraps in a new paragraph.')
		exit(0)
	}

	fn check_native_reader_scroll() {
		mut app := (unsafe { desktop }).current()
		assert app.uses_reader_pages()
		pages := app.reader_pages.pages.len
		assert pages > 60
		assert app.reader_pages.cache.len < 10
		assert app.reader_layout == none
		ui.scroll_to_offset(outline_scroll_id, 250 * outline_row_height)
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			assert ui.scroll_offset(outline_scroll_id) > 6000
			assert C.vmd_test_press_search_result(ui.native_window_handle(), c'heading:255')
			assert app.selected == 255
			ui.scroll_to_offset(outline_scroll_id, 0)
			println('PASS: Native outline scroll mounts the distant heading and it remains clickable.')
			advance_native_reader(1)
		})
	}

	fn advance_native_reader(step int) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		scroll := ui.text_view_scroll_id(preview_id)
		ui.scroll_to_offset(scroll, frame.height * f64(step) * 0.8)
		app.track_preview_scroll()
		after_native_test(fn [step] () {
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			assert app.preview_mount_y > 0
			layout := app.reader_display_layout(frame)
			visible := reader_viewport(layout, app.preview_y, frame.height)
			assert visible.items.any(it.kind == .text && it.frame.y >= app.preview_y
				&& it.frame.y < app.preview_y + frame.height)
			assert app.reader_layout == none
			assert app.reader_pages.weight <= reader_cache_budget
			if step < 10 {
				advance_native_reader(step + 1)
				return
			}
			app.select_heading(app.preview.headings.len - 1)
			after_native_test(fn () {
				mut app := (unsafe { desktop }).current()
				frame := app.content_frame(ui.bounds())
				last := app.preview.headings.last().range
				layout := app.reader_display_layout(frame)
				line := layout.range_rect(last.start, last.end) or { panic('Missing last heading') }
				assert line.y >= app.preview_y - 1 && line.y < app.preview_y + frame.height
				assert app.reader_pages.cache.len < app.reader_pages.pages.len / 2
				app.select_heading(0)
				ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), 0)
				app.track_preview_scroll()
				after_native_test(check_native_reader_footnote)
			})
		})
	}

	fn check_native_reader_footnote() {
		mut app := (unsafe { desktop }).current()
		scroll := ui.text_view_scroll_id(preview_id)
		assert ui.scroll_offset(scroll) < 1
		app.navigate_anchor('#fn-1')
		after_native_test(fn [scroll] () {
			assert ui.scroll_offset(scroll) > 1000
			on_action('back')
			after_native_test(fn [scroll] () {
				assert ui.scroll_offset(scroll) < 1
				println('Native reader scrolling, prefetch, distant outline jump and footnote return passed.')
				exit(0)
			})
		})
	}

	const semantic_original = '海底光缆承载全球互联网流量。'
	const semantic_saved = '维护良好的**海底光缆**承载全球互联网流量。'

	fn check_native_workspace_semantic() {
		handle := ui.native_window_handle()
		assert C.vmd_test_click_mode(handle, c'preview')
		assert C.vmd_test_press_search_result(handle, c'workspace-search-open')
		after_native_test(fn () {
			handle := ui.native_window_handle()
			assert C.vmd_test_press_search_result(handle, c'workspace-search-semantic')
			assert C.vmd_test_type_search(handle, c'Submarine cables carry international internet traffic')
			if os.getenv('VMD_TEST_MODEL_PICKER') != '' {
				assert C.vmd_test_press_search_result(handle, c'settings')
				after_native_test(fn () {
					select_native_semantic_model(os.getenv('VMD_TEST_MODEL_PICKER'))
					wait_native_index_activity(180)
				})
				return
			}
			wait_native_semantic(.initial, 180)
		})
	}

	fn select_native_semantic_model(path string) {
		window := unsafe { desktop }
		assert window.settings_open
		expected := os.real_path(path)
		folder := os.dir(expected)
		name := os.file_name(expected)
		handle := ui.native_window_handle()
		assert C.vmd_test_choose_semantic_model(handle, &char(folder.str), &char(name.str))
		assert window.settings_model == expected
		assert C.vmd_test_press_search_result(handle, c'settings-close')
	}

	fn wait_native_index_activity(tries int) {
		window := unsafe { desktop }
		assert window.search.visible && window.search.query == 'Submarine cables carry international internet traffic'
		if !C.vmd_test_has_index_progress(ui.native_window_handle()) {
			assert tries > 0, 'Index progress was not displayed in the native footer'
			after_native_test(fn [tries] () {
				wait_native_index_activity(tries - 1)
			})
			return
		}
		assert window.search.running
		wait_native_semantic(.initial, 240)
	}

	fn wait_native_reused_semantic_index(index WorkspaceSemanticIndex, tries int) {
		window := unsafe { desktop }
		if window.search.running || window.search.result.hits.len == 0 {
			assert tries > 0, 'The retained query did not run with the relocated model'
			after_native_test(fn [index, tries] () {
				wait_native_reused_semantic_index(index, tries - 1)
			})
			return
		}
		assert window.search.semantic_index.key == index.key
		assert window.search.semantic_index.model_path != index.model_path
		assert window.search.semantic_index.stamp == index.stamp
		assert window.search.result.hits[0].text == semantic_original
		println('PASS: Native model settings, footer indexing progress, queued query and index reuse after model relocation.')
		start_native_semantic_repeated_query(0)
	}

	const native_semantic_repeated_queries = [
		'Undersea cables carry internet traffic',
		'海底光缆承载什么流量？',
		'Global internet traffic over submarine cables',
		'海底光缆和全球互联网流量',
	]

	fn start_native_semantic_repeated_query(step int) {
		query := native_semantic_repeated_queries[step]
		assert C.vmd_test_type_search(ui.native_window_handle(), &char(query.str))
		wait_native_semantic_repeated_query(step, 180)
	}

	fn wait_native_semantic_repeated_query(step int, tries int) {
		window := unsafe { desktop }
		if window.search.query != native_semantic_repeated_queries[step] || window.search.running
			|| window.search.result.hits.len == 0 {
			assert tries > 0, window.search.result.detail
			after_native_test(fn [step, tries] () {
				wait_native_semantic_repeated_query(step, tries - 1)
			})
			return
		}
		assert window.search.result.hits[0].text == semantic_original
		match step {
			0 {
				ui.after(6.0, fn () {
					start_native_semantic_repeated_query(1)
				})
			}
			1 {
				ui.after(f64(semantic_session_idle_ms) / 1000.0 + 0.5, fn () {
					start_native_semantic_repeated_query(2)
				})
			}
			2 {
				assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-close')
				after_native_test(fn () {
					assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-open')
					after_native_test(fn () {
						start_native_semantic_repeated_query(3)
					})
				})
			}
			else {
				println('PASS: Native semantic search returns the correct hits between queries, after idling, and after reopening the search panel.')
				assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-hit:0')
				after_native_test(check_native_semantic_read_and_save)
			}
		}
	}

	enum NativeSemanticPhase {
		initial
		saved
		renamed
		deleted
	}

	fn wait_native_semantic(phase NativeSemanticPhase, tries int) {
		window := unsafe { desktop }
		hits := window.search.result.hits
		ready := match phase {
			.initial {
				hits.len > 0 && hits[0].label == '资料/光缆.md' && hits[0].text == semantic_original
			}
			.saved {
				hits.len > 0 && hits[0].label == '资料/光缆.md' && hits[0].line == 3 && hits[0].text == semantic_saved
			}
			.renamed {
				hits.len > 0 && hits[0].label == '归档 光缆.md' && hits.all(it.label != '资料/光缆.md')
			}
			.deleted { hits.len > 0 && hits.all(it.label == 'Recipes.md') }
		}
		if window.search.running || !ready {
			assert tries > 0, '${phase}: ${window.search.result.detail}; ${hits.map(it.label + ' ' + it.text)}'
			after_native_test(fn [phase, tries] () {
				wait_native_semantic(phase, tries - 1)
			})
			return
		}
		assert window.search.result.detail == ''
		handle := ui.native_window_handle()
		match phase {
			.initial {
				if moved := os.getenv_opt('VMD_TEST_MOVED_MODEL') {
					index := window.search.semantic_index
					assert C.vmd_test_press_search_result(handle, c'settings')
					after_native_test(fn [moved, index] () {
						select_native_semantic_model(moved)
						wait_native_reused_semantic_index(index, 180)
					})
					return
				}
				start_native_semantic_repeated_query(0)
			}
			.saved {
				// Rename while results are open. Verify they update without entering a query again.
				root := window.directory.root
				os.mv(os.join_path(root, '资料', '光缆.md'), os.join_path(root, '归档 光缆.md')) or { panic(err) }
				wait_native_semantic(.renamed, 180)
			}
			.renamed {
				assert C.vmd_test_press_search_result(handle, c'workspace-search-hit:0')
				after_native_test(check_native_semantic_edit_and_delete)
			}
			.deleted {
				println('PASS: macOS workspace semantic search uses a real model, updates after save/rename/delete, and highlights the correct passage in Read and Edit.')
				exit(0)
			}
		}
	}

	fn check_native_semantic_read_and_save() {
		window := unsafe { desktop }
		app := window.current()
		handle := ui.native_window_handle()
		assert !window.search.visible && app.mode == .preview && app.title() == '光缆.md'
		range := app.search_highlight or { panic('missing Read semantic highlight') }
		assert app.preview.doc.text[range.start..range.end] == semantic_original
		assert_native_semantic_paint()
		assert C.vmd_test_click_mode(handle, c'source')
		after_native_test(fn () {
			handle := ui.native_window_handle()
			mut app := (unsafe { desktop }).current()
			id := app.editor_text_id()
			editor := native_text_view(id) or { panic('missing source field') }
			ui.text_area_set_selection(id, 0, app.source.runes().len)
			source := '维护记录\n\n' + semantic_saved + '\n'
			assert C.vmd_test_insert_text(handle, editor, &char(source.str))
			assert app.dirty()
			stamp := (unsafe { desktop }).search.semantic_index.stamp
			on_action('save')
			assert !app.dirty()
			assert os.read_file(app.path) or { panic(err) } == source
			assert C.vmd_test_click_mode(handle, c'edit')
			wait_native_semantic_closed(stamp, .saved, 180)
		})
	}

	fn check_native_semantic_edit_and_delete() {
		window := unsafe { desktop }
		app := window.current()
		assert !window.search.visible && app.mode == .edit && app.title() == '归档 光缆.md'
		range := app.search_highlight or { panic('missing Edit semantic highlight') }
		assert app.preview.doc.text[range.start..range.end] == '维护良好的海底光缆承载全球互联网流量。'
		assert_native_semantic_paint()
		assert app.editor_selection.anchor == '维护记录\n\n'.runes().len
		// Wait for the index to change while the panel is closed, then reopen it.
		stamp := window.search.semantic_index.stamp
		os.rm(app.path) or { panic(err) }
		wait_native_semantic_closed(stamp, .deleted, 180)
	}

	fn wait_native_semantic_closed(stamp string, phase NativeSemanticPhase, tries int) {
		window := unsafe { desktop }
		assert !window.search.visible
		if window.search.semantic_index.stamp == stamp {
			assert tries > 0, '${phase} was not indexed in the background'
			after_native_test(fn [stamp, phase, tries] () {
				wait_native_semantic_closed(stamp, phase, tries - 1)
			})
			return
		}
		C.vmd_test_search_shortcut(ui.native_window_handle())
		wait_native_semantic(phase, 180)
	}

	fn assert_native_semantic_paint() {
		id := ui.text_view_scroll_id(preview_id)
		assert C.vmd_test_document_search_highlight(ui.native_window_handle(), &char(id.str),
			workspace_match_background(desktop_is_dark()))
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
		// Results can arrive before the native overlay mounts its clickable rows.
		if window.search.running || window.search.result.hits.len < 3
			|| !C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-hit:1') {
			assert tries > 0, 'The second search result was not clickable after reopening with the keyboard.'
			after_native_test(fn [tries] () {
				open_native_source_search_hit(tries - 1)
			})
			return
		}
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
		assert window.search.result.hits[0].text.len > 1000
		assert C.vmd_test_search_result_has_no_tooltip(handle)
		generation := window.search.generation
		assert C.vmd_test_press_search_result(handle, c'workspace-search-text')
		assert window.search.generation == generation
		assert C.vmd_test_search_result_has_no_tooltip(handle)
		assert C.vmd_test_press_search_result(handle, c'workspace-search-semantic')
		assert C.vmd_test_press_search_result(handle, c'workspace-search-text')
		assert window.search.query == '队列'
		after_native_test(fn () {
			verify_native_search_after_mode_switch(80)
		})
	}

	fn verify_native_search_after_mode_switch(tries int) {
		window := unsafe { desktop }
		handle := ui.native_window_handle()
		if window.search.running || !C.vmd_test_search_result_has_no_tooltip(handle) {
			assert tries > 0, 'The text search should remount its results without a native tooltip.'
			after_native_test(fn [tries] () {
				verify_native_search_after_mode_switch(tries - 1)
			})
			return
		}
		assert !window.search.semantic && window.search.result.hits.len >= 90
		println('PASS: Long results remain usable without native tooltips after switching to Text Search.')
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

	fn check_native_tree_double_click() {
		mut window := unsafe { desktop }
		root := os.dir(os.real_path(os.args[1]))
		path := os.join_path(root, 'Notes', 'Nested.md')
		assert window.directory.root == root && !window.directory.workspace
		assert window.documents.len == 1
		assert window.handle_directory_action(ui.tree_view_toggle_action(directory_tree_id,
			os.dir(path)))
		after_native_test(fn [root, path] () {
			row := ui.tree_view_row_action(directory_tree_id, path)
			assert C.vmd_test_double_click_tree_row(ui.native_window_handle(), &char(row.str))
			after_native_test(fn [root, path] () {
				window := unsafe { desktop }
				assert window.current().path == path
				assert window.directory.root == root
				assert ui.tree_view_selected_ids(window.directory.nodes) == [path]
				assert window.documents.len == 2
				row := ui.tree_view_row_action(directory_tree_id, path)
				assert C.vmd_test_double_click_tree_row(ui.native_window_handle(), &char(row.str))
				after_native_test(fn [root, path] () {
					window := unsafe { desktop }
					assert window.current().path == path
					assert window.directory.root == root
					assert window.documents.len == 2
					println('PASS: Native tree double-click preserves the root and opens only one tab.')
					exit(0)
				})
			})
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
		assert C.vmd_test_download_cli(english), 'The localized application menu must open the CLI release assets.'
		// Start somewhere other than Read so the shortcut has to switch modes.
		mode := if english { 'source' } else { 'edit' }
		assert C.vmd_test_click_mode(handle, &char(mode.str))
		window := unsafe { desktop }
		assert window.current().mode == if english { DesktopMode.source } else { DesktopMode.edit }
		C.vmd_test_press_command(handle, c'2', 19)
		assert window.current().mode == .preview, 'Command-2 must enter Read mode.'
		on_action('settings')
		assert window.settings_open
		model := window.settings_model
		assert C.vmd_test_download_model(handle, english), 'The model download link must open the Hugging Face file directory.'
		assert window.settings_open && window.settings_model == model
		assert C.vmd_test_click_studio_button(handle, c'settings-close')
		language := if english { 'English' } else { 'Simplified Chinese' }
		println('PASS: ${language} footer, View menu, Command-2, CLI downloads and model downloads.')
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
		ui.text_area_set_selection(app.visual_id(), 0, 2)
		after_native_test(fn [path, original, caret, selection] () {
			app := (unsafe { desktop }).current()
			view := macos.msg_id(macos.Id(ui.native_window_handle()), 'contentView')
			assert find_native_view(view, 'selection-actions', false) != none
			location, _ := ui.code_editor_selection_to_native(app.visual_text(), selection)
			ui.text_area_set_caret(app.visual_id(), location)
			after_native_test(fn [path, original, caret] () {
				check_native_collapsed_selection_and_edit(path, original, caret)
			})
		})
	}

	fn check_native_collapsed_selection_and_edit(path string, original string, caret int) {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		view := macos.msg_id(macos.Id(handle), 'contentView')
		assert find_native_view(view, 'selection-actions', false) == none
		editor := native_text_view(app.visual_id()) or { panic('missing rendered editor') }
		assert C.vmd_test_mark_text(editor, c'zi')
		assert visual_has_marked_text()
		assert ui.text(app.visual_id()) == '中文写作🙂zi'
		assert app.source == original
		after_native_test(fn [path, original, caret] () {
			check_native_commit_marked_text(path, original, caret)
		})
	}

	fn check_native_commit_marked_text(path string, original string, caret int) {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		assert visual_has_marked_text() && app.source == original
		editor := native_text_view(app.visual_id()) or { panic('missing marked-text editor') }
		assert C.vmd_test_insert_text(handle, editor, c'字')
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
		assert app.visual.history.undo.len > 0, 'Rendered editor has no undo action.'
		assert macos.msg_id(macos.Id(handle), 'firstResponder') == editor
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == original, 'Undo left the paragraph as ${app.visual_text()}. Native text is ${ui.text(app.visual_id())}.'
		assert app.source_caret() == caret, 'Undo put the caret at ${app.source_caret()} instead of ${caret}.'
		assert app.visual_text() == '中文写作🙂'
		assert ui.text(app.visual_id()) == app.visual_text()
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

	fn advance_native_block_edit(step int, retries int) {
		handle := ui.native_window_handle()
		app := unsafe { desktop }.current()
		id := app.visual_id()
		if ui.focused_text_area_id() != id {
			assert retries > 0, 'The rendered block editor did not receive keyboard focus.'
			after_native_test(fn [step, retries] () { advance_native_block_edit(step, retries - 1) })
			return
		}
		editor := native_text_view(id) or { panic('missing rendered block editor') }
		match step {
			0 {
				assert C.vmd_test_insert_text(handle, editor, c'```v')
			}
			2 {
				assert C.vmd_test_insert_text(handle, editor, c'x := 1')
			}
			5 {
				assert C.vmd_test_insert_text(handle, editor, c'正文')
			}
			else { C.vmd_test_press_text_key(handle, c'\r', 36, false) }
		}
		if step == 1 {
			blank := app.current_blank() or { panic('missing empty code field') }
			assert blank.kind == .code_block
		} else if step == 3 {
			assert app.visual_text() == 'x := 1\n'
		} else if step == 4 {
			blank := app.current_blank() or { panic('missing body field after the fence') }
			assert blank.kind == .paragraph
		} else if step == 5 {
			assert app.source == '```v\nx := 1\n```\n\n正文'
			println('Native fence entry, continuation, exit, and following text passed.')
			exit(0)
		}
		after_native_test(fn [step] () { advance_native_block_edit(step + 1, 50) })
	}

	fn check_native_block_keys() {
		mut app := unsafe { desktop }.current()
		app.set_source_caret(app.source.len)
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		steps := if os.getenv('VMD_TEST_CASE') == 'heading-tab' {
			['# Heading\n\n', '# Heading\n\n', '# Heading\n\nBody']
		} else {
			['# Heading\n\n\tfirst', '# Heading\n\n\tfirst\n\tBody', '# Heading\n\n\tfirst\n\tBody',
				'# Heading\n\n\tfirst\n\tBody\n\n', '# Heading\n\n\tfirst\n\tBody\n\nBody']
		}
		after_native_test(fn [steps] () {
			advance_native_block_keys(steps, 0, 50)
		})
	}

	fn advance_native_block_keys(steps []string, step int, retries int) {
		app := unsafe { desktop }.current()
		id := app.visual_id()
		if ui.focused_text_area_id() != id {
			assert retries > 0, 'The rendered editor did not receive keyboard focus.'
			after_native_test(fn [steps, step, retries] () {
				advance_native_block_keys(steps, step, retries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		heading := steps.len == 3
		if step == steps.len - 1 || (!heading && step == 1) {
			editor := native_text_view(id) or { panic('missing rendered text editor') }
			assert C.vmd_test_insert_text(handle, editor, c'Body')
		} else if heading && step == 1 {
			C.vmd_test_press_text_key(handle, c'\t', 48, false)
			assert ui.text(id) == ''
		} else {
			C.vmd_test_press_text_key(handle, c'\r', 36, false)
		}
		assert app.source == steps[step]
		if step == steps.len - 1 {
			assert app.preview.visual_blocks.last().kind == .paragraph
			assert app.source_caret() == app.source.len
			println('PASS: Native rendered block keys (${os.getenv('VMD_TEST_CASE')}).')
			exit(0)
		}
		after_native_test(fn [steps, step] () {
			advance_native_block_keys(steps, step + 1, 50)
		})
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
