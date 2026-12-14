module main

import ui

// Relayout the affected block. Following items retain their measurements
// and move by the change in height, byte offsets and layout indices.
fn splice_paragraph_layout(layout ui.TextViewLayout, update ParagraphUpdate, range ui.TextViewRange) ?(ui.TextViewLayout, bool) {
	scope := update.scope_range
	mut first := -1
	mut last := -1
	for i, item in layout.items {
		if item.kind == .text && item.container == -1 && item.rendered_start == scope.start {
			first = i
		}
		if first >= 0 && item.kind == .text && item.container == -1
			&& item.rendered_end == scope.end {
			last = i
			break
		}
	}
	if first < 0 || last < first {
		return none
	}
	first_line := layout.items[first].line
	last_line := layout.items[last].line
	if first_line < 0 || last_line < first_line || last_line >= layout.lines.len {
		return none
	}
	local := ui.text_view_layout(update.fragment, width: layout.width, style: layout.style)
	if local.lines.len == 0 || local.items.len == 0 {
		return none
	}
	if old_doc := update.old_scope {
		old_local := ui.text_view_layout(old_doc, width: layout.width, style: layout.style)
		// The scope emits its decorations after its text. Verify the run
		// including bullets, list numbers and quote bars before replacing it.
		last = first + old_local.items.len - 1
		if last >= layout.items.len || old_local.lines.len != last_line - first_line + 1 {
			return none
		}
		for i, item in old_local.items {
			global := layout.items[first + i]
			if item.kind != global.kind || item.role != global.role || item.text != global.text
				|| rebase_paragraph_offset(item.rendered_start, 0, scope.start) != global.rendered_start {
				return none
			}
		}
	} else {
		if layout.items[first..last + 1].any(it.kind != .text || it.container != -1
			|| it.rendered_start < scope.start || it.rendered_end > scope.end) {
			return none
		}
		level := update.fragment.root.children[0].level
		if level in [1, 2] {
			rule := layout.items[last + 1] or { return none }
			if rule.kind != .fill || rule.role != .border || rule.container != -1 {
				return none
			}
			last++
		}
	}
	y := layout.lines[first_line].frame.y - local.lines[0].frame.y
	old_bottom := layout.lines[last_line].frame
	new_bottom := local.lines.last().frame
	height_delta := y + new_bottom.y + new_bottom.height - old_bottom.y - old_bottom.height
	line_delta := local.lines.len - (last_line - first_line + 1)
	item_delta := local.items.len - (last - first + 1)
	mut items := []ui.TextViewItem{cap: layout.items.len + item_delta}
	items << layout.items[..first]
	for item in local.items {
		items << ui.TextViewItem{
			...item
			frame:          paragraph_rect_at(item.frame, y)
			line:           rebase_paragraph_offset(item.line, 0, first_line)
			rendered_start: rebase_paragraph_offset(item.rendered_start, 0, scope.start)
			rendered_end:   rebase_paragraph_offset(item.rendered_end, 0, scope.start)
		}
	}
	for item in layout.items[last + 1..] {
		items << rebase_preview_item(item, update, range.end, height_delta, item_delta,
			last + 1, line_delta, last_line + 1)
	}
	mut lines := []ui.TextViewLine{cap: layout.lines.len + line_delta}
	lines << layout.lines[..first_line]
	for line in local.lines {
		lines << paragraph_layout_line(line, y, scope.start, 0, 0, 0)
	}
	for line in layout.lines[last_line + 1..] {
		lines << paragraph_layout_line(line, height_delta, update.delta, range.end, item_delta,
			last + 1)
	}
	// The native field covers the edited row. Only skip repainting the
	// surrounding document if every row before it stays unchanged.
	stable_line := update.old_scope == none && update.fragment.root.children[0].kind == .paragraph
		&& range == scope && item_delta == 0 && line_delta == 0 && height_delta == 0
		&& native_text_rows_stable(layout.items[first..last + 1], layout.lines[first_line..last_line + 1],
			layout.document.text[scope.start..scope.end], local, y)
	return ui.TextViewLayout{
		...layout
		document: update.preview.doc
		items:    items
		lines:    lines
		height:   layout.height + height_delta
	}, stable_line
}

fn native_text_rows_stable(items []ui.TextViewItem, lines []ui.TextViewLine, text string, local ui.TextViewLayout, y f64) bool {
	last_start := local.lines.last().rendered_start
	if last_start < 0 || last_start > text.len || last_start > local.document.text.len
		|| lines.last().rendered_start - lines[0].rendered_start != last_start
		|| text[..last_start] != local.document.text[..last_start] {
		return false
	}
	for i, item in local.items {
		previous := items[i]
		if item.kind != .text || item.role != .foreground || item.container != -1
			|| item.frame.y + y != previous.frame.y || item.frame.height != previous.frame.height
			|| item.frame.x != previous.frame.x {
			return false
		}
	}
	for i, line in local.lines {
		previous := lines[i]
		if paragraph_rect_at(line.frame, y) != previous.frame || line.baseline + y != previous.baseline {
			return false
		}
	}
	return true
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

fn rebase_preview_item(item ui.TextViewItem, update ParagraphUpdate, rendered_end int, y f64, item_delta int, item_start int, line_delta int, line_start int) ui.TextViewItem {
	return ui.TextViewItem{
		...item
		frame:          paragraph_rect_at(item.frame, y)
		container:      rebase_paragraph_offset(item.container, item_start, item_delta)
		line:           rebase_paragraph_offset(item.line, line_start, line_delta)
		rendered_start: rebase_paragraph_offset(item.rendered_start, rendered_end, update.delta)
		rendered_end:   rebase_paragraph_offset(item.rendered_end, rendered_end, update.delta)
		alt:            rebase_edit_target(item.alt, update.source_end, update.delta)
	}
}

fn rebase_edit_target(alt string, end int, delta int) string {
	if delta != 0 {
		for prefix in [empty_list_hit_prefix, empty_table_hit_prefix] {
			if alt.starts_with(prefix) {
				offset := alt.all_after(prefix).int()
				return prefix + rebase_paragraph_offset(offset, end, delta).str()
			}
		}
	}
	return alt
}
