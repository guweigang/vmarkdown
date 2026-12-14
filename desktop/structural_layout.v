module main

import math
import ui

struct ScopedLayoutFragment {
	doc   ui.TextViewDocument
	empty EmptyEditLayout
	code  CodeLayoutProjection
}

fn (fragment ScopedLayoutFragment) layout(width f64, style ui.TextViewStyle) ui.TextViewLayout {
	doc := ui.TextViewDocument{ ...fragment.doc, root: fragment.empty.root }
	return fragment.empty.restore(fragment.code.restore(ui.text_view_layout(doc,
		width: width
		style: style
	), fragment.doc))
}

struct ScopedLayoutPatch {
	base_html    string
	old          ScopedLayoutFragment
	next         ScopedLayoutFragment
	range        ui.TextViewRange
	source_start int
	source_end   int
	source_delta int
	text_delta   int
	first_code   int
	code_delta   int
	first_table  int
	table_delta  int
}

fn (patch ScopedLayoutPatch) apply(original ui.TextViewLayout, document ui.TextViewDocument) ?ui.TextViewLayout {
	if original.document.source != patch.base_html {
		return none
	}
	old := patch.old.layout(original.width, original.style)
	next := patch.next.layout(original.width, original.style)
	// The cached run can also start with a marker-only list item. Align on
	// the first text anchor, then verify the entire run in order.
	mut first_item := 0
	mut first_line := 0
	mut y := 0.0
	if text := old.items.filter(it.kind == .text && it.rendered_start >= 0 && it.line >= 0)[0] {
		local_index := layout_anchor(old.items, text.rendered_start)?
		anchor := layout_anchor(original.items, patch.range.start + text.rendered_start)?
		first_item = anchor - local_index
		first_line = original.items[anchor].line - old.items[local_index].line
		y = original.items[anchor].frame.y - old.items[local_index].frame.y
	} else {
		local_index := code_header_anchor(old.items, 0)?
		anchor := code_header_anchor(original.items, patch.first_code)?
		first_item = anchor - local_index
		y = original.items[anchor].frame.y - old.items[local_index].frame.y
		top := old.items[0].frame.y + y
		for line in original.lines {
			if line.frame.y >= top {
				break
			}
			first_line++
		}
	}
	end_item := first_item + old.items.len
	end_line := first_line + old.lines.len
	if first_item < 0 || first_line < 0 || end_item > original.items.len
		|| end_line > original.lines.len {
		return none
	}
	for i, item in old.items {
		global := original.items[first_item + i]
		if item.kind != global.kind || item.role != global.role || item.text != global.text
			|| rebase_paragraph_offset(item.container, 0, first_item) != global.container
			|| rebase_paragraph_offset(item.rendered_start, 0, patch.range.start) != global.rendered_start
			|| rebase_edit_target(item.alt, 0, patch.source_start) != global.alt
			|| math.abs(item.frame.y + y - global.frame.y) > 0.000001
			|| item.frame.x != global.frame.x || item.frame.height != global.frame.height {
			return none
		}
	}
	height_delta := next.height - old.height
	line_delta := next.lines.len - old.lines.len
	item_delta := next.items.len - old.items.len
	mut items := original.items[..first_item].clone()
	for item in next.items {
		items << ui.TextViewItem{
			...item
			frame:          paragraph_rect_at(item.frame, y)
			line:           rebase_paragraph_offset(item.line, 0, first_line)
			container:      rebase_paragraph_offset(item.container, 0, first_item)
			rendered_start: rebase_paragraph_offset(item.rendered_start, 0, patch.range.start)
			rendered_end:   rebase_paragraph_offset(item.rendered_end, 0, patch.range.start)
			alt:            rebase_edit_target(item.alt, 0, patch.source_start)
			block:          shifted_layout_block_index(item, 0, patch.first_code, 0, patch.first_table)
		}
	}
	for item in original.items[end_item..] {
		items << ui.TextViewItem{
			...item
			frame:          paragraph_rect_at(item.frame, height_delta)
			line:           rebase_paragraph_offset(item.line, end_line, line_delta)
			container:      rebase_paragraph_offset(item.container, end_item, item_delta)
			rendered_start: rebase_paragraph_offset(item.rendered_start, patch.range.end, patch.text_delta)
			rendered_end:   rebase_paragraph_offset(item.rendered_end, patch.range.end, patch.text_delta)
			alt:            rebase_edit_target(item.alt, patch.source_end, patch.source_delta)
			block:          shifted_layout_block_index(item, patch.first_code, patch.code_delta, patch.first_table, patch.table_delta)
		}
	}
	mut lines := original.lines[..first_line].clone()
	for line in next.lines {
		lines << paragraph_layout_line(line, y, patch.range.start, 0, first_item, 0)
	}
	for line in original.lines[end_line..] {
		lines << paragraph_layout_line(line, height_delta, patch.text_delta, patch.range.end,
			item_delta, end_item)
	}
	return ui.TextViewLayout{
		...original
		document: document
		items:    items
		lines:    lines
		height:   original.height + height_delta
	}
}

fn layout_anchor(items []ui.TextViewItem, start int) ?int {
	for i, item in items {
		if item.kind == .text && item.rendered_start == start && item.line >= 0 {
			return i
		}
	}
	return none
}

fn shifted_layout_block_index(item ui.TextViewItem, first_code int, code_delta int, first_table int, table_delta int) int {
	if item.kind in [.code_header, .plugin] || (item.kind == .container && item.role == .code_background) {
		return rebase_paragraph_offset(item.block, first_code, code_delta)
	}
	if item.kind == .container {
		return rebase_paragraph_offset(item.block, first_table, table_delta)
	}
	return item.block
}

fn code_header_anchor(items []ui.TextViewItem, block int) ?int {
	for i, item in items {
		if item.kind == .code_header && item.block == block {
			return i
		}
	}
	return none
}
