module main

import math
import ui

#flag windows -ldwmapi
#include "@VMODROOT/desktop/chrome_windows.h"

fn C.vmd_windows_title_bar(voidptr, bool)
fn C.vmd_windows_track_switch(voidptr, bool)
fn C.vmd_windows_request_frame_paint(voidptr)
fn C.vmd_windows_resize_guide(voidptr, int, int, int)
fn C.vmd_windows_source_scroll_line(voidptr) int
fn C.vmd_windows_source_scroll_to_line(voidptr, int)
fn C.vmd_windows_reveal_source(voidptr)
fn C.vmd_windows_source_remove_edge(voidptr)
fn C.vmd_windows_source_gutter(voidptr, int, u32, u32)

const windows_source_gutter_width = 70

fn windows_source_native_text(text string) string {
	return text.replace('\r\n', '\n').replace('\n', '\r\n')
}

// Count a CRLF pair as one logical character when crossing the Win32 model boundary.
fn windows_source_logical_offset(text string, offset int) int {
	prefix := text[..byte_offset(text, offset)]
	return prefix.runes().len - prefix.count('\r\n')
}

fn windows_source_rune_at_logical_offset(text string, offset int) int {
	runes := text.runes()
	mut logical := 0
	for i, ch in runes {
		if logical >= offset {
			return i
		}
		if ch != `\r` || i + 1 == runes.len || runes[i + 1] != `\n` {
			logical++
		}
	}
	return runes.len
}

fn windows_source_convert_selection(from string, to string, selection ui.TextSelection) ui.TextSelection {
	return ui.TextSelection{
		anchor: windows_source_rune_at_logical_offset(to, windows_source_logical_offset(from, selection.anchor))
		caret:  windows_source_rune_at_logical_offset(to, windows_source_logical_offset(from, selection.caret))
	}
}

fn windows_source_model_text(previous string, native string) string {
	before := previous.replace('\r\n', '\n')
	after := native.replace('\r\n', '\n')
	if before == after {
		return previous
	}
	change := ui.code_edit_between(before, after)
	start := byte_offset(previous, windows_source_rune_at_logical_offset(previous, change.start))
	end := byte_offset(previous, windows_source_rune_at_logical_offset(previous, change.end))
	inserted := if previous.contains('\r\n') {
		windows_source_native_text(change.insert)
	} else {
		change.insert
	}
	return previous[..start] + inserted + previous[end..]
}

fn windows_source_scroll_line(id string) int {
	return C.vmd_windows_source_scroll_line(ui.windows_native_view_handle(id))
}

fn windows_scroll_source_to_line(id string, line int) {
	C.vmd_windows_source_scroll_to_line(ui.windows_native_view_handle(id), line)
}

fn windows_reveal_source_field(id string) {
	C.vmd_windows_reveal_source(ui.windows_native_view_handle(id))
}

fn windows_source_field_needs_viewport(element ui.Element) bool {
	// The code editor's canvas field includes every wrapped visual row.
	if element.kind == .text_area {
		return element.frame.height >= 32000
	}
	return element.children.any(windows_source_field_needs_viewport(it))
}

fn (app &Desktop) windows_bounded_source(frame ui.Rect, config ui.CodeEditorConfig) ui.Element {
	return ui.Element{
		...ui.text_area(app.editor_text_id(), windows_source_native_text(config.text), frame, ui.BoxStyle{ bg: config.theme.background },
			ui.TextStyle{ font_family: 'Consolas', size: config.font_size, color: config.theme.foreground, lines: 0 })
		readonly:            config.read_only
		accessibility_label: config.label
		padding_left:        windows_source_gutter_width
	}
}

fn windows_complete_frame() {
	C.vmd_windows_request_frame_paint(ui.native_window_handle())
}

fn windows_resize_guide(resize &SidebarResize, boundary f64, bounds ui.Rect) {
	x := if resize.phase == .dragging { int(boundary) } else { -1 }
	C.vmd_windows_resize_guide(ui.native_window_handle(), x, int(header_height), int(bounds.height))
}

fn C.vmd_windows_window_icon(voidptr)
fn C.vmd_windows_observe_document_window(voidptr, fn () bool, fn ())
fn C.vmd_windows_confirm_discard(voidptr, &u16, &u16) bool
fn C.vmd_windows_style_menu(voidptr, bool)

fn windows_confirm_discard(title string, text string) bool {
	wide_title := title.to_wide()
	wide_text := text.to_wide()
	defer {
		unsafe {
			free(wide_title)
			free(wide_text)
		}
	}
	return C.vmd_windows_confirm_discard(ui.native_window_handle(), wide_title, wide_text)
}

fn configure_windows_document_window() {
	handle := ui.native_window_handle()
	C.vmd_windows_window_icon(handle)
	apply_windows_appearance((unsafe { desktop }).preferences.dark())
	C.vmd_windows_observe_document_window(handle, confirm_workspace_close, windows_system_theme_changed)
	ui.windows_on_rendered(windows_document_rendered)
	windows_document_rendered()
}

fn windows_document_rendered() {
	window := unsafe { desktop }
	C.vmd_windows_track_switch(ui.windows_native_view_handle('review:track'), window.preferences.dark())
	if window.active >= 0 && window.active < window.documents.len {
		app := window.documents[window.active]
		if app.mode == .source && app.windows_source_viewport {
			theme := ui.code_editor_theme(window.preferences.dark())
			C.vmd_windows_source_gutter(ui.windows_native_view_handle(app.editor_text_id()),
				windows_source_gutter_width, theme.line_number, theme.gutter_background)
		}
	}
	$if desktop_native_document ? {
		schedule_windows_native_document()
	}
}

fn windows_system_theme_changed() {
	mut window := unsafe { desktop }
	if window.preferences.appearance == .system {
		apply_windows_appearance(window.preferences.dark())
		window.install_menus()
		windows_complete_frame()
	}
}

fn apply_windows_appearance(dark bool) {
	C.vmd_windows_title_bar(ui.native_window_handle(), dark)
	ui.windows_set_dark_scrollbars(dark)
	ui.request_refresh()
}

const windows_tab_menu_prefix = 'windows-tab-menu:'

fn (window &DesktopWindow) windows_tab_menus(element ui.Element) ui.Element {
	mut menu := element.menu.clone()
	mut box := element.box
	if element.id.starts_with(tabs_id + ':') {
		for index, document in window.documents {
			if element.id != ui.tab_bar_tab_action(tabs_id, document.id) {
				continue
			}
			if index == window.active {
				box = ui.BoxStyle{ ...box, radius: 6, border_left: 1, border_top: 1 }
			}
			for scope in [TabCloseScope.tab, .others, .left, .right] {
				if window.tab_close_targets(index, scope).len > 0 {
					label := match scope {
						.tab { UiText.close_tab }
						.others { UiText.close_other_tabs }
						.left { UiText.close_tabs_left }
						.right { UiText.close_tabs_right }
					}
					menu << ui.MenuEntry{
						id:    windows_tab_menu_prefix + scope.str() + ':' + document.id
						title: tr(label)
					}
				}
			}
			if window.can_show_file_in_tree(document) {
				menu << ui.MenuEntry{
					id:    windows_tab_menu_prefix + 'show:' + document.id
					title: tr(.show_file_in_tree)
				}
			}
			break
		}
	}
	if menu.len == element.menu.len && element.children.len == 0 {
		return element
	}
	return ui.Element{
		...element
		box:      box
		menu:     menu
		children: element.children.map(window.windows_tab_menus(it))
	}
}

fn (mut window DesktopWindow) handle_windows_tab_menu(action string) bool {
	if !action.starts_with(windows_tab_menu_prefix) {
		return false
	}
	command := action.all_after(windows_tab_menu_prefix)
	id := command.all_after(':')
	for index, document in window.documents {
		if document.id != id {
			continue
		}
		match command.all_before(':') {
			'show' {
				window.activate_tab(index)
				window.show_file_in_tree()
			}
			'tab' { window.confirm_close_tabs(index, .tab) }
			'others' { window.confirm_close_tabs(index, .others) }
			'left' { window.confirm_close_tabs(index, .left) }
			'right' { window.confirm_close_tabs(index, .right) }
			else {}
		}
		break
	}
	return true
}

fn windows_desktop_theme(base ui.ComponentTheme, dark bool) ui.ComponentTheme {
	return ui.ComponentTheme{
		...base
		background:         if dark { u32(0x202020) } else { u32(0xffffff) }
		foreground:         if dark { u32(0xf5f5f5) } else { u32(0x1b1b1b) }
		muted:              if dark { u32(0x272727) } else { u32(0xf5f5f5) }
		muted_foreground:   if dark { u32(0xc5c5c5) } else { u32(0x595959) }
		border:             if dark { u32(0x3b3b3b) } else { u32(0xe0e0e0) }
		primary:            if dark { u32(0x60cdff) } else { u32(0x005fb8) }
		primary_foreground: if dark { u32(0x13252d) } else { u32(0xffffff) }
	}
}

// The title and list each paint their full width in the same renderer. The
// native tree controls carry only hit testing and accessibility.
fn windows_directory_panel(width f64, height f64, offset f64, tree ui.Element, header []ui.Element, theme ui.ComponentTheme) ui.Element {
	title_height := math.min(tree.frame.y, height)
	list_height := math.max(0, height - title_height)
	inner_width := math.max(0, width - 1)
	scroll_id := ui.tree_view_scroll_id(directory_tree_id)
	mut rows := []ui.Element{}
	mut extent := list_height
	if tree.kind == .label {
		rows << ui.Element{
			...tree
			frame: ui.rect(tree.frame.x, 4, tree.frame.width, tree.frame.height)
		}
	}
	for group in tree.children {
		x := tree.frame.x + group.frame.x
		y := tree.frame.y + group.frame.y - title_height
		if group.kind in [.view, .scroll] {
			for child in group.children {
				if group.kind == .scroll {
					extent = math.max(extent, y + child.frame.y + child.frame.height + 6)
				}
				rows << ui.Element{
					...child
					frame: ui.rect(x + child.frame.x, y + child.frame.y, child.frame.width, child.frame.height)
				}
			}
		} else {
			rows << ui.Element{ ...group, frame: ui.rect(x, y, group.frame.width, group.frame.height) }
		}
	}
	title := ui.windows_document_scroll('directory-header', ui.rect(0, 0, inner_width, title_height),
		theme.muted, title_height, 0, '', header, [])
	list := ui.windows_document_scroll(scroll_id, ui.rect(0, title_height, inner_width, list_height),
		theme.muted, extent, if extent > list_height { offset } else { 0 }, '', rows, [])
	return ui.view('directory-panel', ui.rect(0, header_height, width, height),
		ui.BoxStyle{ bg: theme.muted, border_right: 1, border_color: theme.border }, [
			ui.Element{ ...title, scroll_mode: .vertical_only },
			ui.Element{ ...list, scroll_mode: .vertical_only, accessibility_role: tree.accessibility_role, accessibility_label: tree.accessibility_label },
		])
}

fn windows_navigation_selection(dark bool) u32 {
	return if dark { u32(0x363636) } else { u32(0xe8e8e8) }
}

fn windows_navigation_indicator(height f64, accent u32) ui.Element {
	return ui.view('', ui.rect(2, (height - 16) / 2, 2, 16),
		ui.BoxStyle{ bg: accent, radius: 1 }, [])
}

fn windows_chrome_button(id string, label string, symbol string, frame ui.Rect, selected bool, theme ui.ComponentTheme) ui.Element {
	color := if selected { theme.primary } else { theme.foreground }
	mut content := []ui.Element{cap: 2}
	if symbol == '' {
		content << ui.label('', label, ui.rect(0, 0, frame.width, frame.height), ui.TextStyle{
			font_family: 'Segoe UI'
			size:        12
			color:       color
			bold:        selected
			align:       .center
			valign:      .middle
		})
	} else {
		// Use glyphs shared by the system icon fonts on Windows 10 and 11.
		glyph := match symbol {
			'sidebar.left' { '\ue8b7' } // Folder
			'ellipsis' { '\ue712' }
			'plus' { '\ue710' }
			'magnifyingglass' { '\ue721' }
			'list.bullet' { '\uea37' }
			'doc.on.doc' { '\ue8c8' }
			'xmark' { '\ue711' }
			else { '' }
		}
		if glyph != '' {
			content << ui.label('', glyph, ui.rect(0, 0, frame.width, frame.height), ui.TextStyle{
				font_family: 'Segoe MDL2 Assets'
				size:        15
				color:       color
				align:       .center
				valign:      .middle
			})
		} else {
			content << ui.Element{
				...ui.image('', 'symbol:' + symbol, ui.rect((frame.width - 18) / 2, (frame.height - 18) / 2, 18, 18))
				text_style: ui.TextStyle{ color: color }
			}
		}
	}
	if selected {
		content << ui.view('', ui.rect((frame.width - 16) / 2, frame.height - 3, 16, 2),
			ui.BoxStyle{ bg: theme.primary, radius: 1 }, [])
	}
	return ui.with_tooltip(ui.Element{
		...ui.button_view(id, frame, ui.BoxStyle{ bg: windows_navigation_selection(desktop_is_dark()), transparent: !selected, radius: 4 },
			content)
		accessibility_label: label
	}, label)
}

// Use one Windows glyph for the canvas copy button. Its native hit target
// continues to use the original code-block action and accessibility label.
fn windows_code_copy_icons(element ui.Element, theme ui.ComponentTheme) ui.Element {
	if element.id.starts_with(preview_id + ':component:code:') && element.id.ends_with(':copy') {
		copied := element.accessibility_value == 'Copied'
		return ui.Element{
			...element
			children: [ui.label('', if copied { '\ue73e' } else { '\ue8c8' },
				ui.rect(0, 0, element.frame.width, element.frame.height), ui.TextStyle{
					font_family: 'Segoe MDL2 Assets'
					size:        14
					color:       if copied { theme.primary } else { theme.muted_foreground }
					align:       .center
					valign:      .middle
				})]
		}
	}
	if element.children.len == 0 {
		return element
	}
	return ui.Element{ ...element, children: element.children.map(windows_code_copy_icons(it, theme)) }
}

// In Edit, a link uses the same pointer-to-caret mapping as adjacent text.
fn windows_edit_link_hits(element ui.Element) ui.Element {
	children := element.children.map(windows_edit_link_hits(it))
	if element.accessibility_role == 'link' {
		return ui.Element{
			...element
			children:        children
			clickable:       false
			button_behavior: false
			draggable:       false
		}
	}
	return ui.Element{ ...element, children: children }
}

fn windows_outline_row(index int, label string, frame ui.Rect, indent f64, selected bool, color u32, theme ui.ComponentTheme) ui.Element {
	x := 8 + indent
	width := math.max(0, frame.width - x - 8)
	style := ui.TextStyle{ font_family: 'Segoe UI', size: 12, color: color, valign: .middle }
	text := windows_single_line(label, width, style)
	mut children := [ui.label('', text, ui.rect(x, 0, width, frame.height), style)]
	if selected {
		children << windows_navigation_indicator(frame.height, theme.primary)
	}
	return ui.with_tooltip(ui.Element{
		...ui.button_view('heading:' + index.str(), frame, ui.BoxStyle{
			bg:          windows_navigation_selection(desktop_is_dark())
			radius:      4
			transparent: !selected
		}, children)
		accessibility_label: label
	}, label)
}

fn windows_single_line(text string, width f64, style ui.TextStyle) string {
	if ui.measure_text_width(text, style) <= width - 4 {
		return text
	}
	runes := text.runes()
	for end := runes.len - 1; end > 0; end-- {
		shortened := runes[..end].string() + '…'
		if ui.measure_text_width(shortened, style) <= width - 4 {
			return shortened
		}
	}
	return '…'
}

$if gcboehm ? {
	fn C.vmd_windows_input_is_idle() bool
	fn C.vmd_windows_defer_memory_release(voidptr, fn ())

	fn desktop_input_is_idle() bool {
		$if desktop_native_document ? {
			if C.vmd_native_document_is_composing() {
				return false
			}
		}
		return C.vmd_windows_input_is_idle()
	}

	fn defer_desktop_memory_release(callback fn ()) {
		C.vmd_windows_defer_memory_release(ui.native_window_handle(), callback)
	}
}
