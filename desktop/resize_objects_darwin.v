module main

import math
import ui

const table_resize_marker_length = 12.0
const table_resize_marker_thickness = 5.0
const table_resize_grip_length = 22.0
const table_resize_marker_color = u32(0x3478d4)

fn resize_grip(id string, x f64, y f64, image bool, left f64, right f64, height f64) ui.Element {
	if image {
		label := tr(.resize_picture)
		knob := ui.view('', ui.rect(left - 5, height / 2 - 5, 10, 10), ui.BoxStyle{
			bg: table_resize_marker_color
			radius: 5
			border_color: 0xffffff
			border_left: 1.5
			border_right: 1.5
			border_top: 1.5
			border_bottom: 1.5
		}, [])
		grip := ui.draggable_view_with_cursor(id, ui.rect(x - left, y, left + right, height),
			ui.BoxStyle{transparent: true}, 'resize_ew', [knob])
		return ui.with_tooltip(ui.Element{ ...grip, accessibility_label: label }, label)
	}
	marker_width := table_resize_marker_thickness
	// Column drags begin inside the header, below the insertion strip.
	length := math.min(table_resize_marker_length, height)
	return ui.with_tooltip(ui.draggable_view_with_cursor(id, ui.rect(x - left,
		y, left + right, height), ui.BoxStyle{ transparent: true }, 'resize_ew', [
		ui.view('', ui.rect(left - marker_width / 2, (height - length) / 2, marker_width, length),
			ui.BoxStyle{ bg: table_resize_marker_color, radius: 3 }, []),
	]), tr(.resize_column))
}

fn table_row_grip(id string, x f64, y f64, width f64, previous_row f64, next_row f64) ui.Element {
	// The grip sits inside the first cell. Keep its hit area close to the
	// separator so short rows and small page scales still expose their text.
	above := table_row_resize_reach(previous_row)
	below := table_row_resize_reach(next_row)
	length := math.min(table_resize_marker_length, width)
	return ui.with_tooltip(ui.draggable_view_with_cursor(id, ui.rect(x, y - above, width, above + below),
		ui.BoxStyle{transparent: true}, 'resize_ns', [
			ui.view('', ui.rect((width - length) / 2, above - table_resize_marker_thickness / 2,
				length, table_resize_marker_thickness), ui.BoxStyle{bg: table_resize_marker_color, radius: 3}, [])
		]), if (unsafe { desktop }).preferences.chinese() {
		'拖动调整行高'
	} else {
		'Drag to resize row'
	})
}

fn table_row_resize_reach(gap f64) f64 {
	return math.max(3.0, math.min(6.0, gap * 0.22))
}

fn resize_badge(x f64, y f64, width int) ui.Element {
	return ui.view('resize-feedback', ui.rect(math.max(0, x - 82), math.max(0, y - 30), 78, 24), ui.BoxStyle{ bg: 0x215ca9, radius: 6 }, [
		ui.label('', width.str() + ' px', ui.rect(0, 0, 78, 24), ui.TextStyle{ size: 13, color: 0xffffff, align: .center }),
	])
}

fn table_column_edge(item ui.TextViewItem, top f64, after f64) bool {
	return item.grid_col > 0 && item.role == .border && item.frame.width == 1
		&& item.frame.y == top && item.frame.x > after
}

fn (app &Desktop) resize_controls(layout ui.TextViewLayout, inset f64, visible_only ...bool) []ui.Element {
	mut controls := []ui.Element{}
	filter := visible_only[0] or { false }
	focused := if filter && app.editing_table_cell() {
		if focus := app.table_axis_focus(layout) { focus.axes.frame } else { ui.Rect{} }
	} else { ui.Rect{} }
	z := if app.paged { app.sheets.scale } else { 1.0 }
	for i, item in layout.items {
		r := item.frame
		if item.container >= 0 { continue }
		if item.kind == .image && item.link < 0 && item.path != '' && r.width >= 28 && r.height >= 32 {
			id := 'size:' + int(math.round(r.width / z)).str() + ':' + image_control_id(item)
			controls << resize_grip(id, inset + r.x + r.width - 8, r.y + r.height - 18, true, 10, 8, 18)
			if drag := app.object_drag {
				if drag.action == id {
					width := f64(drag.target) * z
					height := width * r.height / r.width
					center := if app.paged {
						app.sheets.left + app.sheets.body_width / 2
					} else {
						layout.width / 2
					}
					centered := math.abs(r.x + r.width / 2 - center) < 1
					x := inset + if centered { center - width / 2 } else { r.x }
					controls << ui.view('', ui.rect(x, r.y, width, height), ui.BoxStyle{ bg: 0x3478d4, opacity: 0.18 }, [])
					controls << resize_badge(x + width, r.y + height, drag.target)
				}
			}
		}
		if item.kind != .fill || item.role != .table_header { continue }
		for region in app.table_regions {
			if region.frame.y != r.y - 1 || region.frame.x != r.x - 1 { continue }
			if filter && app.object_drag == none && region.position != app.table_hover
				&& (focused.width == 0 || focused.x != region.frame.x || focused.y != region.frame.y) {
				continue
			}
			// Keep the height grip entirely inside the first column, even at
			// reduced zoom or when the first column has been narrowed.
			mut grip_width := table_resize_grip_length
			for edge in layout.items[i + 1..] {
				if edge.kind != .fill { break }
				if table_column_edge(edge, region.frame.y, region.frame.x) {
					grip_width = math.min(grip_width, edge.frame.x - region.frame.x - 3)
					break
				}
			}
			mut last := region.frame.x
			mut column := 0
			mut last_row := region.frame.y
			for j in i + 1 .. layout.items.len {
				edge := layout.items[j]
				if edge.kind != .fill { break }
				if edge.grid_row > 0 {
					if app.paged {
						stride := math.ceil(app.sheets.height) + sheet_gap
						if int((edge.frame.y - sheet_gap) / stride) != int((last_row - sheet_gap) / stride) {
							// This projected interval includes the page gap. Its
							// lower edge is on the next page, beside the repeated header.
							last_row = edge.frame.y
							continue
						}
					}
					h := int(math.round((edge.frame.y - last_row) / z))
					id := 'size:' + h.str() + ':row:' + region.position.str() + ':' + (edge.grid_row - 1).str()
					mut gap := 22.0
					for next in layout.items[j + 1..] {
						if next.kind != .fill { break }
						if next.grid_row > 0 {
							gap = next.frame.y - edge.frame.y
							break
						}
					}
					if grip_width > 0 {
						controls << table_row_grip(id, inset + region.frame.x + 2, edge.frame.y, grip_width,
							edge.frame.y - last_row, gap)
					}
					if drag := app.object_drag {
						if drag.action == id {
							y := last_row + drag.target * z
							controls << ui.view('', ui.rect(inset + region.frame.x, y, region.frame.width, 2), ui.BoxStyle{ bg: 0x3478d4 }, [])
							controls << resize_badge(inset + region.frame.x + 90, y, drag.target)
						}
					}
					last_row = edge.frame.y
				}
				if !table_column_edge(edge, region.frame.y, last) {
					continue
				}
				id := 'size:' + int(math.round((edge.frame.x - last) / z)).str() + ':column:' + region.position.str() + ':' + column.str() + ':' + int((edge.frame.x - last + (if app.paged {
					app.sheets.body_width
				} else {
					layout.width - region.frame.x * 2
				}) - region.frame.width) / z).str()
				left_hit := math.max(2.5, math.min(16, (edge.frame.x - last) / 2))
				mut right_hit := 16.0
				for next in layout.items[j + 1..] {
					if next.kind != .fill { break }
					if table_column_edge(next, region.frame.y, edge.frame.x) {
						right_hit = math.max(2.5, math.min(16, (next.frame.x - edge.frame.x) / 2))
						break
					}
				}
				// The header is only 14 pt tall at 50%. A fixed 22 pt target
				// intercepted clicks and range drags in the first data row.
				grip_height := math.min(table_resize_grip_length, r.height - 1)
				if grip_height > 0 {
					controls << resize_grip(id, inset + edge.frame.x, r.y + 1, false, left_hit, right_hit, grip_height)
				}
				if drag := app.object_drag {
					if drag.action == id {
						x := inset + last + drag.target * z
						controls << ui.view('', ui.rect(x - 1, r.y, 2, region.frame.height), ui.BoxStyle{ bg: 0x3478d4 }, [])
						controls << resize_badge(x, r.y + 41, drag.target)
					}
				}
				last = edge.frame.x
				column++
			}
			break
		}
	}
	return controls
}

fn (mut app Desktop) apply_resize(drag ObjectDrag) ! {
	was_applying := app.grid_applying
	if drag.action.contains(':row:') || drag.action.contains(':column:') {
		app.grid_applying = true
	}
	defer { app.grid_applying = was_applying }
	if drag.action.contains(':row:') {
		parts := drag.action.split(':')
		pos := parts[3].int()
		cell := visual_table_cell(app.source, pos) or { return error(tr(.visual_edit_source)) }
		mut g := read_grid(app.source, pos, cell)!
		// Row height is presentation metadata. Keep formula caches as-is.
		g.apply_command(parts[4].int(), 0, GridCommand{ op: 'height', height: drag.target })!
		next, caret := g.store(app.source, cell.row, cell.column)!
		app.install_object_source(next, caret)!
	} else if drag.action.contains(':column:') {
		parts := drag.action.split(':')
		result := resize_column(app.source, parts[3].int(), parts[4].int(), drag.target) or { return error(tr(.visual_edit_source)) }
		mut caret := app.source_caret()
		if caret > visual_table_line_end(app.source, parts[3].int()) {
			caret += result.len - app.source.len
		}
		app.install_object_source(result, math.max(0, math.min(result.len, caret)))!
	} else {
		objects := app.editable_objects()!
		index := app.image_object_index(objects, drag.action.all_after(':').all_after(':'))!
		obj := objects[index]
		mut height := obj.height
		if !obj.ratio_free && height > 0 {
			image := app.images[obj.url] or { ui.TextViewImage{} }
			ratio := if obj.width > 0 {
				f64(obj.width) / height
			} else if image.width > 0 && image.height > 0 {
				image.width / image.height
			} else {
				0.0
			}
			if ratio > 0 { height = int(math.round(drag.target / ratio)) }
		}
		result := obj.replace_in(app.source, ObjectChange{
			body: obj.body
			center: obj.center
			width: drag.target
			height: height
			ratio_free: obj.ratio_free
			wrap: obj.wrap
		})!
		app.install_object_source(result, obj.start)!
	}
}

fn (mut app Desktop) handle_resize(action string) bool {
	event := ui.parse_pointer_event(action) or { return false }
	if !event.action.starts_with('size:') { return false }
	if app.mode != .edit || app.review.tracking || app.visual.pending_lines > 0 || visual_has_marked_text() {
		app.object_drag = none
		return true
	}
	if event.phase == 'down' {
		app.capture_view()
		app.table_insert_hover = ''
		width := event.action.split(':')[1].int()
		app.object_drag = ObjectDrag{
			action: event.action
			x:      if event.action.contains(':row:') {
				event.y
			} else {
				event.x
			}
			width:  width
			target: width
			source: app.source
			path:   app.path
		}
		return true
	}
	drag := app.object_drag or { return true }
	if drag.action != event.action || app.source != drag.source || app.path != drag.path {
		app.object_drag = none
		return true
	}
	row := drag.action.contains(':row:')
	delta := int(((if row { event.y } else { event.x }) - drag.x) / (if app.paged {
		app.sheets.scale
	} else {
		1.0
	}))
	column := drag.action.contains(':column:')
	w := drag.width + delta
	target := if row {
		math.max(0, math.min(480, w))
	} else if column {
		limit := math.min(1024, drag.action.all_after_last(':').int() / 8 * 8)
		if limit < 64 { drag.width } else { math.max(64, math.min(limit, (w + 4) / 8 * 8)) }
	} else {
		frame := app.content_frame(ui.bounds())
		limit := if app.paged {
			int(app.sheets.print_width)
		} else {
			int(frame.width - 2 * reader_inset(frame.width) - 2 * reader_padding)
		}
		math.max(24, math.min(limit, w))
	}
	if event.phase == 'drag' {
		app.object_drag = ObjectDrag{ ...drag, target: target }
		ui.refresh()
	} else if event.phase == 'up' {
		app.object_drag = none
		if math.abs(delta) >= 3 && target != drag.width {
			app.apply_resize(ObjectDrag{ ...drag, target: target }) or { app.set_status(.visual_edit_source, err.msg()) }
		}
		ui.refresh()
	}
	return true
}
