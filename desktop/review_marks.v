module main

import math
import ui

struct ReviewDecoration {
	id       string
	kind     ReviewKind
	range    ui.TextViewRange
	deletion bool
}

fn review_deletion_accent(dark bool) u32 {
	return if dark { u32(0xff9299) } else { u32(0xa72e3a) }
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
		deletion := entry.kind == .replacement && entry.replacement == '' && entry.anchor.exact != ''
		range := if deletion {
			app.preview.review_deleted_range(source) or { continue }
		} else {
			app.preview.review_rendered_range(source) or { continue }
		}
		result << ReviewDecoration{
			id:       entry.id
			kind:     entry.kind
			range:    range
			deletion: deletion
		}
	}
	return result
}

fn (preview &DesktopPreview) review_deleted_range(source ui.TextViewRange) ?ui.TextViewRange {
	if source.start == source.end {
		return preview.review_rendered_range(source)
	}
	mut start := -1
	mut end := 0
	for block in preview.visual_blocks {
		left := block.rendered_position(math.max(source.start, block.spans[0].source_start))
		right := block.rendered_position(math.min(source.end, block.spans.last().source_end))
		if left < right {
			if start < 0 {
				start = left
			}
			end = right
		}
	}
	if start >= 0 {
		return ui.TextViewRange{ start: start, end: end }
	}
	return preview.review_rendered_range(ui.TextViewRange{ start: source.start, end: source.start })
}

fn review_deleted_text_runs(runs []ui.TextRun, start int, marks []ReviewDecoration, dark bool) []ui.TextRun {
	deletions := marks.filter(it.deletion && it.range.start < it.range.end)
	if deletions.len == 0 {
		return runs
	}
	mut result := []ui.TextRun{}
	mut at := start
	for run in runs {
		end := at + run.text.len
		mut cuts := [at, end]
		for mark in deletions {
			if mark.range.start < end && mark.range.end > at {
				cuts << math.max(at, mark.range.start)
				cuts << math.min(end, mark.range.end)
			}
		}
		cuts.sort()
		for i in 0 .. cuts.len - 1 {
			left, right := cuts[i], cuts[i + 1]
			if left < right {
				deleted := deletions.any(it.range.start <= left && it.range.end >= right)
				result << ui.TextRun{
					text:  run.text[left - at..right - at]
					style: if deleted {
						ui.TextStyle{ ...run.style, color: review_deletion_accent(dark), strikethrough: true }
					} else {
						run.style
					}
				}
			}
		}
		at = end
	}
	return result
}

fn review_highlights(marks []ReviewDecoration, dark bool) []ui.TextViewHighlight {
	mut result := []ui.TextViewHighlight{}
	// Keep a comment's tint visible when it overlaps a replacement.
	for kind in [ReviewKind.replacement, .comment] {
		for mark in marks {
			if mark.kind == kind && mark.range.start < mark.range.end {
				color := if mark.deletion {
					if dark { u32(0x543039) } else { u32(0xfbe2e4) }
				} else {
					review_tint(kind, dark)
				}
				result << ui.TextViewHighlight{ start: mark.range.start, end: mark.range.end, color: color }
			}
		}
	}
	return result
}

fn draw_review_marks(marks []ReviewDecoration, lay ui.TextViewLayout, inset f64, colors ui.TextViewColors, dark bool, native_range ...ui.TextViewRange) []ui.Element {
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
		if mark.deletion && mark.range.start == mark.range.end {
			if frame := review_deletion_frame(mark.range.start, lay, colors) {
				decorations << ui.view('review-deletion:${mark.id}', ui.rect(inset + frame.x,
					frame.y, frame.width, frame.height), ui.BoxStyle{ bg: review_deletion_accent(dark), radius: 1 }, [])
			}
			continue
		}
		for item in lay.items {
			if item.kind != .text || (!mark.deletion && item.container != -1) || item.rendered_start < 0 {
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
			mut start := review_mark_x(item, lo, style)
			mut end := review_mark_x(item, hi, style)
			line := lay.lines[item.line] or { continue }
			if mark.deletion {
				if item.container == -1 && native_range.any(it.start <= lo && it.end >= hi) {
					continue
				}
				if item.container >= 0 {
					container := lay.items[item.container] or { continue }
					kind := if container.role == .code_background { 'code' } else { 'table' }
					scroll := ui.scroll_horizontal_offset('${preview_id}:component:${kind}:${container.block}:scroll')
					start = math.max(container.frame.x, start - scroll)
					end = math.min(container.frame.x + container.frame.width, end - scroll)
					if start >= end {
						continue
					}
				}
				decorations << ui.view('', ui.rect(inset + start, line.baseline - item.size * 0.28,
					math.max(1, end - start), 1.5), ui.BoxStyle{ bg: review_deletion_accent(dark) }, [])
			} else if mark.kind == .replacement {
				// A double underline distinguishes proposed edits even where a comment overlaps.
				for offset in [2.5, 5.0] {
					decorations << ui.view('', ui.rect(inset + start, line.baseline + offset,
						math.max(1, end - start), 1), ui.BoxStyle{ bg: review_accent(.replacement, dark) }, [])
				}
			} else {
				$if windows {
					// The GDI canvas uses integer bounds. A rounded 1px shape
					// can disappear when its corners consume the entire row.
					decorations << ui.view('', ui.rect(inset + start, math.ceil(line.baseline + 2),
						math.max(2, end - start), 2), ui.BoxStyle{ bg: review_accent(.underline, dark) }, [])
				} $else {
					decorations << ui.view('', ui.rect(inset + start, line.baseline + 2,
						math.max(1, end - start), 1.5), ui.BoxStyle{ bg: colors.link, radius: 1 }, [])
				}
			}
		}
	}
	return decorations
}

fn review_deletion_frame(offset int, lay ui.TextViewLayout, colors ui.TextViewColors) ?ui.Rect {
	// A projected deletion has no glyphs. Draw a minus beside its boundary,
	// clear of the caret, without inserting text into the editor.
	for item in lay.items {
		if item.kind != .text || item.rendered_start < 0
			|| offset < item.rendered_start || offset > item.rendered_end {
			continue
		}
		mut x := review_mark_x(item, offset, visual_text_style(item, colors))
		if item.container >= 0 {
			container := lay.items[item.container] or { continue }
			kind := if container.role == .code_background { 'code' } else { 'table' }
			x -= ui.scroll_horizontal_offset('${preview_id}:component:${kind}:${container.block}:scroll')
			if x < container.frame.x || x > container.frame.x + container.frame.width {
				continue
			}
		}
		return ui.rect(x - 8, item.frame.y + 2, 7, 2.5)
	}
	if lay.document.text == '' {
		for item in lay.items {
			if item.alt == visual_blank_id {
				return ui.rect(item.text_x - 8, item.frame.y + 2, 7, 2.5)
			}
		}
		y := if lay.items.len > 0 { math.max(reader_padding, lay.height) } else { reader_padding }
		return ui.rect(reader_padding - 8, y + 2, 7, 2.5)
	}
	return none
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
