module main

import math
import ui

#flag windows -ldwmapi
#include "@VMODROOT/desktop/chrome_windows.h"

fn C.vmd_windows_title_bar(voidptr, bool)
fn C.vmd_windows_window_icon(voidptr)
fn C.vmd_windows_observe_document_window(voidptr, fn () bool, fn ())
fn C.vmd_windows_confirm_discard(voidptr, &u16, &u16) bool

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
	C.vmd_windows_title_bar(handle, (unsafe { desktop }).preferences.dark())
	C.vmd_windows_observe_document_window(handle, confirm_workspace_close, windows_system_theme_changed)
}

fn windows_system_theme_changed() {
	window := unsafe { desktop }
	if window.preferences.appearance == .system {
		C.vmd_windows_title_bar(ui.native_window_handle(), window.preferences.dark())
		ui.request_refresh()
	}
}

fn windows_desktop_theme(base ui.ComponentTheme, dark bool) ui.ComponentTheme {
	return ui.ComponentTheme{
		...base
		background:       if dark { u32(0x202020) } else { u32(0xffffff) }
		foreground:       if dark { u32(0xf5f5f5) } else { u32(0x1b1b1b) }
		muted:            if dark { u32(0x272727) } else { u32(0xf5f5f5) }
		muted_foreground: if dark { u32(0xc5c5c5) } else { u32(0x595959) }
		border:           if dark { u32(0x3b3b3b) } else { u32(0xe0e0e0) }
		primary:          if dark { u32(0x60cdff) } else { u32(0x005fb8) }
	}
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
		icon := if symbol == 'sidebar.left' { 'folder' } else { symbol }
		content << ui.Element{
			...ui.image('', 'symbol:' + icon, ui.rect((frame.width - 18) / 2, (frame.height - 18) / 2,
				18, 18))
			text_style: ui.TextStyle{ color: color }
		}
	}
	if selected {
		content << ui.view('', ui.rect((frame.width - 16) / 2, frame.height - 3, 16, 2),
			ui.BoxStyle{ bg: theme.primary, radius: 1 }, [])
	}
	return ui.with_tooltip(ui.Element{
		...ui.button_view(id, frame, ui.BoxStyle{ bg: theme.muted, transparent: !selected, radius: 4 },
			content)
		accessibility_label: label
	}, label)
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
	return ui.with_tooltip(ui.Element{
		...ui.button_view('heading:' + index.str(), frame, ui.BoxStyle{
			bg:          theme.border
			radius:      4
			transparent: !selected
		}, [ui.label('', text, ui.rect(x, 0, width, frame.height), style)])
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
