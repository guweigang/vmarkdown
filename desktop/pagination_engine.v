module main

import math
import ui

// Only immutable, unscaled geometry is reused between screen projections.
struct SheetFlow {
	layout ui.TextViewLayout
	pages  []PaperPage
	height f64
	widows bool
}

struct PageChange {
	previous []PaperPage
	top      f64
	bottom   f64
	delta    f64
}

// A run of consecutive wrapped text lines has no block gap. Exclude
// image lines and adjacent cells on the same row.
fn protect_paragraph_ends(lines []ui.TextViewLine, height f64, mut bands []PaperBand) {
	mut start := 0
	for start < lines.len {
		first := lines[start]
		mut end := start + 1
		for end < lines.len {
			a, b := lines[end - 1], lines[end]
			if a.rendered_start < 0 || b.rendered_start < 0 || a.container != b.container || (a.frame.x != b.frame.x && math.abs(a.frame.x+a.frame.width-b.frame.x-b.frame.width)>0.01) || math.abs(a.frame.y + a.frame.height - b.frame.y) > 0.01 || b.rendered_start < a.rendered_end {
				break
			}
			end++
		}
		if end - start >= 2 {
			second := lines[start + 1].frame
			last := lines[end - 1].frame
			if second.y + second.height - first.frame.y <= height {
				bands << PaperBand{first.frame.y, second.y + second.height}
			}
			if end - start > 2 && last.y + last.height - lines[end - 2].frame.y <= height {
				bands << PaperBand{lines[end - 2].frame.y, last.y + last.height}
			}
		}
		start = end
	}
}

fn sheet_flow(layout ui.TextViewLayout, height f64, widows bool, change PageChange) SheetFlow {
	pages := paginate(layout, height, '', widows, change)
	return SheetFlow{layout, pages, height, widows}
}

fn (flow SheetFlow) patch(layout ui.TextViewLayout, update ParagraphUpdate, stable bool) SheetFlow {
	if stable {
		return SheetFlow{ ...flow, layout: layout }
	}
	delta := layout.height - flow.layout.height
	mut top := -1.0
	mut bottom := 0.0
	for line in flow.layout.lines {
		if line.rendered_start >= update.scope_range.end { break }
		if line.rendered_start >= update.scope_range.start {
			if top < 0 { top = line.frame.y }
			bottom = line.frame.y + line.frame.height
		}
	}
	if top < 0 || update.old_scope != none || update.fragment.root.children[0].kind != .paragraph {
		return sheet_flow(layout, flow.height, flow.widows, PageChange{})
	}
	return sheet_flow(layout, flow.height, flow.widows, PageChange{flow.pages, top, bottom + delta, delta})
}

fn (app &Desktop) spread() bool {
	return app.two_pages && app.reading_surface()
}

fn (app &Desktop) screen_sheet(width f64, blank bool) SheetLayout {
	base := sheet_layout(app.paper_options, width)
	columns := if app.spread() { 2 } else { 1 }
	gap := sheet_gap * f64(columns - 1)
	scale := if app.paper_zoom > 0 {
		f64(app.paper_zoom) / 100
	} else {
		math.min(1.0, (width - gap) / (columns * base.width))
	}
	canvas := math.max(width, columns * base.width * scale + gap)
	x := math.max(0, math.floor((canvas - columns * base.width * scale - gap) / 2))
	return SheetLayout{ ...base, settings: app.paper_options, zoom: app.paper_zoom, blank: blank, scale: scale, columns: columns, canvas: canvas, x: x, width: base.width * scale, height: base.height * scale, left: x + base.left * scale, top: base.top * scale, body_width: base.body_width * scale, body_height: base.body_height * scale }
}

fn (s SheetLayout) column(i int) f64 {
	return f64(i % s.columns) * (s.width + sheet_gap)
}

fn (app &Desktop) horizontal_offset() f64 {
	return if app.paged {
		ui.scroll_horizontal_offset(ui.text_view_scroll_id(preview_id))
	} else {
		0.0
	}
}

fn (mut app Desktop) cache_sheet(flow SheetFlow, base ReaderLayout) ui.TextViewLayout {
	app.sheets.sections=page_sections(flow.pages,section_notes(app.source))
	mut display:=flow
	if flow.layout.document.links.any(it.starts_with(page_link) || it.starts_with(directory_link)) {
		targets:=page_targets(flow.layout,flow.pages,app.preview.anchors)
		display=SheetFlow{...flow,layout:fill_page_fields(flow.layout,app.sheets,targets)}
	}
	layout := app.sheets.project(display)
	cached := ReaderLayout{ ...base, width: app.sheets.available, flow: flow, layout: layout }
	if base.blank { app.blank_reader_layout = cached } else { app.reader_layout = cached }
	return layout
}

// On a spread the neighbouring page may have a closer baseline than the
// paragraph under the pointer. Restrict the search to the intended column.
fn (app &Desktop) sheet_pointer_item(lay ui.TextViewLayout, x f64, y f64) ?ui.TextViewItem {
	if app.paged && app.spread() {
		middle := app.sheets.canvas / 2
		right := x >= middle
		column := ui.TextViewLayout{ ...lay, items: lay.items.filter((it.frame.x >= middle) == right) }
		if hit := visual_pointer_item(column, x, y) { return hit }
	}
	return visual_pointer_item(lay, x, y, app.mode == .edit)
}

fn (app &Desktop) reveal_sheet_x(lay ui.TextViewLayout, offset int, width f64) {
	if !app.paged || app.sheets.canvas <= app.sheets.available { return }
	for item in lay.items {
		if item.kind != .text || item.rendered_start < 0 || item.rendered_start > offset || item.rendered_end < offset {
			continue
		}
		x := reader_inset(width) + visual_run_x_at(item, offset, visual_text_style(item, ui.text_view_colors(desktop_theme())))
		current := app.horizontal_offset()
		if x < current + 16 || x > current + width - 16 {
			ui.scroll_to_horizontal_offset(ui.text_view_scroll_id(preview_id), math.max(0, x - width / 2))
		}
		return
	}
}
