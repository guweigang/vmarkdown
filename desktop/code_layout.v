module main

import strings
import ui

// md4c expands indentation tabs. Keep the literal code available to the
// editor when both parsers agree on the block and its contents after expansion.
fn restore_fenced_code_tabs(html string, markdown ui.TextViewNode, rendered ui.TextViewNode) ?string {
	mut replacements := []VisualChange{}
	find_fenced_code_tabs(html, markdown, rendered, mut replacements)
	if replacements.len == 0 {
		return none
	}
	mut restored := strings.new_builder(html.len)
	mut start := 0
	for change in replacements {
		restored.write_string(html[start..change.start])
		restored.write_string(change.text)
		start = change.end
	}
	restored.write_string(html[start..])
	return restored.str()
}

fn find_fenced_code_tabs(html string, a ui.TextViewNode, b ui.TextViewNode, mut replacements []VisualChange) {
	if a.kind != b.kind {
		return
	}
	if a.kind == .code_block {
		if !a.fenced || a.text == b.text || !a.text.contains('\t')
			|| a.children.len != b.children.len {
			return
		}
		for i, line in a.children {
			if line.text != b.children[i].text
				&& expand_leading_code_tabs(line.text) != b.children[i].text {
				return
			}
		}
		block := html[b.source_start..b.source_end]
		if !block.starts_with('<pre>\n<code') || !block.ends_with('</code></pre>') {
			return
		}
		opening := block.index_after('>', '<pre>\n'.len) or { return }
		replacements << VisualChange{
			start: b.source_start + opening + 1
			end:   b.source_end - '</code></pre>'.len
			text:  a.text.replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;']) + '\n'
		}
		return
	}
	for i, child in a.children {
		other := b.children[i] or { break }
		if child.kind != other.kind {
			break
		}
		find_fenced_code_tabs(html, child, other, mut replacements)
	}
}

fn expand_leading_code_tabs(line string) string {
	mut columns := 0
	for i, character in line {
		match character {
			` ` { columns++ }
			`\t` { columns += code_tab_columns(columns) }
			else { return ' '.repeat(columns) + line[i..] }
		}
	}
	return ' '.repeat(columns)
}

fn code_tab_columns(columns int) int {
	return 4 - columns % 4
}

struct CodeLayoutLine {
	virtual_start int
	source_start  int
	text          string
	offsets       []int
}

struct CodeLayoutProjection {
	root  ui.TextViewNode
	lines []CodeLayoutLine
}

fn project_code_layout(doc ui.TextViewDocument) CodeLayoutProjection {
	mut lines := []CodeLayoutLine{}
	root := project_code_node(doc.root, doc.text.len + 1, mut lines)
	return CodeLayoutProjection{ root: root, lines: lines }
}

fn project_code_node(node ui.TextViewNode, virtual_base int, mut lines []CodeLayoutLine) ui.TextViewNode {
	if node.kind == .code_block {
		mut children := []ui.TextViewNode{cap: node.children.len}
		for line in node.children {
			if line.text != '' && !line.text.starts_with(' ') && !line.text.contains('\t') {
				children << line
				continue
			}
			mut start := virtual_base
			if lines.len > 0 {
				previous := lines.last()
				start = previous.virtual_start + previous.display_length() + 1
			}
			display, offsets := if line.text == '' {
				'\u200b', [0, 0, 0, 0]
			} else {
				projected_code_line(line.text)
			}
			lines << CodeLayoutLine{
				virtual_start: start
				source_start:  line.rendered_start
				text:          line.text
				offsets:       offsets
			}
			children << ui.TextViewNode{
				...line
				text:           display
				rendered_start: start
				rendered_end:   start + display.len
			}
		}
		return ui.TextViewNode{ ...node, children: children }
	}
	if node.children.len == 0 {
		return node
	}
	mut children := []ui.TextViewNode{cap: node.children.len}
	for child in node.children {
		children << project_code_node(child, virtual_base, mut lines)
	}
	return ui.TextViewNode{ ...node, children: children }
}

// TextView wraps words as prose and strips a row's initial whitespace. Reserve
// the indentation with equal-width monospace characters during layout. Restore
// the actual text and byte offsets before constructing any controls.
fn projected_code_line(text string) (string, []int) {
	mut display := strings.new_builder(text.len)
	has_tabs := text.contains('\t')
	mut offsets := if has_tabs { [0] } else { []int{} }
	mut leading := true
	for i, ch in text {
		if ch == `\t` {
			width := if leading { code_tab_columns(display.len) } else { 4 }
			display.write_string(if leading { '0'.repeat(width) } else { '    ' })
			for _ in 1 .. width {
				offsets << i
			}
			offsets << i + 1
		} else {
			leading = leading && ch == ` `
			display.write_u8(if leading { `0` } else { ch })
			if has_tabs {
				offsets << i + 1
			}
		}
	}
	return display.str(), offsets
}

fn (line CodeLayoutLine) display_length() int {
	return if line.offsets.len > 0 { line.offsets.len - 1 } else { line.text.len }
}

fn (line CodeLayoutLine) local_offset(position int) int {
	offset := position - line.virtual_start
	return if line.offsets.len > 0 { line.offsets[offset] } else { offset }
}

fn (projection CodeLayoutProjection) find(position int) ?CodeLayoutLine {
	if projection.lines.len == 0 || position < projection.lines[0].virtual_start {
		return none
	}
	mut left := 0
	mut right := projection.lines.len
	for left < right {
		middle := (left + right) / 2
		if projection.lines[middle].virtual_start <= position {
			left = middle + 1
		} else {
			right = middle
		}
	}
	line := projection.lines[left - 1]
	if position > line.virtual_start + line.display_length() {
		return none
	}
	return line
}

fn (projection CodeLayoutProjection) restore(layout ui.TextViewLayout, doc ui.TextViewDocument) ui.TextViewLayout {
	if projection.lines.len == 0 {
		return layout
	}
	mut items := layout.items.clone()
	mut space := 0.0
	for i, item in items {
		if item.kind != .text || item.role != .code_block {
			continue
		}
		original := projection.find(item.rendered_start) or { continue }
		start := original.local_offset(item.rendered_start)
		end := original.local_offset(item.rendered_end)
		text := original.text[start..end]
		leading := text.len - text.trim_left(' ').len
		if leading > 0 && space == 0 {
			space = code_layout_space_width(item.size, layout.style.code_family)
		}
		// The label renderer trims ASCII spaces and starts drawing the glyphs
		// after them. Match its frame so syntax coloring can find the label.
		items[i] = ui.TextViewItem{
			...item
			text:           text
			frame:          ui.rect(item.frame.x + f64(leading) * space, item.frame.y,
				item.frame.width, item.frame.height)
			rendered_start: original.source_start + start
			rendered_end:   original.source_start + end
		}
	}
	mut lines := layout.lines.clone()
	for i, line in lines {
		original := projection.find(line.rendered_start) or { continue }
		lines[i] = ui.TextViewLine{
			...line
			rendered_start: original.source_start + original.local_offset(line.rendered_start)
			rendered_end:   original.source_start + original.local_offset(line.rendered_end)
		}
	}
	return ui.TextViewLayout{ ...layout, document: doc, items: items, lines: lines }
}

fn code_layout_space_width(size f64, family string) f64 {
	style := ui.TextStyle{ size: size, font_family: family }
	return ui.measure_text_width('n n', style) - ui.measure_text_width('nn', style)
}
