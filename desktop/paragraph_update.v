module main

import strings
import ui

// The fast path handles one literal, standalone paragraph. Markdown syntax
// and edits crossing block boundaries continue through the complete parser.
fn (mut app Desktop) try_paragraph_update(source string, range ui.TextViewRange, text string, caret int) bool {
	if app.mode != .edit || app.review.tracking || app.source != app.preview_source
		|| text == '' || text.contains_any('\r\n\t') || text.trim_space() != text {
		return false
	}
	cached := app.reader_layout or { return false }
	if cached.blank {
		return false
	}
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	if block.range != range || block.kind != .paragraph || block.spans.len != 1 {
		return false
	}
	span := block.spans[0]
	before := app.preview.doc.text[range.start..range.end]
	if !span.verbatim || before.contains_any('\r\n\t')
		|| app.source[span.source_start..span.source_end] != before
		|| !standalone_paragraph(app.source, span.source_start, span.source_end)
		|| source != app.source[..span.source_start] + text + app.source[span.source_end..] {
		return false
	}
	updated := app.preview.replace_literal_paragraph(app.visual.active, span.source_start, range,
		before, text) or { return false }
	layout := splice_paragraph_layout(cached.layout, updated, range) or { return false }
	app.source = source
	app.review.target = none
	app.visual.pending_lines = 0
	app.install_preview(updated.preview)
	app.reader_layout = ReaderLayout{ ...cached, layout: layout }
	app.image_layout_doc = ui.TextViewDocument{}
	if app.mermaid_images.len > 0 {
		root := mermaid_display_node(updated.preview.empty_items.root, app.mermaid_images)
		app.mermaid_doc = ui.TextViewDocument{ ...updated.preview.doc, root: root }
	}
	app.set_status(.none, '')
	app.set_source_caret(caret)
	return true
}

fn standalone_paragraph(source string, start int, end int) bool {
	head := source[..start]
	tail := source[end..]
	return (head == '' || head.ends_with('\n\n') || head.ends_with('\r\n\r\n'))
		&& (tail in ['', '\n', '\r\n'] || tail.starts_with('\n\n') || tail.starts_with('\r\n\r\n'))
}

struct ParagraphUpdate {
	preview    DesktopPreview
	fragment   ui.TextViewDocument
	delta      int
	source_end int
}

fn (preview &DesktopPreview) replace_literal_paragraph(block_index int, source_start int, range ui.TextViewRange, before string, text string) ?ParagraphUpdate {
	doc := preview.doc
	mut index := -1
	for i, node in doc.root.children {
		if node.kind == .paragraph && node.rendered_start == range.start
			&& node.rendered_end == range.end {
			index = i
			break
		}
	}
	if index < 0 {
		return none
	}
	old_node := doc.root.children[index]
	if old_node.children.len != 1 || old_node.children[0].kind != .text
		|| old_node.children[0].text != before {
		return none
	}
	old_html := '<p>${before}</p>'
	html_start := old_node.source_start
	html_end := html_start + old_html.len
	if html_end > doc.source.len || doc.source[html_start..html_end] != old_html {
		return none
	}
	parsed := build_preview(text) or { return none }
	fragment := parsed.doc
	// Require the Markdown and HTML parsers to agree that the new text is
	// literal prose. In particular a reference definition can render nothing.
	if fragment.source != '<p>${text}</p>\n' || fragment.text != text
		|| fragment.root.children.len != 1 || parsed.visual_blocks.len != 1 {
		return none
	}
	delta := text.len - before.len
	source_end := source_start + before.len
	tail := rebase_paragraph_task_attributes(doc.source[html_end..], delta)?
	mut children := doc.root.children.clone()
	children[index] = shift_preview_node(fragment.root.children[0], html_start, range.start)
	for i in index + 1 .. children.len {
		children[i] = shift_preview_node(children[i], delta, delta)
	}
	mut spans := []ui.TextViewSpan{cap: doc.spans.len}
	for span in doc.spans {
		if span.rendered_end <= range.start {
			spans << span
		}
	}
	for span in fragment.spans {
		spans << shift_preview_span(span, html_start, range.start)
	}
	for span in doc.spans {
		if span.rendered_start >= range.end {
			spans << shift_preview_span(span, delta, delta)
		}
	}
	next_doc := ui.TextViewDocument{
		...doc
		root:   ui.TextViewNode{
			...doc.root
			children:     children
			source_end:   doc.root.source_end + delta
			rendered_end: doc.root.rendered_end + delta
		}
		source: doc.source[..html_start] + fragment.source[..fragment.source.len - 1] + tail
		text:   doc.text[..range.start] + text + doc.text[range.end..]
		spans:  spans
	}
	mut blocks := preview.visual_blocks.clone()
	blocks[block_index] = shift_visual_block(parsed.visual_blocks[0], source_start, range.start)
	for i in block_index + 1 .. blocks.len {
		blocks[i] = shift_visual_block(blocks[i], delta, delta)
	}
	mut anchors := map[string]ui.TextViewRange{}
	for key, anchor in preview.anchors {
		anchors[key] = rebase_paragraph_range(anchor, range.end, delta)
	}
	mut anchor_sources := map[string]int{}
	for key, offset in preview.anchor_source {
		anchor_sources[key] = rebase_paragraph_offset(offset, source_end, delta)
	}
	mut syntax := map[int]CodeSyntax{}
	for key, entry in preview.code_syntax {
		syntax[key] = CodeSyntax{
			...entry
			start: rebase_paragraph_offset(entry.start, range.end, delta)
			end:   rebase_paragraph_offset(entry.end, range.end, delta)
		}
	}
	mut empty_targets := map[int]EmptyEditTarget{}
	for offset, target in preview.empty_targets {
		empty_targets[rebase_paragraph_offset(offset, html_end, delta)] = EmptyEditTarget{
			...target
			offset: rebase_paragraph_offset(target.offset, source_end, delta)
		}
	}
	code_layout := project_code_layout(next_doc)
	return ParagraphUpdate{
		fragment:   fragment
		delta:      delta
		source_end: source_end
		preview:    DesktopPreview{
			...preview
			doc:            next_doc
			visual_blocks:  blocks
			headings:       preview.headings.map(rebase_outline_heading(it, range.end, source_end, delta))
			source_outline: preview.source_outline.map(rebase_outline_heading(it, range.end, source_end, delta))
			underlines:     preview.underlines.map(rebase_paragraph_range(it, range.end, delta))
			anchors:        anchors
			anchor_source:  anchor_sources
			code_syntax:    syntax
			code_layout:    code_layout
			empty_targets:  empty_targets
			empty_items:    project_empty_edit_layout(code_layout, next_doc.text.len, empty_targets)
			task_marks:     preview.task_marks.map(rebase_paragraph_offset(it, source_end, delta))
		}
	}
}

// The renderer embeds task offsets in its private HTML. A change in digit
// count would also shift the HTML source map, so handle it by reparsing.
fn rebase_paragraph_task_attributes(html string, delta int) ?string {
	prefix := '<li class="task-list-item" data-task-mark-offset="'
	if delta == 0 || !html.contains(prefix) {
		return html
	}
	mut output := strings.new_builder(html.len)
	mut at := 0
	for {
		open := html.index_after(prefix, at) or { break }
		start := open + prefix.len
		end := html.index_after('"', start)?
		size := html[start..end]
		updated := (size.int() + delta).str()
		if updated.len != size.len {
			return none
		}
		output.write_string(html[at..start])
		output.write_string(updated)
		at = end
	}
	output.write_string(html[at..])
	return output.str()
}

fn shift_preview_node(node ui.TextViewNode, source_delta int, text_delta int) ui.TextViewNode {
	return ui.TextViewNode{
		...node
		children:       if node.children.len > 0 {
			node.children.map(shift_preview_node(it, source_delta, text_delta))
		} else {
			node.children
		}
		source_start:   node.source_start + source_delta
		source_end:     node.source_end + source_delta
		rendered_start: rebase_paragraph_offset(node.rendered_start, 0, text_delta)
		rendered_end:   rebase_paragraph_offset(node.rendered_end, 0, text_delta)
	}
}

fn shift_preview_span(span ui.TextViewSpan, source_delta int, text_delta int) ui.TextViewSpan {
	return ui.TextViewSpan{
		...span
		source_start:   span.source_start + source_delta
		source_end:     span.source_end + source_delta
		rendered_start: span.rendered_start + text_delta
		rendered_end:   span.rendered_end + text_delta
	}
}

fn shift_visual_block(block VisualBlock, source_delta int, text_delta int) VisualBlock {
	return VisualBlock{
		...block
		range: rebase_paragraph_range(block.range, 0, text_delta)
		spans: block.spans.map(shift_preview_span(it, source_delta, text_delta))
	}
}

fn rebase_paragraph_offset(offset int, end int, delta int) int {
	return if offset >= end { offset + delta } else { offset }
}

fn rebase_paragraph_range(range ui.TextViewRange, end int, delta int) ui.TextViewRange {
	return ui.TextViewRange{
		start: rebase_paragraph_offset(range.start, end, delta)
		end:   if range.end > end || range.start >= end { range.end + delta } else { range.end }
	}
}

fn rebase_outline_heading(row OutlineHeading, text_end int, source_end int, delta int) OutlineHeading {
	return OutlineHeading{
		...row
		range:         rebase_paragraph_range(row.range, text_end, delta)
		source_offset: rebase_paragraph_offset(row.source_offset, source_end, delta)
	}
}
