module main

$if desktop_ui_test ? {
	import os
	import ui

	enum PinyinPassageShape {
		line
		paragraph
		page
	}

	struct PinyinPassageRound {
		fixture PinyinCommandFixture
		shape PinyinPassageShape
		index int
		range ui.TextViewRange
		anchor int
		end int
		expected string
	}

	fn prepare_pinyin_passage(folder string, index int) {
		shape := [PinyinPassageShape.line, .paragraph, .page][index / 2]
		prefix := '核对🙂`KEEP` 左侧保留。'
		suffix := '右侧保留`TAIL`及中文。\n'
		between := match shape {
			.line { '需要替换的中文和 `SUM(A1)` 数据。'.repeat(12) }
			.paragraph { '跨段选择甲 `SUM(A1)`。\n\n跨段选择乙 `FUNC`。' }
			.page { '跨页选择中文与 `SUM(A1)` 及需要替换的数据。\n\n'.repeat(36) + '最后一段和 `FUNC`。' }
		}
		source := prefix + between + suffix
		path := os.join_path(folder, '拼音替换-${shape}-${index}.md')
		os.write_file(path, source) or { panic(err) }
		mut window := unsafe { desktop }
		window.open_tab(path) or { panic(err) }
		window.restore_active()
		mut doc := window.current()
		doc.switch_mode(.edit)
		if doc.paged != (shape == .page) {
			window.page_action('paper:toggle') or { panic(err) }
		}
		C.vmd_test_document_width(ui.native_window_handle(), 550)
		start := doc.preview.doc.text.index(if shape == .line { '需要替换的中文' } else { '跨${if shape == .page { '页' } else { '段' }}选择' }) or { panic('Start fixture') }
		end := doc.preview.doc.text.index('右侧保留') or { panic('End fixture') }
		round := PinyinPassageRound{
			fixture: PinyinCommandFixture{ id: doc.id, path: path, saved: source }
			shape: shape
			index: index
			range: ui.TextViewRange{ start: start, end: end }
			anchor: if index % 2 == 0 { start } else { end }
			end: if index % 2 == 0 { end } else { start }
			expected: prefix + '你好' + suffix
		}
		after_pinyin_command(fn [round] () { select_pinyin_passage(round) })
	}

	fn select_pinyin_passage(round PinyinPassageRound) {
		mut doc := (unsafe { desktop }).current()
		frame := doc.content_frame(ui.bounds())
		layout := doc.reader_display_layout(frame)
		first := layout.range_rect(round.range.start, round.range.start + '需'.len) or { panic('Missing first span') }
		last := layout.range_rect(round.range.end - '。'.len, round.range.end) or { panic('Missing last span') }
		assert last.y > first.y
		if round.shape == .page {
			assert doc.sheets.count > 1 && last.y - first.y > doc.sheets.height
		}
		assert doc.preview.doc.text[round.range.start..round.range.end].contains('SUM(A1)')
		doc.visual.selection = VisualSelection{ anchor: round.anchor, end: round.end, dragged: true }
		doc.finish_visual_drag()
		after_pinyin_command(fn [round] () {
			assert_pinyin_passage_selection(round)
			C.vmd_test_type_pinyin()
			after_pinyin_command(fn [round] () {
				assert_pinyin_command_document(round.fixture, round.fixture.saved, .edit)
				assert visual_has_marked_text(), '${round.shape}: selected passage does not accept native Pinyin'
				C.vmd_test_pinyin_switch_app()
				after_pinyin_command(fn [round] () { check_pinyin_passage_focus_loss(round, 20) })
			})
		})
	}

	fn check_pinyin_passage_focus_loss(round PinyinPassageRound, attempts int) {
		if !C.vmd_test_pinyin_other_app_is_active() {
			assert attempts > 0, 'Cmd-Tab did not activate another app'
			if attempts == 10 {
				C.vmd_test_pinyin_switch_app()
			}
			if attempts == 5 {
				println('Test focus: Cmd-Tab was not delivered; activating Finder through AppKit.')
				assert C.vmd_test_pinyin_activate_finder()
			}
			after_native_test(fn [round, attempts] () { check_pinyin_passage_focus_loss(round, attempts - 1) })
			return
		}
		assert_pinyin_inactive_document(round.fixture, round.fixture.saved)
		C.vmd_test_pinyin_switch_app()
		after_pinyin_command(fn [round] () { finish_pinyin_passage_input(round, 20) })
	}

	fn assert_pinyin_passage_selection(round PinyinPassageRound) {
		doc := (unsafe { desktop }).current()
		range := doc.rendered_selection() or { panic('No restored selection for ${round.shape}') }
		assert range == round.range, 'Incorrect restored selection for ${round.shape}'
		if doc.visual.selection.range() != none {
			assert doc.visual.selection.anchor == round.anchor && doc.visual.selection.end == round.end
		}
	}

	fn finish_pinyin_passage_input(round PinyinPassageRound, attempts int) {
		handle := ui.native_window_handle()
		if !C.vmd_test_pinyin_window_has_focus(handle) {
			assert attempts > 0, 'Cmd-Tab did not return to the document'
			if attempts == 10 && C.vmd_test_pinyin_other_app_is_active() {
				C.vmd_test_pinyin_switch_app()
			}
			if attempts == 5 {
				println('Test focus: Cmd-Tab did not return to the test window; restoring focus through AppKit.')
				C.vmd_test_window_ready(handle)
			}
			after_native_test(fn [round, attempts] () { finish_pinyin_passage_input(round, attempts - 1) })
			return
		}
		if os.getenv('VMD_TEST_PINYIN_RESET') == '1' {
			assert !C.vmd_test_pinyin_is_selected()
			assert !visual_has_marked_text()
			app := (unsafe { desktop }).current()
			assert_dirty_tab_state(app, round.fixture.saved)
			assert app.visual.history.undo.len == 0
			assert_pinyin_passage_selection(round)
			println('PASS: Input source reset preserved the passage.')
			exit(0)
		}
		assert_pinyin_command_document(round.fixture, round.fixture.saved, .edit)
		assert visual_has_marked_text()
		if round.index % 2 == 0 {
			C.vmd_test_pinyin_escape()
			after_pinyin_command(fn [round] () {
				app := (unsafe { desktop }).current()
				assert_pinyin_command_document(round.fixture, round.fixture.saved, .edit)
				assert !visual_has_marked_text() && app.visual.history.undo.len == 0
				assert_pinyin_passage_selection(round)
				next_pinyin_passage(round)
			})
		} else {
			C.vmd_test_ime_key(49, 0)
			after_pinyin_command(fn [round] () {
				app := (unsafe { desktop }).current()
				if app.status == .passage_candidate_closed {
					assert_pinyin_command_document(round.fixture, round.fixture.saved, .edit)
					assert app.visual.history.undo.len == 0
					assert_pinyin_passage_selection(round)
					assert !visual_has_marked_text()
					println('PASS: ${round.shape}, retained the original selection when macOS returned raw Pinyin.')
					C.vmd_test_type_pinyin()
					after_pinyin_command(fn [round] () {
						assert visual_has_marked_text()
						C.vmd_test_ime_key(49, 0)
						after_pinyin_command(fn [round] () { assert_pinyin_passage_commit(round) })
					})
				} else {
					assert_pinyin_passage_commit(round)
				}
			})
		}
	}

	fn assert_pinyin_passage_commit(round PinyinPassageRound) {
		app := (unsafe { desktop }).current()
		assert app.source == round.expected, 'Commit did not replace the passage (marked=${visual_has_marked_text()}, focus=${ui.focused_text_area_id()}, status=${app.status})'
		assert_pinyin_command_document(round.fixture, round.expected, .edit)
		assert !visual_has_marked_text() && app.visual.history.undo.len == 1
		assert app.rendered_selection() == none
		C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
		after_pinyin_command(fn [round] () { undo_pinyin_passage(round) })
	}

	fn undo_pinyin_passage(round PinyinPassageRound) {
		assert_pinyin_command_document(round.fixture, round.fixture.saved, .edit)
		assert_pinyin_passage_selection(round)
		C.vmd_test_press_command_key(ui.native_window_handle(), c'Z', 6, true)
		after_pinyin_command(fn [round] () {
			assert (unsafe { desktop }).current().source == round.expected,
				'Redo did not restore the replacement (focus=${ui.focused_text_area_id()})'
			assert_pinyin_command_document(round.fixture, round.expected, .edit)
			assert (unsafe { desktop }).current().rendered_selection() == none
			assert !visual_has_marked_text()
			C.vmd_test_press_command(ui.native_window_handle(), c's', 1)
			after_pinyin_command(fn [round] () {
				assert_pinyin_command_document(PinyinCommandFixture{ ...round.fixture, saved: round.expected },
					round.expected, .edit)
				next_pinyin_passage(round)
			})
		})
	}

	fn next_pinyin_passage(round PinyinPassageRound) {
		println('PASS: Pinyin replacement, ${round.shape}, ${if round.index % 2 == 0 { "Escape" } else { "commit, Undo, Redo and Save" }}.')
		if round.index == 5 {
			assert C.vmd_test_pinyin_activate_finder()
			assert C.vmd_test_pinyin_activate_finder()
			after_pinyin_command(fn () {
				assert C.vmd_test_pinyin_finder_is_active()
				C.vmd_test_restore_input_source()
				exit(0)
			})
		} else {
			prepare_pinyin_passage(os.dir(round.fixture.path), round.index + 1)
		}
	}
}
