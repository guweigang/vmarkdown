module main

import strings
import ui

// A literal leaf can be reparsed in isolation when its enclosing block
// stays the same and the edit has no cross-block dependencies.
fn (mut app Desktop) try_paragraph_update(source string, range ui.TextViewRange, text string, caret int) bool {
	if app.mode != .edit || app.review.tracking || app.source != app.preview_source
		|| text == '' || text.contains_any('\r\n\t[]') || text.trim_space() != text {
		return false
	}
	cached := app.reader_layout or { return false }
	if cached.blank {
		return false
	}
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	if block.range != range || block.kind !in [.paragraph, .heading] || block.spans.len != 1 {
		return false
	}
	span := block.spans[0]
	before := app.preview.doc.text[range.start..range.end]
	if !span.verbatim || before.contains_any('\r\n\t')
		|| app.source[span.source_start..span.source_end] != before
		|| source != app.source[..span.source_start] + text + app.source[span.source_end..] {
		return false
	}
	index := app.preview.structure.at(span.source_start) or { return false }
	node := app.preview.structure.nodes[index]
	if node.span.start != span.source_start || node.span.end != span.source_end {
		return false
	}
	mut fragment_source := text
	mut previous_source := ''
	mut fragment_start := span.source_start
	if node.parent >= 0 {
		root := app.preview.structure.root(index)
		if root.kind !in [.blockquote, .list] || node.kind != .paragraph || !root.span.is_valid() {
			return false
		}
		fragment_start = markdown_line_start(app.source, root.span.start)
		end := visual_paragraph_end(app.source, root.span.end, .paragraph)
		if !standalone_paragraph(app.source, fragment_start, end) {
			return false
		}
		previous_source = app.source[fragment_start..end]
		fragment_source = source[fragment_start..end + text.len - before.len]
	} else if block.kind == .paragraph {
		if node.kind != .paragraph || !standalone_paragraph(app.source, span.source_start, span.source_end) {
			return false
		}
	} else {
		if node.kind != .heading {
			return false
		}
		fragment_start = markdown_line_start(app.source, span.source_start)
		end := visual_paragraph_end(app.source, span.source_end, block.kind)
		fragment_source = source[fragment_start..end + text.len - before.len]
	}
	updated := app.preview.replace_literal_block(app.visual.active, span.source_start, range,
		before, text, fragment_source, previous_source, fragment_start) or { return false }
	return app.install_paragraph_update(source, cached, updated, range, caret)
}

fn (mut app Desktop) install_paragraph_update(source string, cached ReaderLayout, updated ParagraphUpdate, range ui.TextViewRange, caret int) bool {
	$if macos {
		if app.source.contains('data-vmd-wrap') { return false }
	}
	if app.paged && (app.preview.figure_captions.len > 0
		|| app.preview.doc.source.contains('<section class="footnotes">')) { return false }
	if app.source.contains(grid_prefix) || app.source.contains(book_prefix) {return false}
	if app.source.contains(format_prefix) {
		block := app.preview.visual_blocks[app.visual.active] or {return false}
		span := block.spans[0] or {return false}
		if preceding_design(app.source, markdown_line_start(app.source, span.source_start)) != none {
			return false
		}
	}
	base := if flow := cached.flow { flow.layout } else { cached.layout }
	if app.paged && (cached.flow == none || app.sheets.blank) { return false }
	layout, stable_line := splice_paragraph_layout(base, updated, range) or { return false }
	app.record_visual_edit(source, caret, none)
	app.source = source
	app.review.target = none
	app.visual.pending_lines = 0
	app.install_preview(updated.preview)
	app.visual.native_line_stable = stable_line
	if flow := cached.flow {
		app.cache_sheet(flow.patch(layout, updated, stable_line), cached)
	} else {
		app.reader_layout = ReaderLayout{ ...cached, layout: layout }
	}
	app.image_layout_doc = ui.TextViewDocument{}
	if app.mermaid_images.len > 0 {
		root := mermaid_display_node(updated.preview.empty_items.root, app.mermaid_images)
		app.mermaid_doc = ui.TextViewDocument{ ...updated.preview.doc, root: root }
	}
	app.update_reader_pages(updated, range)
	for i, position in app.returns {
		app.returns[i] = ReferencePosition{
			...position
			source:        rebase_paragraph_offset(position.source, updated.source_end, updated.delta)
			reader_anchor: if anchor := position.reader_anchor {
				ReaderAnchor{ ...anchor, text: rebase_paragraph_offset(anchor.text, range.end, updated.delta) }
			} else {
				none
			}
		}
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
	preview     DesktopPreview
	fragment    ui.TextViewDocument
	delta       int
	source_end  int
	root_index  int
	old_scope   ?ui.TextViewDocument
	scope_range ui.TextViewRange
}

fn (preview &DesktopPreview) replace_literal_block(block_index int, source_start int, range ui.TextViewRange, before string, text string, fragment_source string, previous_source string, fragment_start int) ?ParagraphUpdate {
	doc := preview.doc
	container := previous_source != ''
	mut index := -1
	for i, node in doc.root.children {
		if container && node.kind in [.blockquote, .list] && node.rendered_start <= range.start && range.end <= node.rendered_end {
			index = i
			break
		}
		if !container && node.kind in [.paragraph, .heading] && node.rendered_start == range.start
			&& node.rendered_end == range.end {
			index = i
			break
		}
	}
	if index < 0 {
		return none
	}
	old_node := doc.root.children[index]
	tag := if old_node.kind == .heading { 'h${old_node.level}' } else { 'p' }
	previous := if container {
		build_preview(previous_source) or { return none }
	} else {
		DesktopPreview{}
	}
	// Container offsets include the separator before their first child.
	// A fragment parsed at the start of a document lacks that separator.
	scope_start := if container {
		old_node.rendered_end - previous.doc.text.len
	} else {
		old_node.rendered_start
	}
	if scope_start < old_node.rendered_start || scope_start > range.start
		|| doc.text[old_node.rendered_start..scope_start] !in ['', '\n'] {
		return none
	}
	scope_range := ui.TextViewRange{ start: scope_start, end: old_node.rendered_end }
	parsed := build_preview(fragment_source) or { return none }
	fragment := parsed.doc
	if fragment.root.children.len != 1 {
		return none
	}
	old_html := if container {
		if !local_prose_tree(previous.doc.root) || !local_prose_tree(fragment.root)
			|| previous.structure.nodes.len != parsed.structure.nodes.len
			|| previous.doc.text != doc.text[scope_range.start..scope_range.end] {
			return none
		}
		for i, node in previous.structure.nodes {
			next := parsed.structure.nodes[i]
			if node.kind != next.kind || node.parent != next.parent {
				return none
			}
		}
		local_start := range.start - scope_range.start
		local_end := range.end - scope_range.start
		if fragment.text != previous.doc.text[..local_start] + text + previous.doc.text[local_end..]
			|| !previous.doc.source.ends_with('\n') {
			return none
		}
		previous.doc.source[..previous.doc.source.len - 1]
	} else {
		if old_node.children.len != 1 || old_node.children[0].kind != .text
			|| old_node.children[0].text != before || fragment.source != '<${tag}>${text}</${tag}>\n'
			|| fragment.text != text || parsed.visual_blocks.len != 1 {
			return none
		}
		'<${tag}>${before}</${tag}>'
	}
	html_start := old_node.source_start
	html_end := html_start + old_html.len
	if html_end > doc.source.len || doc.source[html_start..html_end] != old_html || !fragment.source.ends_with('\n') {
		return none
	}
	delta := text.len - before.len
	source_end := source_start + before.len
	local_leaf := parsed.visual_blocks.filter(it.range.start == range.start - scope_range.start
		&& it.range.end == range.end - scope_range.start + delta && it.spans.len == 1)[0] or { return none }
	placement := ParagraphUpdate{
		fragment:    fragment
		delta:       delta
		source_end:  source_end
		root_index:  index
		old_scope:   if container { previous.doc } else { none }
		scope_range: scope_range
	}
	return preview.splice_paragraph(block_index, shift_visual_block(local_leaf, fragment_start, scope_range.start),
		placement, range, text, source_start, html_start, html_end, container)
}

fn (preview &DesktopPreview) splice_paragraph(block_index int, block VisualBlock, placement ParagraphUpdate, range ui.TextViewRange, text string, source_start int, html_start int, html_end int, container bool) ?ParagraphUpdate {
	doc := preview.doc
	fragment := placement.fragment
	delta := placement.delta
	source_end := placement.source_end
	index := placement.root_index
	scope_range := placement.scope_range
	old_node := doc.root.children[index]
	tail := rebase_paragraph_task_attributes(doc.source[html_end..], delta)?
	mut children := doc.root.children.clone()
	children[index] = if container {
		rebase_container_fragment(old_node, fragment.root.children[0], html_start, scope_range.start)?
	} else {
		shift_preview_node(fragment.root.children[0], html_start, scope_range.start)
	}
	for i in index + 1 .. children.len {
		children[i] = shift_preview_node(children[i], delta, delta)
	}
	mut spans := []ui.TextViewSpan{cap: doc.spans.len}
	for span in doc.spans {
		if span.rendered_end <= scope_range.start {
			spans << span
		}
	}
	for span in fragment.spans {
		spans << shift_preview_span(span, html_start, scope_range.start)
	}
	for span in doc.spans {
		if span.rendered_start >= scope_range.end {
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
	blocks[block_index] = block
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
		...placement
		preview: DesktopPreview{
			...preview
			layout_patch:   none
			doc:            next_doc
			visual_blocks:  blocks
			structure:      preview.structure.rebase(source_end, delta)
			headings:       preview.headings.map(update_outline_heading(it, range, source_start, source_end, text, delta))
			source_outline: preview.source_outline.map(update_outline_heading(it, range, source_start, source_end, text, delta))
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

// Task offsets have fixed width in the desktop's HTML projection.
fn rebase_paragraph_task_attributes(html string, delta int) ?string {
	prefix := task_offset_attribute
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
		if updated.len > size.len || updated.starts_with('-') {
			return none
		}
		output.write_string(html[at..start])
		output.write_string('0'.repeat(size.len - updated.len))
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
		range:       rebase_paragraph_range(block.range, 0, text_delta)
		fence_end:   rebase_paragraph_offset(block.fence_end, 0, source_delta)
		fence_start: rebase_paragraph_offset(block.fence_start, 0, source_delta)
		spans:       block.spans.map(shift_preview_span(it, source_delta, text_delta))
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

fn update_outline_heading(row OutlineHeading, range ui.TextViewRange, source_start int, source_end int, text string, delta int) OutlineHeading {
	if row.source_offset == source_start {
		label := text.fields().join(' ')
		return OutlineHeading{
			...row
			label: label
			range: if row.range == range {
				ui.TextViewRange{ start: range.start, end: range.end + delta }
			} else {
				row.range
			}
		}
	}
	return rebase_outline_heading(row, range.end, source_end, delta)
}

// A fragment can be spliced only while its rendering is independent of
// document-level references and indices. Task items also embed source offsets
// in HTML, so let the full renderer handle edits inside task lists.
fn local_prose_tree(node ui.TextViewNode) bool {
	if node.kind !in [.document, .blockquote, .list, .list_item, .paragraph, .text, .soft_break,
		.hard_break]
		|| (node.kind == .list_item && (node.task != .plain || node.children.len == 0)) {
		return false
	}
	return node.children.all(local_prose_tree(it))
}

fn rebase_container_fragment(previous ui.TextViewNode, next ui.TextViewNode, html_start int, rendered_start int) ?ui.TextViewNode {
	if previous.kind != next.kind || previous.children.len != next.children.len {
		return none
	}
	mut children := []ui.TextViewNode{cap: next.children.len}
	for i, child in next.children {
		children << rebase_container_fragment(previous.children[i], child, html_start, rendered_start)?
	}
	return ui.TextViewNode{
		...next
		children:       children
		source_start:   next.source_start + html_start
		source_end:     next.source_end + html_start
		rendered_start: if next.rendered_start == 0 && previous.rendered_start < rendered_start {
			previous.rendered_start
		} else {
			next.rendered_start + rendered_start
		}
		rendered_end:   next.rendered_end + rendered_start
	}
}
