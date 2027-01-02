module main

import math
import ui

#include "@VMODROOT/desktop/passage_input_darwin.m"

fn C.vmd_prepare_passage_input(voidptr, fn (&char, &char))

fn (app &Desktop) passage_input_id() string {
	return 'passage-input:' + app.id
}

fn (app &Desktop) passage_input_available() bool {
	return app.editing_surface() && !app.review.tracking && !app.visual.selection.pressed
		&& app.visual.selection.range() != none
}

fn (app &Desktop) passage_input(lay ui.TextViewLayout, inset f64, frame ui.Rect, colors ui.TextViewColors) ui.Element {
	// Keep the original highlight and feed the IME a separate field at the
	// visible selection endpoint. Only its committed text replaces the passage.
	end := app.visual.selection.end
	caret := passage_caret_rect(lay, end, colors)
	width := math.min(180.0, frame.width - 8)
	height := math.max(24.0, lay.style.font_size * 1.5)
	x := math.max(app.preview_mount_x + 4,
		math.min(inset + caret.x, app.preview_mount_x + frame.width - width - 4))
	y := math.max(app.preview_mount_y, math.min(caret.y + caret.height,
		app.preview_mount_y + frame.height - height))
	return ui.Element{
		...ui.text_area_without_scroll(app.passage_input_id(), '', ui.rect(x, y, width, height),
			ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: lay.style.font_size, color: colors.foreground, valign: .top })
		// This IME proxy and the body editor occupy the same sibling slot.
		// Never recycle its transparent NSTextView or its commit handlers as prose.
		key: app.passage_input_id()
		accessibility_label: tr(.rendered_editor)
	}
}

fn passage_caret_rect(lay ui.TextViewLayout, offset int, colors ui.TextViewColors) ui.Rect {
	for item in lay.items {
		if item.kind == .text && item.rendered_start >= 0 && offset >= item.rendered_start
			&& offset <= item.rendered_end {
			x := visual_run_x_at(item, offset, visual_text_style(item, colors))
			return ui.rect(x, item.frame.y, 0, item.frame.height)
		}
	}
	return ui.Rect{}
}

fn focus_passage_input(_ voidptr) {
	if C.mdx_inline_open() { return }
	window := unsafe { desktop }
	app := window.current()
	if app.passage_input_available() && !window.search.visible && !window.settings_open
		&& !window.about_open && !studio_is_key() {
		input := native_text_view(app.passage_input_id()) or { return }
		C.vmd_prepare_passage_input(voidptr(input), commit_passage_input)
		focus := ui.focused_text_area_id()
		if focus == '' || focus == app.visual_id() {
			ui.focus(app.passage_input_id())
		}
	}
}

fn commit_passage_input(identifier &char, inserted &char) {
	mut window := unsafe { desktop }
	mut app := window.current()
	id := unsafe { cstring_to_vstring(identifier) }
	if id != app.passage_input_id() || !app.passage_input_available() { return }
	if inserted == unsafe { nil } {
		app.set_status(.passage_candidate_closed, '')
		ui.refresh()
		return
	}
	text := unsafe { cstring_to_vstring(inserted) }
	edit := app.plan_passage_edit(text) or {
		ui.set_text(id, '')
		app.set_status(.visual_edit_source, '')
		ui.refresh()
		return
	}
	app.apply_passage_edit(edit)
}

fn can_edit_passage() bool {
	if studio_is_key() || visual_has_marked_text() { return false }
	window := unsafe { desktop }
	app := window.current()
	focus := ui.focused_text_area_id()
	return !app.read_only && !window.about_open && !window.settings_open && !window.search.visible && app.mode == .edit
		&& (focus == '' || focus in [app.visual_id(), app.passage_input_id()])
		&& app.visual.selection.range() != none
}

fn can_copy_document_selection() bool {
	window := unsafe { desktop }
	app := window.current()
	return !studio_is_key() && !window.about_open && !window.settings_open && !window.search.visible
		&& ui.focused_text_area_id() == ''
		&& (app.active_table_axis_selection() != none
			|| (app.read_only && app.visual.selection.range() != none))
}

fn handle_passage_edit_shortcut(key int, shift bool) bool {
	letter := if key in int(`A`) .. int(`Z`) + 1 { key + 32 } else { key }
	if letter == `c` && !shift && can_copy_document_selection() {
		on_action('selection:copy')
		return true
	}
	if letter == `v` && can_copy_document_selection() {
		mut window := unsafe { desktop }
		if window.current().active_table_axis_selection() != none {
			return window.paste_table_rectangle(ui.clipboard_text() or { return true })
		}
	}
	if letter == `v` && !shift {
		mut window := unsafe { desktop }
		app := window.current()
		if app.editing_surface() && app.editing_table_cell() && ui.focused_text_area_id() == app.visual_id()
			&& !window.about_open && !window.settings_open && !window.search.visible && !studio_is_key()
			&& !visual_has_marked_text() && !app.review.tracking && app.visual.selection.range() == none {
			if text := ui.clipboard_text() {
				if text.contains('\t') || text.trim_right('\r\n').contains_any('\r\n') {
					return window.paste_table_rectangle(text)
				}
			}
		}
	}
	if (letter !in [int(`c`), int(`x`), int(`v`), 127] || (letter in [`c`, `x`] && shift)) || !can_edit_passage() {
		return false
	}
	mut app := (unsafe { desktop }).current()
	if letter == `c` {
		on_action('selection:copy')
		return true
	}
	if app.review.tracking || app.visual.pending_lines > 0 {
		app.set_status(if app.review.tracking { .passage_edit_tracked } else { .visual_edit_source }, '')
		ui.refresh()
		return true
	}
	if letter == `v` && !shift {
		if edit := app.formatted_passage_edit() {
			app.apply_passage_edit(edit)
			return true
		}
	}
	replacement := if letter == `v` {
		(ui.clipboard_text() or { return true }).replace('\r\n', '\n').replace('\r', '\n')
	} else { '' }
	edit := app.plan_passage_edit(replacement) or {
		app.set_status(.visual_edit_source, '')
		ui.refresh()
		return true
	}
	if letter == `x` {
		range := app.rendered_selection() or { return true }
		if !ui.set_clipboard_text(app.preview.doc.text[range.start..range.end]) {
			app.set_status(.copy_failed, '')
			ui.refresh()
			return true
		}
	}
	app.apply_passage_edit(edit)
	return true
}

fn (app &Desktop) formatted_passage_edit() ?PassageEdit {
	markdown := formatted_clipboard(true)?
	if markdown.block {
		return app.plan_passage_source('\n' + markdown.visible + '\n', '\n\n' + markdown.text + '\n\n') or { none }
	}
	return app.plan_passage_source(markdown.visible, markdown.text) or { none }
}
