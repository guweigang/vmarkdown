module main

import ui

#include "@VMODROOT/desktop/review_navigation_darwin.m"

fn C.vmd_observe_review_clicks(voidptr, voidptr, voidptr)

fn observe_review_clicks() {
	C.vmd_observe_review_clicks(ui.native_window_handle(), voidptr(native_review_click), voidptr(native_card_click))
}

fn native_review_click(window voidptr, x f64, y f64, reveal bool) bool {
	if window != ui.native_window_handle() {
		return false
	}
	mut workspace := unsafe { desktop }
	mut app := workspace.current()
	if app.mode == .source || (app.review.entries.len == 0 && app.preview.doc.links.len == 0) {
		return false
	}
	bounds := ui.bounds()
	frame := app.content_frame(bounds)
	if x < frame.x || x >= frame.x + frame.width || y < frame.y || y >= frame.y + frame.height {
		return false
	}
	scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	layout := reader_viewport(app.reader_display_layout(frame), scroll, frame.height)
	local_x := x - frame.x - reader_inset(frame.width)+app.horizontal_offset()
	local_y := y - frame.y + scroll
	if app.review.entries.len > 0 {
		theme := desktop_theme()
		if mark := review_card_at(app.review_decorations(), layout, local_x, local_y,
			ui.text_view_colors(theme), app.review.selected_id) {
			if reveal {
				app.reveal_review_card(mark, bounds, theme)
			}
			return true
		}
	}
	item := app.sheet_pointer_item(layout,local_x,local_y) or { return false }
	link := link_at_item(layout, item, local_x, local_y) or { return false }
	if reveal {
		return workspace.open_markdown_link(link)
	}
	return local_markdown_link(link, app.path) != none
}

fn native_card_click(raw &char) {
	id := unsafe { cstring_to_vstring(raw) }
	mut window := unsafe { desktop }
	app := window.current()
	if app.review.entries.any(it.id == id && it.state == .pending && app.review_entry_range(it) != none) {
		window.review_action('review:locate:' + id)
	}
}
