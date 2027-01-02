module main

import math
import os
import ui
import vmarkdown

const tabs_id = 'documents'
const header_edge_inset = 12.0
const header_rightmost_inset = header_edge_inset + toolbar_control_size
const new_tab_inset = header_rightmost_inset + toolbar_control_size + 6
const header_action_step = toolbar_control_size + 2
const header_pair_width = header_action_step + toolbar_control_size
const header_group_gap = 6.0
const header_tab_gap = 8.0
const tab_rail_outset = 3.0
const document_tab_rail_top = header_height - 2
const tab_bar_leading = 104.0
const workspace_more_x = $if macos { header_edge_inset + header_action_step } $else { 51.0 }
const document_tab_dirty_badge = '•'
const document_tab_dot_size = 6.0
const document_tab_pill_spacing = 4.0

enum TabCloseScope {
	tab
	others
	left
	right
}

enum TabCloseChoice {
	cancel
	save
	discard
}

fn (scope TabCloseScope) label() UiText {
	return match scope {
		.tab { .close_tab }
		.others { .close_other_tabs }
		.left { .close_tabs_left }
		.right { .close_tabs_right }
	}
}

@[heap]
struct DesktopWindow {
mut:
	local_plugins         []InstalledDesktopPlugin
	plugin_studio         DesktopPluginStudio
	studio_parked []DesktopPluginStudio
	studio_serial int
	studio_wrap bool = true
	plugin_language       PluginLanguageState
	grid_running bool
	grid_pending []GridCalculationJob
	script_busy           bool
	web_verification_url  string
	documents             []&Desktop
	recovery              DraftRecovery
	active                int = -1
	tab_clock             u64
	tab_view_width        f64
	tab_reveal_pending    bool
	next_id               int
	untitled              int
	preferences           DesktopPreferences
	about_open            bool
	settings_open         bool
	settings_model        string
	settings_error        string
	empty                 &Desktop = &Desktop{}
	remote_images         RemoteImages
	mermaid_renderer      MermaidRenderer
	highlight_loaded      bool
	highlight_context     voidptr
	code_highlights       map[string][]CodeColorSpan
	code_highlight_budget CacheBudget
	directory             DirectoryPane
	review_store          ReviewStore = JsonReviewStore{}
	review_author         string
	review_author_open    bool
	review_author_focus   string
	recent_files          []string
	pending_selection     ?DesktopTextSelection
	table_pointer         ?TableMenuPointer
	table_insert_press    ?TableInsertionPress
	drag_scroll           VisualDragScroll
	text_drop             ?TextDrop
	search                WorkspaceSearchPane
	edit_chrome_pending   bool
	edit_chrome           EditChromeChanges
}

fn (mut window DesktopWindow) new_tab() {
	if window.documents.len >= desktop_tab_limit {
		window.current().set_status(.document_tab_limit, '')
		return
	}
	window.untitled++
	window.documents << &Desktop{
		id:              'file-${window.next_id}'
		untitled_number: window.untitled
		sidebar_tab: $if macos { .properties } $else { .outline }
		mode:            .edit
	}
	window.next_id++
	window.active = window.documents.len - 1
	window.trim_background_documents()
}

fn (window &DesktopWindow) current() &Desktop {
	if window.active >= 0 {
		return window.documents[window.active]
	}
	return window.empty
}

fn (mut window DesktopWindow) open_tab(path string) ! {
	absolute := os.real_path(path)
	for i, document in window.documents {
		if document.path == absolute {
			window.active = i
			window.remember_recent_file(absolute)
			return
		}
	}
	if window.documents.len >= desktop_tab_limit {
		return error(tr(.document_tab_limit))
	}
	original := read_desktop_document(absolute)!
	if window.open_text_bytes() + original.text.len > desktop_open_text_bytes {
		return error(tr(.document_buffer_limit))
	}
	mut document := &Desktop{ id: 'file-${window.next_id}',sidebar_tab: $if macos { .properties } $else { .outline } }
	document.load_document(absolute, original)!
	window.load_review_entries(mut document) or {
		document.set_status(.review_load_failed, err.msg())
	}
	window.next_id++
	window.documents << document
	window.active = window.documents.len - 1
	window.remember_recent_file(absolute)
	window.trim_background_documents()
}

fn (mut window DesktopWindow) close_tab(index int) {
	window.documents.delete(index)
	if window.active > index || window.active == window.documents.len {
		window.active--
	}
}

fn (window &DesktopWindow) trailing_header_inset() f64 {
	$if macos {
		return header_edge_inset
	}
	return new_tab_inset
}

fn (window &DesktopWindow) tab_config(width f64, theme ui.ComponentTheme) ui.TabBarConfig {
	mut items := []ui.TabBarItem{cap: window.documents.len}
	for document in window.documents {
		name := document.title()
		icon := $if windows { 'doc' } $else { '' }
		dirty := document.dirty()
		state := if dirty { tr(.unsaved_tab) } else { '' }
		badge := $if macos { if dirty { document_tab_dirty_badge } else { '' } } $else { state }
		caption := if dirty { '${name} — ${state}' } else { name }
		path := if document.path == '' { name } else { document.path }
		items << ui.TabBarItem{
			id:                  document.id
			label:               name
			icon:                icon
			badge:               badge
			badge_tone:          .warning
			tooltip:             if dirty { '${path}\n${state}' } else { path }
			accessibility_label: caption
			closable:            true
		}
	}
	variant := $if windows { ui.TabVariant.tab } $else { ui.TabVariant.pill }
	height := ui.tab_bar_height(variant, .medium)
	y := $if macos {
		document_tab_rail_top + tab_rail_outset
	} $else $if windows {
		header_height - height
	} $else {
		header_height + (tab_row_height - height) / 2
	}
	leading := $if macos {
		header_edge_inset + tab_rail_outset
	} $else {
		tab_bar_leading
	}
	trailing_gap := $if macos { tab_rail_outset } $else { 10.0 }
	rail_width := math.max(0, width - window.trailing_header_inset() - leading - trailing_gap)
	mut min_width := 115.0
	mut max_width := 205.0
	$if macos {
		if items.len > 0 {
			share := math.floor((rail_width - document_tab_pill_spacing * f64(items.len - 1)) / f64(items.len))
			// Keep a few tabs fully visible by shortening their filenames before scrolling.
			// Reserve room for the unsaved dot, a readable filename and the close target.
			if share >= 100 {
				min_width = math.min(min_width, share)
				max_width = math.min(max_width, share)
			}
		}
	}
	return ui.TabBarConfig{
		id:            tabs_id
		frame:         ui.rect(leading, y, rail_width, height)
		items:         items
		state:         ui.TabBarState{ selected: window.current().id }
		theme:         ui.ComponentTheme{ ...theme, primary: theme.background, primary_foreground: theme.foreground }
		variant:       variant
		min_tab_width: min_width
		max_tab_width: max_width
		fill:          $if windows { false } $else { true }
		animate:       false
		offset:        $if macos { ui.scroll_horizontal_offset(ui.tab_bar_scroll_id(tabs_id)) } $else { 0.0 }
	}
}

fn (window &DesktopWindow) tab_header(width f64, theme ui.ComponentTheme) ui.Element {
	$if macos {
		return window.document_toolbar(width, theme)
	}
	config := window.tab_config(width, theme)
	y := config.frame.y + (config.frame.height - toolbar_control_size) / 2
	shown := window.directory_width(width) > 0
	files := tr(if shown { .hide_files } else if window.directory.root == '' { .open_directory } else { .show_files })
	search := width - header_rightmost_inset
	add := search - toolbar_control_size - 6
	mut controls := [
		toolbar_glass('workspace', header_edge_inset, 78, header_height),
		toolbar_glass('new-tab', add, toolbar_control_size, header_height),
		toolbar_glass('workspace-search', search, toolbar_control_size, header_height),
		toolbar_icon_at('toggle-directory', files, 'sidebar.left', ui.rect(13,y,toolbar_control_size,toolbar_control_size),toolbar_symbol_size,shown,theme),
		toolbar_icon_at('workspace-more', tr(.workspace_more), 'ellipsis',ui.rect(workspace_more_x,y,toolbar_control_size,toolbar_control_size),toolbar_symbol_size,false,theme),
		toolbar_icon_at('new-tab', tr(.new_tab), 'plus',ui.rect(add,y,toolbar_control_size,toolbar_control_size),toolbar_symbol_size,false,theme),
		toolbar_icon_at('workspace-search-open',tr(.workspace_search),'magnifyingglass',ui.rect(search,y,toolbar_control_size,toolbar_control_size),toolbar_symbol_size,window.search.visible,theme),
	]
	$if windows {
		if bar := ui.tab_bar(config) { controls << window.windows_tab_menus(bar) }
	}
	return ui.view('document-header',ui.rect(0,0,width,header_height),ui.BoxStyle{bg:theme.muted,border_bottom:1,border_color:theme.border},controls)
}

// Keep the selected pill readable while showing the glass beneath it.
fn tint_glass_tab_selection(bar ui.Element, tint u32) ui.Element {
	mut slots := bar.children.clone()
	for i, slot in slots {
		if slot.key != 'strip' {
			continue
		}
		mut tabs := slot.children.clone()
		for j, tab in tabs {
			if tab.key.starts_with('indicator:') {
				tabs[j] = ui.Element{ ...tab, box: ui.BoxStyle{ ...tab.box, bg: tint, opacity: 0.12 } }
			}
			$if macos {
				if tab.key.starts_with('tab:') {
					tabs[j] = align_document_tab(tab)
				}
			}
		}
		// AppKit uses the horizontal scroller flag to enable wheel scrolling
		// and programmatic reveal. The native toolbar hides only the overlay.
		hide_scroller := $if macos { false } $else { slot.disable_scroll }
		slots[i] = ui.Element{ ...slot, children: tabs, disable_scroll: hide_scroller }
		break
	}
	return ui.Element{ ...bar, children: slots }
}

fn align_document_tab(tab ui.Element) ui.Element {
	mut children := tab.children.clone()
	mut label_index := -1
	mut close_shift := 0.0
	for i, child in children {
		if child.key == 'label' {
			label_index = i
		} else if child.key == 'badge' && label_index >= 0 {
			label := children[label_index]
			size := document_tab_dot_size
			width := math.ceil(ui.measure_text_width(label.text, label.text_style))
			// Reclaim the text badge's extra width. On the narrowest tabs also
			// tighten the gaps so the filename keeps room for a prefix and an ellipsis.
			gain := child.frame.width - size
			remaining := math.max(0, width - label.frame.width)
			compact := tab.frame.width < 90 && remaining > gain
			leading := if compact { 8.0 } else { 0.0 }
			gap := if compact { 2.0 } else { 0.0 }
			close_shift = if compact { 3.0 } else { 0.0 }
			growth := math.min(remaining, gain + leading + close_shift + 2 * gap)
			children[label_index] = ui.Element{
				...label
				frame: ui.Rect{ ...label.frame, x: label.frame.x - leading, width: label.frame.width + growth }
			}
			dot_x := child.frame.x + growth - leading - gap
			frame := ui.rect(dot_x, (tab.frame.height - size) / 2, size, size)
			children[i] = ui.Element{
				...ui.view('document-dirty-' + tab.key, frame, ui.BoxStyle{ bg: child.box.bg, radius: size / 2 }, [])
				key: child.key
			}
		} else if child.key == 'close' {
			// Avoid rounding both the 17 pt hit area and the 10 pt symbol down the rail.
			height := 2 * math.ceil(child.frame.height / 2)
			mut symbols := child.children.clone()
			for k, symbol in symbols {
				symbols[k] = ui.Element{ ...symbol, frame: ui.Rect{ ...symbol.frame,
					y: (height - symbol.frame.height) / 2 } }
			}
			children[i] = ui.Element{
				...child
				frame: ui.Rect{ ...child.frame, x: child.frame.x + close_shift,
					y: (tab.frame.height - height) / 2, height: height }
				children: symbols
			}
		}
	}
	return ui.Element{ ...tab, children: children }
}

fn (mut window DesktopWindow) save_untitled(mut app Desktop) !bool {
	path := pick_untitled_path(app) or { return false }
	destination := window.untitled_destination(path)!
	window.checkpoint_drafts({window.active: destination}, true)
	window.write_untitled(mut app, destination)!
	// Save As changes the file identity but keeps the same native editor.
	window.refresh_active(true, desktop_uses_appkit && app.mode == .source)
	return true
}

fn pick_untitled_path(app &Desktop) ?string {
	$if macos && desktop_ui_test ? {
		if C.vmd_test_save_responses_active() {
			response := C.vmd_test_save_destination()
			if isnil(response) { return none }
			return os.real_path(unsafe { cstring_to_vstring(response) })
		}
	}
	paths := ui.save_file_dialog(
		title:    tr(.save_markdown)
		filename: app.title() + '.md'
		filters:  [ui.FileDialogFilter{ name: 'Markdown', extensions: ['md', 'markdown'] }]
	)
	return os.real_path(paths[0] or { return none })
}

struct UntitledDestination {
	path     string
	original ?vmarkdown.MarkdownFile
}

fn (window &DesktopWindow) untitled_destination(path string) !UntitledDestination {
	for document in window.documents {
		if document.path == path {
			return error(tr(.already_open))
		}
	}
	return UntitledDestination{
		path: path
		original: if os.exists(path) { ?vmarkdown.MarkdownFile(vmarkdown.read_markdown_file(path)!) } else { none }
	}
}

fn (mut window DesktopWindow) write_untitled(mut app Desktop, destination UntitledDestination) ! {
	path := destination.path
	if native_path(path) {return error('请使用「存储为 MarkDocX 文档…」创建原生文档。')}
	if original := destination.original {
		vmarkdown.save_markdown_file_if_unchanged(path, original, app.source)!
	} else {
		$if macos {
			create_new_desktop_document(path, app.source)!
		} $else {
			vmarkdown.create_file_exclusive(path, app.source.bytes())!
		}
	}
	$if macos && desktop_ui_test ? {
		if window.recovery.path != '' && os.getenv('VMD_TEST_DRAFT_RECOVERY_INTERRUPT') == 'rename' {
			C.vmd_test_interrupt_recovery(true)
		}
	}
	app.original = vmarkdown.read_markdown_file(path)!
	app.path = path
	if app.sidebar_tab in [.agent,.review] { app.load_agent() }
	window.remember_recent_file(path)
	app.set_status(.saved, '')
	window.directory.refresh_parent(path)
}

fn (mut window DesktopWindow) restore_active(reveal_tab ...bool) {
	window.refresh_active(reveal_tab[0] or { true }, false)
}

fn (mut window DesktopWindow) refresh_active(reveal_tab bool, keep_source bool) {
	window.trim_background_documents()
	// Pointer coordinates belong to the previous viewport, never to a document.
	window.table_pointer = none
	window.table_insert_press = none
	mut app := window.current()
	app.clear_table_pointer_state()
	$if macos {
		if app.sidebar_tab==.outline && app.id!='' {
			if app.sidebar_visible {app.navigation=.outline}
			app.sidebar_tab=.properties
			app.sidebar_visible=false
		}
	}
	if app.sidebar_tab in [.agent,.review] { app.load_agent() }
	$if macos {
		if app.sidebar_visible && app.sidebar_tab == .versions { app.refresh_versions() }
	}
	if app.mode != .source {
		app.resume_document_preview() or {
			app.mode = .source
			app.set_status(.preview_failed, err.msg())
		}
	}
	previous_root := window.directory.root
	window.directory.follow_file(window.directory.file_location(app))
	if previous_root != window.directory.root {
		window.search.cancel_index_sync()
	}
	if previous_root != window.directory.root && window.directory.shown {
		window.make_room_for_directory(mut app, ui.bounds().width)
	}
	window.install_menus()
	$if macos {
		app.update_window_document()
	}
	if !keep_source { app.source_highlight = none }
	// A layout notification from the outgoing view can precede selection restoration.
	restore_editor_y, restore_preview_y := app.editor_y, app.preview_y
	if app.editing_surface() && app.visual.selection.range() == none && app.search_highlight == none {
		app.prepare_visual_editor()
	}
	ui.refresh()
	schedule_idle_memory_release()
	if previous_root != window.directory.root && window.directory.shown {
		ui.scroll_to_offset(ui.tree_view_scroll_id(directory_tree_id), 0)
	}
	if app.id.len == 0 {
		set_desktop_window_title(app_name)
		return
	}
	set_desktop_window_title(app.title() + ' — ' + app_name)
	app.restore_sidebar_scroll()
	$if macos {app.restore_navigation()}
	if app.mode == .source {
		app.editor_y=restore_editor_y
		if !keep_source { app.restore_editor() }
	} else {
		app.preview_y=restore_preview_y
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), restore_preview_y)
		if app.mode == .edit {
			app.restore_visual_selection()
		}
	}
	if reveal_tab {
		$if macos {
			window.queue_tab_reveal()
		} $else {
			window.reveal_active_tab()
		}
	}
	window.reveal_directory_selection()
}

fn (window &DesktopWindow) reveal_active_tab() {
	config := window.tab_config(ui.bounds().width, desktop_theme())
	if offset := ui.tab_bar_reveal_offset(config, window.current().id) {
		if math.abs(offset - config.offset) > 0.5 {
			ui.scroll_to_horizontal_offset(ui.tab_bar_scroll_id(tabs_id), offset)
		}
	}
}

fn (window &DesktopWindow) active_tab_is_visible() bool {
	config := window.tab_config(ui.bounds().width, desktop_theme())
	layout := ui.tab_bar_layout(config) or { return false }
	if !layout.scrolls { return true }
	tab := layout.tabs[window.active] or { return false }
	return tab.x >= config.offset - 0.5 && tab.x + tab.width <= config.offset + layout.strip.width + 0.5
}

fn (mut window DesktopWindow) handle_tab_action(action string) bool {
	config := window.tab_config(ui.bounds().width, desktop_theme())
	step := ui.tab_bar_update(config, action) or {
		$if macos {
			// A wheel gesture can leave the active tab partially visible.
			// Clicking it again should reveal it even though selection did not change.
			selected := config.state.selected
			if selected != '' && action == ui.tab_bar_tab_action(tabs_id, selected) {
				if !window.active_tab_is_visible() {
					window.reveal_active_tab()
				}
				return true
			}
		}
		return false
	}
	for i, document in window.documents {
		if document.id == step.closed {
			$if macos {
				// The first click on a clipped tab, even on its faded x, only reveals it.
				if layout := ui.tab_bar_layout(config) {
					tab := layout.tabs[i]
					if layout.scrolls && (tab.x < config.offset - 0.5
						|| tab.x + tab.width > config.offset + layout.strip.width + 0.5) {
						if i == window.active { window.reveal_active_tab() } else { window.activate_tab(i) }
						return true
					}
				}
			}
			window.confirm_close(i)
			return true
		}
		if step.selected && document.id == step.state.selected {
			window.activate_tab(i)
			return true
		}
	}
	return true
}

fn (mut app Desktop) clear_table_pointer_state() {
	app.table_menu = none
	app.image_hover_frames.clear()
	app.image_hover = -1
	app.table_hover = -1
	app.table_insert_hover = ''
	app.table_insert_symbol = none
	app.table_range_drag = none
}

fn (mut window DesktopWindow) activate_tab(index int) {
	if index < 0 || index >= window.documents.len || visual_has_marked_text() { return }
	mut previous := window.current()
	previous.object_drag = none
	$if macos {
		if previous.image_move != none { window.cancel_image_move() }
		if previous.table_axis_drag != none { window.cancel_table_axis_drag() }
		if previous.table_block_drag != none { window.cancel_table_block_drag() }
	}
	previous.clear_table_pointer_state()
	previous.capture_view()
	window.active = index
	window.restore_active()
}

fn (mut window DesktopWindow) cycle_tab(direction int) {
	count := window.documents.len
	if count > 1 {
		window.activate_tab((window.active + count + direction) % count)
	}
}

fn confirm_workspace_close() bool {
	mut window := unsafe { desktop }
	$if macos {
		if window.plugin_studio.open {
			window.capture_plugin_draft()
		}
		if window.studio_dirty_names().len > 0
			&& !confirm_discard(tr(.plugin_studio_discard), window.studio_dirty_names().join('\n')) {
			return false
		}
	}
	targets := window.dirty_close_targets([]int{len: window.documents.len, init: index})
	if targets.len == 0 {
		window.clear_draft_recovery()
		return true
	}
	names := targets.map(window.tab_close_name(it))
	detail := if names.len == 1 {
		$if macos {
			tr(.save_close_single_details).replace('{name}', names[0])
		} $else {
			tr(.discard_details).replace('{name}', names[0])
		}
	} else {
		tr(.discard_window_details).replace('{names}', names.join('\n'))
	}
	allowed := window.confirm_tab_close_choice(detail, targets)
	if allowed { window.clear_draft_recovery() }
	return allowed
}

fn (mut window DesktopWindow) confirm_close(index int) {
	window.confirm_close_tabs(index, .tab)
}

fn (window &DesktopWindow) tab_close_targets(anchor int, scope TabCloseScope) []int {
	indices := []int{len: window.documents.len, init: index}
	return match scope {
		.tab { [anchor] }
		.others { indices.filter(it != anchor) }
		.left { indices[..anchor] }
		.right { indices[anchor + 1..] }
	}
}

fn (window &DesktopWindow) tab_close_name(index int) string {
	app := window.documents[index]
	title := app.title()
	if app.path != '' && window.documents.any(it.id != app.id && it.title() == title) {
		return app.path
	}
	return title
}

fn (app &Desktop) has_live_tab_edit() bool {
	if app.read_only || app.review.tracking { return false }
	id := if app.mode == .source { app.editor_text_id() } else if app.mode == .edit {
		app.visual_id()
	} else {
		return false
	}
	$if macos {
		if native_text_view(id) == none { return false }
	} $else {
		if ui.focused_text_area_id() != id { return false }
	}
	declared := if app.mode == .source { app.original.text } else { app.visual_text() }
	return ui.text(id) != declared
}

fn (window &DesktopWindow) dirty_close_targets(targets []int) []int {
	mut dirty := []int{}
	for target in targets {
		app := window.documents[target]
		if app.dirty() || (target == window.active && app.has_live_tab_edit()) {
			dirty << target
		}
	}
	return dirty
}

fn (window &DesktopWindow) tab_close_details(index int, scope TabCloseScope, total int, dirty []int) string {
	names := dirty.map(window.tab_close_name(it))
	if scope == .tab {
		key := $if macos { UiText.save_close_single_details } $else { UiText.discard_details }
		return tr(key).replace('{name}', names[0])
	}
	key := $if macos { UiText.save_close_tabs_details } $else { UiText.discard_tabs_details }
	return tr(key).replace_each([
		'{action}', tr(scope.label()),
		'{anchor}', window.tab_close_name(index),
		'{count}', total.str(),
		'{names}', names.join('\n'),
	])
}

fn (mut window DesktopWindow) confirm_tab_close_choice(detail string, dirty []int) bool {
	$if macos {
		app := window.current()
		source_scroll := if app.mode == .source { ui.code_editor_scroll_id(app.editor_id()) } else { '' }
		offset := ui.scroll_offset(source_scroll)
		allowed := match choose_tab_close(detail) {
			.cancel { false }
			.discard { true }
			.save {
				window.save_tabs_for_close(dirty) or {
					ui.refresh()
					ui.alert(tr(.save_failed), err.msg() + '\n\n' + tr(.save_close_failed))
					false
				}
			}
		}
		if !allowed && source_scroll != '' {
			ui.scroll_to_offset(source_scroll, offset)
		}
		return allowed
	} $else {
		return confirm_discard(tr(.discard_question), detail)
	}
}

fn (mut window DesktopWindow) save_tabs_for_close(dirty []int) !bool {
	// Resolve every Save As before writing anything. Cancelling any panel
	// leaves the whole batch open, including changes still in the editor.
	mut destinations := map[int]UntitledDestination{}
	for index in dirty {
		app := window.documents[index]
		if app.path != '' { continue }
		path := pick_untitled_path(app) or { return false }
		if destinations.values().any(it.path == path) {
			return error(window.tab_close_name(index) + '\n' + tr(.already_open))
		}
		destinations[index] = window.untitled_destination(path) or {
			return error(window.tab_close_name(index) + '\n' + err.msg())
		}
	}
	window.checkpoint_drafts(destinations, true)
	// Save the live editor last so a failure on a background document
	// cannot commit pending text in the active editor.
	mut order := dirty.filter(it != window.active)
	if window.active in dirty { order << window.active }
	for index in order {
		name := window.tab_close_name(index)
		mut app := window.documents[index]
		if index == window.active && app.has_live_tab_edit() {
			app.capture_live_tab_for_save() or { return error(name + '\n' + err.msg()) }
		}
		if app.visual.pending_lines > 0 {
			return error(name + '\n' + tr(.visual_edit_source))
		}
		if destination := destinations[index] {
			window.write_untitled(mut app, destination) or { return error(name + '\n' + err.msg()) }
		} else {
			app.save_document() or { return error(name + '\n' + err.msg()) }
		}
		window.checkpoint_drafts(destinations, true)
		$if macos && desktop_ui_test ? {
			if window.recovery.path != '' && os.getenv('VMD_TEST_DRAFT_RECOVERY_INTERRUPT') == 'batch' {
				C.vmd_test_interrupt_recovery(false)
			}
		}
	}
	return true
}

fn (mut app Desktop) capture_live_tab_for_save() ! {
	if app.mode == .source {
		app.capture_view()
		return
	}
	id := app.visual_id()
	text := ui.text(id)
	selection := desktop_text_selection(id, text)
	pending := app.visual.pending_lines
	before := app.source
	app.capture_view()
	if app.status == .visual_edit_source || (app.source == before && app.visual_text() != text) {
		ui.set_text(id, text)
		start, length := ui.code_editor_selection_to_native(text, selection)
		set_visual_native_selection(id, start, length, app.visual.metrics)
		app.visual.pending_lines = pending
		return error(tr(.visual_edit_source))
	}
}

fn (mut window DesktopWindow) confirm_close_tabs(index int, scope TabCloseScope) {
	if visual_has_marked_text() { return }
	targets := window.tab_close_targets(index, scope)
	if targets.len == 0 {
		return
	}
	previous_id := window.current().id
	keep_visible := $if macos { window.active_tab_is_visible() } $else { true }
	dirty := window.dirty_close_targets(targets)
	if dirty.len > 0 && !window.confirm_tab_close_choice(window.tab_close_details(index, scope, targets.len, dirty), dirty) {
		return
	}
	window.close_tabs(targets, index)
	window.checkpoint_drafts({}, false)
	if window.current().id != previous_id {
		window.restore_active()
		return
	}
	window.trim_background_documents()
	window.install_menus()
	ui.refresh()
	schedule_idle_memory_release()
	if keep_visible {
		$if macos {
			window.queue_tab_reveal()
		} $else {
			window.reveal_active_tab()
		}
	}
}

fn (mut window DesktopWindow) close_tabs(targets []int, anchor int) {
	if anchor !in targets && window.active in targets {
		window.active = anchor
	}
	for i in targets.reverse() {
		window.close_tab(i)
	}
}
