module main

import ui
import vmarkdown

// The edit can be applied to an isolated top-level block when its unchanged
// blank separators keep it independent of its neighbors. Verify the old
// fragment against the installed preview before splicing the new one.
fn (preview &DesktopPreview) structural_preview(source string, next string) ?DesktopPreview {
	if source.contains(grid_prefix)||next.contains(grid_prefix)||source.contains(book_prefix) || next.contains(book_prefix) || source.contains(field_prefix) || next.contains(field_prefix) || source.contains(format_prefix) || next.contains(format_prefix) || source == next || preview.doc.root.children.len == 0 {
		return none
	}
	start, before_end, after_end := changed_source_bounds(source, next)
	structure := preview.structure
	mut root := -1
	mut scope_start := 0
	mut scope_end := source.len
	for index, node in structure.nodes {
		if node.parent >= 0 || (!node.span.is_valid() && node.fence_start < 0) {
			continue
		}
		begin := if node.fence_start >= 0 { node.fence_start } else { node.span.start }
		line := markdown_line_start(source, begin)
		if line > start || (line == start && before_end == start && root >= 0) {
			scope_end = line
			break
		}
		root = index
		scope_start = line
	}
	if root < 0 || before_end > scope_end || !independent_scope_boundary(source, scope_start) {
		return none
	}
	scope_kind := structure.nodes[root].kind
	if scope_kind !in [.paragraph, .heading, .list, .blockquote, .code_block, .table] {
		return none
	}
	source_delta := after_end - before_end
	next_end := scope_end + source_delta
	if next_end < scope_start || next_end > next.len
		|| !independent_scope_boundary(source, scope_end) || !independent_scope_boundary(next, next_end) {
		return none
	}
	original := source[scope_start..scope_end]
	replacement := next[scope_start..next_end]
	old := build_preview(original) or { return none }
	new := build_preview(replacement) or { return none }
	if old.doc.root.children.len != 1 || new.doc.root.children.len == 0
		|| (old.doc.text == '' && old.doc.root.children[0].kind != .code_block) || (new.doc.text == '' && !(new.doc.root.children.len == 1
		&& new.doc.root.children[0].kind == .code_block)) || !editable_scope_tree(old.doc.root)
		|| !editable_scope_tree(new.doc.root)
		|| !local_scope_syntax(original, old)
		|| !local_scope_syntax(replacement, new) {
		return none
	}
	scoped := if old.doc.text == '' {
		code_index := structure.nodes[..root].filter(it.kind == .code_block).len
		preview.empty_fence_rendered_scope(code_index, old)?
	} else {
		preview.scope_rendered_node(scope_start, scope_end, old)?
	}
	// A list can absorb another list across a blank line. Reject that edge
	// when the replacement changes what type of block meets its neighbor.
	if scoped.index > 0 && new.doc.root.children[0].kind == .list
		&& preview.doc.root.children[scoped.index - 1].kind == .list
	{
		return none
	}
	if following := preview.doc.root.children[scoped.index + 1] {
		if new.doc.root.children.last().kind == .list && following.kind == .list
		{
			return none
		}
	}
	return preview.splice_structural_scope(scoped, old, new, root, scope_start, scope_end,
		source_delta)
}

// Compare bytes without converting a cursor's UTF-8 offsets to rune indices.
fn changed_source_bounds(source string, next string) (int, int, int) {
	mut start := 0
	for start < source.len && start < next.len && source[start] == next[start] {
		start++
	}
	mut end := source.len
	mut next_end := next.len
	for end > start && next_end > start && source[end - 1] == next[next_end - 1] {
		end--
		next_end--
	}
	return start, end, next_end
}

fn independent_scope_boundary(source string, index int) bool {
	return index == 0 || index == source.len || source[..index].ends_with('\n\n')
		|| source[..index].ends_with('\r\n\r\n')
}

fn editable_scope_tree(node ui.TextViewNode) bool {
	if node.kind !in [.document, .paragraph, .heading, .blockquote, .list, .list_item, .text, .strong,
		.emphasis, .code_span, .strikethrough, .soft_break, .hard_break, .code_block, .table,
		.table_row, .table_cell]
	{
		return false
	}
	return node.children.all(editable_scope_tree(it))
}

struct RenderedEditScope {
	index int
	start int
	end   int
	html  int
}

fn (preview &DesktopPreview) scope_rendered_node(start int, end int, fragment DesktopPreview) ?RenderedEditScope {
	for block in preview.visual_blocks {
		offset := block.spans[0].source_start
		if offset < start || offset >= end {
			continue
		}
		for index, node in preview.doc.root.children {
			if node.rendered_start > block.range.start || node.rendered_end < block.range.end {
				continue
			}
			rendered_start := node.rendered_end - fragment.doc.text.len
			html_end := node.source_start + fragment.doc.source.len
			html := rebase_paragraph_task_attributes(fragment.doc.source, start)?
			if rendered_start < node.rendered_start || html_end > preview.doc.source.len
				|| preview.doc.text[rendered_start..node.rendered_end] != fragment.doc.text
				|| preview.doc.source[node.source_start..html_end] != html
				|| !reader_nodes_match(fragment.doc.root.children[0], node, rendered_start) {
				return none
			}
			return RenderedEditScope{ index: index, start: rendered_start, end: node.rendered_end, html: node.source_start }
		}
	}
	return none
}

fn (preview &DesktopPreview) splice_structural_scope(scope RenderedEditScope, old DesktopPreview, next DesktopPreview, root int, source_start int, source_end int, source_delta int) ?DesktopPreview {
	doc := preview.doc
	html_end := scope.html + old.doc.source.len
	html_delta := next.doc.source.len - old.doc.source.len
	text_delta := next.doc.text.len - old.doc.text.len
	tail := rebase_paragraph_task_attributes(doc.source[html_end..], source_delta)?
	fragment_html := rebase_paragraph_task_attributes(next.doc.source, source_start)?
	mut first_code := 0
	mut first_table := 0
	mut first_task := 0
	for node in doc.root.children[..scope.index] {
		first_code += structural_node_count(node, .code_block)
		first_table += structural_node_count(node, .table)
		first_task += structural_task_count(node)
	}
	task_end := first_task + old.task_marks.len
	if task_end > preview.task_marks.len {
		return none
	}
	table_delta := structural_node_count(next.doc.root, .table) -
		structural_node_count(old.doc.root, .table)
	code_end := first_code + old.doc.code_blocks.len
	code_delta := next.doc.code_blocks.len - old.doc.code_blocks.len
	mut codes := doc.code_blocks[..first_code].clone()
	codes << next.doc.code_blocks.map(ui.TextViewCodeBlock{ ...it, index: it.index + first_code })
	codes << doc.code_blocks[code_end..].map(ui.TextViewCodeBlock{ ...it, index: it.index + code_delta })
	mut top := doc.root.children[..scope.index].clone()
	for node in next.doc.root.children {
		top << shift_structural_node(node, scope.html, scope.start,
			doc.root.children[scope.index].rendered_start, first_code)
	}
	for node in doc.root.children[scope.index + 1..] {
		shifted := shift_preview_node(node, html_delta, text_delta)
		top << if code_delta == 0 {
			shifted
		} else {
			shift_structural_code_index(shifted, code_delta)
		}
	}
	mut spans := doc.spans.filter(it.rendered_end <= scope.start)
	spans << next.doc.spans.map(shift_preview_span(it, scope.html, scope.start))
	spans << doc.spans.filter(it.rendered_start >= scope.end).map(shift_preview_span(it,
		html_delta, text_delta))
	updated := ui.TextViewDocument{
		...doc
		source:      doc.source[..scope.html] + fragment_html + tail
		text:        doc.text[..scope.start] + next.doc.text + doc.text[scope.end..]
		root:        ui.TextViewNode{
			...doc.root
			children:     top
			source_end:   doc.root.source_end + html_delta
			rendered_end: doc.root.rendered_end + text_delta
		}
		spans:       spans
		code_blocks: codes
	}
	mut blocks := preview.visual_blocks.filter(it.range.end <= scope.start)
	blocks << next.visual_blocks.map(shift_visual_block(it, source_start, scope.start))
	blocks << preview.visual_blocks.filter(it.range.start >= scope.end).map(shift_visual_block(it,
		source_delta, text_delta))
	mut anchors := map[string]ui.TextViewRange{}
	for key, value in preview.anchors {
		anchors[key] = rebase_paragraph_range(value, scope.end, text_delta)
	}
	mut anchor_sources := map[string]int{}
	for key, value in preview.anchor_source {
		anchor_sources[key] = rebase_paragraph_offset(value, source_end, source_delta)
	}
	mut syntax := map[int]CodeSyntax{}
	for key, entry in preview.code_syntax {
		if key < first_code || key >= code_end {
			syntax[rebase_paragraph_offset(key, code_end, code_delta)] = CodeSyntax{
				...entry
				start: rebase_paragraph_offset(entry.start, scope.end, text_delta)
				end:   rebase_paragraph_offset(entry.end, scope.end, text_delta)
			}
		}
	}
	for key, entry in next.code_syntax {
		syntax[key + first_code] = CodeSyntax{
			...entry
			start: entry.start + scope.start
			end:   entry.end + scope.start
		}
	}
	mut empty_targets := map[int]EmptyEditTarget{}
	for offset, target in preview.empty_targets {
		if offset < scope.html || offset >= html_end {
			empty_targets[rebase_paragraph_offset(offset, html_end, html_delta)] = EmptyEditTarget{
				...target
				offset: rebase_paragraph_offset(target.offset, source_end, source_delta)
			}
		}
	}
	for offset, target in next.empty_targets {
		empty_targets[scope.html + offset] = EmptyEditTarget{ ...target, offset: source_start + target.offset }
	}
	code_layout := project_code_layout(updated)
	mut task_marks := preview.task_marks[..first_task].clone()
	task_marks << next.task_marks.map(rebase_paragraph_offset(it, 0, source_start))
	task_marks << preview.task_marks[task_end..].map(rebase_paragraph_offset(it, source_end, source_delta))
	return DesktopPreview{
		...preview
		doc:            updated
		layout_patch:   ScopedLayoutPatch{
			base_html:    doc.source
			old:          ScopedLayoutFragment{ doc: old.doc, empty: old.empty_items, code: old.code_layout }
			next:         ScopedLayoutFragment{ doc: next.doc, empty: next.empty_items, code: next.code_layout }
			range:        ui.TextViewRange{ start: scope.start, end: scope.end }
			source_start: source_start
			source_end:   source_end
			source_delta: source_delta
			text_delta:   text_delta
			first_code:   first_code
			code_delta:   code_delta
			first_table:  first_table
			table_delta:  table_delta
		}
		visual_blocks:  blocks
		structure:      preview.structure.splice_root(root, next.structure, source_start, source_end, source_delta)
		headings:       splice_scope_headings(preview.headings, next.headings, scope, source_start, source_end, source_delta, text_delta)
		source_outline: splice_scope_headings(preview.source_outline, next.source_outline, scope, source_start, source_end, source_delta, text_delta)
		anchors:        anchors
		anchor_source:  anchor_sources
		underlines:     preview.underlines.map(rebase_paragraph_range(it, scope.end, text_delta))
		code_syntax:    syntax
		mermaid:        if code_delta == 0 {
			preview.mermaid
		} else {
			preview.mermaid.map(MermaidBlock{ ...it, index: rebase_paragraph_offset(it.index, code_end, code_delta) })
		}
		code_layout:    code_layout
		empty_targets:  empty_targets
		empty_items:    project_empty_edit_layout(code_layout, updated.text.len, empty_targets)
		task_marks:     task_marks
	}
}

fn splice_scope_headings(before []OutlineHeading, local []OutlineHeading, scope RenderedEditScope, start int, end int, source_delta int, text_delta int) []OutlineHeading {
	mut headings := before.filter(it.source_offset < start)
	for heading in local {
		headings << OutlineHeading{
			...heading
			source_offset: start + heading.source_offset
			range:         if heading.range.end > heading.range.start {
				rebase_paragraph_range(heading.range, 0, scope.start)
			} else {
				heading.range
			}
		}
	}
	for heading in before {
		if heading.source_offset >= end {
			headings << OutlineHeading{
				...heading
				source_offset: heading.source_offset + source_delta
				range:         rebase_paragraph_range(heading.range, scope.end, text_delta)
			}
		}
	}
	return headings
}

fn shift_structural_node(node ui.TextViewNode, html int, rendered int, leading int, code_offset int) ui.TextViewNode {
	return ui.TextViewNode{
		...node
		children:       node.children.map(shift_structural_node(it, html, rendered, leading, code_offset))
		index:          if node.kind == .code_block { node.index + code_offset } else { node.index }
		source_start:   node.source_start + html
		source_end:     node.source_end + html
		rendered_start: if node.rendered_start == 0 && node.kind in [.list, .list_item, .blockquote,
			.table] {
			leading
		} else {
			rebase_paragraph_offset(node.rendered_start, 0, rendered)
		}
		rendered_end:   rebase_paragraph_offset(node.rendered_end, 0, rendered)
	}
}

fn (structure &EditStructure) splice_root(index int, fragment EditStructure, start int, source_end int, delta int) EditStructure {
	mut end := index + 1
	for end < structure.nodes.len && structure.nodes[end].parent >= 0 {
		end++
	}
	index_delta := fragment.nodes.len - (end - index)
	mut nodes := structure.nodes[..index].clone()
	for node in fragment.nodes {
		nodes << shift_edit_node(node, start, index, 0)
	}
	for node in structure.nodes[end..] {
		nodes << shift_edit_node(node, delta, index_delta, end)
	}
	mut leaves := structure.leaves.filter(it < index)
	leaves << fragment.leaves.map(it + index)
	leaves << structure.leaves.filter(it >= end).map(it + index_delta)
	mut labels := structure.link_labels.filter(it.end <= start)
	labels << fragment.link_labels.map(shift_link_label(it, 0, start))
	labels << structure.link_labels.filter(it.start >= source_end).map(shift_link_label(it, source_end, delta))
	return EditStructure{ nodes: nodes, leaves: leaves, link_labels: labels }
}

fn shift_edit_node(node EditNode, source_delta int, index_delta int, index_start int) EditNode {
	return EditNode{
		...node
		fence_start: rebase_paragraph_offset(node.fence_start, 0, source_delta)
		fence_end:   rebase_paragraph_offset(node.fence_end, 0, source_delta)
		span:        vmarkdown.SourceSpan{
			start: rebase_paragraph_offset(node.span.start, 0, source_delta)
			end:   rebase_paragraph_offset(node.span.end, 0, source_delta)
		}
		parent:      rebase_paragraph_offset(node.parent, index_start, index_delta)
		previous:    rebase_paragraph_offset(node.previous, index_start, index_delta)
		last_child:  rebase_paragraph_offset(node.last_child, index_start, index_delta)
	}
}

// Edit operations supply the new source before committing it. A changed
// reference-bearing scope or an unproven boundary uses the complete parser.
fn (app &Desktop) edit_preview(source string) !DesktopPreview {
	if app.mode == .edit && app.preview_source == app.source {
		if source == app.source {
			return app.preview
		}
		if preview := app.preview.structural_preview(app.source, source) {
			return preview
		}
	}
	return build_preview(source)
}

// A code fence may contain otherwise document-scoped Markdown syntax.
// Check both edges of every fence before allowing the surrounding splice.
fn local_scope_syntax(source string, preview DesktopPreview) bool {
	mut fences := []ui.TextViewRange{}
	if preview.doc.code_blocks.len > 0 {
		if preview.doc.code_blocks.any(it.lang.to_lower() == 'mermaid') {
			return false
		}
		for node in preview.structure.nodes {
			if node.kind == .code_block {
				if node.fence_start < 0 || node.fence_end < 0 {
					return false
				}
				fences << ui.TextViewRange{ start: node.fence_start, end: node.fence_end }
			}
		}
		if fences.len != preview.doc.code_blocks.len {
			return false
		}
	}
	for i, ch in source {
		if ch in [`<`, `[`] && !fences.any(i >= it.start && i < it.end) {
			if ch != `[` || i + 1 !in preview.task_marks {
				return false
			}
		}
	}
	return true
}

fn structural_node_count(node ui.TextViewNode, kind ui.TextViewNodeKind) int {
	mut count := if node.kind == kind { 1 } else { 0 }
	for child in node.children {
		count += structural_node_count(child, kind)
	}
	return count
}

fn shift_structural_code_index(node ui.TextViewNode, delta int) ui.TextViewNode {
	return ui.TextViewNode{
		...node
		children: node.children.map(shift_structural_code_index(it, delta))
		index:    if node.kind == .code_block { node.index + delta } else { node.index }
	}
}

fn structural_task_count(node ui.TextViewNode) int {
	mut count := if node.kind == .list_item && node.task != .plain { 1 } else { 0 }
	for child in node.children {
		count += structural_task_count(child)
	}
	return count
}

fn (preview &DesktopPreview) empty_fence_rendered_scope(code_index int, fragment DesktopPreview) ?RenderedEditScope {
	for i, node in preview.doc.root.children {
		if node.kind == .code_block && node.index == code_index {
			end := node.source_start + fragment.doc.source.len
			if end <= preview.doc.source.len && preview.doc.source[node.source_start..end] == fragment.doc.source
				&& node.rendered_start == node.rendered_end {
				return RenderedEditScope{ index: i, start: node.rendered_start, end: node.rendered_end, html: node.source_start }
			}
		}
	}
	return none
}
