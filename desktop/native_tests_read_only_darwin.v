module main

$if desktop_ui_test ? {
	import os
	import ui

	fn C.vmd_test_footer_modes(voidptr, bool, bool) bool

	fn check_native_footer_modes() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_footer_modes)
			return
		}
		C.vmd_test_document_width(handle, 1100)
		after_native_test(fn () {
			handle := ui.native_window_handle()
			assert C.vmd_test_footer_modes(handle, false, false)
			C.vmd_test_document_width(handle, 550)
			after_native_test(check_narrow_footer_modes)
		})
	}

	fn check_narrow_footer_modes() {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		assert ui.bounds().width <= 551
		assert C.vmd_test_footer_modes(handle, false, false)
		assert C.vmd_test_view_command(c'Page View', c'分页视图')
		assert app.paged
		assert C.vmd_test_click_visible_tab_action(handle, c'read-only')
		assert app.read_only && !app.review.tracking
		assert C.vmd_test_footer_modes(handle, true, false)
		assert C.vmd_test_click_visible_tab_action(handle, c'read-only')
		assert !app.read_only
		assert C.vmd_test_click_visible_tab_action(handle, c'review:track')
		assert app.review.tracking
		assert C.vmd_test_click_visible_tab_action(handle, c'read-only')
		assert app.read_only && app.review.tracking
		assert C.vmd_test_footer_modes(handle, true, true)
		assert C.vmd_test_click_visible_tab_action(handle, c'read-only')
		assert !app.read_only && app.review.tracking
		assert C.vmd_test_footer_modes(handle, false, true)
		assert C.vmd_test_click_visible_tab_action(handle, c'review:track')
		assert !app.review.tracking
		println('PASS: Footer modes stay visible and aligned at 550 pt. Read Only disables Track Changes while preserving both switch states.')
		exit(0)
	}

	fn check_native_read_only() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_read_only)
			return
		}
		mut window := unsafe { desktop }
		mut doc := window.current()
		assert doc.mode == .edit && !doc.read_only
		id := doc.id
		start := doc.source.index('采购记录 10') or { panic('Missing comment fixture') }
		end := start + '采购记录'.len
		anchor := make_review_anchor(doc.source, ui.TextViewRange{ start: start, end: end }) or { panic(err) }
		window.review_store.save(doc.path, ReviewSnapshot{
			entries: [ReviewEntry{ id: 'existing-comment', kind: .comment, anchor: anchor, author: '验收', message: '已有批注' }]
		}) or { panic(err) }
		window.load_review_entries(mut doc) or { panic(err) }
		if os.getenv('VMD_TEST_READ_ONLY_PAGED') == '1' {
			assert C.vmd_test_view_command(c'Page View', c'分页视图')
			assert doc.paged && !doc.read_only
		}
		other := os.join_path(os.dir(doc.path), 'Other.md')
		os.write_file(other, '另一个标签。\n') or { panic(err) }
		window.open_tab(other) or { panic(err) }
		window.activate_tab(0)
		assert window.current().id == id
		after_native_test(fn () {
			mut doc := (unsafe { desktop }).current()
			anchor := doc.source.index('采购记录 35') or { panic('Missing fixture paragraph') }
			doc.set_source_caret(anchor)
			doc.prepare_visual_editor()
			ui.refresh()
			doc.restore_visual_selection()
			doc.reveal_visual_caret()
			after_native_test(fn () { select_read_only_fixture() })
		})
	}

	fn select_read_only_fixture() {
		doc := (unsafe { desktop }).current()
		type_dirty_tab_text('草稿')
		after_pinyin_command(fn () {
			doc := (unsafe { desktop }).current()
			assert doc.dirty() && doc.source.contains('草稿')
			text := doc.visual_text()
			assert text.contains('采购记录 35')
			ui.text_area_set_selection(doc.visual_id(), 0, 2)
			after_native_test(fn () {
				doc := (unsafe { desktop }).current()
				range := doc.rendered_selection() or { panic('Missing native selection') }
				scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
				assert scroll > 0
				source := doc.source.clone()
				saved := doc.original.text.clone()
				id := doc.id
				assert C.vmd_test_click_studio_button(ui.native_window_handle(), c'read-only')
				after_native_test(fn [id, source, saved, scroll, range] () {
					verify_read_only_fixture(id, source, saved, scroll, range)
				})
			})
		})
	}

	fn verify_read_only_fixture(id string, source string, saved string, scroll f64, range ui.TextViewRange) {
		mut window := unsafe { desktop }
		mut doc := window.current()
		assert doc.id == id && doc.mode == .edit && doc.read_only
		assert (doc.rendered_selection() or { panic("Selection lost") }) == range
		assert ui.scroll_offset(ui.text_view_scroll_id(preview_id)) == scroll, 'expected ${scroll}, actual ${ui.scroll_offset(ui.text_view_scroll_id(preview_id))}'
		assert_dirty_tab_state(doc, source)
		assert native_text_view(doc.visual_id()) == none
		assert !C.vmd_test_has_view(ui.native_window_handle(), c'selection-actions')
		assert C.vmd_test_copy_selection(ui.native_window_handle(), doc.preview.doc.text[range.start..range.end].str)
		before_review := doc.review.entries.clone()
		on_action('review:accept:missing')
		on_action('review:comment')
		on_action('review:track')
		assert doc.review.entries == before_review && !doc.review.tracking
		on_action('review:section:comments')
		assert doc.review.section == .comments
		assert !window.can_run_desktop_plugin()
		mut blocked := false
		window.apply_plugin_outcome(mut doc, DesktopPluginOutcome{}) or {
			assert err.msg() == tr(.read_only_mode)
			blocked = true
		}
		assert blocked
		assert C.vmd_test_paste_selection(ui.native_window_handle(), c'不能粘贴', false)
		assert doc.source == source
		if os.getenv('VMD_TEST_SYSTEM_PINYIN') == '1' {
			assert C.vmd_test_select_pinyin()
			after_pinyin_command(fn [id, source, saved, range] () {
				C.vmd_test_type_pinyin()
				after_pinyin_command(fn [id, source, saved, range] () {
					assert !visual_has_marked_text()
					C.vmd_test_ime_key(49, 0)
					after_pinyin_command(fn [id, source, saved, range] () {
						assert !visual_has_marked_text()
						verify_read_only_tab_roundtrip(id, source, saved, range)
					})
				})
			})
		} else {
			verify_read_only_tab_roundtrip(id, source, saved, range)
		}
	}

	fn verify_read_only_tab_roundtrip(id string, source string, saved string, range ui.TextViewRange) {
		mut window := unsafe { desktop }
		app := window.current()
		assert_dirty_tab_state(app, source)
		assert (os.read_file(app.path) or { panic(err) }) == saved
		assert (app.rendered_selection() or { panic("Selection lost") }) == range
		window.activate_tab(1)
		assert !window.current().read_only
		window.activate_tab(0)
		assert window.current().id == id && window.current().read_only
		on_action('source')
		after_native_test(fn [id, source, range] () {
			doc := (unsafe { desktop }).current()
			assert doc.mode == .source && doc.read_only
			assert ui.text(doc.editor_text_id()) == source
			assert C.vmd_test_paste_selection(ui.native_window_handle(), c'源码也不能粘贴', false)
			assert ui.text(doc.editor_text_id()) == source
			on_action('source')
			after_native_test(fn [id, source, range] () {
				doc := (unsafe { desktop }).current()
				assert doc.mode == .edit && doc.read_only
				assert (doc.rendered_selection() or { panic('Selection lost after Source') }) == range
				unlock_read_only_fixture(id, source, range)
			})
		})
	}

	fn unlock_read_only_fixture(id string, source string, range ui.TextViewRange) {
		on_action('read-only')
		after_native_test(fn [id, source, range] () {
			doc := (unsafe { desktop }).current()
			assert doc.id == id && doc.mode == .edit && !doc.read_only
			assert_dirty_tab_state(doc, source)
			assert (doc.rendered_selection() or { panic("Selection lost") }) == range
			on_action('read-only')
			after_native_test(fn [source] () {
				mut window := unsafe { desktop }
				mut doc := window.current()
				window.perform_review_action(mut doc, 'review:locate:existing-comment') or { panic(err) }
				assert doc.review.selected_id == 'existing-comment'
				assert doc.review.target != none
				assert_dirty_tab_state(doc, source)
				link := doc.preview.doc.links.index('#acceptance')
				assert link >= 0
				on_action('${preview_id}:component:link:${link}')
				after_native_test(fn [source] () {
					mut doc := (unsafe { desktop }).current()
					target := doc.preview.headings.filter(it.label == 'Acceptance')[0] or { panic('Missing target') }
					assert doc.source_caret() == target.source_offset
					assert_dirty_tab_state(doc, source)
					first := doc.preview.doc.text.index('采购记录 04') or { panic('Missing selection start') }
					last := doc.preview.doc.text.index('采购记录 40') or { panic('Missing selection end') }
					multi := ui.TextViewRange{ start: first, end: last + '采购记录'.len }
					doc.visual.selection = VisualSelection{ anchor: multi.start, end: multi.end }
					on_action('read-only')
					after_native_test(fn [source, multi] () {
						doc := (unsafe { desktop }).current()
						assert !doc.read_only
						assert (doc.rendered_selection() or { panic('Passage selection lost') }) == multi
						assert_dirty_tab_state(doc, source)
						println('PASS: Read-only preserves drafts, single-block and long passage selections, and scroll. Source, links and comments work. Paste, macros, review writes and system Pinyin are blocked when enabled.')
						exit(0)
					})
				})
			})
		})
	}
}
