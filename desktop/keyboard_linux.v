module main

import gg
import ui

// The Linux renderer handles focused editing keys before on_key_event.
fn handle_linux_text_event(event &gg.Event) bool {
	if event.typ in [.key_down, .char] {
		flush_linux_text_selection()
	} else if event.typ == .mouse_down {
		mut window := unsafe { desktop }
		window.pending_selection = none
	}
	modifiers := event.modifiers & u32(gg.Modifier.ctrl | gg.Modifier.alt | gg.Modifier.super | gg.Modifier.shift)
	if event.typ == .key_down && modifiers == 0
		&& handle_workspace_search_key(unsafe { ui.KeyCode(int(event.key_code)) }) {
		return true
	}
	if event.typ == .key_down && run_document_menu_key(ui.KeyEvent{
		code:  unsafe { ui.KeyCode(int(event.key_code)) }
		ctrl:  modifiers & u32(gg.Modifier.ctrl) != 0
		alt:   modifiers & u32(gg.Modifier.alt) != 0
		shift: modifiers & u32(gg.Modifier.shift) != 0
		cmd:   modifiers & u32(gg.Modifier.super) != 0
	}) {
		return true
	}
	if event.typ == .key_down
		&& modifiers in [u32(gg.Modifier.ctrl), u32(gg.Modifier.ctrl | gg.Modifier.shift)]
		&& handle_selection_format_shortcut(int(event.key_code), (modifiers & u32(gg.Modifier.shift)) != 0) {
		return true
	}
	if event.typ == .key_down && modifiers in [u32(0), u32(gg.Modifier.shift)]
		&& handle_slash_key(unsafe { ui.KeyCode(int(event.key_code)) }, modifiers != 0) {
		return true
	}
	if modifiers == 0 {
		if event.typ == .char && handle_review_shortcut(int(event.char_code)) {
			return true
		}
		if event.typ == .key_down && event.key_code == .escape && handle_review_shortcut(27) {
			return true
		}
	}
	if event.typ != .key_down || event.key_code !in [.backspace, .delete, .enter, .kp_enter, .up,
		.down, .left, .right] {
		return false
	}
	if modifiers == u32(gg.Modifier.ctrl) && event.key_code in [.backspace, .delete] {
		return delete_desktop_word(if event.key_code == .backspace { -1 } else { 1 })
	}
	if event.key_code in [.up, .down, .left, .right] {
		if modifiers != 0 {
			return false
		}
		direction := if event.key_code in [.up, .left] { -1 } else { 1 }
		vertical := event.key_code in [.up, .down]
		return (vertical && move_linux_source_through_blank(direction))
			|| move_visual_between_blocks(direction, vertical)
	}
	app := unsafe { desktop }.current()
	return modifiers == 0 && event.key_code != .delete
		&& ui.focused_text_area_id() == app.visual_id()
		&& apply_visual_key(event.key_code != .backspace)
}

// vlang/ui's X11 row mapping can give an empty line the same offset as the
// preceding line's end. Recover the actual source-line positions at that boundary.
fn move_linux_source_through_blank(direction int) bool {
	mut app := unsafe { desktop }.current()
	id := app.editor_text_id()
	if app.mode != .source || ui.focused_text_area_id() != id || ui.text_area_selection_length(id) > 0 {
		return false
	}
	text := ui.text(id)
	selection := desktop_text_selection(id, text)
	step := source_vertical_at_blank(text, selection.caret, direction, app.source_vertical) or {
		app.source_vertical = none
		return false
	}
	frame := app.content_frame(ui.bounds())
	config := app.editor_config(frame)
	boundary := ui.TextSelection{ anchor: step.boundary, caret: step.boundary }
	if selection.caret != step.boundary && ui.code_editor_caret_rect(ui.CodeEditorConfig{
		...config
		selection: selection
	}).y != ui.code_editor_caret_rect(ui.CodeEditorConfig{ ...config, selection: boundary }).y {
		app.source_vertical = none
		return false
	}
	app.source_vertical = step
	app.editor_selection = ui.TextSelection{ anchor: step.caret, caret: step.caret }
	app.apply_editor_selection()
	app.reveal_editor_caret()
	return true
}

// The X11 renderer mounts focusable fields in the next frame. A selection
// applied before mounting would be dropped and focus would start at EOF.
fn apply_linux_text_selection(id string, location int, length int) {
	mut window := unsafe { desktop }
	ui.focus(id)
	if ui.focused_text_area_id() == id {
		window.pending_selection = none
		ui.text_area_set_selection(id, location, length)
		return
	}
	window.pending_selection = DesktopTextSelection{id, location, length}
	ui.after(0, fn () {
		if !flush_linux_text_selection() {
			ui.after(0, fn () { flush_linux_text_selection() })
		}
	})
}

fn flush_linux_text_selection() bool {
	mut window := unsafe { desktop }
	pending := window.pending_selection or { return true }
	app := window.current()
	id := if app.mode == .source {
		app.editor_text_id()
	} else if app.mode == .edit {
		app.visual_id()
	} else {
		''
	}
	if pending.id != id {
		window.pending_selection = none
		return true
	}
	if ui.focused_text_area_id() != pending.id {
		return false
	}
	window.pending_selection = none
	ui.text_area_set_selection(pending.id, pending.location, pending.length)
	return true
}
