module main

import math
import ui

struct VisualVerticalTarget {
	block  int
	offset int
	line   int
	x      f64
	kind   ui.TextViewNodeKind
}

fn is_visual_navigation_text(item ui.TextViewItem) bool {
	return item.kind == .text && item.container == -1 && item.line >= 0
		&& item.rendered_start >= 0
		&& (item.rendered_end > item.rendered_start || (item.role == .code_block && item.text == ''))
}

fn visual_navigation_block(blocks []VisualBlock, item ui.TextViewItem) ?int {
	if item.rendered_end == item.rendered_start {
		for i, block in blocks {
			if block.kind == .code_block && item.rendered_start >= block.range.start
				&& item.rendered_end <= block.range.end {
				return i
			}
		}
		return none
	}
	return block_at_rendered(blocks, item.rendered_start, item.rendered_end)
}

fn visual_vertical_origin(lay ui.TextViewLayout, block ?VisualBlock, caret int, prior ?VisualVerticalTarget) ?ui.TextViewItem {
	active := block or {
		for item in lay.items {
			if item.alt == visual_blank_id && item.container == -1 {
				return item
			}
		}
		return none
	}
	mut current := ?ui.TextViewItem(none)
	for item in lay.items {
		if !is_visual_navigation_text(item) || item.rendered_start < active.range.start
			|| item.rendered_end > active.range.end || caret < item.rendered_start
			|| caret > item.rendered_end {
			continue
		}
		if previous := prior {
			if previous.line == item.line {
				return item
			}
		}
		current = item
	}
	return current
}

fn visual_vertical_target(lay ui.TextViewLayout, blocks []VisualBlock, block int, caret int, direction int, goal ?VisualVerticalTarget, colors ui.TextViewColors) ?VisualVerticalTarget {
	prior := if old := goal {
		if old.block == block && (old.offset == caret || block == -1) {
			?VisualVerticalTarget(old)
		} else {
			none
		}
	} else {
		none
	}
	active := if block >= 0 && block < blocks.len { ?VisualBlock(blocks[block]) } else { none }
	current := visual_vertical_origin(lay, active, caret, prior)?
	line := lay.lines[current.line] or { return none }
	x := if old := prior {
		old.x
	} else if current.rendered_start < 0 || caret == current.rendered_start {
		current.text_x
	} else if caret == current.rendered_end {
		current.text_x + current.advance
	} else {
		style := visual_text_style(current, colors)
		prefix := lay.document.text[current.rendered_start..caret]
		current.text_x + ui.measure_text_width('n' + prefix + 'n', style) -
			ui.measure_text_width('nn', style)
	}
	mut best_y := math.inf(1)
	mut best_x := math.inf(1)
	mut target := ?VisualVerticalTarget(none)
	for item in lay.items {
		empty := empty_edit_target(item)
		if empty == none && !is_visual_navigation_text(item) {
			continue
		}
		row := lay.lines[item.line] or { continue }
		dy := f64(direction) * (row.frame.y - line.frame.y)
		if dy <= 0.5 || dy > best_y {
			continue
		}
		left, right := if empty != none && item.alt.starts_with(empty_table_hit_prefix) {
			row.frame.x, row.frame.x + row.frame.width
		} else {
			item.text_x, item.text_x + item.advance
		}
		dx := math.max(0, math.max(left - x, x - right))
		if dy == best_y && dx >= best_x {
			continue
		}
		next := if empty != none {
			-1
		} else {
			visual_navigation_block(blocks, item) or { continue }
		}
		best_y = dy
		best_x = dx
		target = VisualVerticalTarget{
			block:  next
			offset: if hit := empty {
				hit.offset
			} else {
				visual_pointer_offset(lay, item, x, colors)
			}
			kind:   if hit := empty { hit.kind } else { .document }
			line:   item.line
			x:      x
		}
	}
	return target
}

fn visual_horizontal_target(lay ui.TextViewLayout, blocks []VisualBlock, active int, source_edge int, direction int) ?VisualVerticalTarget {
	mut next := ?VisualVerticalTarget(none)
	mut distance := max_int
	first := if active >= 0 {
		active + direction
	} else if direction < 0 {
		blocks.len - 1
	} else {
		0
	}
	for index := first; index >= 0 && index < blocks.len; index += direction {
		block := blocks[index]
		edge := if direction < 0 {
			block.spans.last().source_end
		} else {
			block.spans[0].source_start
		}
		step := (edge - source_edge) * direction
		if step < 0 {
			continue
		}
		offset := if direction < 0 { block.range.end } else { block.range.start }
		item := visual_vertical_origin(lay, block, offset, none) or { continue }
		next = VisualVerticalTarget{ block: index, offset: offset, line: item.line }
		distance = step
		break
	}
	// Empty items are laid out but absent from the rendered text, so order
	// them alongside text blocks using their Markdown positions.
	for item in lay.items {
		hit := empty_edit_target(item) or { continue }
		step := (hit.offset - source_edge) * direction
		if step > 0 && step < distance {
			next = VisualVerticalTarget{ block: -1, offset: hit.offset, line: item.line, kind: hit.kind }
			distance = step
		}
	}
	return next
}

fn (app &Desktop) visual_horizontal_edge(caret int, direction int) ?int {
	if block := app.preview.visual_blocks[app.visual.active] {
		if direction < 0 && caret == block.range.start {
			return block.spans[0].source_start
		}
		if direction > 0 && caret == block.range.end {
			return block.spans.last().source_end
		}
	} else if blank := app.current_blank() {
		if blank.kind == .table_cell || (blank.exit_at >= 0 && markdown_line_prefix(app.source[blank.exit_at..blank.offset]).marker != '') {
			return blank.offset
		}
	}
	return none
}

// The focused text control contains one Markdown block. Let it handle
// movement within that block and transfer focus at a block boundary.
fn move_visual_between_blocks(direction int, vertical bool) bool {
	mut window := unsafe { desktop }
	mut app := window.current()
	id := app.visual_id()
	if app.mode != .edit || ui.focused_text_area_id() != id || visual_has_marked_text()
		|| app.visual.pending_lines > 0 || ui.text_area_selection_length(id) > 0 {
		return false
	}
	text := app.visual_text()
	if ui.text(id) != text {
		return false
	}
	blocks := app.preview.visual_blocks
	active := app.visual.active
	caret := if block := blocks[active] {
		block.range.start + byte_offset(text, desktop_text_selection(id, text).caret)
	} else if app.current_blank() != none {
		-1
	} else {
		return false
	}
	edge := if !vertical {
		app.visual.vertical_goal = none
		app.visual_horizontal_edge(caret, direction) or { return false }
	} else {
		0
	}
	frame := app.content_frame(ui.bounds())
	lay := app.preview_layout(frame.width)
	mut next := ?VisualVerticalTarget(none)
	if vertical {
		next = visual_vertical_target(lay, blocks, active, caret, direction,
			app.visual.vertical_goal, ui.text_view_colors(desktop_theme()))
	} else {
		next = visual_horizontal_target(lay, blocks, active, edge, direction)
	}
	target := next or { return false }
	if target.block == active && active != -1 {
		app.visual.vertical_goal = none
		return false
	}
	if target.block == -1 {
		if !app.focus_empty_edit_item(EmptyEditTarget{ offset: target.offset, kind: target.kind }) {
			return false
		}
	} else {
		block := blocks[target.block]
		app.visual.selection = VisualSelection{}
		app.review.target = none
		app.visual.active = target.block
		app.set_source_caret(if target.offset == block.range.end {
			block.source_position(target.offset)
		} else {
			block.source_position_after_boundary(target.offset)
		})
	}
	if vertical {
		app.visual.vertical_goal = target
	}
	$if linux {
		// refresh schedules a frame. Update the shared control before restoring
		// the selection so the old block's length cannot clamp the new caret.
		ui.set_text(id, app.visual_text())
	}
	row := lay.lines[target.line].frame
	scroll := ui.text_view_scroll_id(preview_id)
	ui.scroll_to_rect(scroll, 0, row.y, 1, row.height)
	app.preview_y = ui.scroll_offset(scroll)
	ui.refresh()
	app.restore_visual_selection()
	return true
}

struct SourceVerticalTarget {
	caret    int
	column   int
	boundary int
}

fn source_vertical_at_blank(text string, caret int, direction int, goal ?SourceVerticalTarget) ?SourceVerticalTarget {
	offset := byte_offset(text, caret)
	start := markdown_line_start(text, offset)
	end := text.index_after('\n', offset) or { text.len }
	// Treat the CR in CRLF as part of the line ending.
	visible_end := if end > start && text[end - 1] == `\r` { end - 1 } else { end }
	mut next_start := 0
	mut next_end := 0
	if direction > 0 {
		if end == text.len {
			return none
		}
		next_start = end + 1
		next_end = text.index_after('\n', next_start) or { text.len }
	} else {
		if start == 0 {
			return none
		}
		next_end = start - 1
		next_start = markdown_line_start(text, next_end)
	}
	if next_end > next_start && text[next_end - 1] == `\r` {
		next_end--
	}
	mut column := text[start..math.min(offset, visible_end)].runes().len
	mut restoring_column := false
	if previous := goal {
		if previous.caret == caret && previous.column > column {
			column = previous.column
			restoring_column = true
		}
	}
	// Once past the blank, keep the original column until it is reachable.
	if visible_end != start && next_end != next_start && !restoring_column {
		return none
	}
	boundary := if direction > 0 { visible_end } else { start }
	return SourceVerticalTarget{
		caret:    text[..next_start].runes().len + math.min(column, text[next_start..next_end].runes().len)
		column:   column
		boundary: text[..boundary].runes().len
	}
}
