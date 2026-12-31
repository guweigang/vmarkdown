module main

import math
import macos
import ui

const image_move_prefix = 'object:move:'

fn image_move_handle(item ui.TextViewItem, inset f64, theme ui.ComponentTheme) ui.Element {
	r := item.frame
	handle := ui.draggable_view_with_cursor(image_move_prefix + image_control_id(item),
		ui.rect(inset + r.x + image_button_gap, r.y + image_button_gap, image_button_size, image_button_size),
		image_handle_style(theme), 'pointing_hand', [
			ui.Element{ ...ui.image('', 'symbol:arrow.up.and.down.and.arrow.left.and.right', ui.rect(5, 5, 16, 16)), text_style: ui.TextStyle{ color: theme.foreground } },
		])
	label := if (unsafe { desktop }).preferences.chinese() { '拖动图片与题注' } else { 'Move image and caption' }
	return ui.with_tooltip(ui.Element{ ...handle, accessibility_label: label }, label)
}

fn (mut app Desktop) image_drop_at(frame ui.Rect, view TableMenuPointer) ?ImageDrop {
	if !table_menu_contains(frame, view) { return none }
	x := view.x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	y := view.y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	layout := app.reader_display_layout(frame)
	return app.image_drop_in_layout(layout, x, y)
}

fn (app &Desktop) image_drop_in_layout(layout ui.TextViewLayout, x f64, y f64) ?ImageDrop {
	item := visual_pointer_item(layout, x, y, true)?
	line := layout.lines[item.line] or { return none }
	if y < line.frame.y - 3 || y > line.frame.y + line.frame.height + 3 { return none }
	if x < line.frame.x || x >= line.frame.x + line.frame.width { return none }
	block := app.preview.visual_blocks[visual_navigation_block(app.preview.visual_blocks, item)?]
	span := block.spans[0] or { return none }
	node := app.preview.structure.nodes[app.preview.structure.at(span.source_start)?]
	if block.kind != .paragraph || node.parent >= 0 || block.html_text { return none }
	at := markdown_line_start(app.source, node.span.start)
	if image_drop_boundary(app.source, at) < 0 { return none }
	mut lead := line.frame
	for earlier in layout.lines {
		if earlier.rendered_start >= block.range.start && earlier.rendered_end > earlier.rendered_start
			&& earlier.rendered_start <= line.rendered_start {
			lead = earlier.frame
			break
		}
	}
	return ImageDrop{at, lead}
}

fn (app &Desktop) permits_image_move() bool {
	return app.editing_surface() && !app.review.tracking && !visual_has_marked_text()
		&& app.visual.pending_lines == 0 && app.current_blank() == none
}

fn (mut window DesktopWindow) cancel_image_move() {
	window.current().image_move = none
	window.stop_drag_scroll()
	ui.request_refresh()
}

fn (mut window DesktopWindow) image_move_pointer(action string, phase NativeDocumentDragPhase, point TableMenuPointer) bool {
	mut app := window.current()
	if phase == .start {
		if !app.permits_image_move() || window.about_open || window.settings_open || window.search.visible { return false }
		objects := app.editable_objects() or { return false }
		index := app.image_object_index(objects, action[image_move_prefix.len..]) or { return false }
		source := app.source
		app.capture_view()
		if app.source != source { return false }
		app.image_move = ImageMove{action: action, source: source, image: objects[index], point: point}
		return true
	}
	mut drag := app.image_move or { return true }
	if phase == .cancel || !app.permits_image_move() || drag.source != app.source || drag.action != action
		|| !macos.msg_bool(macos.Id(ui.native_window_handle()), 'isKeyWindow') {
		window.cancel_image_move()
		return true
	}
	frame := app.content_frame(ui.bounds())
	if phase == .move {
		drag.active = drag.active || math.max(math.abs(point.x-drag.point.x), math.abs(point.y-drag.point.y)) >= 6
		if drag.active {
			drag.drop = app.image_drop_at(frame, point)
			window.track_drag_scroll(app.id, frame, point.x, point.y)
		}
		app.image_move = drag
		app.refresh_visual_at_scroll()
	} else if phase == .end {
		window.cancel_image_move()
		if !drag.active { return true }
		if drop := app.image_drop_at(frame, point) {
			zh := window.preferences.chinese()
			next, caret := move_local_image(app.source, drag.image, drop.at, zh) or {
				app.set_status(.visual_edit_source, err.msg())
				ui.request_refresh()
				return true
			}
			app.install_object_source(next, caret) or { app.set_status(.visual_edit_source, err.msg()) }
		}
	}
	return true
}

fn (mut window DesktopWindow) tick_image_move_scroll(scroll VisualDragScroll) {
	mut app := window.current()
	mut drag := app.image_move or { return }
	if !app.permits_image_move() || app.id != scroll.document_id || app.source != drag.source
		|| !macos.msg_bool(macos.Id(ui.native_window_handle()), 'isKeyWindow') {
		window.cancel_image_move()
		return
	}
	frame := app.content_frame(ui.bounds())
	delta := drag_scroll_delta(frame, scroll.x, scroll.y)
	id := ui.text_view_scroll_id(preview_id)
	before := ui.scroll_offset(id)
	ui.scroll_to_offset(id, math.max(0, before + delta))
	app.preview_y = ui.scroll_offset(id)
	if math.abs(app.preview_y - before) < 0.5 {
		window.stop_drag_scroll()
		return
	}
	drag.drop = app.image_drop_at(frame, TableMenuPointer{scroll.x, scroll.y})
	app.image_move = drag
	app.refresh_visual_at_scroll()
	window.drag_scroll.timer = ui.after(0.035, tick_drag_scroll)
}

fn (app &Desktop) image_drop_indicator(inset f64, theme ui.ComponentTheme) []ui.Element {
	if drag := app.image_move {
		if drop := drag.drop {
			r := drop.frame
			return [ui.view('image-drop', ui.rect(inset + r.x, math.max(0, r.y - 3), r.width, 2),
				ui.BoxStyle{bg: theme.primary}, [])]
		}
	}
	return []
}
