module main

import math
import ui

fn underlined_text_runs(text string, start int, end int, style ui.TextStyle, underlines []ui.TextViewRange) []ui.TextRun {
	if style.underline {
		return [ui.TextRun{ text: text[start..end], style: style }]
	}
	mut cuts := [start, end]
	for range in underlines {
		if range.start < end && range.end > start {
			cuts << math.max(start, range.start)
			cuts << math.min(end, range.end)
		}
	}
	cuts.sort()
	mut runs := []ui.TextRun{}
	for i in 0 .. cuts.len - 1 {
		a := cuts[i]
		b := cuts[i + 1]
		if a < b {
			underlined := underlines.any(it.start <= a && it.end >= b)
			runs << ui.TextRun{ text: text[a..b], style: ui.TextStyle{ ...style, underline: underlined } }
		}
	}
	return runs
}

// TextView has no HTML underline node. Add its normal fill items beneath the
// glyphs, retaining the container so underlines scroll with table cells.
fn underline_preview_layout(layout ui.TextViewLayout, underlines []ui.TextViewRange, active ?ui.TextViewRange, colors ui.TextViewColors) ui.TextViewLayout {
	if underlines.len == 0 {
		return layout
	}
	mut items := layout.items.clone()
	for item in layout.items {
		if item.kind != .text || item.underline || item.rendered_start < 0 || item.rendered_end <= item.rendered_start {
			continue
		}
		if area := active {
			if item.container == -1 && area.start <= item.rendered_start && item.rendered_end <= area.end {
				continue
			}
		}
		line := layout.lines[item.line] or { continue }
		for range in underlines {
			start := math.max(range.start, item.rendered_start)
			end := math.min(range.end, item.rendered_end)
			if start >= end {
				continue
			}
			style := visual_text_style(item, colors)
			left := visual_run_x_at(item, start, style)
			right := visual_run_x_at(item, end, style)
			items << ui.TextViewItem{
				kind:      .fill
				frame:     ui.rect(left, line.baseline + 2, math.max(1, right - left), 1)
				role:      item.role
				container: item.container
				line:      item.line
			}
		}
	}
	return ui.TextViewLayout{ ...layout, items: items }
}
