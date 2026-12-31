module main

import math
import ui

fn reader_viewport(layout ui.TextViewLayout, offset f64, height f64, dark ...bool) ui.TextViewLayout {
	use_dark := dark.len > 0 && dark[0]
	top := offset - height
	bottom := offset + 2 * height
	mut items := []ui.TextViewItem{}
	mut containers := map[int]int{}
	for i, item in layout.items {
		if item.frame.y >= bottom || item.frame.y + item.frame.height <= top {
			continue
		}
		parent := if item.container == -1 { -1 } else { containers[item.container] or { continue } }
		if item.kind == .container {
			containers[i] = items.len
		}
		// Keep light print fills on the source layout. Only tint mounted rows.
		mut color := item.grid_color
		if use_dark && item.kind == .fill && color != 0 {
			color = dark_grid_fill(color)
		}
		items << ui.TextViewItem{ ...item, container: parent, grid_color: color }
	}
	return ui.TextViewLayout{ ...layout, items: items }
}

fn (mut app Desktop) track_preview_scroll() {
	if app.resize_page_pending {return}
	if app.reader_scroll != none {
		$if windows {
			// Win32 only reports user scrolling here. An offset queued while
			// measuring a page must not override a newer thumb position.
			app.reader_scroll = none
		} $else {
			return
		}
	}
	previous_y := app.preview_y
	app.preview_y = ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	height := app.content_frame(ui.bounds()).height
	mut needs_pages := app.uses_reader_pages()
	$if windows {
		// The native scrollbar already moves and paints the mounted controls.
		// Refresh before reaching any page that has no native controls yet.
		needs_pages = needs_pages && (app.preview_y < app.reader_mount_top
			|| app.preview_y + height + height / 4 > app.reader_mount_bottom)
	}
	// A layout pass can itself send a scroll notification. The ruler only
	// moves horizontally, so a stationary viewport must not schedule itself.
	ruler_moved := app.ruler_visible() && math.abs(app.horizontal_offset() - app.ruler_offset) > 0.25
	if !ruler_moved && previous_y == app.preview_y && app.preview_mount_y == app.preview_y
		&& app.horizontal_offset() == app.preview_mount_x { return }
	insert_moved := app.table_insert_hover != ''
		&& (app.preview_y != app.preview_mount_y || app.horizontal_offset() != app.preview_mount_x)
	if ruler_moved || needs_pages || insert_moved || math.abs(app.preview_y - app.preview_mount_y) > height / 2
		|| app.rendered_selection() != none {
		$if windows {
			ui.windows_repaint_scroll_on_refresh(ui.text_view_scroll_id(preview_id))
		} $else {
			ui.request_refresh()
		}
	}
}

fn (mut app Desktop) track_source_scroll(id string) {
	app.editor_y = ui.scroll_offset(id)
	if math.abs(app.editor_y - app.editor_mount_y) > app.content_frame(ui.bounds()).height / 2 {
		ui.request_refresh()
	}
}

fn reader_top_line(layout ui.TextViewLayout, offset f64) ?ui.TextViewLine {
	for line in layout.lines {
		if line.container == -1 && line.rendered_start >= 0 && line.frame.y + line.frame.height > offset {
			return line
		}
	}
	return none
}

fn dark_grid_fill(color u32) u32 {
	return match color {
		0xc9dff8 { u32(0x254567) }
		0xeef5ff { u32(0x232f40) }
		0xc2e6d9 { u32(0x214d44) }
		0xe9f6f0 { u32(0x203630) }
		else { color }
	}
}
