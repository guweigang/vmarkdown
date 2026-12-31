module main

import ui
import json2
import math

#flag -framework UniformTypeIdentifiers

fn C.vmd_edit_object(&char, int, bool) &char

fn image_control_id(item ui.TextViewItem) string {
	return 'object:image:' + item.frame.y.str() + ':' + review_digest(item.path)
}

// Only mounted, editable pictures participate. Keep the full image as the
// hover target so that entering a control does not dismiss its own toolbar.
fn (app &Desktop) hovered_picture(frame ui.Rect, pointer ?TableMenuPointer) int {
	if app.image_hover_frames.len == 0 { return -1 }
	point := pointer or { return -1 }
	if !table_menu_contains(frame, point) { return -1 }
	local := TableMenuPointer{
		x: point.x - frame.x + app.horizontal_offset()
		y: point.y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	}
	for i, rect in app.image_hover_frames {
		if table_menu_contains(rect, local) { return i }
	}
	return -1
}

const image_button_size = 26.0
const image_button_gap = 3.0

fn image_handle_style(theme ui.ComponentTheme) ui.BoxStyle {
	return ui.BoxStyle{
		bg: theme.background
		radius: image_button_size / 2
		border_color: theme.border
		border_top: 1
		border_bottom: 1
		border_left: 1
		border_right: 1
	}
}

fn image_control(item ui.TextViewItem, inset f64, theme ui.ComponentTheme) ui.Element {
	frame := ui.rect(inset + item.frame.x + math.max(0, item.frame.width - image_button_size - image_button_gap),
		item.frame.y + image_button_gap, image_button_size, image_button_size)
	label := if (unsafe { desktop }).preferences.chinese() { '调整大小、替换图片或编辑题注' } else { 'Resize, replace or edit caption' }
	return ui.Element{
		...ui.button(image_control_id(item), '', frame, image_handle_style(theme), ui.TextStyle{ color: theme.foreground })
		image_path:          'symbol:slider.horizontal.3'
		button_image_size:   14
		tooltip:             label
		accessibility_label: label
	}
}

fn (mut app Desktop) image_object_index(objects []LocalObject, action string) !int {
	layout := app.reader_display_layout(app.content_frame(ui.bounds()))
	mut ordinal := 0
	mut count := 0
	mut path := ''
	for item in layout.items {
		if item.kind == .image && image_control_id(item) == action {
			path = item.path
			break
		}
	}
	if path == '' { return error(tr(.object_missing)) }
	for item in layout.items {
		if item.kind == .image && item.path == path {
			if image_control_id(item) == action { ordinal = count }
			count++
		}
	}
	// Do not guess which occurrence was clicked when some are inside links.
	mut matches := []int{}
	for i, obj in objects {
		if obj.kind == 'image' && obj.path == path { matches << i }
	}
	if matches.len != count { return error(tr(.object_missing)) }
	return matches[ordinal]
}

fn (mut window DesktopWindow) edit_local_object(action string) ! {
	mut app := window.current()
	if app.id == '' || app.read_only || window.about_open || window.settings_open || studio_is_key() { return }
	if app.review.tracking || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return error(tr(.visual_edit_source))
	}
	app.capture_view()
	before := app.source
	document := app.id
	path := app.path
	objects := app.editable_objects()!
	if objects.len == 0 { return error(tr(.object_missing)) }
	at := app.source_caret()
	mut index := 0
	mut distance := max_int
	for i, obj in objects {
		d := if at < obj.start {
			obj.start - at
		} else if at > obj.end {
			at - obj.end
		} else {
			0
		}
		if d < distance {
			distance = d
			index = i
		}
	}
	if action.starts_with('object:image:') { index = app.image_object_index(objects, action)! }
	data := json2.encode(objects)
	raw := C.vmd_edit_object(data.str, index, window.preferences.chinese())
	if isnil(raw) { return }
	mut change := json2.decode[ObjectChange](unsafe { cstring_to_vstring(raw) }, strict: true)!
	obj := objects[change.index] or { return error(tr(.object_missing)) }
	if window.current().id != document || app.read_only || app.path != path || app.source != before || app.review.tracking || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return error(tr(.review_changed))
	}
	if change.replacement != '' && obj.kind == 'image' {
		url := local_image_reference(change.replacement, path) or { return error(tr(.object_boundary)) }
		if desktop_image(change.replacement).path == '' { return error(tr(.object_boundary)) }
		change = ObjectChange{ ...change, url: url }
	}
	result := if obj.kind == 'image' {
		obj.replace_image_and_caption(before, change, window.preferences.chinese())!
	} else {
		obj.replace_in(before, change)!
	}
	app.switch_mode(.edit)
	if app.mode != .edit || app.source != before { return error(tr(.review_changed)) }
	app.install_object_source(result, obj.start)!
}

fn (mut app Desktop) install_object_source(source string, caret int) ! {
	if app.read_only { return error(tr(.read_only_mode)) }
	if source == app.source { return }
	preview := build_preview(source)!
	app.accept_visual_source(source, preview, caret)
	app.visual.blank = none
	app.visual.selection = VisualSelection{}
	app.table_menu = none
	app.slash_menu = none
	app.snippet = none
	app.prepare_visual_editor()
	app.refresh_visual_at_scroll()
	app.sync_visual_editor_text()
	app.restore_visual_selection()
}

fn (app &Desktop) editable_objects() ![]LocalObject {
	mut objects := local_objects(app.source)!
	for mut obj in objects {
		if obj.kind == 'image' {
			image := app.images[obj.url] or { ui.TextViewImage{} }
			path := if image.path != '' {
				image.path
			} else {
				local_image_path(obj.url, app.path) or { '' }
			}
			caption := if linked := image_caption(app.source, obj.end) {
				app.source[linked.start..linked.end]
			} else { '' }
			obj = LocalObject{ ...obj, path: path, caption: caption }
		}
	}
	return objects
}
