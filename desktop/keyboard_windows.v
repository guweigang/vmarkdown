module main

import ui

#include "@VMODROOT/desktop/keyboard_windows.h"

fn C.vmd_windows_focused_control() voidptr
fn C.vmd_windows_discard_char(voidptr, u32)

fn discard_windows_text_char(control voidptr, enter bool) {
	C.vmd_windows_discard_char(control, if enter { 13 } else { 8 })
}

fn handle_native_text_shortcut(event ui.KeyEvent) {
	mut window := unsafe { desktop }
	if window.review_author_open {
		action := match event.code {
			.enter, .kp_enter { 'reviewer-name-save' }
			.escape { 'reviewer-name-cancel' }
			else { '' }
		}
		if action != '' {
			control := C.vmd_windows_focused_control()
			C.vmd_windows_discard_char(control, if event.code == .escape { 27 } else { 13 })
			window.handle_windows_review_author(action)
			ui.consume_key()
		}
		return
	}
	if event.ctrl && !event.alt && !event.cmd {
		control := C.vmd_windows_focused_control()
		if run_document_menu_key(event) {
			code := int(event.code)
			if event.code == .tab {
				C.vmd_windows_discard_char(control, 9)
			} else if code >= int(ui.KeyCode.a) && code <= int(ui.KeyCode.z) {
				C.vmd_windows_discard_char(control, u32(code & 31))
			}
			ui.consume_key()
			return
		}
		if handle_selection_format_shortcut(int(event.code), event.shift) {
			C.vmd_windows_discard_char(control, u32(int(event.code) & 31))
			ui.consume_key()
			return
		}
	}
	if !event.ctrl && !event.alt && !event.cmd {
		control := C.vmd_windows_focused_control()
		if (!event.shift && handle_workspace_search_key(event.code))
			|| handle_slash_key(event.code, event.shift) {
			character := match event.code {
				.tab { 9 }
				.enter, .kp_enter { 13 }
				.escape { 27 }
				else { 0 }
			}
			if character != 0 {
				C.vmd_windows_discard_char(control, u32(character))
			}
			ui.consume_key()
			return
		}
	}
	if !event.ctrl && !event.alt && !event.cmd && !event.shift {
		key := if event.code == .escape { 27 } else { int(event.code) }
		control := C.vmd_windows_focused_control()
		if handle_review_shortcut(key) {
			C.vmd_windows_discard_char(control, u32(key))
			ui.consume_key()
			return
		}
	}
	if !event.ctrl && !event.alt && !event.cmd && !event.shift && event.code in [.up, .down, .left,
		.right] {
		direction := if event.code in [.up, .left] { -1 } else { 1 }
		if move_visual_between_blocks(direction, event.code in [.up, .down]) {
			ui.consume_key()
		}
		return
	}
	if event.ctrl && !event.alt && !event.cmd && !event.shift && event.code in [
		.backspace,
		.delete,
	] {
		if delete_desktop_word(if event.code == .backspace { -1 } else { 1 }) {
			ui.consume_key()
		}
	}
}
