module main

import os
import ui
import vmarkdown

const desktop = &DesktopWindow{}
const app_name = 'MarkDocX'
const preview_id = 'document'

fn desktop_file_extensions() []string {
	mut extensions:=vmarkdown.markdown_file_extensions.clone()
	extensions << 'mdocx'
	return extensions
}

fn main() {
	defer { if os.is_dir(native_cache_root) { os.rmdir_all(native_cache_root) or {} } }
	$if windows && desktop_native_document ? {
		enable_windows_native_document()
	}
	mut window := unsafe { desktop }
	$if macos { C.mdx_upgrade_preferences() }
	window.preferences = load_desktop_preferences()
	window.review_author = window.preferences.review_author
	window.recent_files = load_recent_files()
	$if macos {
		C.mdx_watch_native_files(open_native_event)
		window.local_plugins = desktop_plugin_files()
		ui.on_drop(handle_document_drop)
		window.load_draft_recovery()
	}
	paths := $if macos { macos_document_paths(os.args[1..]) } $else { os.args[1..] }
	for path in paths {
		$if windows && desktop_native_document ? {
			if path == '--native-document' {
				continue
			}
		}
		if os.is_dir(path) {
			window.directory.open(path) or { window.empty.set_status(.directory_failed, err.msg()) }
		} else {
			window.open_tab(path) or { window.empty.set_status(.open_failed, err.msg()) }
		}
	}
	if window.documents.len == 0 && window.empty.status == .none && window.directory.root == '' {
		window.new_tab()
	}
	ui.on_window_ready(fn () {
		mut window := unsafe { desktop }
		$if macos {
			configure_document_window()
			C.mdx_review_watch(online_current, online_receive, online_ack)
			C.mdx_start_account(refresh_account_header, account_manage_links)
			resume_word_cleanup()
			observe_tab_context_clicks()
			observe_native_selection()
			observe_review_clicks()
			apply_window_appearance(window.preferences.appearance)
		} $else $if windows {
			configure_windows_document_window()
		}
		save_recent_files(window.recent_files)
		window.preferences.follow_appearance()
		window.restore_active()
		$if macos {
			run_draft_recovery_checkpoint(unsafe { nil })
		}
		if folder := workspace_semantic_directory() {
			if os.is_file(workspace_semantic_model(folder)) {
				window.search.semantic_enabled = true
				schedule_semantic_poll(0.3)
			}
		}
		$if macos && desktop_perf ? {
			start_desktop_perf()
		}
		$if macos && desktop_ui_test ? {
			run_macos_ui_test()
		}
		$if macos && workflow_ui_test ? {
			ui.after(1.0, fn () { workflow_gui(0, 0) })
		}
	})
	$if !macos {
		ui.on_pointer_move(update_table_pointer)
	}
	ui.on_scroll(fn (id string) {
		mut window := unsafe { desktop }
		if window.about_open || window.settings_open {
			return
		}
		handle_directory_scroll(id)
		$if macos {
			if id == review_scroll_id {
				C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, update_review_glass)
			}
		}
		if id == workspace_results_id && window.search.visible {
			window.search.track_scroll()
			return
		}
		mut app := window.current()
		if id == thumbnail_id {
			next:=ui.scroll_offset(thumbnail_id)
			refresh:=int(next/thumbnail_step)!=int(app.thumbnail_offset/thumbnail_step)
			app.thumbnail_offset=next
			if refresh {ui.request_refresh()}
			return
		}
		if id == outline_scroll_id {
			app.track_outline_scroll()
			return
		}
		if id == ui.text_view_scroll_id(preview_id) && app.mode != .source {
			app.track_preview_scroll()
			$if macos {app.sync_thumbnails()}
			if app.mode == .edit && (app.table_regions.len > 0 || app.table_insertions.len > 0) {
				if app.table_menu != none {
					app.table_menu = none
					ui.request_refresh()
				}
				app.update_table_hover(app.content_frame(ui.bounds()), window.table_pointer)
			}
		} else if app.mode == .source && id == ui.code_editor_scroll_id(app.editor_id()) {
			app.track_source_scroll(id)
		}
	})
	ui.on_key(handle_visual_key)
	$if linux {
		ui.set_window_event_filter(handle_linux_text_event)
	} $else {
		ui.on_key_event(handle_native_text_shortcut)
	}
	ui.run_window(app_name, 1080, 760, build, on_action)
}

fn document_menu_key(menus []ui.Menu, event ui.KeyEvent) ?string {
	$if !macos {
		if event.cmd {
			return none
		}
	}
	if !event.cmd && !event.ctrl {
		return none
	}
	pressed := ui.MenuShortcut{
		key:   event.code.name()
		cmd:   event.cmd
		ctrl:  event.ctrl
		alt:   event.alt
		shift: event.shift
	}
	for menu in menus {
		if item := ui.find_menu_shortcut(menu.items, pressed) {
			return item.id
		}
	}
	return none
}

fn run_document_menu_key(event ui.KeyEvent) bool {
	$if !macos {
		if event.ctrl && !event.cmd && !event.alt {
			if event.code == .z && (run_desktop_edit_history(event.shift)
				|| (ui.focused_text_area_id() == '' && run_preview_task_history(event.shift))) {
				return true
			}
			if event.code == .y && !event.shift && run_desktop_edit_history(true) {
				return true
			}
		}
	}
	action := document_menu_key(ui.menu_bar(), event) or { return false }
	on_action(action)
	return true
}

fn on_action(action string) {
	mut window := unsafe { desktop }
	if !window.current().permits_document_action(action) { return }
	$if macos {
		if action.starts_with('chart:') {
   window.chart_action(action) or { ui.alert('MarkDocX',err.msg()) }
   return
  }
  if action.starts_with('binding:') {
			window.binding_action(action) or { ui.alert('MarkDocX',err.msg()) }
			return
		}
		if action == 'close' && C.mdx_close_key_share() { return }
		if action.starts_with('chrome:') {
			if !visual_has_marked_text() { window.toolbar_action(action) }
			return
		}
		// Saving would copy the live field into Markdown, including marked Pinyin.
		if (action in ['new-tab', 'save', 'close', 'toggle-sidebar', 'show-outline', 'review:show', 'agent:show',
			'review:track', 'toggle-directory', 'workspace-search', 'workspace-search-open']
			|| action.starts_with(sidebar_tabs_id + ':component:') || action.starts_with(tabs_id + ':component:')
			|| action.starts_with('appearance:') || action.starts_with('language:')) && visual_has_marked_text() {
			return
		}
		if action == 'online-share' {
			window.share_current() or { ui.alert('MarkDocX Share', err.msg()) }
			return
		}
		if action == 'online-manage' {
			C.mdx_open_share(unsafe { nil }, 0, ''.str, online_receive, window.preferences.chinese())
			return
		}
		if action == 'native-backup' {
			window.backup_project() or {ui.alert('MarkDocX',err.msg())}
			return
		}
		if action.starts_with('version-diff:') {
			window.inspect_version(action) or { ui.alert('MarkDocX', err.msg()) }
			return
		}
		if action == 'native-history' {
			window.native_history() or { ui.alert('MarkDocX',err.msg()) }
			return
		}
		if action == 'native-compare' {
			window.compare_native() or { ui.alert('MarkDocX',err.msg()) }
			return
		}
		if action in ['dismiss-format','disable-format'] {
            mut doc:=window.current()
            doc.format_hint_hidden=true
            if action=='disable-format' { C.mdx_hide_hint() }
            ui.refresh()
            return
        }
        if action in ['default-md','default-mdx'] {
            C.mdx_default_editor(action=='default-mdx',window.preferences.chinese())
            return
        }
        if action=='markdown-export' {
            window.export_markdown() or {ui.alert('MarkDocX',err.msg())}
            return
        }
        if action in ['native-save','native-share'] {
			window.save_native_copy(action == 'native-share') or { ui.alert('MarkDocX',err.msg()) }
			mut active := window.current()
			if active.sidebar_tab == .versions && active.sidebar_visible { active.refresh_versions() ui.refresh() }
			return
		}
		if action == 'proof-center' {
			window.proof_center() or { ui.alert('专业审校中心',err.msg()) }
			return
		}
		if action == 'ai-check' {
			window.start_smart_check() or { ui.alert('MarkDocX AI',err.msg()) }
			return
		}
		if action == 'ai-polish' {
			window.start_polish() or { ui.alert('MarkDocX AI',err.msg()) }
			return
		}
		if action == 'ai-inline' {
			mut target := window.current()
			begin_inline_edit(mut target) or { ui.alert('MarkDocX AI', err.msg()) }
			return
		}
		if action.starts_with('agent:') {
			window.agent_action(action) or { ui.alert('MarkDocX AI', err.msg()) }
			return
		}
		if action == 'workbench' {
			window.workbench() or { ui.alert('MarkDocX', err.msg()) }
			return
		}
		if action == 'compare-word' {
			window.compare_word() or { ui.alert('Word',err.msg()) }
			return
		}
		if action == 'import-word' {
			window.import_word() or { ui.alert('Word', err.msg()) }
			return
		}
		if action.starts_with('inspector:') {
			window.inspect_action(action.all_after('inspector:')) or { ui.alert(property_title(), err.msg()) }
			return
		}
		if action=='commands' {
			window.pick_command()
			return
		}
		if action.starts_with('grid:') {
			window.grid_action(action.all_after('grid:')) or {ui.alert(if window.preferences.chinese(){'表格'}else{'Table'},err.msg())}
			return
		}
		if action.starts_with('style:') {
			window.style_action(action.all_after('style:')) or {ui.alert(style_tab_title(),err.msg())}
			return
		}
		if action.starts_with('structure:') {
			window.structure_action(action.all_after('structure:')) or {ui.alert(structure_title(window.preferences.chinese()),err.msg())}
			return
		}
		if action == 'ruler-paragraph' {
			window.page_action('paper:paragraph') or { ui.alert(tr(.page_layout), err.msg()) }
			return
		}
		if action.starts_with('paper:') {
			window.page_action(action) or { ui.alert(tr(.page_layout), err.msg()) }
			return
		}
		if action.starts_with('object:') {
			window.edit_local_object(action) or { ui.alert(tr(.local_objects), err.msg()) }
			return
		}
		if action == 'download-cli' {
			if !ui.open_url('https://github.com/guweigang/vmarkdown/releases/latest#assets') {
				ui.alert(tr(.download_cli), tr(.download_cli_failed))
			}
			return
		}
		if window.handle_plugin_studio(action) {
			return
		}
	}
	$if windows {
		if window.handle_windows_review_author(action) || window.handle_windows_tab_menu(action) {
			return
		}
	}
	if window.handle_settings_action(action) || window.handle_about_action(action) {
		return
	}
	$if macos {
		if window.handle_desktop_script_action(action) {
			return
		}
	}
	if window.handle_workspace_search(action) {
		return
	}
	if window.handle_preview_task(action) || window.handle_selection_format(action) || window.handle_table_menu(action) {
		return
	}
	if window.handle_recent_file_action(action) || window.handle_sidebar_action(action) || window.review_action(action) || window.handle_preferences(action) || window.handle_directory_action(action)
		|| window.handle_tab_action(action) {
		return
	}
	mut app := window.current()
	$if macos {
		if !app.read_only && (window.chapter_pointer(action) || app.handle_ruler(action) || app.handle_resize(action)) { return }
	}
	if window.handle_directory_resize(action) || app.handle_outline_resize(action)
		|| window.handle_visual_pointer(action) {
		return
	}
	if app.mode == .source && action == app.editor_text_id() {
		if visual_has_marked_text(){return}
		before := app.source
		app.read_editor()
		app.update_slash_edit(before, false)
		app.set_status(.none, '')
		ui.refresh()
		return
	}
	if app.mode == .edit && action == app.visual_id() {
		if !visual_has_marked_text() {
			before := app.source
			$if macos {
				chrome := window.visual_edit_chrome(app)
				app.update_native_visual_edit(window, before, chrome)
			} $else $if windows {
				app.update_windows_visual_edit(mut window, before)
			} $else {
				app.apply_visual_input(window, before)
				if app.review.tracking && app.visual.pending_lines == 0 {
					app.sync_visual_editor_text()
				}
				ui.refresh()
				if app.visual.pending_lines == 0 {
					app.restore_visual_selection()
					app.reveal_visual_caret()
				}
			}
		}
		return
	}
	if app.mode in [.edit, .preview] {
		if event := ui.text_view_event_from_action(preview_id, app.preview.doc, [], action) {
			if event.kind == .copy_code {
				if ui.set_clipboard_text(event.code) {
					app.copied_code_block = event.block
					app.set_status(.copied, '')
				} else {
					app.set_status(.copy_failed, '')
				}
				ui.refresh()
				return
			}
		}
	}
	if menu := app.slash_menu {
		if action == 'slash-back' {
			app.return_from_slash_group(menu)
			ui.refresh()
			return
		}
		if action.starts_with('slash-row:') {
			app.choose_slash_entry(menu, action.all_after('slash-row:').int())
			return
		}
		app.slash_menu = none
	}
	match action {
		'new-tab', 'empty-new-tab' {
			app.capture_view()
			window.new_tab()
			window.restore_active()
			return
		}
		'open-directory' {
			window.choose_directory()
			return
		}
		'toggle-directory' {
			$if macos { if app.navigation!=.none {window.navigate(.none)} }
			window.toggle_directory()
			return
		}
		'show-file-in-tree' {
			window.show_file_in_tree()
			return
		}
		'workspace-more' {
			$if macos {
				C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, show_workspace_menu)
			} $else {
				on_action('open')
			}
			return
		}
		'open' {
			mut directory := ''
			$if macos && desktop_ui_test ? {
				if fixture := os.getenv_opt('VMD_TEST_MARKDOWN') {
					directory = os.dir(os.real_path(fixture))
				}
			}
			paths := ui.open_file_dialog(
				title:     tr(.open_markdown)
				directory: directory
				multiple:  true
				filters:   [
					ui.FileDialogFilter{
						name:       'Markdown'
						extensions: desktop_file_extensions()
					},
				]
			)
			if paths.len > 0 {
				app.capture_view()
				mut open_error := ''
				for path in paths {
					window.open_tab(path) or { open_error = err.msg() }
				}
				mut opened := window.current()
				if open_error.len > 0 {
					opened.set_status(.open_failed, open_error)
				}
				window.restore_active()
			}
			return
		}
		'close' {
			if window.active >= 0 {
				window.confirm_close(window.active)
			}
			return
		}
		'selection:copy' {
			if cells := app.table_axis_clipboard() {
				ok := ui.set_clipboard_text(cells)
				app.set_status(if ok { .copied } else { .copy_failed }, '')
			} else if range := app.rendered_selection() {
				ok := ui.set_clipboard_text(app.preview.doc.text[range.start..range.end])
				app.set_status(if ok { .copied } else { .copy_failed }, '')
			}
		}
		'copy' {
			if app.mode == .edit {
				app.capture_view()
			}
			if app.id.len > 0 {
				text := app.plain_text() or {
					app.set_status(.copy_failed, err.msg())
					ui.refresh()
					return
				}
				app.set_status(if ui.set_clipboard_text(text) { .copied } else { .copy_failed }, '')
			}
		}
		'save' {
			if app.mode == .edit {
				app.capture_view()
				$if macos {
					if app.dirty() && !app.read_only {
						zh := window.preferences.chinese()
						app.update_doc_fields(zh) or {
							// A damaged field must never prevent saving the user's text.
							message := if zh { '自动更新已跳过，将按原文保存。' } else { 'Fields were left unchanged. Saving the current text.' }
							ui.alert(structure_title(zh), message + '\n' + err.msg())
						}
					}
				}
			}
			if app.mode == .source {
				app.capture_view()
			}
			source_offset := app.editor_y
			mut restored_tab := false
			if app.has_saved_suggestions() {
				app.set_status(.review_changes_saved, '')
			} else if app.id.len > 0 && app.path.len == 0 {
				if saved := window.save_untitled(mut app) {
					if !saved { return }
					restored_tab = true
				} else {
					app.set_status(.save_failed, err.msg())
				}
			} else if app.path.len > 0 && app.dirty() {
				app.save_document() or { app.set_status(.save_failed, err.msg()) }
			}
			window.checkpoint_drafts({}, true)
			if app.status == .saved && window.search.semantic_enabled
				&& window.directory.relative_file(app.path) != none {
				window.search.semantic_revision++
				schedule_semantic_poll(0.01)
			}
			if !restored_tab { ui.refresh() }
			$if macos {
				if app.mode == .source {
					app.restore_source_save_scroll(source_offset, restored_tab)
				}
			}
			return
		}
		'toggle-sidebar' {
			if app.id.len > 0 {
				app.toggle_sidebar()
				return
			}
		}
		'show-outline' {
			if app.id != '' {
				$if macos {window.navigate(.outline)} $else {app.select_sidebar_tab(.outline)}
			}
			return
		}
		'tab-next', 'tab-previous' {
			window.cycle_tab(if action == 'tab-next' { 1 } else { -1 })
			return
		}
		'read-only' {
			window.toggle_read_only()
			return
		}
		'edit', 'source' {
			mode := if action == 'source' && app.mode != .source { DesktopMode.source } else { DesktopMode.edit }
			app.switch_mode(mode)
			return
		}
		'back' {
			if app.mode != .source && app.returns.len > 0 {
				position := app.returns.pop()
				app.set_source_caret(position.source)
				app.visual.initialized = position.anchored
				app.preview_y = position.scroll_y
				if app.uses_reader_pages() {
					if anchor := position.reader_anchor {
						app.measure_reader_page(anchor.page)
						app.preview_y = app.reader_pages.anchor_offset(anchor)
					}
					app.reader_scroll = none
					ui.refresh()
				}
				ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
			}
		}
		else {
			if action.starts_with('heading:') {
				app.select_heading(action.all_after('heading:').int())
			} else if app.mode != .source {
				if href := ui.text_view_link_from_action(preview_id, app.preview.doc, action) {
					window.navigate_url(href)
				}
			} else if app.mode == .source {
				if step := ui.code_editor_update(app.editor_config(app.content_frame(ui.bounds())), action) {
					app.editor_selection = step.selection
					app.apply_editor_selection()
				}
			}
		}
	}
	ui.refresh()
}

fn (mut app Desktop) navigate_anchor(raw_url string) {
	url:=publication_target(raw_url)
	target := app.preview.anchors[url] or {
		if url.starts_with('#') {
			app.navigate_heading_fragment(url)
		}
		return
	}
	if url.starts_with('#fn-') || url.starts_with(field_link) {
		scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		app.returns << ReferencePosition{
			scroll_y:      scroll
			reader_anchor: if app.uses_reader_pages() {
				app.reader_pages.anchor(scroll)
			} else {
				none
			}
			source:        app.source_caret()
			anchored:      app.visual.initialized
		}
	} else if app.returns.len > 0 {
		app.returns.pop()
	}
	if offset := app.preview.anchor_source[url] {
		app.set_source_caret(offset)
	}
	app.jump(target)
}
