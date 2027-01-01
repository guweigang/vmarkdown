module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_clip_tab_close(voidptr, &char, bool) bool
	fn C.vmd_test_tab_wheel(voidptr, &char, int) bool
	fn C.vmd_test_tab_fully_visible(voidptr, &char) bool
	fn C.vmd_test_tab_visible_width(voidptr, &char) f64
	fn C.vmd_test_click_visible_tab_action(voidptr, &char) bool
	fn C.vmd_test_click_tab_action(voidptr, &char) bool
	fn C.vmd_test_cycle_document_tab(voidptr, bool)
	fn C.vmd_test_dirty_tab_layout(voidptr, &char, &char, &char, &char, bool) bool
	fn C.vmd_test_has_view(voidptr, &char) bool
	fn C.vmd_test_document_is_edited(voidptr) bool

	enum DirtyTabPhase {
		opened
		edit
		edited
		undone
		pending_space
		space_undone
		saved
		reopened
	}

	fn check_dirty_tab_lifecycle() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_dirty_tab_lifecycle)
			return
		}
		doc := (unsafe { desktop }).current()
		assert doc.path != ''
		C.vmd_test_document_width(handle, 550)
		queue_dirty_tab_phase(doc.path, doc.original.text.clone(), 0, .opened)
	}

	fn queue_dirty_tab_phase(path string, saved string, iteration int, phase DirtyTabPhase) {
		after_native_test(fn [path, saved, iteration, phase] () {
			// The native editor can defer its toolbar update by 100 ms.
			after_native_test(fn [path, saved, iteration, phase] () {
				check_dirty_tab_phase(path, saved, iteration, phase)
			})
		})
	}

	fn check_dirty_tab_phase(path string, saved string, iteration int, phase DirtyTabPhase) {
		mut window := unsafe { desktop }
		mut doc := window.current()
		handle := ui.native_window_handle()
		expected_dirty := phase in [.edited, .pending_space]
		assert doc.path == path
		assert doc.original.text == saved
		assert_visible_document_tab(doc.id)
		dot := if window.documents.len==1 {'title-dirty'}else{'document-dirty-tab:' + doc.id}
		assert doc.dirty() == expected_dirty, 'Iteration ${iteration}, ${phase}: model dirty=${doc.dirty()}, pending=${doc.visual.pending_lines}, source=${doc.source.bytes()}, saved=${saved.bytes()}'
		assert C.vmd_test_has_view(handle, dot.str) == expected_dirty, 'Iteration ${iteration}, ${phase}: label disagrees with the document'
		assert C.vmd_test_document_is_edited(handle) == expected_dirty, 'Iteration ${iteration}, ${phase}: edited window marker disagrees with the document'
		assert (os.read_file(path) or { panic(err) }) == saved
		if !expected_dirty {
			assert doc.source == saved
		}
		match phase {
			.opened {
				assert doc.mode == .edit
				doc.switch_mode(.edit)
				queue_dirty_tab_phase(path, saved, iteration, .edit)
			}
			.edit {
				type_dirty_tab_text('临时修改')
				queue_dirty_tab_phase(path, saved, iteration, .edited)
			}
			.edited {
				assert doc.source.contains('临时修改')
				C.vmd_test_press_command(handle, c'z', 6)
				queue_dirty_tab_phase(path, saved, iteration, .undone)
			}
			.undone {
				// End of the single paragraph, so an added space is still an uncommitted edit.
				ui.text_area_set_selection(doc.visual_id(), int(source_utf16_offsets(doc.visual_text()).last()), 0)
				C.vmd_test_press_text_key(handle, c' ', 49, false)
				queue_dirty_tab_phase(path, saved, iteration, .pending_space)
			}
			.pending_space {
				assert doc.source == saved && doc.visual.pending_lines > 0
				C.vmd_test_press_command(handle, c'z', 6)
				queue_dirty_tab_phase(path, saved, iteration, .space_undone)
			}
			.space_undone {
				assert ui.text(doc.visual_id()) == doc.visual_text()
				type_dirty_tab_text('已保存')
				assert doc.dirty()
				modified := doc.source.clone()
				assert modified == saved.trim_right('\n') + '已保存\n'
				C.vmd_test_press_command(handle, c's', 1)
				queue_dirty_tab_phase(path, modified, iteration, .saved)
			}
			.saved {
				closing := doc.id
				if window.documents.len==1 {
					C.vmd_test_press_command(handle,c'w',13)
				} else {
					assert C.vmd_test_click_tab_action(handle, ui.tab_bar_close_action(tabs_id, closing).str)
				}
				assert window.documents.all(it.id != closing)
				window.open_tab(path) or { panic(err) }
				window.restore_active()
				queue_dirty_tab_phase(path, saved, iteration, .reopened)
			}
			.reopened {
				assert doc.mode == .edit && doc.visual.history.undo.len == 0
				if iteration == 7 {
					println('PASS: Eight native open, edit, undo, pending whitespace undo, save and reopen cycles. Model, yellow dot, edited window marker and disk agree.')
					exit(0)
				}
				queue_dirty_tab_phase(path, saved, iteration + 1, .opened)
			}
		}
	}

	fn type_dirty_tab_text(text string) {
		doc := (unsafe { desktop }).current()
		editor := native_text_view(doc.visual_id()) or { panic('Missing native document editor') }
		assert C.vmd_test_insert_text(ui.native_window_handle(), editor, text.str)
	}

	fn check_rapid_dirty_tab_history() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_rapid_dirty_tab_history)
			return
		}
		mut window := unsafe { desktop }
		mut first := window.current()
		first.switch_mode(.edit)
		other_path := os.join_path(os.dir(first.path), '另一个标签的采购说明.md')
		os.write_file(other_path, '第二份独立的采购说明。\n') or { panic(err) }
		window.open_tab(other_path) or { panic(err) }
		mut second := window.current()
		second.switch_mode(.edit)
		window.restore_active()
		C.vmd_test_document_width(handle, 550)
		after_native_test(fn () { rapid_dirty_tab_round(0) })
	}

	fn rapid_dirty_tab_round(round int) {
		window := unsafe { desktop }
		first, second := window.documents[0], window.documents[1]
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [round] () { rapid_dirty_tab_round(round) })
			return
		}
		assert_current_tab_state(second.id, second.original.text, false)
		second_base := second.original.text
		second_draft := if round % 2 == 0 { second_base } else {
			ui.text_area_set_selection(second.visual_id(), int(source_utf16_offsets(second.visual_text()).last()), 0)
			type_dirty_tab_text('乙方草稿')
			second_base.trim_right('\n') + '乙方草稿\n'
		}
		C.vmd_test_cycle_document_tab(handle, true)
		assert window.current().id == first.id, 'Round ${round}: initial Ctrl-Shift-Tab did not select the first file (marked text: ${visual_has_marked_text()})'
		first_base := first.original.text
		assert_current_tab_state(first.id, first_base, false)
		assert_dirty_tab_state(second, second_draft)
		ui.text_area_set_selection(first.visual_id(), int(source_utf16_offsets(first.visual_text()).last()), 0)
		mut steps := [first_base]
		for fragment in ['版本', ' 与', '税率', '确认', '🙂'] {
			if fragment.starts_with(' ') {
				// A space from its own key event stays in the native field until the next word.
				type_dirty_tab_text(' ')
				assert first.source == steps.last() && first.visual.pending_lines > 0
				assert ui.text(first.visual_id()) == steps.last().trim_right('\n') + ' ', 'A refresh replaced the pending space in the native editor'
				type_dirty_tab_text(fragment[1..])
			} else {
				type_dirty_tab_text(fragment)
			}
			steps << steps.last().trim_right('\n') + fragment + '\n'
			assert first.source == steps.last()
		}
		for index := steps.len - 2; index >= 0; index-- {
			C.vmd_test_press_command(handle, c'z', 6)
			assert_current_tab_state(first.id, steps[index], true)
			assert_dirty_tab_state(second, second_draft)
		}
		switch_dirty_tab_pair(first.id, second.id, first_base, second_draft, round % 2 == 0)
		for index in 1 .. steps.len {
			C.vmd_test_press_command_key(handle, c'Z', 6, true)
			assert_current_tab_state(first.id, steps[index], true)
			assert_dirty_tab_state(second, second_draft)
		}
		switch_dirty_tab_pair(first.id, second.id, steps.last(), second_draft, round % 2 != 0)
		for index := steps.len - 2; index >= 0; index-- {
			C.vmd_test_press_command(handle, c'z', 6)
			assert_current_tab_state(first.id, steps[index], true)
		}
		// Leave the other tab active while any delayed refresh from the burst can fire.
		C.vmd_test_cycle_document_tab(handle, false)
		after_native_test(fn [round, first_base, second_draft, second_base] () {
			after_native_test(fn [round, first_base, second_draft, second_base] () {
				window := unsafe { desktop }
				first, second := window.documents[0], window.documents[1]
				assert_current_tab_state(second.id, second_draft, true)
				assert_dirty_tab_state(first, first_base)
				assert (os.read_file(first.path) or { panic(err) }) == first_base
				assert (os.read_file(second.path) or { panic(err) }) == second_base
				if second_draft != second_base {
					C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
				}
				if round == 7 {
					assert_current_tab_state(second.id, second_base, true)
					println('PASS: Eight rapid edit, undo and redo bursts with immediate tab switching. Each tab keeps its own text, disk snapshot and yellow dot, even after deferred updates.')
					exit(0)
				}
				after_native_test(fn [round] () { rapid_dirty_tab_round(round + 1) })
			})
		})
	}

	fn switch_dirty_tab_pair(first string, second string, first_source string, second_source string, mouse bool) {
		handle := ui.native_window_handle()
		if mouse {
			assert C.vmd_test_click_tab_action(handle, ui.tab_bar_tab_action(tabs_id, second).str)
		} else {
			C.vmd_test_cycle_document_tab(handle, false)
		}
		assert (unsafe { desktop }).current().id == second, 'Switch to second tab failed (mouse=${mouse}, marked text=${visual_has_marked_text()})'
		assert_current_tab_state(second, second_source, true)
		assert_dirty_tab_state((unsafe { desktop }).documents[0], first_source)
		if mouse {
			assert C.vmd_test_click_tab_action(handle, ui.tab_bar_tab_action(tabs_id, first).str)
		} else {
			C.vmd_test_cycle_document_tab(handle, true)
		}
		assert (unsafe { desktop }).current().id == first, 'Switch back to first tab failed (mouse=${mouse}, marked text=${visual_has_marked_text()})'
		assert_current_tab_state(first, first_source, true)
		assert_dirty_tab_state((unsafe { desktop }).documents[1], second_source)
	}

	fn assert_current_tab_state(id string, expected string, check_native_text bool) {
		window := unsafe { desktop }
		doc := window.current()
		assert_visible_document_tab(id)
		assert_dirty_tab_state(doc, expected)
		assert C.vmd_test_document_is_edited(ui.native_window_handle()) == doc.dirty()
		if check_native_text {
			assert ui.text(doc.visual_id()) == expected.trim_right('\n'), 'Native editor differs from expected Markdown for ${id}'
		}
	}

	fn assert_dirty_tab_state(doc &Desktop, expected string) {
		assert doc.source == expected, 'Wrong Markdown for ${doc.id}: ${doc.source}'
		assert doc.visual.pending_lines == 0
		dirty := expected != doc.original.text
		assert doc.dirty() == dirty
		dot := if (unsafe { desktop }).documents.len == 1 { 'title-dirty' } else { 'document-dirty-tab:' + doc.id }
		assert C.vmd_test_has_view(ui.native_window_handle(), dot.str) == dirty, 'Wrong yellow dot for ${doc.id}: expected ${dirty}'
	}

	fn check_dirty_document_tab() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_dirty_document_tab)
			return
		}
		mut window := unsafe { desktop }
		window.preferences.language = .chinese
		filename := '采购报价单与付款条件最终确认.md'
		path := os.join_path(os.dir(window.current().path), filename)
		os.write_file(path, '已保存的采购说明。\n') or { panic(err) }
		window.open_tab(path) or { panic(err) }
		C.vmd_test_document_width(handle, 550)
		window.restore_active()
		id := window.current().id
		after_native_test(fn [id, filename, path] () {
			mut window := unsafe { desktop }
			doc := window.current()
			dot := 'document-dirty-tab:' + id
			handle := ui.native_window_handle()
			assert_visible_document_tab(id)
			assert !doc.dirty(), 'Freshly opened file changed while entering edit mode: pending=${doc.visual.pending_lines}, source=${doc.source.bytes()}, saved=${doc.original.text.bytes()}'
			assert !C.vmd_test_has_view(handle, dot.str), 'A clean document still shows a yellow dot'
			editor := native_text_view(doc.visual_id()) or { panic('Missing native document editor') }
			assert C.vmd_test_insert_text(handle, editor, c'新增')
			assert doc.dirty()
			await_dirty_dot(dot, 10, fn [id, filename, path, dot] () {
				assert_dirty_tab_layout(id, filename, dot, true)
				on_action('new-tab')
				after_native_test(fn [id, filename, path, dot] () {
					// The narrow rail must fit all three tabs, including a dirty background tab.
					assert_dirty_tab_layout(id, filename, dot, true)
					handle := ui.native_window_handle()
					assert C.vmd_test_click_tab_action(handle, ui.tab_bar_tab_action(tabs_id, id).str)
					C.vmd_test_document_width(handle, 1250)
					after_native_test(fn [id, filename, path, dot] () {
						assert_visible_document_tab(id)
						assert_dirty_tab_layout(id, filename, dot, false)
						on_action('save')
						after_native_test(fn [path, dot] () {
							assert !C.vmd_test_has_view(ui.native_window_handle(), dot.str)
							assert (os.read_file(path) or { panic(err) }).contains('新增')
							println('PASS: A named document gains a fully visible yellow dot after editing and loses it after saving. At 550 points its title truncates before the dot and close button, even as a background tab.')
							exit(0)
						})
					})
				})
			})
		})
	}

	// Editing posts the header refresh asynchronously. Wait for its first paint
	// without forcing a refresh or delaying the model assertion.
	fn await_dirty_dot(dot string, remaining int, ready fn ()) {
		after_native_test(fn [dot, remaining, ready] () {
			if C.vmd_test_has_view(ui.native_window_handle(), dot.str) {
				ready()
				return
			}
			assert remaining > 0, 'Missing unsaved indicator ${dot} after editing'
			await_dirty_dot(dot, remaining - 1, ready)
		})
	}

	fn assert_dirty_tab_layout(id string, title string, dot string, shortened bool) {
		assert C.vmd_test_dirty_tab_layout(ui.native_window_handle(), ui.tab_bar_tab_action(tabs_id, id).str,
			dot.str, ui.tab_bar_close_action(tabs_id, id).str, title.str, shortened)
	}

	const crowded_dirty_tabs = 18

	fn check_crowded_dirty_tabs() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_crowded_dirty_tabs)
			return
		}
		mut window := unsafe { desktop }
		folder := os.dir(window.current().path)
		window.preferences.language = .chinese
		window.close_tab(0)
		C.vmd_test_document_width(handle, 550)
		edit_crowded_dirty_tab(folder, 0)
	}

	fn edit_crowded_dirty_tab(folder string, index int) {
		mut window := unsafe { desktop }
		filename := '${index + 1:02d}－采购交付合同付款条件与报价核对记录发货清单及汇总审批说明'.repeat(2) + '.md'
		path := os.join_path(folder, filename)
		os.write_file(path, '已保存的采购说明。\n') or { panic(err) }
		window.open_tab(path) or { panic(err) }
		mut doc := window.current()
		doc.switch_mode(.edit)
		window.restore_active()
		after_native_test(fn [folder, index] () {
			doc := (unsafe { desktop }).current()
			editor := native_text_view(doc.visual_id()) or { panic('Missing native document editor') }
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c'尚未保存')
			after_native_test(fn [folder, index] () {
				// Native input can defer the header refresh by 100 ms.
				after_native_test(fn [folder, index] () { finish_crowded_dirty_edit(folder, index) })
			})
		})
	}

	fn finish_crowded_dirty_edit(folder string, index int) {
		mut window := unsafe { desktop }
		mut doc := window.current()
		assert_current_dirty_tab(doc.id)
		doc.capture_view()
		assert doc.source.contains('尚未保存')
		if index + 1 < crowded_dirty_tabs {
			edit_crowded_dirty_tab(folder, index + 1)
		} else {
			assert window.documents.len == crowded_dirty_tabs
			assert window.documents.all(it.dirty() && it.source.contains('尚未保存'))
			scroll_crowded_dirty_tabs(true)
		}
	}

	fn scroll_crowded_dirty_tabs(reselect bool) {
		window := unsafe { desktop }
		last := window.documents.last().id
		previous := window.documents[window.documents.len - 2].id
		scroll := ui.tab_bar_scroll_id(tabs_id)
		offset := ui.scroll_horizontal_offset(scroll)
		assert ui.bounds().width == 550 && offset > 0
		// The rail now spans the entire window. Put the target halfway across its right edge.
		layout:=ui.tab_bar_layout(window.tab_config(ui.bounds().width,desktop_theme())) or {panic(err)}
		tab:=layout.tabs[layout.tabs.len-if reselect {1}else{2}]
		delta:=int(offset+layout.strip.width-tab.x-tab.width/2)
		assert delta>0
		assert C.vmd_test_tab_wheel(ui.native_window_handle(), scroll.str, delta)
		after_native_test(fn [last, previous, scroll, offset, reselect] () {
			handle := ui.native_window_handle()
			assert ui.scroll_horizontal_offset(scroll) < offset
			assert (unsafe { desktop }).current().id == last
			target := if reselect { last } else { previous }
			action := ui.tab_bar_tab_action(tabs_id, target)
			assert C.vmd_test_tab_visible_width(handle, action.str) >= 18
			assert !C.vmd_test_tab_fully_visible(handle, action.str)
			assert C.vmd_test_click_visible_tab_action(handle, action.str)
			after_native_test(fn [target, reselect] () {
				assert C.vmd_test_tab_fully_visible(ui.native_window_handle(),
					ui.tab_bar_tab_action(tabs_id, target).str), 'Clicking a partially visible tab should reveal it, even when it is already active'
				assert_current_dirty_tab(target)
				if reselect {
					scroll_crowded_dirty_tabs(false)
				} else {
					wheel_forward_to_last_dirty_tab()
				}
			})
		})
	}

	fn wheel_forward_to_last_dirty_tab() {
		window := unsafe { desktop }
		last := window.documents.last().id
		scroll := ui.tab_bar_scroll_id(tabs_id)
		offset := ui.scroll_horizontal_offset(scroll)
		assert C.vmd_test_tab_wheel(ui.native_window_handle(), scroll.str, -90)
		after_native_test(fn [last, scroll, offset] () {
			assert ui.scroll_horizontal_offset(scroll) > offset
			action := ui.tab_bar_tab_action(tabs_id, last)
			assert C.vmd_test_click_visible_tab_action(ui.native_window_handle(), action.str)
			after_native_test(fn [last] () {
				assert_current_dirty_tab(last)
				cycle_crowded_dirty_tabs(0)
			})
		})
	}

	fn cycle_crowded_dirty_tabs(index int) {
		window := unsafe { desktop }
		// Start at the last tab, wrap to the first, and check every tab by keyboard.
		target := window.documents[index].id
		C.vmd_test_cycle_document_tab(ui.native_window_handle(), false)
		after_native_test(fn [target, index] () {
			assert_current_dirty_tab(target)
			if index < crowded_dirty_tabs - 1 {
				cycle_crowded_dirty_tabs(index + 1)
			} else {
				first := (unsafe { desktop }).documents[0].id
				C.vmd_test_cycle_document_tab(ui.native_window_handle(), false)
				after_native_test(fn [first, target] () {
					assert_current_dirty_tab(first)
					C.vmd_test_cycle_document_tab(ui.native_window_handle(), true)
					after_native_test(fn [target] () {
						assert_current_dirty_tab(target)
						assert (unsafe { desktop }).documents.all(it.dirty() && it.source.contains('尚未保存'))
						println('PASS: 18 unsaved documents with long Chinese titles at 550 points. Both wheel directions, partially visible mouse targets, and keyboard wrap keep the active dot and close button fully visible and clickable.')
						exit(0)
					})
				})
			}
		})
	}

	fn assert_current_dirty_tab(id string) {
		window := unsafe { desktop }
		assert_visible_document_tab(id)
		assert window.current().dirty()
		if window.documents.len == 1 {
			assert C.vmd_test_has_view(ui.native_window_handle(), c'title-dirty')
		} else {
			assert_dirty_tab_layout(id, window.current().title(), 'document-dirty-tab:' + id, true)
		}
	}

	fn check_many_document_tabs() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_many_document_tabs)
			return
		}
		C.vmd_test_document_width(handle, 550)
		for _ in 0 .. 17 { on_action('new-tab') }
		after_native_test(fn () { check_clipped_close(true) })
	}

	fn check_clipped_close(left bool) {
		window := unsafe { desktop }
		target := window.documents[if left { 6 } else { 12 }].id
		close := ui.tab_bar_close_action(tabs_id, target)
		assert C.vmd_test_clip_tab_close(ui.native_window_handle(), close.str, left)
		after_native_test(fn [left, target, close] () {
			handle := ui.native_window_handle()
			assert !C.vmd_test_tab_fully_visible(handle, close.str)
			assert C.vmd_test_click_visible_tab_action(handle, close.str)
			after_native_test(fn [left, target] () {
				mut window := unsafe { desktop }
				assert window.documents.len == 18
				assert_visible_document_tab(target)
				if left {
					check_clipped_close(false)
				} else {
					window.activate_tab(17)
					after_native_test(check_tab_wheel_and_click)
				}
			})
		})
	}

	fn check_tab_wheel_and_click() {
		window := unsafe { desktop }
		handle := ui.native_window_handle()
		scroll := ui.tab_bar_scroll_id(tabs_id)
		assert ui.bounds().width == 550
		assert window.documents.len == 18
		last := window.documents.last().id
		assert_visible_document_tab(last)
		before := ui.scroll_horizontal_offset(scroll)
		assert before > 0
		assert C.vmd_test_tab_wheel(handle, scroll.str, 300)
		after_native_test(fn [before, last, scroll] () {
			window := unsafe { desktop }
			assert window.current().id == last && ui.scroll_horizontal_offset(scroll) < before
			target := window.documents.filter(it.id != last && C.vmd_test_tab_fully_visible(ui.native_window_handle(),
				ui.tab_bar_tab_action(tabs_id, it.id).str))[0] or { panic('Wheel did not expose a different tab') }
			offset := ui.scroll_horizontal_offset(scroll)
			assert C.vmd_test_click_tab_action(ui.native_window_handle(), ui.tab_bar_close_action(tabs_id, target.id).str)
			after_native_test(fn [last, scroll, offset] () { check_background_close(last, scroll, offset) })
		})
	}

	fn check_background_close(last string, scroll string, offset f64) {
		window := unsafe { desktop }
		assert window.documents.len == 17 && window.current().id == last
		assert ui.scroll_horizontal_offset(scroll) <= offset + 1, 'Closing a background tab jumped to the active tab'
		target := window.documents.filter(it.id != last && C.vmd_test_tab_fully_visible(ui.native_window_handle(),
			ui.tab_bar_tab_action(tabs_id, it.id).str))[0] or { panic('No visible tab after closing') }
		assert C.vmd_test_click_tab_action(ui.native_window_handle(), ui.tab_bar_tab_action(tabs_id, target.id).str)
		after_native_test(fn [target] () {
			assert_visible_document_tab(target.id)
			scroll_to_first_document_tab()
		})
	}

	fn scroll_to_first_document_tab() {
		scroll := ui.tab_bar_scroll_id(tabs_id)
		assert C.vmd_test_tab_wheel(ui.native_window_handle(), scroll.str, 4000)
		after_native_test(fn [scroll] () {
			window := unsafe { desktop }
			first := window.documents[0].id
			last := window.documents.last().id
			handle := ui.native_window_handle()
			assert ui.scroll_horizontal_offset(scroll) < 1
			assert C.vmd_test_click_tab_action(handle, ui.tab_bar_tab_action(tabs_id, first).str)
			after_native_test(fn [first, last] () {
				assert_visible_document_tab(first)
				C.vmd_test_cycle_document_tab(ui.native_window_handle(), true)
				after_native_test(fn [first, last] () {
					assert_visible_document_tab(last)
					C.vmd_test_cycle_document_tab(ui.native_window_handle(), false)
					after_native_test(fn [first] () {
						assert_visible_document_tab(first)
						check_close_document_tabs()
					})
				})
			})
		})
	}

	fn check_close_document_tabs() {
		window := unsafe { desktop }
		handle := ui.native_window_handle()
		first := window.current().id
		next := window.documents[1].id
		assert C.vmd_test_click_tab_action(handle, ui.tab_bar_close_action(tabs_id, first).str)
		after_native_test(fn [next] () {
			window := unsafe { desktop }
			assert window.documents.len == 16
			assert_visible_document_tab(next)
			last := window.documents.last().id
			C.vmd_test_cycle_document_tab(ui.native_window_handle(), true)
			after_native_test(fn [last] () {
				window := unsafe { desktop }
				assert_visible_document_tab(last)
				previous := window.documents[window.documents.len - 2].id
				assert C.vmd_test_click_tab_action(ui.native_window_handle(), ui.tab_bar_close_action(tabs_id, last).str)
				after_native_test(fn [previous] () {
					window := unsafe { desktop }
					assert window.documents.len == 15
					assert_visible_document_tab(previous)
					check_document_tabs_after_resize(previous)
				})
			})
		})
	}

	fn check_document_tabs_after_resize(selected string) {
		C.vmd_test_document_width(ui.native_window_handle(), 1100)
		after_native_test(fn [selected] () {
			assert_visible_document_tab(selected)
			C.vmd_test_document_width(ui.native_window_handle(), 550)
			after_native_test(fn [selected] () {
				assert_visible_document_tab(selected)
				println('PASS: 18 document tabs at 550 points: horizontal wheel, hit-testing, keyboard wrap, close and automatic reveal after resizing.')
				exit(0)
			})
		})
	}

	fn assert_visible_document_tab(id string) {
		window := unsafe { desktop }
		assert window.current().id == id
		if window.documents.len==1 {
			assert C.vmd_test_has_view(ui.native_window_handle(),c'document-title')
			return
		}
		assert C.vmd_test_tab_fully_visible(ui.native_window_handle(), ui.tab_bar_tab_action(tabs_id, id).str), 'Selected tab ${id} is clipped'
	}
}
