module main

import ui
import vmarkdown

// The parser's half-open source ranges identify nodes. Parent and sibling
// indices preserve structure even when a block uses lazy continuation lines.
struct EditNode {
	kind        vmarkdown.AstNodeKind
	span        vmarkdown.SourceSpan
	parent      int = -1
	previous    int = -1
	fence_start int = -1
	fence_end   int = -1
mut:
	last_child int = -1
}

struct EditStructure {
	nodes       []EditNode
	leaves      []int
	link_labels []vmarkdown.SourceSpan
}

struct EditStructureBuilder {
mut:
	nodes       []EditNode
	stack       []int
	leaves      []int
	link_labels []vmarkdown.SourceSpan
}

fn collect_edit_node(visit vmarkdown.AstVisit, context voidptr) bool {
	mut builder := unsafe { &EditStructureBuilder(context) }
	if visit.node is vmarkdown.LinkNode {
		link := visit.node as vmarkdown.LinkNode
		if link.text.len == 1 && link.text[0] is vmarkdown.TextNode && link.span.is_valid() {
			builder.link_labels << link.span
		}
	}
	if visit.kind !in [.paragraph, .heading, .code_block, .table_cell, .list, .list_item, .blockquote,
		.admonition, .table, .table_row] {
		return true
	}
	for builder.stack.len > visit.depth {
		builder.stack.pop()
	}
	parent := builder.stack.last()
	previous := if parent >= 0 { builder.nodes[parent].last_child } else { -1 }
	index := builder.nodes.len
	builder.nodes << EditNode{ kind: visit.kind, span: visit.span, parent: parent, previous: previous }
	if parent >= 0 {
		builder.nodes[parent].last_child = index
	}
	builder.stack << index
	if visit.kind in [.paragraph, .heading, .code_block, .table_cell] && visit.span.is_valid() {
		builder.leaves << index
	}
	return true
}

struct EditLeaf {
	index int
	start int
}

fn edit_structure(doc vmarkdown.Document, markdown ui.TextViewNode, source string) EditStructure {
	mut builder := EditStructureBuilder{ stack: [-1] }
	doc.walk_with_context(voidptr(&builder), collect_edit_node)
	// Definitions and tables can be emitted out of source order.
	mut ordered := builder.leaves.map(EditLeaf{it, builder.nodes[it].span.start})
	ordered.sort_with_compare(fn (a &EditLeaf, b &EditLeaf) int {
		return if a.start == b.start { a.index - b.index } else { a.start - b.start }
	})
	return EditStructure{
		nodes:       attach_edit_fences(builder.nodes, markdown, source)
		leaves:      ordered.map(it.index)
		link_labels: builder.link_labels
	}
}

fn (structure &EditStructure) at(offset int) ?int {
	mut low := 0
	mut high := structure.leaves.len
	for low < high {
		mid := low + (high - low) / 2
		if structure.nodes[structure.leaves[mid]].span.start <= offset {
			low = mid + 1
		} else {
			high = mid
		}
	}
	if low > 0 {
		index := structure.leaves[low - 1]
		if offset <= structure.nodes[index].span.end {
			return index
		}
	}
	return none
}

fn (structure &EditStructure) ancestor(index int, kinds []vmarkdown.AstNodeKind) ?int {
	for i := index; i >= 0; i = structure.nodes[i].parent {
		if structure.nodes[i].kind in kinds {
			return i
		}
	}
	return none
}

fn shift_link_label(span vmarkdown.SourceSpan, end int, delta int) vmarkdown.SourceSpan {
	return vmarkdown.SourceSpan{
		start: rebase_paragraph_offset(span.start, end, delta)
		end:   rebase_paragraph_offset(span.end, end, delta)
	}
}

fn (structure &EditStructure) rebase(end int, delta int) EditStructure {
	return EditStructure{
		...structure
		link_labels: structure.link_labels.map(shift_link_label(it, end, delta))
		nodes:       structure.nodes.map(EditNode{
			...it
			fence_start: rebase_paragraph_offset(it.fence_start, end, delta)
			fence_end:   rebase_paragraph_offset(it.fence_end, end, delta)
			span:        vmarkdown.SourceSpan{
				start: rebase_paragraph_offset(it.span.start, end, delta)
				end:   rebase_paragraph_offset(it.span.end, end, delta)
			}
		})
	}
}

fn (structure &EditStructure) container(index int) ?int {
	return structure.ancestor(index, [.list_item, .blockquote, .admonition])
}

fn (app &Desktop) block_prefix(start int, end int, first int) MarkdownLinePrefix {
	raw := app.source[start..end]
	prefix := markdown_line_prefix(raw)
	if index := app.preview.structure.at(first) {
		if scope := app.preview.structure.container(index) {
			node := app.preview.structure.nodes[scope]
			if node.kind == .list_item && node.span.is_valid() {
				return markdown_line_prefix(app.edit_node_line(node))
			}
			if prefix.quote != '' {
				// A quote can sit below a list item. Its own continuation uses
				// the quote prefix rather than continuing that enclosing list.
				return MarkdownLinePrefix{ ...prefix, marker: '', next_marker: '', task: '' }
			}
			line := if node.span.is_valid() { app.edit_node_line(node) } else { '' }
			quote := markdown_line_prefix(line).quote
			return MarkdownLinePrefix{ ...prefix, quote: quote, marker: '', next_marker: '', task: '' }
		}
	}
	// As-yet-unformatted input may contain an escaped marker inserted by
	// Edit. Enter can promote it. Existing structure always comes from AST.
	if raw[..prefix.body].contains('\\') {
		return prefix
	}
	return MarkdownLinePrefix{}
}

fn (app &Desktop) edit_node_line(node EditNode) string {
	start := markdown_line_start(app.source, node.span.start)
	end := app.source.index_after('\n', start) or { app.source.len }
	return app.source[start..end].trim_right('\r')
}

fn (structure &EditStructure) blank_container(blank VisualBlank) ?EditNode {
	index := structure.at(blank.offset + blank.padding.len)?
	scope := structure.container(index)?
	return structure.nodes[scope]
}

fn (structure &EditStructure) root(index int) EditNode {
	mut i := index
	for structure.nodes[i].parent >= 0 {
		i = structure.nodes[i].parent
	}
	return structure.nodes[i]
}

// md4c supplies the code body's range. The desktop Markdown tree supplies
// the fence delimiters, including fences whose bodies have no source bytes.
fn attach_edit_fences(nodes []EditNode, markdown ui.TextViewNode, source string) []EditNode {
	if !nodes.any(it.kind == .code_block) {
		return nodes
	}
	mut code_nodes := []ui.TextViewNode{}
	collect_edit_fences(markdown, mut code_nodes)
	if code_nodes.len != nodes.filter(it.kind == .code_block).len {
		return nodes
	}
	mut result := nodes.clone()
	mut index := 0
	for i, node in nodes {
		if node.kind != .code_block {
			continue
		}
		code := code_nodes[index]
		index++
		end := visual_closed_fence(source, code)
		if end >= 0 && (!node.span.is_valid() || (node.span.start >= code.source_start && node.span.end <= end)) {
			result[i] = EditNode{ ...node, fence_start: code.source_start, fence_end: end }
		}
	}
	return result
}

fn collect_edit_fences(node ui.TextViewNode, mut codes []ui.TextViewNode) {
	if node.kind == .code_block {
		codes << node
		return
	}
	for child in node.children {
		collect_edit_fences(child, mut codes)
	}
}
