module main

import math
import time
import ui

const outline_resize_id = 'outline-resize'
const outline_min_width = 154.0
const outline_max_width = 480.0
const reader_min_width = 380.0

struct SidebarResize {
mut:
	preferred   f64 // Zero follows the default width as the window changes.
	phase       ui.ResizeHandlePhase
	press_x     f64
	press_width f64
	drag_width  f64
	last_click  ui.TitleBarClick
}

fn outline_width_limits(window_width f64) (f64, f64) {
	minimum := math.min(outline_min_width, math.max(0.0, window_width - 120.0))
	maximum := math.max(minimum, math.min(outline_max_width, window_width - reader_min_width))
	return minimum, maximum
}

fn (resize &SidebarResize) outline_width(window_width f64) f64 {
	minimum, maximum := outline_width_limits(window_width)
	default_width := $if windows {
		math.max(248.0, math.min(292.0, window_width * 0.235))
	} $else {
		math.min(278.0, window_width * 0.235)
	}
	desired := if resize.preferred > 0 {
		resize.preferred
	} else {
		default_width
	}
	return math.max(minimum, math.min(desired, maximum))
}

// Win32 shows a live divider while keeping the document geometry stable.
fn (mut resize SidebarResize) drag_pointer(event ui.PointerEvent, width f64, minimum f64, maximum f64, edge ui.ResizeHandleEdge, now i64) bool {
	previous := resize.preferred
	resize.pointer(event, width, minimum, maximum, edge, now)
	$if windows {
		if event.phase == 'drag' {
			resize.drag_width = resize.preferred
			resize.preferred = previous
			return false
		}
		return resize.preferred != previous
	}
	return true
}

fn (mut resize SidebarResize) pointer(event ui.PointerEvent, width f64, minimum f64, maximum f64, edge ui.ResizeHandleEdge, now i64) {
	active := resize.phase in [.pressed, .dragging]
	match event.phase {
		'enter' {
			if !active {
				resize.phase = .hovered
			}
		}
		'leave' {
			if !active {
				resize.phase = .idle
			}
		}
		'down' {
			press := ui.TitleBarClick{ time_ms: now, x: event.x, y: event.y, count: 1 }
			if ui.title_bar_is_double_click(resize.last_click, press) {
				resize.preferred = 0.0
				resize.last_click = ui.TitleBarClick{}
				resize.phase = .hovered
				return
			}
			resize.last_click = press
			resize.press_x = event.x
			resize.press_width = width
			resize.phase = .pressed
		}
		'drag', 'up' {
			if !active {
				return
			}
			delta := if edge == .trailing {
				event.x - resize.press_x
			} else {
				resize.press_x - event.x
			}
			if math.abs(delta) > 3 || resize.phase == .dragging {
				resize.preferred = math.max(minimum, math.min(maximum, resize.press_width + delta))
				resize.last_click = ui.TitleBarClick{}
				resize.phase = .dragging
			}
			if event.phase == 'up' {
				resize.phase = .idle
			}
		}
		else {}
	}
}

fn sidebar_resize_handle(id string, divider f64, width f64, window ui.Rect, edge ui.ResizeHandleEdge, phase ui.ResizeHandlePhase, label string, theme ui.ComponentTheme) ?ui.Element {
	if width < 5 || window.height <= header_height {
		return none
	}
	// Keep the grab band inside the sidebar so the reader remains clickable.
	handle := ui.resize_handle(
		id:                  id
		frame:               ui.resize_handle_frame(.horizontal, divider, header_height,
			window.height - header_height, edge)
		edge:                edge
		phase:               phase
		line:                false
		accessibility_label: label
		accessibility_value: int(width).str()
		theme:               theme
	) or { return none }
	return ui.with_tooltip(handle, label)
}

fn (mut app Desktop) handle_outline_resize(action string) bool {
	event := ui.parse_pointer_event(action) or { return false }
	if event.action != outline_resize_id || !app.sidebar_visible {
		return false
	}
	bounds := ui.bounds()
	width := bounds.width - workspace_left(bounds.width)
	before := app.document_width(width)
	minimum, maximum := outline_width_limits(width)
	moved := app.outline_resize.drag_pointer(event, width - before, minimum, maximum,
		.leading, time.ticks())
	$if windows {
		windows_resize_guide(app.outline_resize, bounds.width - app.outline_resize.drag_width, bounds)
		if !moved || app.outline_resize.phase == .dragging {
			return true
		}
	}
	app.reflow_document(before, app.document_width(width))
	return true
}
