module main

import math
import ui

struct NoteCall {
	y      f64
	bottom f64
	rows   []int
}

struct NotePlan {
	first int
	end   f64
	calls []NoteCall
}

// Use the renderer's footnote anchors, not a search for footnote-like text.
fn note_plan(lay ui.TextViewLayout, anchors map[string]ui.TextViewRange) ?NotePlan {
	if !lay.document.source.contains('<section class="footnotes">') { return none }
	mut calls := []NoteCall{}
	mut seen := map[string]bool{}
	mut first := lay.lines.len
	for item in lay.items {
		if item.link < 0 || item.line < 0 { continue }
		key := lay.document.links[item.link] or { continue }
		if !key.starts_with('#fn-') || key in seen { continue }
		r := anchors[key] or { continue }
		mut rows := []int{}
		for i, line in lay.lines {
			if line.rendered_start >= r.start && line.rendered_start < r.end {
				rows << i
				first = math.min(first, i)
			}
		}
		if rows.len == 0 { return none }
		seen[key] = true
		line := lay.lines[item.line].frame
		calls << NoteCall{line.y, line.y + line.height, rows}
	}
	if calls.len == 0 || first == 0 { return none }
	// Complex note contents (e.g. nested tables) need their own block flow.
	// Never detach a subset of a definition.
	mut total := 0
	for call in calls { total += call.rows.len }
	if first + total != lay.lines.len { return none }
	calls.sort(a.y < b.y)
	mut end := 0.0
	for r in lay.lines[..first] { end = math.max(end, r.frame.y + r.frame.height) }
	for it in lay.items {
		if it.line < 0 && it.frame.y < lay.lines[first].frame.y {
			end = math.max(end, it.frame.y + it.frame.height)
		}
	}
	return NotePlan{first, end, calls}
}

fn protected_cut(start f64, limit f64, end f64, bands []PaperBand) f64 {
	mut cut := math.min(limit, end)
	if cut == end { return cut }
	for {
		mut earlier := cut
		for band in bands {
			if band.top >= cut { break }
			if band.top > start && band.bottom > cut {
				earlier = band.top
				break
			}
		}
		if earlier == cut { return cut }
		cut = earlier
	}
	return cut
}

fn bottom_note_pages(lay ui.TextViewLayout, h f64, plan NotePlan, bands []PaperBand, forced []PaperBand) []PaperPage {
	mut pages := []PaperPage{}
	mut start := 0.0
	mut next := 0
	mut call := 0
	mut queue := []int{}
	mut cursor := 0
	headers:=lay.items.filter(it.grid_repeat)
	for {
		reserved:=if head:=grid_continuation(headers,start,h){head.frame.height}else{0.0}
		available:=h-reserved
		stop := forced[next] or { PaperBand{plan.end, plan.end} }
		continued := cursor < queue.len
		extra := if continued { 18.0 } else { 9.0 }
		mut space := 0.0
		mut last := cursor
		// Reserve rows from the previous page before considering new calls.
		for last < queue.len {
			row := lay.lines[queue[last]].frame.height
			if space + row + extra > available * 0.55 && last > cursor && start < plan.end { break }
			if space + row + extra > available { break }
			space += row
			last++
		}
		mut cut := protected_cut(start, start + available - if space > 0 { space + extra } else { 0.0 }, stop.top, bands)
		for call < plan.calls.len && plan.calls[call].y < cut {
			c := plan.calls[call]
			mut proposed := space
			mut take := 0
			if last == queue.len {
				for row in c.rows {
					dy := lay.lines[row].frame.height
					if proposed + dy + extra > available * 0.45 && take > 0 { break }
					if proposed + dy + extra > available { break }
					proposed += dy
					take++
				}
			}
			mut candidate := protected_cut(start, start + available - proposed - extra, stop.top, bands)
			// A later call may move to the next page, but must not evict
			// an earlier call whose footnote has already been committed.
			if candidate < c.bottom && c.y > start && (call == 0 || plan.calls[call - 1].y < c.y) {
				shorter := protected_cut(start, c.y, stop.top, bands)
				if shorter > start && (call == 0 || plan.calls[call - 1].y < shorter) {
					cut = shorter
					break
				}
			}
			for take > 0 && candidate < c.bottom {
				take--
				proposed -= lay.lines[c.rows[take]].frame.height
				candidate = protected_cut(start, start + available - proposed - extra, stop.top, bands)
			}
			queue << c.rows
			last += take
			space = proposed
			if take > 0 { cut = candidate }
			call++
		}
		if start >= plan.end && last == cursor && cursor < queue.len { last++ }
		pages << PaperPage{ start: start, end: cut, notes: queue[cursor..last].clone(), continued: continued }
		cursor = last
		if cut >= stop.top {
			if next < forced.len {
				start = stop.bottom
				next++
			} else if cursor < queue.len {
				start = plan.end
			} else {
				break
			}
		} else {
			start = cut
		}
	}
	return pages
}

// Rebase lines to full-height paper slots. Only explicit breaks leave
// gaps, preserving the existing section and manual-break semantics.
fn pack_notes(lay ui.TextViewLayout, raw []PaperPage, height f64, plan NotePlan, marker string) SheetFlow {
	mut rows := lay.lines.clone()
	mut pages := []PaperPage{}
	mut shifts := []f64{}
	mut delta := []f64{len: rows.len}
	mut extras := []ui.TextViewItem{}
	mut pos := 0.0
	headers:=lay.items.filter(it.grid_repeat)
	for i, p in raw {
		if i > 0 && p.start > raw[i - 1].end { pos += p.start - raw[i - 1].end }
		if head:=grid_continuation(headers,p.start,height) {
			copy_grid_header(lay,head,pos,mut rows,mut extras)
			shifts<<pos-p.start+head.frame.height
		}else{shifts << pos - p.start}
		pages << PaperPage{ start: pos, end: pos + height, notes: p.notes, continued: p.continued }
		pos += height
		mut bottom := pos
		for j := p.notes.len - 1; j >= 0; j-- {
			idx := p.notes[j]
			bottom -= rows[idx].frame.height
			delta[idx] = bottom - rows[idx].frame.y
		}
		if p.notes.len > 0 {
			extras << ui.TextViewItem{ kind: .fill, role: .border, frame: ui.rect(0, bottom - 5, lay.width * 0.32, 1) }
			if p.continued {
				line := rows.len
				rows << ui.TextViewLine{ frame: ui.rect(0, bottom - 18, lay.width, 12), baseline: bottom - 8 }
				extras << ui.TextViewItem{ kind: .text, text: '续注', size: 9, role: .muted, frame: ui.rect(0, bottom - 18, 36, 12), line: line }
			}
		}
	}
	for i, row in lay.lines {
		if i < plan.first { delta[i] = shifts[sheet_index(raw, row.frame.y)] }
		r := row.frame
		rows[i] = ui.TextViewLine{ ...row, frame: ui.rect(r.x, r.y + delta[i], r.width, r.height), baseline: row.baseline + delta[i] }
	}
	mut items := lay.items.clone()
	for i, item in lay.items {
		r := item.frame
		dy := delta[item.line] or { shifts[sheet_index(raw, r.y)] }
		mut h := r.height
		if item.kind in [.container, .fill] && h > 1 && r.y < plan.end {
			h += shifts[sheet_index(raw, r.y + h - 0.01)] - dy
		}
		items[i] = ui.TextViewItem{ ...item, frame: ui.rect(r.x, r.y + dy, r.width, h) }
	}
	items << extras
	result := ui.TextViewLayout{ ...lay, items: items, lines: rows, height: pos }
	if marker != '' { bucket_paper_items(result, marker, mut pages) }
	return SheetFlow{ layout: result, pages: pages, height: height, widows: true }
}

fn figure_bands(lay ui.TextViewLayout, height f64, anchors map[string]ui.TextViewRange, ids []string) []PaperBand {
	mut bands := []PaperBand{}
	for id in ids {
		range := anchors[id] or { continue }
		for i, line in lay.lines {
			if i == 0 || line.rendered_end <= range.start || line.rendered_start > range.start { continue }
			above := lay.lines[i - 1]
			if above.rendered_start >= 0 || above.container >= 0 || !lay.items.any(it.kind == .image
				&& it.container < 0 && it.frame.y == above.frame.y && it.frame.height == above.frame.height) { break }
			mut bottom := line.frame.y + line.frame.height
			for next in lay.lines[i + 1..] {
				if next.rendered_start < 0 || next.rendered_start >= range.end { break }
				bottom = next.frame.y + next.frame.height
			}
			if bottom - above.frame.y <= height { bands << PaperBand{above.frame.y, bottom} }
			break
		}
	}
	return bands
}

fn publication_flow(lay ui.TextViewLayout, height f64, marker string, widows bool, anchors map[string]ui.TextViewRange, figure_ids ...string) SheetFlow {
	figures := figure_bands(lay, height, anchors, figure_ids)
	mut notes:=note_plan(lay,anchors)
	if notes==none && lay.items.any(it.grid_repeat) {notes=NotePlan{first:lay.lines.len,end:lay.height}}
	if plan := notes {
		if height <= 0 || lay.lines[plan.first..].any(it.frame.height + 18 >= height) {
			return SheetFlow{lay, paginate_with_notes(lay, height, marker, widows, PageChange{}, none, ...figures), height, widows}
		}
		raw := paginate_with_notes(lay, height, marker, widows, PageChange{}, plan, ...figures)
		packed := pack_notes(lay, raw, height, plan, marker)
		return SheetFlow{ ...packed, widows: widows }
	}
	return SheetFlow{lay, paginate_with_notes(lay, height, marker, widows, PageChange{}, none, ...figures), height, widows}
}
