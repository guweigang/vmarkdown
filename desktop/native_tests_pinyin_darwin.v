module main

$if desktop_ui_test ? {
	import os
	import ui

	#flag darwin -framework Carbon

	fn C.vmd_test_select_pinyin() bool
	fn C.vmd_test_pinyin_is_selected() bool
	fn C.vmd_test_ime_key(u16, u64)
	fn C.vmd_test_type_pinyin()
	fn C.vmd_test_type_split_pinyin(bool, bool)
	fn C.vmd_test_ime_click_view(voidptr, &char) bool
	fn C.vmd_test_ime_watch_for_modal(voidptr)
	fn C.vmd_test_type_shijie()
	fn C.vmd_test_type_zhongguo()
	fn C.vmd_test_observe_pinyin_escape(voidptr)
	fn C.vmd_test_pinyin_escape()
	fn C.vmd_test_log_pinyin_escape(voidptr)
	fn C.vmd_test_pinyin_window_has_focus(voidptr) bool
	fn C.vmd_test_pinyin_activate_finder() bool
	fn C.vmd_test_pinyin_finder_is_active() bool
	fn C.vmd_test_pinyin_other_app_is_active() bool
	fn C.vmd_test_pinyin_switch_app()
	fn C.vmd_test_restore_input_source()

	enum PinyinTestPhase {
		start
		composing
		clicked_during_composition
		cycled_during_composition
		cancelled
		switched
		returned
		ready_to_commit
		committed
		undone
		redone
		other_tab
		other_tab_composing
		other_tab_cancelled
		settled_commit_return
		settled_commit_undone
		settled_commit_composing
		settled_commit
	}

	fn check_native_pinyin() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_pinyin)
			return
		}
		mut window := unsafe { desktop }
		mut first := window.current()
		first.switch_mode(.edit)
		path := os.join_path(os.dir(first.path), '另一个拼音测试文档.md')
		os.write_file(path, '另一标签保持原样。\n') or { panic(err) }
		window.open_tab(path) or { panic(err) }
		mut second := window.current()
		second.switch_mode(.edit)
		window.activate_tab(0)
		C.vmd_test_document_width(handle, 550)
		assert C.vmd_test_select_pinyin()
		queue_pinyin_test(.start)
	}

	struct PinyinCommandFixture {
		id    string
		path  string
		saved string
	}

	enum PinyinDocumentCommand {
		save
		close
		read_only_key
		read_only_button
		edit
	}

	fn check_native_pinyin_commands() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_pinyin_commands)
			return
		}
		mut window := unsafe { desktop }
		mut doc := window.current()
		doc.switch_mode(.edit)
		window.restore_active()
		fixture := PinyinCommandFixture{ id: doc.id, path: doc.path, saved: doc.original.text.clone() }
		assert C.vmd_test_select_pinyin()
		C.vmd_test_ime_watch_for_modal(handle)
		after_pinyin_command(fn [fixture] () { begin_pinyin_commands(fixture, fixture.saved) })
	}

	fn after_pinyin_command(callback fn ()) {
		after_native_test(fn [callback] () {
			after_native_test(fn [callback] () { after_native_test(callback) })
		})
	}

	fn begin_pinyin_commands(fixture PinyinCommandFixture, expected string) {
		doc := (unsafe { desktop }).current()
		assert_pinyin_command_document(fixture, expected, .edit)
		assert !visual_has_marked_text() && ui.text(doc.visual_id()) == doc.visual_text()
		ui.text_area_set_selection(doc.visual_id(), int(source_utf16_offsets(doc.visual_text()).last()), 0)
		C.vmd_test_type_pinyin()
		after_pinyin_command(fn [fixture, expected] () {
			doc := (unsafe { desktop }).current()
			assert visual_has_marked_text(), 'System Pinyin did not produce a marked candidate'
			check_pinyin_document_command(fixture, expected, ui.text(doc.visual_id()).clone(), 0)
		})
	}

	fn check_pinyin_document_command(fixture PinyinCommandFixture, expected string, candidate string, index int) {
		commands := [PinyinDocumentCommand.save, .close, .read_only_key, .read_only_button, .edit]
		doc := (unsafe { desktop }).current()
		if index > 0 {
			previous := commands[index - 1]
			assert doc.source == expected, '${previous} changed Markdown while Pinyin was marked: ${doc.source}'
			assert (os.read_file(fixture.path) or { panic(err) }) == fixture.saved, '${previous} wrote to disk with a marked candidate'
			assert visual_has_marked_text() && ui.text(doc.visual_id()) == candidate, '${previous} disturbed the marked candidate'
		}
		assert_pinyin_command_document(fixture, expected, .edit)
		if command := commands[index] {
			match command {
				.save { C.vmd_test_ime_key(1, 1 << 20) }
				.close { C.vmd_test_ime_key(13, 1 << 20) }
				.read_only_key { C.vmd_test_ime_key(19, 1 << 20) }
				.read_only_button { assert C.vmd_test_ime_click_view(ui.native_window_handle(), c'read-only') }
				.edit { C.vmd_test_ime_key(18, 1 << 20) }
			}
			after_pinyin_command(fn [fixture, expected, candidate, index] () {
				check_pinyin_document_command(fixture, expected, candidate, index + 1)
			})
			return
		}
		C.vmd_test_ime_key(53, 0)
		after_pinyin_command(fn [fixture, expected] () { finish_pinyin_document_commands(fixture, expected) })
	}

	fn finish_pinyin_document_commands(fixture PinyinCommandFixture, expected string) {
		assert_pinyin_command_document(fixture, expected, .edit)
		assert !visual_has_marked_text()
		assert_current_tab_state(fixture.id, expected, true)
		C.vmd_test_ime_key(19, 1 << 20)
		after_pinyin_command(fn [fixture, expected] () {
			assert_pinyin_command_document(fixture, expected, .edit)
			assert (unsafe { desktop }).current().read_only
			C.vmd_test_ime_key(19, 1 << 20)
			after_pinyin_command(fn [fixture, expected] () {
				assert_pinyin_command_document(fixture, expected, .edit)
				assert !(unsafe { desktop }).current().read_only
				if expected == fixture.saved {
					C.vmd_test_type_pinyin()
					after_pinyin_command(fn [fixture] () {
						assert visual_has_marked_text()
						C.vmd_test_ime_key(49, 0)
						committed := fixture.saved.trim_right('\n') + '你好\n'
						after_pinyin_command(fn [fixture, committed] () {
							begin_pinyin_commands(fixture, committed)
						})
					})
				} else {
					C.vmd_test_ime_key(1, 1 << 20)
					after_pinyin_command(fn [fixture, expected] () {
						assert_pinyin_command_document(PinyinCommandFixture{ ...fixture, saved: expected },
							expected, .edit)
						C.vmd_test_ime_key(13, 1 << 20)
						after_pinyin_command(fn [fixture, expected] () {
							assert (unsafe { desktop }).documents.all(it.id != fixture.id)
							assert (os.read_file(fixture.path) or { panic(err) }) == expected
							println('PASS: MacOS Pinyin with clean and dirty files. Save, Close and view shortcuts preserve the candidate without writing it or showing a dialog. After Escape, save and close keep the accepted text.')
							exit(0)
						})
					})
				}
			})
		})
	}

	fn assert_pinyin_command_document(fixture PinyinCommandFixture, expected string, mode DesktopMode) {
		doc := (unsafe { desktop }).current()
		assert C.vmd_test_pinyin_is_selected()
		assert doc.id == fixture.id && doc.mode == mode
		assert doc.original.text == fixture.saved
		assert_dirty_tab_state(doc, expected)
		assert C.vmd_test_document_is_edited(ui.native_window_handle()) == doc.dirty()
		assert (os.read_file(fixture.path) or { panic(err) }) == fixture.saved
	}

	enum PinyinEscapeAction {
		no_command
		save
		close
		read_only_button
		combined
	}

	const pinyin_escape_rounds = 20
	const pinyin_app_switch_rounds = 8

	fn check_native_pinyin_app_switch() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_pinyin_app_switch)
			return
		}
		mut window := unsafe { desktop }
		mut doc := window.current()
		doc.switch_mode(.edit)
		window.restore_active()
		fixture := PinyinCommandFixture{ id: doc.id, path: doc.path, saved: doc.original.text.clone() }
		C.vmd_test_observe_pinyin_escape(handle)
		C.vmd_test_ime_watch_for_modal(handle)
		test_case := os.getenv('VMD_TEST_CASE')
		// Establish Finder as the previous app. The switches with live
		// compositions below run through the system app switcher.
		assert C.vmd_test_pinyin_activate_finder()
		after_pinyin_command(fn [fixture, test_case] () {
			assert C.vmd_test_pinyin_finder_is_active()
			C.vmd_test_window_ready(ui.native_window_handle())
			after_pinyin_command(fn [fixture, test_case] () {
				assert C.vmd_test_pinyin_window_has_focus(ui.native_window_handle())
				assert C.vmd_test_select_pinyin()
				start_pinyin_rounds(fixture, test_case)
			})
		})
	}

	fn start_pinyin_rounds(fixture PinyinCommandFixture, test_case string) {
		after_pinyin_command(fn [fixture, test_case] () {
			match test_case {
				'system-pinyin-replace' { pinyin_replace_round(fixture, 0) }
				'system-pinyin-passage' { prepare_pinyin_passage(os.dir(fixture.path), 0) }
				'system-pinyin-resume' { pinyin_resume_round(fixture, 0) }
				else { pinyin_app_switch_round(fixture, 0, fixture.saved) }
			}
		})
	}

	struct PinyinReplaceRound {
		fixture  PinyinCommandFixture
		index    int
		baseline string
		prefix   string
		suffix   string
		start    int
		length   int
		undo_len int
		china    bool
	}

	fn pinyin_replace_round(fixture PinyinCommandFixture, index int) {
		doc := (unsafe { desktop }).current()
		assert C.vmd_test_pinyin_window_has_focus(ui.native_window_handle())
		assert_pinyin_command_document(fixture, fixture.saved, .edit)
		ui.focus(doc.visual_id())
		if index % 4 >= 2 {
			ui.text_area_set_selection(doc.visual_id(), int(source_utf16_offsets(doc.visual_text()).last()), 0)
			type_dirty_tab_text('。附记')
			after_pinyin_command(fn [fixture, index] () {
				select_pinyin_replacement(fixture, index, fixture.saved.trim_right('\n') + '。附记\n')
			})
		} else {
			select_pinyin_replacement(fixture, index, fixture.saved)
		}
	}

	fn select_pinyin_replacement(fixture PinyinCommandFixture, index int, baseline string) {
		doc := (unsafe { desktop }).current()
		assert_pinyin_command_document(fixture, baseline, .edit)
		prefix := '核对🙂'
		suffix_start := baseline.index('与交付日期') or { panic('Missing fixture suffix') }
		round := PinyinReplaceRound{
			fixture: fixture
			index: index
			baseline: baseline
			prefix: prefix
			suffix: baseline[suffix_start..].trim_right('\n')
			start: int(source_utf16_offsets(prefix).last())
			length: int(source_utf16_offsets(baseline[prefix.len..suffix_start]).last())
			undo_len: doc.visual.history.undo.len
			china: index % 4 >= 2
		}
		ui.text_area_set_selection(doc.visual_id(), round.start, round.length)
		after_native_test(fn [round] () {
			assert_pinyin_replacement_selection(round, 'before typing')
			C.vmd_test_type_split_pinyin(round.china, false)
			after_pinyin_command(fn [round] () {
				assert_pinyin_replacement_candidate(round, false)
				C.vmd_test_pinyin_switch_app()
				after_pinyin_command(fn [round] () {
					assert_pinyin_finder_document(round.fixture, round.baseline)
					C.vmd_test_pinyin_switch_app()
					after_native_test(fn [round] () { finish_pinyin_replacement_input(round, 10) })
				})
			})
		})
	}

	fn assert_pinyin_replacement_selection(round PinyinReplaceRound, phase string) {
		doc := (unsafe { desktop }).current()
		assert_current_tab_state(round.fixture.id, round.baseline, true)
		assert ui.text_area_caret(doc.visual_id()) == round.start &&
			ui.text_area_selection_length(doc.visual_id()) == round.length,
			'Incorrect replacement selection ${phase}: expected ${round.start}+${round.length}, got ${ui.text_area_caret(doc.visual_id())}+${ui.text_area_selection_length(doc.visual_id())}'
	}

	fn assert_pinyin_replacement_candidate(round PinyinReplaceRound, complete bool) {
		doc := (unsafe { desktop }).current()
		assert_pinyin_command_document(round.fixture, round.baseline, .edit)
		assert visual_has_marked_text()
		assert doc.visual.history.undo.len == round.undo_len
		syllables := if round.china {
			if complete { 'zhongguo' } else { 'zhong' }
		} else {
			if complete { 'nihao' } else { 'ni' }
		}
		live := ui.text(doc.visual_id())
		assert live.replace(' ', '') == round.prefix + syllables + round.suffix,
			'Wrong live replacement at round ${round.index + 1}: ${live}'
	}

	fn finish_pinyin_replacement_input(round PinyinReplaceRound, attempts int) {
		if !C.vmd_test_pinyin_window_has_focus(ui.native_window_handle()) {
			assert attempts > 0, 'Cmd-Tab did not return to MarkDocX'
			after_native_test(fn [round, attempts] () { finish_pinyin_replacement_input(round, attempts - 1) })
			return
		}
		if os.getenv('VMD_TEST_PINYIN_RESET') == '1' {
			assert_pinyin_reset(round.fixture, round.baseline)
			assert_pinyin_replacement_selection(round, 'after input source reset')
			println('PASS: Input source reset preserved the replacement selection.')
			exit(0)
		}
		assert_pinyin_replacement_candidate(round, false)
		C.vmd_test_type_split_pinyin(round.china, true)
		after_pinyin_command(fn [round] () {
			assert_pinyin_replacement_candidate(round, true)
			if round.index % 2 == 0 {
				C.vmd_test_pinyin_escape()
				after_pinyin_command(fn [round] () { verify_cancelled_pinyin_replacement(round) })
			} else {
				C.vmd_test_ime_key(49, 0)
				after_native_test(fn [round] () { verify_committed_pinyin_replacement(round) })
			}
		})
	}

	fn verify_cancelled_pinyin_replacement(round PinyinReplaceRound) {
		doc := (unsafe { desktop }).current()
		assert_pinyin_command_document(round.fixture, round.baseline, .edit)
		assert !visual_has_marked_text()
		assert doc.visual.history.undo.len == round.undo_len
		assert_pinyin_replacement_selection(round, 'after Escape')
		if round.index == 0 {
			C.vmd_test_ime_key(124, 0)
			after_native_test(fn [round] () { check_typing_after_pinyin_selection_collapses(round) })
		} else if round.baseline != round.fixture.saved {
			C.vmd_test_ime_key(6, 1 << 20)
			after_native_test(fn [round] () { next_pinyin_replace_round(round.fixture, round.index) })
		} else {
			next_pinyin_replace_round(round.fixture, round.index)
		}
	}

	fn check_typing_after_pinyin_selection_collapses(round PinyinReplaceRound) {
		doc := (unsafe { desktop }).current()
		caret := round.start + round.length
		assert ui.text_area_caret(doc.visual_id()) == caret
		assert ui.text_area_selection_length(doc.visual_id()) == 0
		type_dirty_tab_text('核验')
		expected := round.baseline[..round.baseline.len - round.suffix.len - 1] + '核验' + round.suffix + '\n'
		after_pinyin_command(fn [round, caret, expected] () {
			assert_pinyin_command_document(round.fixture, expected, .edit)
			C.vmd_test_ime_key(6, 1 << 20)
			after_native_test(fn [round, caret] () {
				doc := (unsafe { desktop }).current()
				assert ui.text_area_caret(doc.visual_id()) == caret
				assert ui.text_area_selection_length(doc.visual_id()) == 0
				next_pinyin_replace_round(round.fixture, round.index)
			})
		})
	}

	fn verify_committed_pinyin_replacement(round PinyinReplaceRound) {
		window := unsafe { desktop }
		doc := window.current()
		word := if round.china { '中国' } else { '你好' }
		expected := round.prefix + word + round.suffix + '\n'
		assert doc.source == expected && ui.text(doc.visual_id()) == expected.trim_right('\n')
		assert !visual_has_marked_text() && doc.visual.history.undo.len == round.undo_len + 1
		assert (os.read_file(round.fixture.path) or { panic(err) }) == round.fixture.saved
		if !window.edit_chrome_pending {
			assert_current_tab_state(round.fixture.id, expected, true)
		}
		C.vmd_test_ime_key(6, 1 << 20)
		after_native_test(fn [round, expected] () {
			assert_pinyin_command_document(round.fixture, round.baseline, .edit)
			assert_pinyin_replacement_selection(round, 'after Undo')
			C.vmd_test_ime_key(6, (1 << 20) | (1 << 17))
			after_native_test(fn [round, expected] () {
				doc := (unsafe { desktop }).current()
				assert_pinyin_command_document(round.fixture, expected, .edit)
				assert_current_tab_state(round.fixture.id, expected, true)
				assert ui.text_area_caret(doc.visual_id()) == round.start + 2
				assert ui.text_area_selection_length(doc.visual_id()) == 0
				C.vmd_test_ime_key(1, 1 << 20)
				after_pinyin_command(fn [round, expected] () {
					next_pinyin_replace_round(PinyinCommandFixture{ ...round.fixture, saved: expected }, round.index)
				})
			})
		})
	}

	fn next_pinyin_replace_round(fixture PinyinCommandFixture, index int) {
		assert_pinyin_command_document(fixture, fixture.saved, .edit)
		assert_current_tab_state(fixture.id, fixture.saved, true)
		if index + 1 == pinyin_app_switch_rounds {
			assert C.vmd_test_pinyin_activate_finder()
			after_pinyin_command(fn () {
				assert C.vmd_test_pinyin_finder_is_active()
				C.vmd_test_restore_input_source()
				println('PASS: ${pinyin_app_switch_rounds} real Pinyin replacement round trips. Escape and Undo restore the original selection; Redo replaces it once; Save writes the exact Markdown.')
				exit(0)
			})
		} else {
			pinyin_replace_round(fixture, index + 1)
		}
	}

	struct PinyinResumeRound {
		fixture  PinyinCommandFixture
		index    int
		baseline string
		undo_len int
		china    bool
	}

	fn pinyin_resume_round(fixture PinyinCommandFixture, index int) {
		doc := (unsafe { desktop }).current()
		assert C.vmd_test_pinyin_window_has_focus(ui.native_window_handle())
		assert_pinyin_command_document(fixture, fixture.saved, .edit)
		assert !visual_has_marked_text() && ui.text(doc.visual_id()) == doc.visual_text()
		ui.focus(doc.visual_id())
		ui.text_area_set_selection(doc.visual_id(), int(source_utf16_offsets(doc.visual_text()).last()), 0)
		if index % 2 == 1 {
			type_dirty_tab_text('前文')
			after_pinyin_command(fn [fixture, index] () {
				start_pinyin_resume(fixture, index, fixture.saved.trim_right('\n') + '前文\n')
			})
		} else {
			start_pinyin_resume(fixture, index, fixture.saved)
		}
	}

	fn start_pinyin_resume(fixture PinyinCommandFixture, index int, baseline string) {
		doc := (unsafe { desktop }).current()
		assert_pinyin_command_document(fixture, baseline, .edit)
		round := PinyinResumeRound{ fixture: fixture, index: index, baseline: baseline, undo_len: doc.visual.history.undo.len, china: index % 4 >= 2 }
		C.vmd_test_type_split_pinyin(round.china, false)
		after_pinyin_command(fn [round] () {
			assert_split_pinyin(round, false)
			C.vmd_test_pinyin_switch_app()
			after_pinyin_command(fn [round] () {
				assert_pinyin_finder_document(round.fixture, round.baseline)
				C.vmd_test_pinyin_switch_app()
				after_native_test(fn [round] () { continue_pinyin_after_return(round, 10) })
			})
		})
	}

	fn assert_split_pinyin(round PinyinResumeRound, complete bool) {
		doc := (unsafe { desktop }).current()
		assert_pinyin_command_document(round.fixture, round.baseline, .edit)
		assert visual_has_marked_text(), 'No Pinyin candidate in round ${round.index + 1}'
		assert doc.visual.history.undo.len == round.undo_len
		syllables := if round.china {
			if complete { 'zhongguo' } else { 'zhong' }
		} else {
			if complete { 'nihao' } else { 'ni' }
		}
		live := ui.text(doc.visual_id())
		prefix := round.baseline.trim_right('\n')
		assert live.starts_with(prefix) && live[prefix.len..].replace(' ', '') == syllables,
			'Unexpected marked Pinyin in round ${round.index + 1}: ${live}'
	}

	fn continue_pinyin_after_return(round PinyinResumeRound, attempts int) {
		if !C.vmd_test_pinyin_window_has_focus(ui.native_window_handle()) {
			assert attempts > 0, 'Cmd-Tab did not return to the document'
			after_native_test(fn [round, attempts] () { continue_pinyin_after_return(round, attempts - 1) })
			return
		}
		assert_split_pinyin(round, false)
		C.vmd_test_type_split_pinyin(round.china, true)
		after_pinyin_command(fn [round] () {
			assert_split_pinyin(round, true)
			C.vmd_test_ime_key(49, 0)
			if round.index in [2, 7] {
				// Also check the settled marker for a clean file and an existing draft.
				after_pinyin_command(fn [round] () { verify_resumed_pinyin_commit(round) })
			} else {
				after_native_test(fn [round] () { verify_resumed_pinyin_commit(round) })
			}
		})
	}

	fn verify_resumed_pinyin_commit(round PinyinResumeRound) {
		window := unsafe { desktop }
		doc := window.current()
		handle := ui.native_window_handle()
		word := if round.china { '中国' } else { '你好' }
		expected := round.baseline.trim_right('\n') + word + '\n'
		assert_visible_document_tab(round.fixture.id)
		assert !visual_has_marked_text()
		assert doc.source == expected && ui.text(doc.visual_id()) == expected.trim_right('\n')
		assert doc.dirty() && doc.visual.history.undo.len == round.undo_len + 1
		assert doc.original.text == round.fixture.saved
		assert (os.read_file(round.fixture.path) or { panic(err) }) == round.fixture.saved
		if round.index in [2, 7] || !window.edit_chrome_pending {
			assert_current_tab_state(round.fixture.id, expected, true)
		}
		C.vmd_test_ime_key(6, 1 << 20)
		after_native_test(fn [round, expected] () {
			assert_pinyin_command_document(round.fixture, round.baseline, .edit)
			assert_current_tab_state(round.fixture.id, round.baseline, true)
			assert !visual_has_marked_text()
			C.vmd_test_ime_key(6, (1 << 20) | (1 << 17))
			after_native_test(fn [round, expected] () {
				assert_pinyin_command_document(round.fixture, expected, .edit)
				assert_current_tab_state(round.fixture.id, expected, true)
				C.vmd_test_ime_key(1, 1 << 20)
				after_pinyin_command(fn [round, expected] () {
					saved := PinyinCommandFixture{ ...round.fixture, saved: expected }
					assert_pinyin_command_document(saved, expected, .edit)
					assert_current_tab_state(saved.id, expected, true)
					if round.index + 1 == pinyin_app_switch_rounds {
						assert C.vmd_test_pinyin_activate_finder()
						after_pinyin_command(fn () {
							assert C.vmd_test_pinyin_finder_is_active()
							C.vmd_test_restore_input_source()
							println('PASS: ${pinyin_app_switch_rounds} real Pinyin round trips with the word split across Cmd-Tab, immediate undo and redo, and exact saved Markdown.')
							exit(0)
						})
					} else {
						pinyin_resume_round(saved, round.index + 1)
					}
				})
			})
		})
	}

	fn pinyin_app_switch_round(fixture PinyinCommandFixture, round int, baseline string) {
		doc := (unsafe { desktop }).current()
		assert C.vmd_test_pinyin_window_has_focus(ui.native_window_handle())
		assert_pinyin_command_document(fixture, baseline, .edit)
		assert !visual_has_marked_text() && ui.text(doc.visual_id()) == doc.visual_text()
		ui.focus(doc.visual_id())
		ui.text_area_set_selection(doc.visual_id(), int(source_utf16_offsets(doc.visual_text()).last()), 0)
		C.vmd_test_type_pinyin()
		after_pinyin_command(fn [fixture, round, baseline] () {
			assert_pinyin_command_document(fixture, baseline, .edit)
			assert visual_has_marked_text(), 'No Pinyin candidate before Cmd-Tab in round ${round + 1}'
			C.vmd_test_pinyin_switch_app()
			after_pinyin_command(fn [fixture, round, baseline] () {
				check_pinyin_while_in_finder(fixture, round, baseline)
			})
		})
	}

	fn check_pinyin_while_in_finder(fixture PinyinCommandFixture, round int, baseline string) {
		assert_pinyin_finder_document(fixture, baseline)
		C.vmd_test_pinyin_switch_app()
		if round % 4 < 2 {
			after_native_test(fn [fixture, round, baseline] () {
				escape_after_pinyin_app_return(fixture, round, baseline, 10)
			})
		} else {
			after_pinyin_command(fn [fixture, round, baseline] () {
				escape_after_pinyin_app_return(fixture, round, baseline, 10)
			})
		}
	}

	fn assert_pinyin_finder_document(fixture PinyinCommandFixture, baseline string) {
		assert C.vmd_test_pinyin_finder_is_active(), 'Cmd-Tab did not activate Finder'
		assert_pinyin_inactive_document(fixture, baseline)
	}

	fn assert_pinyin_inactive_document(fixture PinyinCommandFixture, baseline string) {
		doc := (unsafe { desktop }).current()
		assert !C.vmd_test_pinyin_window_has_focus(ui.native_window_handle())
		assert doc.id == fixture.id && doc.mode == .edit
		assert doc.source == baseline, 'Focus loss wrote a Pinyin candidate into Markdown: ${doc.source}'
		assert_dirty_tab_state(doc, baseline)
		assert C.vmd_test_document_is_edited(ui.native_window_handle()) == doc.dirty()
		assert (os.read_file(fixture.path) or { panic(err) }) == fixture.saved
	}

	fn assert_pinyin_reset(fixture PinyinCommandFixture, baseline string) {
		assert !C.vmd_test_pinyin_is_selected()
		assert !visual_has_marked_text()
		doc := (unsafe { desktop }).current()
		assert_dirty_tab_state(doc, baseline)
		assert ui.text(doc.visual_id()) == doc.visual_text()
		assert (os.read_file(fixture.path) or { panic(err) }) == fixture.saved
	}

	fn escape_after_pinyin_app_return(fixture PinyinCommandFixture, round int, baseline string, attempts int) {
		handle := ui.native_window_handle()
		if !C.vmd_test_pinyin_window_has_focus(handle) {
			assert attempts > 0, 'Cmd-Tab did not return to MarkDocX'
			after_native_test(fn [fixture, round, baseline, attempts] () {
				escape_after_pinyin_app_return(fixture, round, baseline, attempts - 1)
			})
			return
		}
		if os.getenv('VMD_TEST_PINYIN_RESET') == '1' {
			assert_pinyin_reset(fixture, baseline)
			println('PASS: Input source reset discarded raw unconfirmed Pinyin.')
			exit(0)
		}
		assert_pinyin_command_document(fixture, baseline, .edit)
		println('Cmd-Tab round ${round + 1}: marked candidate on return=${visual_has_marked_text()}')
		C.vmd_test_pinyin_escape()
		after_pinyin_command(fn [fixture, round, baseline] () {
			assert_pinyin_command_document(fixture, baseline, .edit)
			if visual_has_marked_text() {
				C.vmd_test_log_pinyin_escape(ui.native_window_handle())
				assert !visual_has_marked_text(), 'Escape left a candidate after returning from Finder'
			}
			assert_current_tab_state(fixture.id, baseline, true)
			if baseline == fixture.saved {
				C.vmd_test_type_shijie()
			} else {
				C.vmd_test_type_zhongguo()
			}
			after_pinyin_command(fn [fixture, round, baseline] () {
				assert_pinyin_command_document(fixture, baseline, .edit)
				assert visual_has_marked_text(), 'New Pinyin failed after switching apps'
				C.vmd_test_ime_key(49, 0)
				after_pinyin_command(fn [fixture, round, baseline] () {
					finish_pinyin_app_switch_round(fixture, round, baseline)
				})
			})
		})
	}

	fn finish_pinyin_app_switch_round(fixture PinyinCommandFixture, round int, baseline string) {
		word := if baseline == fixture.saved { '世界' } else { '中国' }
		follow_up := baseline.trim_right('\n') + word + '\n'
		assert_pinyin_command_document(fixture, follow_up, .edit)
		assert !visual_has_marked_text()
		assert_current_tab_state(fixture.id, follow_up, true)
		if round + 1 == pinyin_app_switch_rounds {
			// Restore the source after Finder is active. macOS may otherwise
			// switch input sources again when closing the test process.
			assert C.vmd_test_pinyin_activate_finder()
			after_pinyin_command(fn () {
				assert C.vmd_test_pinyin_finder_is_active()
				C.vmd_test_restore_input_source()
				println('PASS: ${pinyin_app_switch_rounds} real Cmd-Tab round trips to Finder while composing Pinyin. One Escape cleared the candidate and fresh input committed once per round.')
				exit(0)
			})
			return
		}
		if baseline == fixture.saved {
			pinyin_app_switch_round(fixture, round + 1, follow_up)
		} else {
			C.vmd_test_ime_key(6, 1 << 20)
			C.vmd_test_ime_key(6, 1 << 20)
			after_pinyin_command(fn [fixture, round] () {
				pinyin_app_switch_round(fixture, round + 1, fixture.saved)
			})
		}
	}

	fn check_native_pinyin_escape() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_pinyin_escape)
			return
		}
		mut window := unsafe { desktop }
		mut doc := window.current()
		doc.switch_mode(.edit)
		window.restore_active()
		fixture := PinyinCommandFixture{ id: doc.id, path: doc.path, saved: doc.original.text.clone() }
		assert C.vmd_test_select_pinyin()
		C.vmd_test_ime_watch_for_modal(handle)
		C.vmd_test_observe_pinyin_escape(handle)
		after_pinyin_command(fn [fixture] () { pinyin_escape_round(fixture, 0, fixture.saved) })
	}

	fn pinyin_escape_round(fixture PinyinCommandFixture, round int, baseline string) {
		doc := (unsafe { desktop }).current()
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_pinyin_command(fn [fixture, round, baseline] () {
				pinyin_escape_round(fixture, round, baseline)
			})
			return
		}
		assert_pinyin_command_document(fixture, baseline, .edit)
		assert !visual_has_marked_text() && ui.text(doc.visual_id()) == doc.visual_text()
		ui.focus(doc.visual_id())
		ui.text_area_set_selection(doc.visual_id(), int(source_utf16_offsets(doc.visual_text()).last()), 0)
		C.vmd_test_type_pinyin()
		action := [PinyinEscapeAction.no_command, .save, .close, .read_only_button, .combined][round % 5]
		after_pinyin_command(fn [fixture, round, baseline, action] () {
			assert_pinyin_command_document(fixture, baseline, .edit)
			if !visual_has_marked_text() {
				C.vmd_test_log_pinyin_escape(ui.native_window_handle())
			}
			assert visual_has_marked_text(), 'No candidate before ${action} in round ${round + 1}'
			send_pinyin_escape_action(fixture, round, baseline, action)
		})
	}

	fn send_pinyin_escape_action(fixture PinyinCommandFixture, round int, baseline string, action PinyinEscapeAction) {
		handle := ui.native_window_handle()
		match action {
			.no_command {}
			.save { C.vmd_test_ime_key(1, 1 << 20) }
			.close { C.vmd_test_ime_key(13, 1 << 20) }
			.read_only_button { assert C.vmd_test_ime_click_view(handle, c'read-only') }
			.combined {
				C.vmd_test_ime_key(1, 1 << 20)
				after_native_test(fn [fixture, round, baseline, action] () {
					C.vmd_test_ime_key(13, 1 << 20)
					after_native_test(fn [fixture, round, baseline, action] () {
						assert C.vmd_test_ime_click_view(ui.native_window_handle(), c'read-only')
						after_native_test(fn [fixture, round, baseline, action] () {
							escape_after_pinyin_action(fixture, round, baseline, action)
						})
					})
				})
				return
			}
		}
		after_native_test(fn [fixture, round, baseline, action] () {
			escape_after_pinyin_action(fixture, round, baseline, action)
		})
	}

	fn escape_after_pinyin_action(fixture PinyinCommandFixture, round int, baseline string, action PinyinEscapeAction) {
		assert_pinyin_command_document(fixture, baseline, .edit)
		assert visual_has_marked_text(), '${action} dismissed the candidate before Escape in round ${round + 1}'
		assert_pinyin_escape_focus(round, action, 'before Esc')
		C.vmd_test_pinyin_escape()
		after_pinyin_command(fn [fixture, round, baseline, action] () {
			assert_pinyin_command_document(fixture, baseline, .edit)
			if visual_has_marked_text() {
				C.vmd_test_log_pinyin_escape(ui.native_window_handle())
				assert !visual_has_marked_text(), 'One Escape left a candidate after ${action} in round ${round + 1}'
			}
			assert_current_tab_state(fixture.id, baseline, true)
			assert_pinyin_escape_focus(round, action, 'before follow-up')
			if baseline == fixture.saved {
				C.vmd_test_type_shijie()
			} else {
				C.vmd_test_type_zhongguo()
			}
			after_pinyin_command(fn [fixture, round, baseline, action] () {
				doc := (unsafe { desktop }).current()
				if !visual_has_marked_text() || doc.source != baseline {
					C.vmd_test_log_pinyin_escape(ui.native_window_handle())
					assert false, 'Unexpected follow-up after ${action} in round ${round + 1}: editor=${ui.text(doc.visual_id())}, source=${doc.source}'
				}
				assert_pinyin_command_document(fixture, baseline, .edit)
				C.vmd_test_ime_key(49, 0)
				after_pinyin_command(fn [fixture, round, baseline] () {
					finish_pinyin_escape_round(fixture, round, baseline)
				})
			})
		})
	}

	fn assert_pinyin_escape_focus(round int, action PinyinEscapeAction, stage string) {
		handle := ui.native_window_handle()
		if !C.vmd_test_pinyin_window_has_focus(handle) {
			C.vmd_test_log_pinyin_escape(handle)
			assert false, 'Document lost focus at ${stage} after ${action} in round ${round + 1}'
		}
	}

	fn finish_pinyin_escape_round(fixture PinyinCommandFixture, round int, baseline string) {
		word := if baseline == fixture.saved { '世界' } else { '中国' }
		follow_up := baseline.trim_right('\n') + word + '\n'
		assert_pinyin_command_document(fixture, follow_up, .edit)
		assert !visual_has_marked_text()
		assert_current_tab_state(fixture.id, follow_up, true)
		if round + 1 == pinyin_escape_rounds {
			println('PASS: ${pinyin_escape_rounds} real Pinyin single-Escape rounds, including Save, Close and Preview alone and combined. Fresh Pinyin committed once in every round.')
			exit(0)
		}
		if baseline == fixture.saved {
			pinyin_escape_round(fixture, round + 1, follow_up)
		} else {
			handle := ui.native_window_handle()
			C.vmd_test_ime_key(6, 1 << 20)
			C.vmd_test_ime_key(6, 1 << 20)
			after_pinyin_command(fn [fixture, round] () {
				pinyin_escape_round(fixture, round + 1, fixture.saved)
			})
		}
	}

	fn queue_pinyin_test(phase PinyinTestPhase) {
		after_native_test(fn [phase] () {
			after_native_test(fn [phase] () {
				after_native_test(fn [phase] () { check_pinyin_phase(phase) })
			})
		})
	}

	fn check_pinyin_phase(phase PinyinTestPhase) {
		window := unsafe { desktop }
		first, second := window.documents[0], window.documents[1]
		handle := ui.native_window_handle()
		commit := first.original.text.trim_right('\n') + '你好\n'
		assert C.vmd_test_pinyin_is_selected(), 'Pinyin is no longer selected at ${phase}'
		assert_dirty_tab_state(second, second.original.text)
		expected := if phase in [.committed, .redone, .other_tab, .other_tab_composing,
			.other_tab_cancelled, .settled_commit_return, .settled_commit] {
			commit
		} else {
			first.original.text
		}
		assert first.source == expected, 'Unexpected Markdown at ${phase}: ${first.source}'
		assert (os.read_file(first.path) or { panic(err) }) == first.original.text
		assert (os.read_file(second.path) or { panic(err) }) == second.original.text
		// An edit can defer header rendering for 100 ms. Drive the next Undo
		// without waiting for that timer, then verify the dot after Undo and Redo.
		commit_refresh_pending := phase == .committed && window.edit_chrome_pending
		if !commit_refresh_pending {
			assert_dirty_tab_state(first, expected)
			assert C.vmd_test_document_is_edited(handle) == window.current().dirty()
		}
		match phase {
			.start, .returned {
				assert_visible_document_tab(first.id)
				assert !visual_has_marked_text()
				assert ui.text(first.visual_id()) == first.visual_text()
				ui.text_area_set_selection(first.visual_id(), int(source_utf16_offsets(first.visual_text()).last()), 0)
				C.vmd_test_type_pinyin()
				queue_pinyin_test(if phase == .start { .composing } else { .ready_to_commit })
			}
			.composing {
				assert_visible_document_tab(first.id)
				assert visual_has_marked_text(), 'Real Pinyin keys did not create a candidate: ${ui.text(first.visual_id())}'
				println('Observed macOS Pinyin marked text: ${ui.text(first.visual_id())}')
				assert C.vmd_test_ime_click_view(handle, ui.tab_bar_tab_action(tabs_id, second.id).str)
				queue_pinyin_test(.clicked_during_composition)
			}
			.clicked_during_composition {
				assert_visible_document_tab(first.id)
				assert visual_has_marked_text(), 'Mouse click dismissed the active Pinyin candidate'
				C.vmd_test_ime_key(48, 1 << 18)
				queue_pinyin_test(.cycled_during_composition)
			}
			.cycled_during_composition {
				assert_visible_document_tab(first.id)
				assert visual_has_marked_text(), 'Ctrl-Tab dismissed the active Pinyin candidate'
				C.vmd_test_ime_key(53, 0)
				queue_pinyin_test(.cancelled)
			}
			.cancelled {
				assert_current_tab_state(first.id, expected, true)
				assert !visual_has_marked_text() && first.visual.history.undo.len == 0
				assert C.vmd_test_ime_click_view(handle, ui.tab_bar_tab_action(tabs_id, second.id).str)
				queue_pinyin_test(.switched)
			}
			.switched {
				assert_current_tab_state(second.id, second.original.text, true)
				C.vmd_test_ime_key(48, (1 << 18) | (1 << 17))
				queue_pinyin_test(.returned)
			}
			.ready_to_commit {
				assert visual_has_marked_text()
				C.vmd_test_ime_key(49, 0)
				after_native_test(fn () { check_pinyin_phase(.committed) })
			}
			.committed {
				assert_visible_document_tab(first.id)
				assert ui.text(first.visual_id()) == first.visual_text() && first.dirty()
				assert !visual_has_marked_text() && first.visual.history.undo.len == 1
				C.vmd_test_ime_key(6, 1 << 20)
				after_native_test(fn () { check_pinyin_phase(.undone) })
			}
			.undone {
				assert_current_tab_state(first.id, first.original.text, true)
				C.vmd_test_ime_key(6, (1 << 20) | (1 << 17))
				after_native_test(fn () { check_pinyin_phase(.redone) })
			}
			.redone {
				assert_current_tab_state(first.id, commit, true)
				assert first.visual.history.undo.len == 1
				assert C.vmd_test_ime_click_view(handle, ui.tab_bar_tab_action(tabs_id, second.id).str)
				queue_pinyin_test(.other_tab)
			}
			.other_tab {
				assert_current_tab_state(second.id, second.original.text, true)
				ui.text_area_set_selection(second.visual_id(), int(source_utf16_offsets(second.visual_text()).last()), 0)
				C.vmd_test_type_pinyin()
				queue_pinyin_test(.other_tab_composing)
			}
			.other_tab_composing {
				assert_visible_document_tab(second.id)
				assert visual_has_marked_text()
				C.vmd_test_ime_key(53, 0)
				queue_pinyin_test(.other_tab_cancelled)
			}
			.other_tab_cancelled {
				assert_current_tab_state(second.id, second.original.text, true)
				assert !visual_has_marked_text() && second.visual.history.undo.len == 0
				assert C.vmd_test_ime_click_view(handle, ui.tab_bar_tab_action(tabs_id, first.id).str)
				queue_pinyin_test(.settled_commit_return)
			}
			.settled_commit_return {
				assert_current_tab_state(first.id, commit, true)
				C.vmd_test_ime_key(6, 1 << 20)
				queue_pinyin_test(.settled_commit_undone)
			}
			.settled_commit_undone {
				assert_current_tab_state(first.id, first.original.text, true)
				C.vmd_test_type_pinyin()
				queue_pinyin_test(.settled_commit_composing)
			}
			.settled_commit_composing {
				assert visual_has_marked_text()
				C.vmd_test_ime_key(49, 0)
				queue_pinyin_test(.settled_commit)
			}
			.settled_commit {
				assert_current_tab_state(first.id, commit, true)
				assert !visual_has_marked_text() && first.visual.history.undo.len == 1
				println('PASS: Real macOS Pinyin key events. Mouse and keyboard tab attempts preserve the candidate; Escape cancels it; 你好 commits once, immediately undoes and redoes, and only its own tab becomes dirty.')
				exit(0)
			}
		}
	}
}
