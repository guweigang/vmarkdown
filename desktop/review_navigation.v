module main

import math
import ui

fn review_card_at(marks []ReviewDecoration, layout ui.TextViewLayout, x f64, y f64, colors ui.TextViewColors, selected string) ?ReviewDecoration {
	mut hits := []ReviewDecoration{}
	for mark in marks {
		if review_mark_contains(mark, layout, x, y, colors) {
			hits << mark
		}
	}
	hits.sort_with_compare(fn (a &ReviewDecoration, b &ReviewDecoration) int {
		return (a.range.end - a.range.start) - (b.range.end - b.range.start)
	})
	for i, hit in hits {
		if hit.id == selected {
			return hits[(i + 1) % hits.len]
		}
	}
	return hits[0] or { none }
}

fn review_mark_contains(mark ReviewDecoration, layout ui.TextViewLayout, x f64, y f64, colors ui.TextViewColors) bool {
	if mark.deletion && mark.range.start == mark.range.end {
		if frame := review_deletion_frame(mark.range.start, layout, colors) {
			if x >= frame.x - 3 && x <= frame.x + frame.width + 3 && y >= frame.y - 3
				&& y <= frame.y + frame.height + 3 {
				return true
			}
		}
	}
	if mark.simple || mark.kind == .block_mark {
		if rail := review_block_rail(mark.range, layout, 0, colors.link) {
			box := rail.frame
			if y >= box.y && y <= box.y + box.height && x >= box.x - 3 && x <= box.x + box.width + 3 {
				return true
			}
		}
	}
	for item in layout.items {
		if item.kind != .text || item.rendered_start < 0 {
			continue
		}
		line := layout.lines[item.line] or { continue }
		if y < line.frame.y || y > line.frame.y + line.frame.height {
			continue
		}
		mut text_x := x
		if item.container >= 0 {
			container := layout.items[item.container] or { continue }
			clip := container.frame
			if x < clip.x || x > clip.x + clip.width || y < clip.y || y > clip.y + clip.height {
				continue
			}
			kind := if container.role == .code_background { 'code' } else { 'table' }
			text_x += ui.scroll_horizontal_offset('${preview_id}:component:${kind}:${container.block}:scroll')
		}
		lo := math.max(mark.range.start, item.rendered_start)
		hi := math.min(mark.range.end, item.rendered_end)
		style := visual_text_style(item, colors)
		if mark.range.start == mark.range.end && lo == hi {
			if math.abs(text_x - visual_run_x_at(item, lo, style)) <= 4 {
				return true
			}
		} else if lo < hi && text_x >= visual_run_x_at(item, lo, style)
			&& text_x <= visual_run_x_at(item, hi, style) {
			return true
		}
	}
	return false
}

fn (mut app Desktop) reveal_review_card(mark ReviewDecoration, bounds ui.Rect, theme ui.ComponentTheme) {
	for entry in app.review.entries {
		if entry.id != mark.id { continue }
		if !app.review.matches(entry) { app.review.clear_filters() }
		app.review.target = app.review_entry_range(entry)
		break
	}
	app.review.selected_id = mark.id
	app.select_review_section(mark.kind.section())
	body := app.content_frame(bounds)
	panel := app.review_content(bounds.width - body.x - body.width, bounds.height, theme)
	list := panel.children.last()
	for card in list.children {
		if card.id == 'review-card:${mark.id}' {
			ui.scroll_to_rect(review_scroll_id, card.frame.x, card.frame.y, card.frame.width,
				card.frame.height)
			app.capture_sidebar_scroll()
			break
		}
	}
}
