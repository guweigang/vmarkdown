module main

import ui
import math

fn C.mdx_start_text_drag(voidptr, &char, &u8) bool
fn C.mdx_drag_traits(&char, &u8, int) bool

fn drag_traits(node ui.TextViewNode, start int, mut styles []u8) {
	if node.rendered_end <= start || node.rendered_start >= start + styles.len { return }
	flag := match node.kind {
		.code_span { 1 }
		.strong { 2 }
		.emphasis { 4 }
		.strikethrough { 8 }
		else { 0 }
	}
	if flag != 0 {
		for i in math.max(0, node.rendered_start - start) .. math.min(styles.len, node.rendered_end - start) {
			styles[i] |= u8(flag)
		}
	}
	for child in node.children { drag_traits(child, start, mut styles) }
}

fn (mut window DesktopWindow) start_external_drag() bool {
	drop := window.text_drop or { return false }
	i := window.drop_tab_index(drop.id)
	if i < 0 || window.current().id != drop.active_id { return false }
	origin := window.documents[i]
	if origin.source != drop.source || origin.preview_source != origin.source || origin.visual.pending_lines != 0
		|| !ui.text_view_valid_range(origin.preview.doc.text, drop.range.start, drop.range.end) {
		return false
	}
	plain := origin.preview.doc.text[drop.range.start..drop.range.end]
	mut styles := []u8{len: plain.len}
	drag_traits(origin.preview.doc.root, drop.range.start, mut styles)
	if !C.mdx_start_text_drag(ui.native_window_handle(), plain.str, styles.data) { return false }
	window.finish_text_drag(drop, false)
	ui.refresh()
	return true
}

fn external_markdown(plain string, styles []u8) string {
	mut parts := []string{}
	for i := 0; i < plain.len; {
		mask := styles[i]
		mut j := i + 1
		for j < plain.len && styles[j] == mask { j++ }
		raw := plain[i..j]
		core := raw.trim_space()
		if mask == 0 || core == '' || core.contains_any('\r\n') {
			parts << visual_prose_lines(raw)
		} else {
			mut value := visual_prose_lines(core)
			if mask & 1 != 0 && !core.contains('`') { value = '`' + core + '`' }
			if mask & 2 != 0 { value = '**' + value + '**' }
			if mask & 4 != 0 { value = '*' + value + '*' }
			if mask & 8 != 0 { value = '~~' + value + '~~' }
			parts << raw.replace_once(core, value)
		}
		i = j
	}
	return parts.join('')
}

fn (mut app Desktop) import_external_text(event ui.DropEvent, frame ui.Rect) bool {
	if event.text == '' || event.text.len > desktop_document_bytes || event.text.contains('\x00') {
		return false
	}
	at := app.text_drop_position(frame, event.x, event.y, ui.TextViewRange{ start: -1, end: -1 }) or { return false }
	plain := event.text.replace('\r\n', '\n').replace('\r', '\n')
	mut styles := []u8{len: event.text.len}
	mut payload := visual_prose_lines(plain)
	if plain == event.text && C.mdx_drag_traits(event.text.str, styles.data, styles.len) {
		payload = external_markdown(plain, styles)
	}
	for candidate in passage_boundaries_text(payload, visual_prose_lines(plain)) {
		if edit := app.receive_drop(DropFragment{ payload: candidate }, plain, at) {
			app.apply_passage_edit(edit)
			return true
		}
	}
	return false
}

fn passage_boundaries_text(primary string, alternate string) []string {
	return if primary == alternate { [primary] } else { [primary, alternate] }
}
