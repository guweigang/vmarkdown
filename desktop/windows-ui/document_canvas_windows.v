module ui

import math

$if !ui_custom_rendering ? {
	fn C.ui2_document_validate(voidptr)
	fn C.ui2_document_edit_colors(voidptr, voidptr, u32, u32, voidptr) i64
	fn C.ui2_document_paint_scrollbars(voidptr)

	pub fn windows_paint_native_scrollbars(window voidptr) {
		C.ui2_document_paint_scrollbars(window)
	}
	fn C.ui2_win_canvas_dpi(voidptr) u32
	fn C.ui2_document_paint(voidptr, u32, u64, int, fn (voidptr, voidptr, int, int) int)
	fn C.ui2_document_push_clip(voidptr, int, int, int, int) int
	fn C.ui2_document_pop_clip(voidptr, int)
	fn C.ui2_document_box(voidptr, int, int, int, int, u32, f64, int, f64, u32, f64, f64, f64, f64, &C.ui2_win_shape)
	fn C.ui2_document_label(voidptr, voidptr, &u16, int, int, int, int, u32, u32, int, int, int)
	fn C.ui2_document_image(voidptr, voidptr, int, int, int, int)
	fn C.ui2_document_load_image(&u16) voidptr
	fn C.ui2_document_dispose_image(voidptr)

	pub fn windows_native_view_handle(id string) voidptr {
		return windows_state().views[id] or { unsafe { nil } }
	}

	const windows_canvas_scene_key = 'ui.windows.document.scene'
	const windows_canvas_hit_prefix = 'ui.windows.document.hit:'
	const windows_canvas_font_limit = 256
	const windows_canvas_image_limit = 16

	struct WindowsCanvasAssets {
	mut:
		fonts  map[string]voidptr
		images map[string]voidptr
	}

	const windows_canvas_assets = &WindowsCanvasAssets{}

	// The scene uses document coordinates. The frame also supplies the complete
	// scroll extent without mounting a full-height native window.
	pub fn windows_document_scroll(id string, frame Rect, bg u32, document_height f64, scene_offset f64, action string, scene []Element, native []Element) Element {
		mut children := [Element{
			...view('', rect(0, scene_offset, frame.width, math.max(0, document_height - scene_offset)),
				BoxStyle{ bg: bg }, scene)
			key:       windows_canvas_scene_key
			action_id: action
		}]
		children << native
		return scroll(id, frame, bg, children)
	}

	fn windows_canvas_font(hwnd voidptr, style TextStyle, text string, wide &u16) voidptr {
		mut assets := unsafe { windows_canvas_assets }
		fallback := windows_font_glyph_key(text)
		family_name := windows_font_family(style.font_family)
		key := '${C.ui2_win_canvas_dpi(hwnd)}:${family_name}:${style.size}:${style.bold}:${style.italic}:${style.underline}:${style.strikethrough}:${fallback}'
		if font := assets.fonts[key] {
			return font
		}
		if assets.fonts.len == windows_canvas_font_limit {
			for _, font in assets.fonts {
				if font != unsafe { nil } {
					C.ui2_win_delete_object(font)
				}
			}
			assets.fonts.clear()
		}
		family := family_name.to_wide()
		font := C.ui2_win_create_font(hwnd, style.size, family, windows_bool(style.bold),
			windows_bool(style.italic), windows_bool(style.underline), windows_bool(style.strikethrough),
			wide)
		unsafe { free(family) }
		assets.fonts[key] = font
		return font
	}

	fn windows_canvas_image(path string) voidptr {
		mut assets := unsafe { windows_canvas_assets }
		if image := assets.images[path] {
			return image
		}
		if assets.images.len == windows_canvas_image_limit {
			for _, image in assets.images {
				C.ui2_document_dispose_image(image)
			}
			assets.images.clear()
		}
		wide := path.to_wide()
		image := C.ui2_document_load_image(wide)
		unsafe { free(wide) }
		assets.images[path] = image
		return image
	}

	fn windows_canvas_release_assets() {
		mut assets := unsafe { windows_canvas_assets }
		for _, font in assets.fonts {
			if font != unsafe { nil } {
				C.ui2_win_delete_object(font)
			}
		}
		for _, image in assets.images {
			C.ui2_document_dispose_image(image)
		}
		assets.fonts.clear()
		assets.images.clear()
	}

	fn windows_canvas_draw(hwnd voidptr, dc voidptr, el Element, ox f64, oy f64, clip Rect) {
		if el.hidden {
			return
		}
		x := int(ox + el.frame.x)
		y := int(oy + el.frame.y)
		width := int(el.frame.width)
		height := int(el.frame.height)
		left := math.max(x, int(clip.x))
		top := math.max(y, int(clip.y))
		right := math.min(x + width, int(clip.x + clip.width))
		bottom := math.min(y + height, int(clip.y + clip.height))
		if right <= left || bottom <= top {
			return
		}
		box := el.box
		if el.kind in [.view, .scroll, .button] && (!box.transparent || box_draws_border(box) || element_has_shape(el)) {
			shape := windows_pack_shape(el)
			style := shape.style
			native_shape := C.ui2_win_shape{
				commands:       shape.commands.data
				count:          shape.commands.len / 7
				has_fill:       windows_bool(style.fill != none && style.fill_opacity > 0)
				fill:           style.fill or { 0 }
				fill_opacity:   style.fill_opacity
				has_stroke:     windows_bool(style.stroke != none && style.stroke_opacity > 0)
				stroke:         style.stroke or { 0 }
				stroke_opacity: style.stroke_opacity
				stroke_width:   style.stroke_width
				join:           int(style.line_join)
				cap:            int(style.line_cap)
				even_odd:       windows_bool(style.fill_rule == .even_odd)
			}
			C.ui2_document_box(dc, x, y, width, height, box.bg, box.radius,
				windows_bool(box.transparent), box.opacity, box.border_color, box.border_left,
				box.border_top, box.border_right, box.border_bottom, &native_shape)
		}
		match el.kind {
			.label, .button {
				if el.text.len > 0 {
					style := el.text_style
					wide := el.text.to_wide()
					font := windows_canvas_font(hwnd, style, el.text, wide)
					C.ui2_document_label(dc, font, wide, x, y, width, height, style.color,
						style.background_color, int(style.align), int(style.valign), style.lines)
					unsafe { free(wide) }
				}
			}
			.image {
				if el.image_path.len > 0 {
					C.ui2_document_image(dc, windows_canvas_image(el.image_path), x, y, width, height)
				}
			}
			else {}
		}
		if el.children.len == 0 {
			return
		}
		mut child_x := f64(x)
		if el.kind == .scroll {
			child_x -= scroll_horizontal_offset(el.id)
		}
		saved := if left != int(clip.x) || top != int(clip.y) || right != int(clip.x + clip.width)
			|| bottom != int(clip.y + clip.height) {
			C.ui2_document_push_clip(dc, left, top, right - left, bottom - top)
		} else {
			0
		}
		for child in el.children {
			windows_canvas_draw(hwnd, dc, child, child_x, f64(y), rect(left, top, right - left,
				bottom - top))
		}
		C.ui2_document_pop_clip(dc, saved)
	}

	fn windows_draw_canvas(hwnd voidptr, dc voidptr, width int, height int) int {
		st := windows_state()
		key := st.handle_keys[windows_handle_id(hwnd)] or { return -1 }
		scene := st.document_canvases[key] or { return -1 }
		requested := f64(st.scroll_positions[key] or { 0 })
		// A large jump can arrive before the next page has been laid out. Paint
		// the last complete page until the replacement scene is ready.
		offset := if math.abs(requested - scene.frame.y) < height {
			requested
		} else {
			scene.frame.y
		}
		for child in scene.children {
			windows_canvas_draw(hwnd, dc, child, 0, -offset, rect(0, 0, width, height))
		}
		return int(offset)
	}

	// Keep native action, focus, accessibility and horizontal scrollbar targets.
	// Text and decorative elements have no HWND in the document viewport.
	fn windows_canvas_hit_children(children []Element, x f64, y f64) []Element {
		mut targets := []Element{}
		for child in children {
			if child.hidden {
				continue
			}
			left := x + child.frame.x
			top := y + child.frame.y
			interactive := child.enabled && (child.draggable || child.clickable || child.button_behavior
				|| child.hoverable || child.menu.len > 0)
			if child.kind == .scroll || interactive {
				mut nested := windows_canvas_hit_children(child.children, 0, 0)
				if child.kind == .scroll {
					nested << view('', rect(scroll_content_width(child.children), 0, 0, 0),
						BoxStyle{ transparent: true }, [])
				}
				targets << Element{
					...child
					key:      windows_canvas_hit_prefix + child.key
					frame:    rect(left, top, child.frame.width, child.frame.height)
					box:      BoxStyle{ transparent: true }
					children: nested
				}
			} else {
				targets << windows_canvas_hit_children(child.children, left, top)
			}
		}
		// Some semantic hit targets share an empty declared key.
		mut keyed := []Element{cap: targets.len}
		for i, target in targets {
			keyed << Element{ ...target, key: windows_canvas_hit_prefix + i.str() + ':' + target.key }
		}
		return keyed
	}

	pub fn windows_document_thumb_tracking(id string) bool {
		st := windows_state()
		key := st.view_keys[id] or { return false }
		return st.document_thumb_key == key
	}

	// Keep the live editor mounted while the canvas paints a thumb drag.
	// Park off-screen editors too, to keep large Win32 child coordinates
	// out of the visible rectangle.
	fn windows_canvas_editor_top(kind Kind, frame Rect, position int, viewport_height int, tracking bool) int {
		top := int(frame.y) - position
		if viewport_height > 0 && kind in [.text_field, .text_area]
			&& (tracking || top + int(frame.height) <= 0 || top >= viewport_height) {
			return viewport_height
		}
		return top
	}

	fn windows_canvas_native_children(el Element, scene Element) []Element {
		origin := math.floor(math.max(0, scene.frame.y - el.frame.height))
		height := math.min(scene.frame.y + scene.frame.height, scene.frame.y + 2 * el.frame.height) - origin
		mut children := [Element{
			...draggable_view('', rect(0, origin, el.frame.width, math.max(el.frame.height, height)),
				BoxStyle{ transparent: true }, windows_canvas_hit_children(scene.children, 0, -origin))
			key:       windows_canvas_hit_prefix + 'body'
			action_id: scene.action_id
		}]
		children << el.children[1..]
		return children
	}
}
