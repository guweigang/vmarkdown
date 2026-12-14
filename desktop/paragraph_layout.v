module main

import ui

// Relayout only the paragraph. Following items keep their text measurements
// and move by the change in height, byte offsets and layout indices.
fn splice_paragraph_layout(layout ui.TextViewLayout, update ParagraphUpdate, range ui.TextViewRange) ?ui.TextViewLayout {
	mut first := -1
	mut last := -1
	for i, item in layout.items {
		if item.kind == .text && item.container == -1 && item.rendered_start == range.start {
			first = i
		}
		if first >= 0 && item.kind == .text && item.container == -1
			&& item.rendered_end == range.end {
			last = i
			break
		}
	}
	if first < 0 || last < first {
		return none
	}
	old_items := layout.items[first..last + 1]
	if old_items.any(it.kind != .text || it.container != -1 || it.rendered_start < range.start
		|| it.rendered_end > range.end) {
		return none
	}
	first_line := old_items[0].line
	last_line := old_items.last().line
	if first_line < 0 || last_line < first_line || last_line >= layout.lines.len {
		return none
	}
	local := ui.text_view_layout(update.fragment, width: layout.width, style: layout.style)
	if local.lines.len == 0 || local.items.len == 0 {
		return none
	}
	y := layout.lines[first_line].frame.y - local.lines[0].frame.y
	old_bottom := layout.lines[last_line].frame
	new_bottom := local.lines.last().frame
	height_delta := y + new_bottom.y + new_bottom.height - old_bottom.y - old_bottom.height
	line_delta := local.lines.len - (last_line - first_line + 1)
	item_delta := local.items.len - old_items.len
	mut items := []ui.TextViewItem{cap: layout.items.len + item_delta}
	items << layout.items[..first]
	for item in local.items {
		items << ui.TextViewItem{
			...item
			frame:          paragraph_rect_at(item.frame, y)
			line:           item.line + first_line
			rendered_start: item.rendered_start + range.start
			rendered_end:   item.rendered_end + range.start
		}
	}
	for item in layout.items[last + 1..] {
		mut alt := item.alt
		for prefix in [empty_list_hit_prefix, empty_table_hit_prefix] {
			if alt.starts_with(prefix) {
				previous := alt.all_after(prefix).int()
				alt = prefix + rebase_paragraph_offset(previous, update.source_end, update.delta).str()
				break
			}
		}
		items << ui.TextViewItem{
			...item
			frame:          paragraph_rect_at(item.frame, height_delta)
			container:      rebase_paragraph_offset(item.container, last + 1, item_delta)
			line:           rebase_paragraph_offset(item.line, last_line + 1, line_delta)
			rendered_start: rebase_paragraph_offset(item.rendered_start, range.end, update.delta)
			rendered_end:   rebase_paragraph_offset(item.rendered_end, range.end, update.delta)
			alt:            alt
		}
	}
	mut lines := []ui.TextViewLine{cap: layout.lines.len + line_delta}
	lines << layout.lines[..first_line]
	for line in local.lines {
		lines << paragraph_layout_line(line, y, range.start, 0, 0, 0)
	}
	for line in layout.lines[last_line + 1..] {
		lines << paragraph_layout_line(line, height_delta, update.delta, range.end, item_delta,
			last + 1)
	}
	return ui.TextViewLayout{
		...layout
		document: update.preview.doc
		items:    items
		lines:    lines
		height:   layout.height + height_delta
	}
}

fn paragraph_rect_at(frame ui.Rect, y f64) ui.Rect {
	return ui.Rect{ ...frame, y: frame.y + y }
}

fn paragraph_layout_line(line ui.TextViewLine, y f64, text_delta int, text_start int, item_delta int, item_start int) ui.TextViewLine {
	return ui.TextViewLine{
		...line
		frame:          paragraph_rect_at(line.frame, y)
		baseline:       line.baseline + y
		container:      rebase_paragraph_offset(line.container, item_start, item_delta)
		rendered_start: rebase_paragraph_offset(line.rendered_start, text_start, text_delta)
		rendered_end:   rebase_paragraph_offset(line.rendered_end, text_start, text_delta)
	}
}
