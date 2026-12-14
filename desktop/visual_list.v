module main

import math
import strings
import ui

struct VisualListContext {
	item         EditNode
	previous     ?EditNode
	parent       ?EditNode
	parent_index int = -1
}

fn (structure &EditStructure) list_context(index int) ?VisualListContext {
	item := structure.ancestor(index, [.list_item])?
	node := structure.nodes[item]
	parent := structure.ancestor(node.parent, [.list_item])
	return VisualListContext{
		item:         node
		previous:     if node.previous >= 0 { structure.nodes[node.previous] } else { none }
		parent:       if i := parent { structure.nodes[i] } else { none }
		parent_index: parent or { -1 }
	}
}

fn blank_list_context(blank VisualBlank) ?VisualListContext {
	if blank.kind != .paragraph || blank.exit_at < 0 {
		return none
	}
	structure := blank.preview.structure
	index := structure.at(blank.offset + blank.padding.len)?
	scope := structure.container(index)?
	if structure.nodes[scope].kind != .list_item {
		return none
	}
	return structure.list_context(scope)
}

fn shift_visual_list_item(outdent bool) bool {
	mut window := unsafe { desktop }
	mut app := window.current()
	id := app.visual_id()
	if app.mode != .edit || ui.focused_text_area_id() != id || visual_has_marked_text() {
		return false
	}
	text := ui.text(id)
	changed := if blank := app.current_blank() {
		text == '' && if outdent {
			app.outdent_blank_list_item(blank) or { false }
		} else {
			app.indent_blank_list_item(blank)
		}
	} else {
		app.shift_rendered_list_item(text, desktop_text_selection(id, text), outdent)
	}
	if changed {
		window.record_revision_or_restore(mut app)
		ui.refresh()
		app.reveal_visual_caret()
		app.restore_visual_selection()
	}
	return changed
}

fn (mut app Desktop) indent_blank_list_item(blank VisualBlank) bool {
	context := blank_list_context(blank) or { return false }
	line := app.source[blank.exit_at..blank.offset]
	prefix := markdown_line_prefix(line)
	marker := app.indented_list_marker(context, prefix, blank.preview.structure) or { return false }
	return app.replace_blank_list_prefix(blank, marker + ' ' + prefix.task)
}

fn (app &Desktop) indented_list_marker(context VisualListContext, prefix MarkdownLinePrefix, structure EditStructure) ?string {
	previous := context.previous?
	if !previous.span.is_valid() {
		return none
	}
	if prefix.marker == '' {
		return none
	}
	previous_line := app.edit_node_line(previous)
	previous_prefix := markdown_line_prefix(previous_line)
	if previous_prefix.marker == '' {
		return none
	}
	// The child marker must start at the previous item's content column.
	// A task checkbox is part of its text, not part of that indentation.
	padding := visual_markdown_width(previous_line[previous_prefix.marker_start + previous_prefix.marker.len..previous_prefix.content_start])
	width := previous_prefix.marker.len + if padding == 0 || padding > 4 || previous_prefix.content_start == previous_line.len {
		1
	} else {
		padding
	}
	marker := if prefix.marker[0].is_digit() {
		'1' + prefix.marker[prefix.marker.len - 1..]
	} else {
		prefix.marker
	}
	if list := structure.nodes[previous.last_child] {
		if list.kind == .list && list.last_child >= 0 && structure.nodes[list.last_child].span.is_valid() {
			sibling := app.edit_node_line(structure.nodes[list.last_child])
			sibling_prefix := markdown_line_prefix(sibling)
			if sibling_prefix.marker.ends_with(marker[marker.len - 1..]) {
				return sibling[..sibling_prefix.marker_start] + sibling_prefix.next_marker
			}
		}
	}
	return previous_line[..previous_prefix.marker_start] + ' '.repeat(width) + marker
}

fn (mut app Desktop) outdent_blank_list_item(blank VisualBlank) ?bool {
	context := blank_list_context(blank)?
	parent := context.parent?
	if !parent.span.is_valid() {
		return none
	}
	line := app.edit_node_line(parent)
	prefix := markdown_line_prefix(line)
	replacement := line[..prefix.marker_start] + prefix.next_marker + ' ' +
		if prefix.task == '' { '' } else { '[ ] ' }
	return app.replace_blank_list_prefix(blank, replacement)
}

fn (mut app Desktop) replace_blank_list_prefix(blank VisualBlank, replacement string) bool {
	end := blank.exit_at + replacement.len
	source := app.source[..blank.exit_at] + replacement + app.source[blank.offset..]
	return app.open_visual_blank(source, end, blank.exit_at)
}

fn (mut app Desktop) shift_rendered_list_item(text string, selection ui.TextSelection, outdent bool) bool {
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	if block.kind !in [.paragraph, .heading] || block.html_text || text != app.visual_text() {
		return false
	}
	structure := app.preview.structure
	index := structure.at(block.spans[0].source_start) or { return false }
	context := structure.list_context(index) or { return false }
	start := markdown_line_start(app.source, context.item.span.start)
	line := app.edit_node_line(context.item)
	prefix := markdown_line_prefix(line)
	old_marker_end := prefix.marker_start + prefix.marker.len
	if prefix.marker == '' || line[prefix.marker_start..old_marker_end] != prefix.marker {
		return false
	}
	end := app.list_item_source_end(context.item)
	mut parent_line := -1
	mut destination := end
	marker := if outdent {
		parent := context.parent or { return false }
		parent_header := app.edit_node_line(parent)
		parent_prefix := markdown_line_prefix(parent_header)
		if parent_prefix.marker == '' {
			return false
		}
		parent_context := structure.list_context(context.parent_index) or { return false }
		parent_line = visual_list_parent_line(app.source, parent_context.parent)
		// Lift the item after its former parent's remaining children. They
		// retain their original parent even when the lifted item was in the middle.
		destination = app.list_item_source_end(parent)
		parent_header[..parent_prefix.marker_start] + parent_prefix.next_marker
	} else {
		parent_line = visual_list_parent_line(app.source, context.previous)
		app.indented_list_marker(context, prefix, structure) or { return false }
	}
	new_prefix := markdown_line_prefix(marker)
	quote_depth := prefix.quote.count('>')
	if quote_depth != new_prefix.quote.count('>') {
		return false
	}
	column_delta := visual_markdown_width(new_prefix.indent) + new_prefix.marker.len -
		visual_markdown_width(prefix.indent) - prefix.marker.len
	app.sync_visual_selection(block, text, selection)
	anchor := byte_offset(app.source, app.editor_selection.anchor)
	caret := app.source_caret()
	if anchor < start || caret < start || anchor > end || caret > end {
		return false
	}
	moved, new_anchor, new_caret := shift_list_source(app.source[start..end], marker, old_marker_end,
		quote_depth, column_delta, anchor - start, caret - start)
	mut insertion := start
	mut source := app.source[..start] + moved + app.source[end..]
	if destination > end {
		newline := if app.source[end..].starts_with('\r\n') { '\r\n' } else { '\n' }
		remaining := app.source[end + newline.len..destination]
		insertion = start + remaining.len + newline.len
		source = app.source[..start] + remaining + newline + moved + app.source[destination..]
	}
	preview := app.edit_preview(source) or { return false }
	placed_at := preview.structure.at(insertion + new_caret) or { return false }
	placed := preview.structure.list_context(placed_at) or { return false }
	if markdown_line_start(source, placed.item.span.start) != insertion
		|| visual_list_parent_line(source, placed.parent) != parent_line {
		return false
	}
	app.accept_visual_source(source, preview, insertion + new_caret)
	app.set_source_selection(insertion + new_anchor, insertion + new_caret)
	return true
}

fn visual_list_parent_line(source string, item ?EditNode) int {
	parent := item or { return -1 }
	return markdown_line_start(source, parent.span.start)
}

fn (app &Desktop) list_item_source_end(item EditNode) int {
	// The parser can include adjacent blank lines in an item's span. Leave
	// those separators in place and retain the last content line's spacing.
	last := app.source[..item.span.end].trim_right(' \t\r\n').len
	end := app.source.index_after('\n', last) or { app.source.len }
	return if end > last && app.source[end - 1] == `\r` { end - 1 } else { end }
}

fn shift_list_source(text string, marker string, marker_end int, quote_depth int, delta int, anchor int, caret int) (string, int, int) {
	mut result := strings.new_builder(text.len)
	mut line_start := 0
	mut new_anchor := anchor
	mut new_caret := caret
	for i, line in text.split('\n') {
		if i > 0 {
			result.write_u8(`\n`)
		}
		old_end, replacement := if i == 0 {
			marker_end, marker
		} else {
			shift_list_continuation(line, quote_depth, delta)
		}
		if anchor >= line_start && anchor <= line_start + line.len {
			new_anchor = result.len + replacement.len + math.max(0, anchor - line_start - old_end)
		}
		if caret >= line_start && caret <= line_start + line.len {
			new_caret = result.len + replacement.len + math.max(0, caret - line_start - old_end)
		}
		result.write_string(replacement)
		result.write_string(line[old_end..])
		line_start += line.len + 1
	}
	return result.str(), new_anchor, new_caret
}

fn shift_list_continuation(line string, quote_depth int, delta int) (int, string) {
	mut start := 0
	for _ in 0 .. quote_depth {
		for start < line.len && line[start] in [` `, `\t`] {
			start++
		}
		if start >= line.len || line[start] != `>` {
			return 0, ''
		}
		start++
		if start < line.len && line[start] == ` ` {
			start++
		}
	}
	tail := line[start..].trim_left(' \t')
	if tail.trim_right('\r') == '' || delta == 0 {
		return 0, ''
	}
	end := line.len - tail.len
	width := visual_markdown_width(line[start..end])
	return end, line[..start] + ' '.repeat(math.max(0, width + delta))
}

fn visual_markdown_width(text string) int {
	mut width := 0
	for ch in text {
		width += if ch == `\t` { 4 - width % 4 } else { 1 }
	}
	return width
}
