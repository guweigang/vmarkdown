module main

import encoding.utf8
import ui
import vmarkdown

fn (mut app Desktop) try_inline_paragraph_update(source string, block VisualBlock, patch VisualChange, change VisualChange, caret int) bool {
	if app.review.tracking || app.mode != .edit || app.source != app.preview_source
		|| block.kind != .paragraph || block.spans.len == 0 || patch.text != change.text {
		return false
	}
	cached := app.reader_layout or { return false }
	if cached.blank {
		return false
	}
	updated := app.preview.replace_inline_paragraph_text(app.source, app.visual.active, block,
		patch, change) or { return false }
	return app.install_paragraph_update(source, cached, updated, block.range, caret)
}

fn (preview &DesktopPreview) replace_inline_paragraph_text(source string, block_index int, block VisualBlock, patch VisualChange, change VisualChange) ?ParagraphUpdate {
	range := block.range
	from := range.start + change.start
	to := range.start + change.end
	span_index := paragraph_edit_span(block.spans, patch, from, to)?
	span := block.spans[span_index]
	if !patch.text.runes().all(utf8.is_letter(it) || utf8.is_number(it))
		|| !source[patch.start..patch.end].runes().all(utf8.is_letter(it) || utf8.is_number(it)) {
		return none
	}
	node_index := preview.structure.at(patch.start)?
	node := preview.structure.nodes[node_index]
	line_start := markdown_line_start(source, node.span.start)
	line_end := visual_paragraph_end(source, node.span.end, .paragraph)
	if node.parent >= 0 || node.kind != .paragraph
		|| !standalone_paragraph(source, line_start, line_end)
		|| source[line_start..line_end].contains_any('\r\n') {
		return none
	}

	doc := preview.doc
	mut index := -1
	for i, rendered in doc.root.children {
		if rendered.kind == .paragraph && rendered.rendered_start == range.start
			&& rendered.rendered_end == range.end {
			index = i
			break
		}
	}
	paragraph := doc.root.children[index] or { return none }
	if !reusable_reader_node(paragraph) {
		return none
	}
	reference_label := preview.structure.link_labels.any(it.start == span.source_start
		&& it.end == span.source_end) && has_explicit_reference_key(source, span, line_end)
	leaf := if reference_label {
		link := paragraph.children.filter(it.kind == .link && it.rendered_start == span.rendered_start
			&& it.rendered_end == span.rendered_end && it.children.len == 1)[0] or { return none }
		link.children[0]
	} else {
		if paragraph.children.len < 2 || span.rendered_end != range.end
			|| span.source_end != node.span.end || from <= span.rendered_start {
			return none
		}
		paragraph.children.last()
	}
	before := source[span.source_start..span.source_end]
	if leaf.kind != .text || leaf.text != before
		|| leaf.rendered_start != span.rendered_start || leaf.rendered_end != span.rendered_end
		|| doc.source[leaf.source_start..leaf.source_end] != before {
		return none
	}
	// Keep the syntax around the text leaf intact. md4c verifies that the
	// changed text cannot introduce an autolink or another inline node.
	next := source[span.source_start..patch.start] + patch.text + source[patch.end..span.source_end]
	if (!reference_label && !before.starts_with(' '))
		|| (reference_label && !inline_edit_stays_text(before)) || !plain_inline_text(before)
		|| !plain_inline_text(next) || !inline_edit_stays_text(next) {
		return none
	}
	html_start := paragraph.source_start
	html_end := paragraph.source_end
	old_html := doc.source[html_start..html_end]
	if !old_html.starts_with('<p>') || !old_html.ends_with('</p>') {
		return none
	}
	old_scope := ui.text_view_html(old_html)
	fragment := ui.text_view_html(doc.source[html_start..leaf.source_start] + next +
		doc.source[leaf.source_end..html_end] + '\n')
	if old_scope.text != doc.text[range.start..range.end]
		|| fragment.text != doc.text[range.start..from] + change.text + doc.text[to..range.end]
		|| fragment.links != old_scope.links || fragment.root.children.len != 1 {
		return none
	}
	link_start := first_inline_link(paragraph) or { 0 }
	if link_start + fragment.links.len > doc.links.len
		|| fragment.links != doc.links[link_start..link_start + fragment.links.len] {
		return none
	}
	delta := next.len - before.len
	mut spans := block.spans.clone()
	spans[span_index] = ui.TextViewSpan{
		...span
		source_end:   span.source_end + delta
		rendered_end: span.rendered_end + delta
	}
	for i in span_index + 1 .. spans.len {
		spans[i] = shift_preview_span(spans[i], delta, delta)
	}
	next_block := VisualBlock{
		...block
		range: ui.TextViewRange{ start: range.start, end: range.end + delta }
		spans: spans
	}
	placement := ParagraphUpdate{
		fragment:    ui.TextViewDocument{ ...fragment, root: shift_inline_links(fragment.root, link_start), links: doc.links }
		delta:       delta
		source_end:  span.source_end
		root_index:  index
		old_scope:   old_scope
		scope_range: range
	}
	return preview.splice_paragraph(block_index, next_block, placement,
		ui.TextViewRange{ start: from, end: to }, change.text, patch.start, html_start, html_end,
		false)
}

fn paragraph_edit_span(spans []ui.TextViewSpan, patch VisualChange, from int, to int) ?int {
	for i, span in spans {
		if span.verbatim && from >= span.rendered_start && to <= span.rendered_end
			&& patch.start == span.source_start + from - span.rendered_start
			&& patch.end == span.source_start + to - span.rendered_start {
			return i
		}
	}
	return none
}

fn has_explicit_reference_key(source string, span ui.TextViewSpan, line_end int) bool {
	// The AST identifies the link text. An adjacent, nonempty key keeps
	// destination lookup independent of that text.
	if span.source_start == 0 || source[span.source_start - 1] != `[`
		|| !source[span.source_end..line_end].starts_with('][') {
		return false
	}
	start := span.source_end + 2
	key_source := source[start..line_end]
	end := key_source.index_u8(`]`)
	return end > 0 && key_source[..end].trim_space() != ''
		&& key_source[..end].runes().all(utf8.is_letter(it) || utf8.is_number(it) || it in [
			` `,
			`-`,
			`_`,
			`.`,
		])
}

fn plain_inline_text(text string) bool {
	return text.len > 0 && text[text.len - 1] != ` `
		&& text.runes().all(utf8.is_letter(it) || utf8.is_number(it) || it in [` `, `.`, `,`, `!`,
			`?`]
			|| (it > 127 && utf8.is_rune_punct(it)))
}

fn inline_edit_stays_text(text string) bool {
	// Give the leading separator ordinary paragraph context.
	fragment := vmarkdown.parse_with_options('Text ' + text, desktop_parse_options) or { return false }
	return fragment.walk(fn (visit vmarkdown.AstVisit) bool {
		return visit.kind in [.document, .paragraph, .text]
	})
}

fn first_inline_link(node ui.TextViewNode) ?int {
	if node.kind == .link {
		return node.index
	}
	for child in node.children {
		if index := first_inline_link(child) {
			return index
		}
	}
	return none
}

fn shift_inline_links(node ui.TextViewNode, offset int) ui.TextViewNode {
	if offset == 0 || (node.kind != .link && node.children.len == 0) {
		return node
	}
	return ui.TextViewNode{
		...node
		index:    if node.kind == .link { node.index + offset } else { node.index }
		children: node.children.map(shift_inline_links(it, offset))
	}
}
