module main

import math
import ui

const visual_blank_id = 'vmd-blank-insertion'

struct VisualBlank {
	offset    int
	exit_at   int = -1
	marker    string
	padding   string
	kind      ui.TextViewNodeKind
	fence_end int = -1
	removed   ui.TextViewRange
	preview   DesktopPreview
}

fn (app &Desktop) current_blank() ?VisualBlank {
	blank := app.visual.blank?
	if app.mode == .edit && app.visual.active == -1 && app.source_caret() == blank.offset {
		return blank
	}
	return none
}

// Lay out an empty paragraph, list item, quote or cell with a zero-width
// character. The real document and its source map never include the character.
fn new_visual_blank(source string, doc ui.TextViewDocument, offset int, exit_at int) ?VisualBlank {
	return new_visual_blank_with_padding(source, doc, offset, exit_at, '')
}

fn new_visual_blank_with_padding(source string, doc ui.TextViewDocument, offset int, exit_at int, padding string, accepted ...DesktopPreview) ?VisualBlank {
	marker := if source.contains('\u200b') { '\u2060' } else { '\u200b' }
	if source.contains(marker) {
		return none
	}
	projected := source[..offset] + padding + marker + source[offset..]
	preview := if base := accepted[0] {
		base.structural_preview(source, projected) or { build_preview(projected) or { return none } }
	} else {
		build_preview(projected) or { return none }
	}
	text := preview.doc.text
	marker_offset := text.index(marker)?
	block := preview.visual_blocks.filter(it.range.start == marker_offset
		&& it.range.end == marker_offset + marker.len)[0] or { return none }
	extra := text.len - doc.text.len
	if extra < marker.len {
		return none
	}
	mut start := 0
	for start < marker_offset && start < doc.text.len && text[start] == doc.text[start] {
		start++
	}
	end := start + extra
	if end < marker_offset + marker.len || end > text.len || text[end..] != doc.text[start..] {
		return none
	}
	return VisualBlank{
		offset:    offset
		exit_at:   exit_at
		marker:    marker
		padding:   padding
		kind:      block.kind
		fence_end: if block.fence_end >= 0 {
			block.fence_end - marker.len - padding.len
		} else {
			-1
		}
		removed:   ui.TextViewRange{ start: start, end: end }
		preview:   preview
	}
}

fn (mut app Desktop) open_visual_blank(source string, offset int, exit_at int) bool {
	preview := app.edit_preview(source) or { return false }
	blank := new_visual_blank_with_padding(source, preview.doc, offset, exit_at, '', preview) or { return false }
	app.accept_visual_source(source, preview, offset, blank)
	return true
}

fn (mut app Desktop) backspace_visual_blank() bool {
	blank := app.current_blank() or { return false }
	if ui.text(app.visual_id()) != '' {
		return false
	}
	return app.erase_visual_blank(blank)
}

fn (mut app Desktop) erase_visual_blank(blank VisualBlank) bool {
	if blank.kind == .table_cell {
		return app.backspace_blank_table_cell(blank)
	}
	head := app.source[..blank.offset]
	tail := app.source[blank.offset..]
	mut start := if blank.exit_at >= 0 { blank.exit_at } else { head.trim_right(' \t').len }
	if blank.kind != .paragraph {
		return false
	}
	if start == 0 {
		prefix := markdown_line_prefix(head)
		if blank.exit_at < 0 || prefix.marker == '' {
			return false
		}
		// There is no previous item. Keep an editable paragraph at the
		// start and separate it from any list items that follow.
		line_break := if tail.starts_with('\r\n') { '\r\n' } else { '\n' }
		separator := if tail.len > line_break.len && !tail.starts_with(line_break.repeat(2)) {
			line_break
		} else {
			''
		}
		return app.open_visual_blank(separator + tail, 0, -1)
	}
	if app.source[start - 1] != `\n` {
		return false
	}
	previous := app.source[..start - 1].trim_right('\r')
	if blank.exit_at < 0 && previous.ends_with('\n') {
		// The editor represents a paragraph split with two source line breaks.
		// When more blank lines precede the caret, remove only the most recent.
		before_blank := previous[..previous.len - 1].trim_right('\r')
		if before_blank.ends_with('\n')
			&& app.open_visual_blank(previous + tail, previous.len, -1) {
			return true
		}
		start = before_blank.len
	} else {
		start = previous.len
	}
	source := app.source[..start] + tail
	preview := app.edit_preview(source) or { return false }
	for i := preview.visual_blocks.len - 1; i >= 0; i-- {
		block := preview.visual_blocks[i]
		if block.spans[0].source_start < start {
			app.accept_visual_source(source, preview, math.min(block.spans.last().source_end,
				start))
			return true
		}
	}
	return app.open_visual_blank(source, start, -1)
}

fn (mut app Desktop) type_in_visual_blank(blank VisualBlank, text string, caret int) {
	if text.trim_space() == '' {
		app.visual.pending_lines = if text == '' { 0 } else { text.count('\n') + 1 }
		return
	}
	escaped := if blank.kind == .code_block {
		text
	} else {
		visual_prose_lines(text)
	}
	start := blank.offset + blank.padding.len
	prefix := text[..byte_offset(text, caret)]
	inserted := if escaped == text { prefix.len } else { visual_prose_lines(prefix).len }
	mut position := start + inserted
	mut source := app.source[..blank.offset] + blank.padding + escaped + app.source[blank.offset..]
	if blank.kind != .code_block {
		source, position = escape_visual_ordered_periods(source, start, start + escaped.len,
			position)
	}
	if blank.kind==.table_cell && source.contains(grid_prefix) {
		cell:=app.blank_table_cell(blank) or {app.reject_visual_change('') return}
		if !grid_writable(app.source,blank.offset,cell) {app.reject_visual_change('') return}
		source,position=grid_refresh(source, position, cell, position) or {
			app.reject_visual_change('')
			app.record_grid_refresh_failure(blank.offset, err)
			return
		}
	}
	preview := app.edit_preview(source) or {
		app.reject_visual_change('')
		return
	}
	app.accept_visual_source(source, preview, position)
}

fn (mut app Desktop) accept_visual_source(source string, preview DesktopPreview, caret int, blank ...VisualBlank) {
	if app.read_only { return }
	changed := source != app.source
	app.record_visual_edit(source, caret, if field := blank[0] { ?EditBlankPosition(edit_blank_position(field)) } else { none })
	app.install_visual_source(source, preview, caret)
	if field := blank[0] {
		app.visual.active = -1
		app.visual.blank = field
	}
	$if macos {
		if changed && !app.grid_applying {
			app.queue_grid_edit(caret)
		}
	}
}

fn (mut app Desktop) install_visual_source(source string, preview DesktopPreview, caret int) {
	app.visual.pending_lines = 0
	if app.source != source { app.grid_failure = none app.chart_draft=TableChartDraft{} }
	app.source = source
	app.review.target = none
	app.replace_preview(preview)
	app.set_status(.none, '')
	app.set_source_caret(caret)
	app.visual.active = app.block_for_source() or { -1 }
}

fn (blank VisualBlank) project_layout(layout ui.TextViewLayout, document ui.TextViewDocument) ui.TextViewLayout {
	mut items := layout.items.clone()
	for i, item in items {
		if target := empty_edit_target(item) {
			offset := target.offset
			if offset >= blank.offset + blank.padding.len + blank.marker.len {
				original := offset - blank.padding.len - blank.marker.len
				items[i] = ui.TextViewItem{ ...item, alt: empty_edit_prefix(target.kind) + original.str() }
			}
		}
		if item.kind != .text || item.rendered_start < 0 {
			continue
		}
		placeholder := item.text.trim_space() == blank.marker
		items[i] = ui.TextViewItem{
			...item
			text:           if placeholder { '' } else { item.text }
			alt:            if placeholder { visual_blank_id } else { item.alt }
			rendered_start: if placeholder { -1 } else { blank.logical_offset(item.rendered_start) }
			rendered_end:   if placeholder { -1 } else { blank.logical_offset(item.rendered_end) }
		}
	}
	mut lines := layout.lines.clone()
	for i, line in lines {
		lines[i] = ui.TextViewLine{
			...line
			rendered_start: blank.logical_offset(line.rendered_start)
			rendered_end:   blank.logical_offset(line.rendered_end)
		}
	}
	return ui.TextViewLayout{ ...layout, document: document, items: items, lines: lines }
}

fn (blank VisualBlank) logical_offset(offset int) int {
	if offset < blank.removed.start {
		return offset
	}
	return offset - math.min(offset - blank.removed.start, blank.removed.end - blank.removed.start)
}

fn (mut app Desktop) blank_field(layout ui.TextViewLayout, inset f64, colors ui.TextViewColors) ?ui.Element {
	for item in layout.items {
		if item.alt != visual_blank_id || item.container != -1 {
			continue
		}
		line := layout.lines[item.line] or { continue }
		app.visual.metrics = VisualFieldMetrics{
			caret_rows:  [VisualCaretRow{
				height:   line.frame.height
				baseline: line.baseline - line.frame.y
			}]
			line_height: line.frame.height
			baseline:    line.baseline
		}
		return ui.Element{
			...ui.text_area_without_scroll(app.visual_id(), '', ui.rect(inset + item.text_x - 5,
				line.frame.y, line.frame.width + 5, math.max(26, line.frame.height)),
				ui.BoxStyle{ transparent: true }, visual_text_style(item, colors))
			accessibility_label: tr(.rendered_editor)
		}
	}
	return none
}
