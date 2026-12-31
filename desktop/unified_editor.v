module main

import json2
import math
import ui

const sheet_gap = 24.0

struct SheetOptions {
	paper      int
	preset     int
	horizontal int
	margins    []string
	header     string
	footer     string
	numbers    int    = 2
	initial    string = '1'
	first      int
}

struct SheetLayout {
	settings     string
	zoom         int
	scale        f64 = 1
	columns      int = 1
	canvas       f64
	print_width  f64
	print_height f64
	options      SheetOptions
	blank        bool
	available    f64
	width        f64
	height       f64
	x            f64
	left         f64
	top          f64
	body_width   f64
	body_height  f64
mut:
	miniatures map[int][]int
	mini_flow SheetFlow
	mini_id u64
	count  int
	manual map[int]bool
	sections map[int]SectionNote
}

fn sheet_layout(raw string, available f64) SheetLayout {
	opts := json2.decode[SheetOptions](raw) or { SheetOptions{} }
	index := if opts.paper in 0 .. 5 { opts.paper } else { 0 }
	mut w := [210.0, 297, 148, 215.9, 215.9][index]
	mut h := [297.0, 420, 210, 279.4, 355.6][index]
	if opts.horizontal != 0 { w, h = h, w }
	mut edges := [25.0, 25, 25, 25]
	if opts.margins.len == 4 {
		for i, value in opts.margins { edges[i] = value.replace(',', '.').f64() }
		if edges.any(it < 6 || it > 420 || math.is_nan(it)) || w - edges[1] - edges[3] < 50 || h - edges[0] - edges[2] < 50 {
			edges = [25.0, 25, 25, 25]
		}
	}
	unit := 72.0 / 25.4
	x := 0.0
	return SheetLayout{
		options:      opts
		print_width:  w * unit - edges[3] * unit - edges[1] * unit
		print_height: h * unit - edges[0] * unit - edges[2] * unit
		available:    available
		width:        w * unit
		height:       h * unit
		x:            x
		left:         x + edges[3] * unit
		top:          edges[0] * unit
		body_width:   w * unit - edges[3] * unit - edges[1] * unit
		body_height:  h * unit - edges[0] * unit - edges[2] * unit
	}
}

fn (s SheetLayout) origin(index int) f64 {
	return sheet_gap + f64(index / s.columns) * (math.ceil(s.height) + sheet_gap)
}

// HTML comments are absent from rendered text. Add a layout-only run at
// each comment so the break precedes even images and empty table cells.
const sheet_sentinel = '\ue000'

fn sheet_root(doc ui.TextViewDocument, height f64) ui.TextViewNode {
	root := paper_fit_images(doc.root, height - 4)
	if !doc.source.contains(page_break_marker) { return root }
	mut children := []ui.TextViewNode{}
	mut next := doc.source.index(page_break_marker) or { return root }
	for node in root.children {
		for next >= 0 && next < node.source_start {
			children << ui.TextViewNode{ kind: .text, text: sheet_sentinel, rendered_start: -1 }
			next = doc.source.index_after(page_break_marker, next + page_break_marker.len) or { -1 }
		}
		children << node
	}
	for next >= 0 {
		children << ui.TextViewNode{ kind: .text, text: sheet_sentinel, rendered_start: -1 }
		next = doc.source.index_after(page_break_marker, next + page_break_marker.len) or { -1 }
	}
	return ui.TextViewNode{ ...root, children: children }
}

fn sheet_marker(item ui.TextViewItem) bool {
	return item.kind == .text && item.rendered_start < 0 && item.text == sheet_sentinel
}

fn sheet_index(pages []PaperPage, y f64) int {
	mut lo := 0
	mut hi := pages.len
	for lo + 1 < hi {
		mid := (lo + hi) / 2
		if pages[mid].start <= y { lo = mid } else { hi = mid }
	}
	return lo
}

fn (mut s SheetLayout) project(flow SheetFlow) ui.TextViewLayout {
	lay, pages := flow.layout, flow.pages
	s.count = pages.len
	s.miniatures=map[int][]int{}
	s.mini_flow = flow
	$if macos { s.mini_id = C.vmd_mini_next() }
	s.manual = map[int]bool{}
	z := s.scale
	mut shifts := []f64{cap: pages.len}
	mut lefts := []f64{cap: pages.len}
	for i, p in pages {
		shifts << s.origin(i) + s.top - p.start * z
		lefts << s.left + s.column(i)
		if i + 1 < pages.len && pages[i + 1].start > p.end { s.manual[i] = true }
	}
	mut rows := []ui.TextViewLine{cap: lay.lines.len}
	for line in lay.lines {
		r := line.frame
		i := sheet_index(pages, r.y)
		rows << ui.TextViewLine{ ...line, frame: ui.rect(r.x * z + lefts[i], r.y * z + shifts[i], r.width * z, r.height * z), baseline: line.baseline * z + shifts[i] }
	}
	mut items := []ui.TextViewItem{cap: lay.items.len}
	mut containers := map[int]int{}
	for ordinal, item in lay.items {
		if sheet_marker(item) {
			items << ui.TextViewItem{ kind: .fill, frame: ui.rect(0, 0, 0, 0) }
			continue
		}
		r := item.frame
		y := if item.line >= 0 { lay.lines[item.line].frame.y } else { r.y }
		i := sheet_index(pages, y)
		if item.kind != .container {
			last_page := if item.kind == .fill { sheet_index(pages,r.y+r.height-0.01) } else { i }
			for page in i .. last_page+1 { s.miniatures[page] << ordinal }
		}
		mut h := r.height * z
		mut w := r.width * z
		mut x := r.x * z + lefts[i]
		mut top := r.y * z + shifts[i]
		if item.kind in [.container, .fill] && r.height > 1 {
			last := sheet_index(pages, r.y + r.height - 0.01)
			if s.columns == 2 && item.kind == .container { containers[ordinal] = items.len - i }
			if s.columns == 1 {
				h += shifts[last] - shifts[i]
			} else if last != i {
				// Split tall rails, fills and scroll containers at each sheet
				// edge. A child belongs to the container on its own sheet.
				for j in i .. last + 1 {
					y0 := math.max(pages[j].start, r.y)
					y1 := math.min(pages[j].end, r.y + r.height)
					parent := if item.container >= 0 { containers[item.container] + j } else { -1 }
					items << ui.TextViewItem{ ...item, container: parent, frame: ui.rect(r.x * z + lefts[j], y0 * z + shifts[j], if r.width == 1 {
						1.0
					} else {
						w
					}, math.max(1, (y1 - y0) * z)), content_width: item.content_width * z, radius: item.radius * z }
				}
				continue
			}
		}
		if item.kind == .fill && item.role == .border {
			if r.width == 1 { w = 1 }
			if r.height == 1 { h = 1 }
		}
		if item.role == .table_header {
			x = (r.x - 1) * z + lefts[i] + 1
			top = (r.y - 1) * z + shifts[i] + 1
			w = (r.width + 2) * z - 2
			if item.grid_height == 0 {
				// The header's top border stays one screen point at every zoom.
				h = math.max(0, (r.height + 1) * z - 1)
			}
		}
		parent := if s.columns == 2 && item.container >= 0 {
			containers[item.container] + i
		} else {
			item.container
		}
		items << ui.TextViewItem{ ...item, container: parent, frame: ui.rect(x, top, w, h), text_x: item.text_x * z + lefts[i], size: item.size * z, advance: item.advance * z, radius: item.radius * z, content_width: item.content_width * z }

	}
	if s.columns == 2 && containers.len > 0 {
		for idx, row in rows {
			if row.container >= 0 {
				rows[idx] = ui.TextViewLine{ ...row, container: containers[row.container] + sheet_index(pages, lay.lines[idx].frame.y) }
			}
		}
	}
	return ui.TextViewLayout{ ...lay, width: s.canvas, height: s.origin(pages.len + s.columns - 1), items: items, lines: rows, style: ui.TextViewStyle{ ...lay.style, font_size: lay.style.font_size * z } }
}

fn (s SheetLayout) expand(value string, title string, index int) string {
	return value.replace('{page}', s.page_label(index)).replace('{pages}', s.count.str()).replace('{title}', title)
}

fn (app &Desktop) sheet_layers(frame ui.Rect, inset f64, theme ui.ComponentTheme, margins bool) []ui.Element {
	s := app.sheets
	mut layers := []ui.Element{}
	style := ui.TextStyle{ size: 9 * s.scale, color: theme.muted_foreground }
	for i in 0 .. s.count {
		y := s.origin(i)
		if y + s.height + sheet_gap < app.preview_y - frame.height { continue }
		if y > app.preview_y + 2 * frame.height { break }
		x := inset + s.x + s.column(i)
		if !margins {
			layers << ui.view('', ui.rect(x - 1, y - 1, s.width + 2, s.height + 2), ui.BoxStyle{ bg: theme.border }, [])
			layers << ui.view('', ui.rect(x, y, s.width, s.height), ui.BoxStyle{ bg: theme.background }, [])
			continue
		}
		// Cover backgrounds and vertical grid lines that span the sheet gap.
		foot := y + s.top + s.body_height
		fh := s.height - s.top - s.body_height
		for j, rect in [ui.rect(x, y, s.width, s.top), ui.rect(x, foot, s.width, fh)] {
			layers << ui.draggable_view(selection_hit_id + ':margin:${i}:${j}', rect, ui.BoxStyle{ bg: theme.background }, [])
		}
		if i + s.columns < s.count {
			layers << ui.view('', ui.rect(x, y + s.height, s.width, sheet_gap), ui.BoxStyle{ bg: theme.muted }, [])
		}
		if s.manual[i] {
			layers << ui.label('', if i+1 in s.sections {tr(.sheet_section)}else{tr(.sheet_break)}, ui.rect(x, y + s.height, s.width, sheet_gap), ui.TextStyle{ ...style, align: .center })
		}
		if i == 0 && s.options.first != 0 { continue }
		left := inset + s.left + s.column(i)
		header,footer:=s.page_fields(i)
		num := if footer.contains('{page}') { 0 } else { s.options.numbers }
		fw := if num == 1 {
			(s.body_width - 60 * s.scale) / 2
		} else if num == 2 {
			s.body_width - 55 * s.scale
		} else {
			s.body_width
		}
		layers << ui.label('', s.expand(header, app.title(), i), ui.rect(left, y, s.body_width, s.top), style)
		layers << ui.label('', s.expand(footer, app.title(), i), ui.rect(left, foot, math.max(1, fw), fh), style)
		if num != 0 {
			layers << ui.label('', s.expand('{page}', app.title(), i), ui.rect(left, foot, s.body_width, fh), ui.TextStyle{
				...style
				align: if num == 1 {
					.center
				} else {
					.right
				}
			})
		}
	}
	return layers
}
