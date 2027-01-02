module main

import math
import ui

fn C.vmd_tab_hover(fn (u64)) u64

fn (mut window DesktopWindow) text_drop_event(phase int, x f64, y f64, option bool) bool {
	mut app := window.current()
	frame := app.content_frame(ui.bounds())
	if phase == int(NativeDocumentDragPhase.start) {
		if app.mode != .edit || app.review.tracking || app.visual.pending_lines > 0
			|| app.preview_source != app.source || visual_has_marked_text() || app.active_table_axis_selection() != none {
			return false
		}
		r := app.rendered_selection() or { return false }
		lay := app.reader_display_layout(frame)
		lx := x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
		ly := y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		item := app.sheet_pointer_item(lay, lx, ly) or { return false }
		if item.kind != .text || ly < item.frame.y || ly > item.frame.y + item.frame.height
			|| lx < item.text_x || lx > item.text_x + item.advance {
			return false
		}
		style := visual_text_style(item, ui.text_view_colors(desktop_theme()))
		if item.rendered_start >= r.end || item.rendered_end <= r.start
			|| lx < visual_run_x_at(item, math.max(item.rendered_start, r.start), style)
			|| lx >= visual_run_x_at(item, math.min(item.rendered_end, r.end), style) {
			return false
		}
		window.text_drop = TextDrop{ active_id: app.id, active_source: app.source, id: app.id, source: app.source, range: r, x: x, y: y, scroll: ui.scroll_offset(ui.text_view_scroll_id(preview_id)) }
		return true
	}
	mut drop := window.text_drop or { return false }
	index := window.drop_tab_index(drop.id)
	if phase == int(NativeDocumentDragPhase.cancel) || index < 0 || drop.active_id != app.id
		|| drop.active_source != app.source || visual_has_marked_text() {
		window.finish_text_drag(drop, true)
		return true
	}
	mut origin := window.documents[index]
	if origin.source != drop.source || origin.mode != .edit || origin.review.tracking {
		window.finish_text_drag(drop, true)
		return true
	}
	cross := origin.id != app.id
	copying := option || origin.read_only
	excluded := if cross { ui.TextViewRange{ start: -1, end: -1 } } else { drop.range }
	editable := app.mode == .edit && !app.read_only && !app.review.tracking && app.visual.pending_lines == 0 && app.preview_source == app.source
	if phase == int(NativeDocumentDragPhase.move) {
		if !drop.moving && math.abs(drop.x - x) < 3 && math.abs(drop.y - y) < 3 { return true }
		repaint := !drop.moving || drop.target >= 0
		drop.moving = true
		drop.copying = copying
		hover := window.drop_hover_id(x, y)
		if hover != drop.hover_id {
			drop.hover_id = hover
			drop.hover_ticket = if hover != '' {
				C.vmd_tab_hover(activate_drop_tab)
			} else {
				u64(0)
			}
		}
		drop.target = -1
		if editable && hover == '' {
			window.track_drag_scroll(app.id, frame, x, y)
			drop.target = app.text_drop_position(frame, x, y, excluded) or { -1 }
		} else {
			window.stop_drag_scroll()
		}
		window.text_drop = drop
		if repaint || drop.target >= 0 { ui.refresh() }
		return true
	}
	window.finish_text_drag(drop, false)
	if !drop.moving {
		for step in ['down', 'up'] {
			window.handle_visual_pointer_event(ui.PointerEvent{ action: selection_hit_id, phase: step, x: x, y: y })
		}
		return true
	}
	if editable {
		if at := app.text_drop_position(frame, x, y, excluded) {
			if cross {
				if window.transfer_drop(index, drop, at, copying) { return true }
			} else if edit := app.plan_text_drop(drop.range, at, option) {
				app.apply_passage_edit(edit)
				return true
			}
		}
	}
	if cross { window.restore_drop_origin(drop) } else { ui.refresh() }
	return true
}

fn (window &DesktopWindow) drop_tab_index(id string) int {
	for i, doc in window.documents { if doc.id == id { return i } }
	return -1
}

fn (window &DesktopWindow) drop_hover_id(x f64, y f64) string {
	if window.documents.len < 2 || y > header_height + tab_row_height { return '' }
	config := window.tab_config(ui.bounds().width, desktop_theme())
	layout := ui.tab_bar_layout(config) or { return '' }
	left := config.frame.x + layout.strip.x
	top := config.frame.y + layout.strip.y
	if x < left || x >= left + layout.strip.width || y < top || y >= top + layout.strip.height {
		return ''
	}
	local := x - left + config.offset
	for i, t in layout.tabs {
		if i != window.active && local >= t.x && local < t.x + t.width {
			return window.documents[i].id
		}
	}
	return ''
}

fn activate_drop_tab(ticket u64) {
	mut window := unsafe { desktop }
	mut drop := window.text_drop or { return }
	if drop.hover_ticket != ticket { return }
	index := window.drop_tab_index(drop.hover_id)
	if index < 0 || window.current().id != drop.active_id || !drop.moving { return }
	drop.hover_ticket = 0
	drop.hover_id = ''
	drop.target = -1
	drop.active_id = window.documents[index].id
	drop.active_source = window.documents[index].source
	window.text_drop = drop
	window.activate_tab(index)
}

fn (mut window DesktopWindow) finish_text_drag(drop TextDrop, cancel bool) {
	window.text_drop = none
	window.stop_drag_scroll()
	if cancel && drop.moving { window.restore_drop_origin(drop) }
}

fn (mut window DesktopWindow) restore_drop_origin(drop TextDrop) {
	index := window.drop_tab_index(drop.id)
	if index >= 0 && window.current().id == drop.active_id && window.documents[index].source == drop.source {
		if index != window.active { window.activate_tab(index) }
		mut origin := window.current()
		if origin.id == drop.id && origin.mode == .edit {
			origin.preview_y = drop.scroll
			ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), drop.scroll)
			origin.refresh_visual_at_scroll()
			return
		}
	}
	ui.refresh()
}

fn (mut window DesktopWindow) transfer_drop(index int, drop TextDrop, at int, copying bool) bool {
	mut origin := window.documents[index]
	mut target := window.current()
	if origin.preview_suspended { origin.resume_document_preview() or { return false } }
	if origin.preview_source != origin.source || origin.visual.pending_lines != 0 { return false }
	part := origin.drop_fragment(drop.range) or { return false }
	visible := origin.preview.doc.text[drop.range.start..drop.range.end]
	insert := target.receive_drop(part, visible, at) or { return false }
	if copying && window.open_text_bytes() + insert.source.len - target.source.len > desktop_open_text_bytes {
		return false
	}
	if !copying {
		remove := origin.remove_drop(part, drop.range) or { return false }
		// The outgoing editor is detached. Only the destination may restore native focus.
		origin.set_source_selection(remove.start, remove.end)
		origin.accept_visual_source(remove.source, remove.preview, remove.caret)
		origin.visual.selection = VisualSelection{}
		origin.visual.blank = none
	}
	target.apply_passage_edit(insert)
	return true
}

// A drop over a page gap or a blank margin must not jump to a distant line.
fn (mut app Desktop) text_drop_position(frame ui.Rect, x f64, y f64, range ui.TextViewRange) ?int {
	if x < frame.x || x > frame.x + frame.width || y < frame.y || y > frame.y + frame.height {
		return none
	}
	if app.source == '' { return 0 }
	lay := app.reader_display_layout(frame)
	lx := x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	ly := y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	item := app.sheet_pointer_item(lay, lx, ly)?
	line := lay.lines[item.line] or { return none }
	if ly < line.frame.y || ly > line.frame.y + line.frame.height || lx < item.text_x - 12 || lx > item.text_x + item.advance + 12 {
		return none
	}
	at := visual_pointer_offset(lay, item, lx, ui.text_view_colors(desktop_theme()))
	if at >= range.start && at <= range.end { return none }
	return at
}
