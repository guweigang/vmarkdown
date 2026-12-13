module main

import math
import ui

struct ReviewDecoration {
	id    string
	kind  ReviewKind
	range ui.TextViewRange
}

fn review_accent(kind ReviewKind, dark bool) u32 {
	return match kind {
		.comment {
			if dark { u32(0xffd06a) } else { u32(0x825200) }
		}
		.replacement {
			if dark { u32(0xcab0ff) } else { u32(0x6434a4) }
		}
		.underline, .block_mark {
			if dark { u32(0x8abaff) } else { u32(0x235d9f) }
		}
	}
}

fn review_tint(kind ReviewKind, dark bool) u32 {
	return match kind {
		.comment {
			if dark { u32(0x5d451c) } else { u32(0xffe6aa) }
		}
		.replacement {
			if dark { u32(0x483763) } else { u32(0xe9ddfa) }
		}
		.underline, .block_mark {
			if dark { u32(0x283c55) } else { u32(0xe4eefb) }
		}
	}
}

fn (app &Desktop) review_decorations() []ReviewDecoration {
	mut result := []ReviewDecoration{}
	for entry in app.review.entries {
		if entry.state != .pending {
			continue
		}
		source := app.review_entry_range(entry) or { continue }
		range := app.preview.review_rendered_range(source) or { continue }
		result << ReviewDecoration{ id: entry.id, kind: entry.kind, range: range }
	}
	return result
}

fn review_highlights(marks []ReviewDecoration, dark bool) []ui.TextViewHighlight {
	mut result := []ui.TextViewHighlight{}
	// Keep a comment's tint visible when it overlaps a replacement.
	for kind in [ReviewKind.replacement, .comment] {
		for mark in marks {
			if mark.kind == kind && mark.range.start < mark.range.end {
				result << ui.TextViewHighlight{ start: mark.range.start, end: mark.range.end, color: review_tint(kind, dark) }
			}
		}
	}
	return result
}

fn draw_review_marks(marks []ReviewDecoration, lay ui.TextViewLayout, inset f64, colors ui.TextViewColors, dark bool) []ui.Element {
	mut decorations := []ui.Element{}
	for mark in marks {
		if mark.kind == .comment {
			continue
		}
		if mark.kind == .block_mark {
			if rail := review_block_rail(mark.range, lay, inset, colors.link) {
				decorations << rail
			}
			continue
		}
		for item in lay.items {
			if item.kind != .text || item.container != -1 || item.rendered_start < 0 {
				continue
			}
			if mark.range.start == mark.range.end && mark.range.start >= item.rendered_start
				&& mark.range.start <= item.rendered_end {
				x := review_mark_x(item, mark.range.start, visual_text_style(item, colors))
				decorations << ui.view('', ui.rect(inset + x, item.frame.y + 3, 2,
					math.max(2, item.frame.height - 6)), ui.BoxStyle{ bg: review_accent(mark.kind, dark), radius: 1 }, [])
				break
			}
			lo := math.max(mark.range.start, item.rendered_start)
			hi := math.min(mark.range.end, item.rendered_end)
			if lo >= hi {
				continue
			}
			style := visual_text_style(item, colors)
			start := review_mark_x(item, lo, style)
			end := review_mark_x(item, hi, style)
			line := lay.lines[item.line] or { continue }
			if mark.kind == .replacement {
				// A double underline distinguishes proposed edits even where a comment overlaps.
				for offset in [2.5, 5.0] {
					decorations << ui.view('', ui.rect(inset + start, line.baseline + offset,
						math.max(1, end - start), 1), ui.BoxStyle{ bg: review_accent(.replacement, dark) }, [])
				}
			} else {
				decorations << ui.view('', ui.rect(inset + start, line.baseline + 2,
					math.max(1, end - start), 1.5), ui.BoxStyle{ bg: colors.link, radius: 1 }, [])
			}
		}
	}
	return decorations
}

fn review_mark_x(item ui.TextViewItem, offset int, style ui.TextStyle) f64 {
	if offset == item.rendered_start {
		return item.text_x
	}
	if offset == item.rendered_end {
		return item.text_x + item.advance
	}
	// Width measurements include the native label's horizontal inset.
	inset := math.max(0.0, 2 * ui.measure_text_width('n', style) - ui.measure_text_width('nn', style))
	prefix := item.text[..offset - item.rendered_start].replace('\t', '    ')
	return item.text_x + math.max(0.0, ui.measure_text_width(prefix, style) - inset)
}

fn review_block_rail(range ui.TextViewRange, lay ui.TextViewLayout, inset f64, color u32) ?ui.Element {
	mut left := math.inf(1)
	mut top := math.inf(1)
	mut bottom := -1.0
	for line in lay.lines {
		if line.container != -1 || line.rendered_start < 0 || line.rendered_end <= range.start
			|| line.rendered_start >= range.end {
			continue
		}
		left = math.min(left, line.frame.x)
		top = math.min(top, line.frame.y)
		bottom = math.max(bottom, line.frame.y + line.frame.height)
	}
	if bottom <= top {
		return none
	}
	return ui.view('', ui.rect(math.max(0, inset + left - 12), top + 2, 3,
		math.max(2, bottom - top - 4)), ui.BoxStyle{ bg: color, radius: 1.5 }, [])
}
