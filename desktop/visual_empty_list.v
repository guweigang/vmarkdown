module main

import ui

const empty_list_hit_prefix = 'vmd-empty-list:'
const empty_table_hit_prefix = 'vmd-empty-table:'
const empty_edit_marker = '\u200b'

struct EmptyEditTarget {
	offset int
	kind   ui.TextViewNodeKind
}

struct EmptyEditLayout {
	root    ui.TextViewNode
	base    int
	targets []EmptyEditTarget
}

fn project_empty_edit_layout(code CodeLayoutProjection, text_length int, empty_items map[int]EmptyEditTarget) EmptyEditLayout {
	if empty_items.len == 0 {
		return EmptyEditLayout{ root: code.root }
	}
	base := if code.lines.len > 0 {
		last := code.lines.last()
		last.virtual_start + last.display_length() + 1
	} else {
		text_length + 1
	}
	mut targets := []EmptyEditTarget{}
	root := project_empty_edit_node(code.root, base, empty_items, mut targets)
	return EmptyEditLayout{ root: root, base: base, targets: targets }
}

fn project_empty_edit_node(node ui.TextViewNode, base int, empty_items map[int]EmptyEditTarget, mut targets []EmptyEditTarget) ui.TextViewNode {
	if node.kind in [.list_item, .table_cell] {
		if target := empty_items[node.source_start] {
			// Give empty items real line boxes without adding text to the
			// document. Use virtual offsets beyond the code projection.
			start := base + targets.len * (empty_edit_marker.len + 1)
			targets << target
			marker := ui.TextViewNode{
				kind:           .text
				text:           empty_edit_marker
				rendered_start: start
				rendered_end:   start + empty_edit_marker.len
			}
			children := if node.kind == .list_item {
				[ui.TextViewNode{ kind: .paragraph, children: [marker] }]
			} else {
				[marker]
			}
			return ui.TextViewNode{ ...node, children: children }
		}
	}
	if node.children.len == 0 {
		return node
	}
	mut children := []ui.TextViewNode{cap: node.children.len}
	for child in node.children {
		children << project_empty_edit_node(child, base, empty_items, mut targets)
	}
	return ui.TextViewNode{ ...node, children: children }
}

fn (projection EmptyEditLayout) restore(layout ui.TextViewLayout) ui.TextViewLayout {
	if projection.base == 0 {
		return layout
	}
	mut items := layout.items.clone()
	for i, item in items {
		if item.kind == .text && item.rendered_start >= projection.base && item.text == empty_edit_marker {
			index := (item.rendered_start - projection.base) / (empty_edit_marker.len + 1)
			target := projection.targets[index] or { continue }
			items[i] = ui.TextViewItem{
				...item
				text:           ''
				alt:            empty_edit_prefix(target.kind) + target.offset.str()
				rendered_start: -1
				rendered_end:   -1
			}
		}
	}
	mut lines := layout.lines.clone()
	for i, line in lines {
		if line.rendered_start >= projection.base {
			lines[i] = ui.TextViewLine{ ...line, rendered_start: -1, rendered_end: -1 }
		}
	}
	return ui.TextViewLayout{ ...layout, items: items, lines: lines }
}

fn empty_edit_prefix(kind ui.TextViewNodeKind) string {
	return if kind == .table_cell { empty_table_hit_prefix } else { empty_list_hit_prefix }
}

fn empty_edit_target(item ui.TextViewItem) ?EmptyEditTarget {
	if item.kind != .text || item.container != -1 {
		return none
	}
	if item.alt.starts_with(empty_table_hit_prefix) {
		return EmptyEditTarget{ offset: item.alt.all_after(empty_table_hit_prefix).int(), kind: .table_cell }
	}
	if item.alt.starts_with(empty_list_hit_prefix) {
		return EmptyEditTarget{ offset: item.alt.all_after(empty_list_hit_prefix).int(), kind: .list_item }
	}
	return none
}

fn (mut app Desktop) focus_empty_edit_item(target EmptyEditTarget) bool {
	if target.kind == .table_cell {
		return app.focus_empty_table_cell(target.offset)
	}
	return app.focus_empty_list_item(target.offset)
}

fn (mut app Desktop) focus_empty_list_item(source_offset int) bool {
	if source_offset < 0 || source_offset >= app.source.len {
		return false
	}
	start := markdown_line_start(app.source, source_offset)
	end := visual_paragraph_end(app.source, source_offset, .paragraph)
	line := app.source[start..end]
	prefix := markdown_line_prefix(line)
	if prefix.marker == '' || prefix.body != line.len {
		return false
	}
	padding := if line.ends_with(' ') || line.ends_with('\t') { '' } else { ' ' }
	blank := new_visual_blank_with_padding(app.source, app.preview.doc, end, start, padding) or { return false }
	app.activate_empty_edit_item(blank)
	return true
}

fn (mut app Desktop) activate_empty_edit_item(blank VisualBlank) {
	app.set_source_caret(blank.offset)
	app.visual.active = -1
	app.visual.pending_lines = 0
	app.visual.blank = blank
	app.visual.selection = VisualSelection{}
	app.visual.vertical_goal = none
	app.review.target = none
}
