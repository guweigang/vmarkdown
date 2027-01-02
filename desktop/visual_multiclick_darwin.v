module main

import math
import ui

fn C.vmd_visual_word(&char, int, int, &int, &int) bool

// Soft Markdown breaks may render as spaces. Resolve both source breaks
// and explicit rendered breaks, never the line fragments created by wrapping.
fn visual_logical_line(source string, text string, block VisualBlock, at int) ?ui.TextViewRange {
	if block.spans.len == 0 || at < block.range.start || at >= block.range.end { return none }
	pos := block.source_position_after_boundary(at)
	if pos < 0 || pos > source.len { return none }
	first := markdown_line_start(source, pos)
	mut last := source.index_after('\n', pos) or { source.len }
	if last > first && source[last - 1] == `\r` { last-- }
	mut start := math.max(block.range.start, block.rendered_position(first))
	// A soft break can occupy a rendered space with no source span.
	// End at the last mapped byte on this line, before that synthetic gap.
	mut end := start
	for span in block.spans {
		if span.source_start >= last { break }
		if span.source_end <= first { continue }
		if span.source_end <= last {
			end = span.rendered_end
		} else if span.verbatim {
			end = span.rendered_start + last - span.source_start
		}
	}
	end = math.min(end, block.range.end)
	if start > at || end <= at || end > text.len { return none }
	if prev := text[start..at].last_index('\n') { start += prev + 1 }
	if next := text[at..end].index('\n') { end = at + next }
	if end > start && text[end - 1] == `\r` { end-- }
	if end <= start { return none }
	return ui.TextViewRange{ start: start, end: end }
}

fn visual_click_range(source string, lay ui.TextViewLayout, item ui.TextViewItem, block VisualBlock, x f64, whole_line bool) ?ui.TextViewRange {
	text := lay.document.text
	lo := block.range.start
	hi := block.range.end
	if lo < 0 || hi <= lo || hi > text.len { return none }
	// Use the glyph under the pointer, not the nearest insertion boundary.
	style := visual_text_style(item, ui.text_view_colors(desktop_theme()))
	mut at := -1
	mut closest := math.inf(1)
	for glyph in visual_run_glyphs(item, style) {
		distance := math.abs(x - (glyph.left + glyph.right) / 2)
		if x >= math.min(glyph.left, glyph.right) && x < math.max(glyph.left, glyph.right) {
			at = glyph.start
			break
		}
		if distance < closest {
			closest = distance
			at = glyph.start
		}
	}
	if at < 0 { at = visual_pointer_offset(lay, item, x, ui.text_view_colors(desktop_theme())) }
	if at < lo || at >= hi { return none }
	if whole_line {
		return visual_logical_line(source, text, block, at)
	}
	mut start, mut end := 0, 0
	if !C.vmd_visual_word(text[lo..hi].str, hi - lo, at - lo, &start, &end) || start < 0 || end <= start || end > hi - lo {
		return none
	}
	return ui.TextViewRange{ start: lo + start, end: lo + end }
}

fn (mut app Desktop) click_unit(wx f64, wy f64, whole_line bool, dragging bool) ?ui.TextViewRange {
	if app.mode != .edit || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return none
	}
	frame := app.content_frame(ui.bounds())
	if !dragging && !table_menu_contains(frame, TableMenuPointer{wx, wy}) { return none }
	lay := app.reader_display_layout(frame)
	x := wx - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	y := math.clamp(wy - frame.y, 0.0, frame.height - 1) + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	item := table_focus_pointer_item(lay, app.preview.visual_blocks, x, y) or { app.sheet_pointer_item(lay, x, y) or { return none } }
	line := lay.lines[item.line] or { return none }
	if !dragging && (y < line.frame.y || y >= line.frame.y + line.frame.height) { return none }
	index := visual_navigation_block(app.preview.visual_blocks, item) or { return none }
	return visual_click_range(app.source, lay, item, app.preview.visual_blocks[index], x, whole_line)
}

fn (mut window DesktopWindow) select_visual_click(wx f64, wy f64, whole_line bool) bool {
	mut app := window.current()
	range := app.click_unit(wx, wy, whole_line, false) or { return false }
	window.stop_drag_scroll()
	app.table_range_drag = none
	app.table_axis_selection = none
	app.search_highlight = none
	app.slash_menu = none
	app.snippet = none
	app.review.target = none
	app.visual.selection = VisualSelection{ anchor: range.start, end: range.end, pressed: true, initial: range, x: wx, y: wy, unit: if whole_line {
		.logical_line
	} else {
		.word
	} }
	app.refresh_visual_at_scroll()
	return true
}

fn (mut app Desktop) extend_visual_unit(x f64, y f64) {
	s := app.visual.selection
	if !s.dragged && math.abs(s.x - x) + math.abs(s.y - y) < 3 { return }
	hit := app.click_unit(x, y, s.unit == .logical_line, true) or { return }
	app.visual.selection.dragged = true
	app.visual.selection.anchor = if hit.start < s.initial.start {
		s.initial.end
	} else {
		s.initial.start
	}
	app.visual.selection.end = if hit.start < s.initial.start { hit.start } else { hit.end }
}

fn (mut window DesktopWindow) continue_visual_click(event ui.PointerEvent) {
	mut app := window.current()
	app.extend_visual_unit(event.x, event.y)
	if event.phase == 'drag' {
		window.track_drag_scroll(app.id, app.content_frame(ui.bounds()), event.x, event.y)
		app.refresh_visual_at_scroll()
		return
	}
	window.stop_drag_scroll()
	app.visual.selection.pressed = false
	app.visual.selection.unit = .character
	app.visual.selection.dragged = true
	app.finish_visual_drag()
}
