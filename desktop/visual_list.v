module main

import math
import strings
import ui

struct VisualListContext {
	item     ui.TextViewNode
	previous ?ui.TextViewNode
	parent   ?ui.TextViewNode
}

// Match actual list items so a marker inside a code block or literal prose
// cannot become a parent just because it looks like one in source.
fn visual_list_context(source string, node ui.TextViewNode, offset int, parent ?ui.TextViewNode) ?VisualListContext {
	for i, child in node.children {
		if offset < markdown_line_start(source, child.source_start) || offset > child.source_end {
			continue
		}
		container := if child.kind == .list_item { ?ui.TextViewNode(child) } else { parent }
		if context := visual_list_context(source, child, offset, container) {
			return context
		}
		if child.kind == .list_item {
			return VisualListContext{
				item:     child
				previous: if i > 0 { ?ui.TextViewNode(node.children[i - 1]) } else { none }
				parent:   parent
			}
		}
	}
	return none
}

fn (app &Desktop) blank_list_context(blank VisualBlank) ?VisualListContext {
	if blank.kind != .paragraph || blank.exit_at < 0 {
		return none
	}
	root := ui.text_view_parse_markdown(app.source, html: false).root
	return visual_list_context(app.source, root, blank.offset, none)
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
	context := app.blank_list_context(blank) or { return false }
	line := app.source[blank.exit_at..blank.offset]
	prefix := markdown_line_prefix(line)
	marker := app.indented_list_marker(context, prefix) or { return false }
	return app.replace_blank_list_prefix(blank, marker + ' ' + prefix.task)
}

fn (app &Desktop) indented_list_marker(context VisualListContext, prefix MarkdownLinePrefix) ?string {
	previous := context.previous?
	if prefix.marker == '' {
		return none
	}
	previous_line := app.list_item_source_line(previous)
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
	if previous.children.len > 0 {
		list := previous.children.last()
		if list.kind == .list && list.children.len > 0 {
			sibling := app.list_item_source_line(list.children.last())
			sibling_prefix := markdown_line_prefix(sibling)
			if sibling_prefix.marker.ends_with(marker[marker.len - 1..]) {
				return sibling[..sibling_prefix.marker_start] + sibling_prefix.next_marker
			}
		}
	}
	return previous_line[..previous_prefix.marker_start] + ' '.repeat(width) + marker
}

fn (mut app Desktop) outdent_blank_list_item(blank VisualBlank) ?bool {
	context := app.blank_list_context(blank)?
	parent := context.parent?
	line := app.list_item_source_line(parent)
	prefix := markdown_line_prefix(line)
	replacement := line[..prefix.marker_start] + prefix.next_marker + ' ' +
		if prefix.task == '' { '' } else { '[ ] ' }
	return app.replace_blank_list_prefix(blank, replacement)
}

fn (app &Desktop) list_item_source_line(item ui.TextViewNode) string {
	start := markdown_line_start(app.source, item.source_start)
	end := app.source.index_after('\n', start) or { app.source.len }
	return app.source[start..end].trim_right('\r')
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
	root := ui.text_view_parse_markdown(app.source, html: false).root
	context := visual_list_context(app.source, root, block.spans[0].source_start, none) or { return false }
	start := markdown_line_start(app.source, context.item.source_start)
	line := app.list_item_source_line(context.item)
	prefix := markdown_line_prefix(line)
	old_marker_end := prefix.marker_start + prefix.marker.len
	if prefix.marker == '' || context.item.source_start > start + prefix.marker_start
		|| line[prefix.marker_start..old_marker_end] != prefix.marker {
		return false
	}
	end := app.list_item_source_end(context.item)
	mut parent_line := -1
	mut destination := end
	marker := if outdent {
		parent := context.parent or { return false }
		parent_header := app.list_item_source_line(parent)
		parent_prefix := markdown_line_prefix(parent_header)
		if parent_prefix.marker == '' {
			return false
		}
		parent_context := visual_list_context(app.source, root, parent.source_start, none) or { return false }
		parent_line = visual_list_parent_line(app.source, parent_context.parent)
		// Lift the item after its former parent's remaining children. They
		// retain their original parent even when the lifted item was in the middle.
		destination = app.list_item_source_end(parent)
		parent_header[..parent_prefix.marker_start] + parent_prefix.next_marker
	} else {
		parent_line = visual_list_parent_line(app.source, context.previous)
		app.indented_list_marker(context, prefix) or { return false }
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
	new_root := ui.text_view_parse_markdown(source, html: false).root
	placed := visual_list_context(source, new_root, insertion + new_prefix.marker_start, none) or { return false }
	if markdown_line_start(source, placed.item.source_start) != insertion
		|| visual_list_parent_line(source, placed.parent) != parent_line {
		return false
	}
	preview := build_preview(source) or { return false }
	app.accept_visual_source(source, preview, insertion + new_caret)
	app.set_source_selection(insertion + new_anchor, insertion + new_caret)
	return true
}

fn visual_list_parent_line(source string, item ?ui.TextViewNode) int {
	parent := item or { return -1 }
	return markdown_line_start(source, parent.source_start)
}

fn (app &Desktop) list_item_source_end(item ui.TextViewNode) int {
	// The parser can include adjacent blank lines in an item's span. Leave
	// those separators in place and retain the last content line's spacing.
	last := app.source[..item.source_end].trim_right(' \t\r\n').len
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
