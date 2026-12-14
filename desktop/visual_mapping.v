module main

import ui

struct VisualBlock {
	range       ui.TextViewRange
	kind        ui.TextViewNodeKind
	spans       []ui.TextViewSpan // Markdown source bytes paired with preview bytes
	code_prefix string
	fenced_code bool
	fence_end   int = -1
	fence_start int = -1
	html_text   bool
}

// Match the Markdown tree first. For inline HTML accepted by preview, use
// TextView's HTML-aware source spans when its text and block boundaries agree.
fn visual_blocks(markdown ui.TextViewDocument, rendered ui.TextViewDocument, inline_markup ui.TextViewDocument, mut empty_items map[int]EmptyEditTarget) []VisualBlock {
	mut blocks := []VisualBlock{}
	mut inline_nodes := map[int]ui.TextViewNode{}
	collect_visual_inline_nodes(inline_markup.root, mut inline_nodes)
	pair_visual_blocks(markdown.root, rendered.root, markdown, rendered, inline_markup,
		inline_nodes, mut blocks, mut empty_items)
	return blocks
}

fn collect_visual_inline_nodes(node ui.TextViewNode, mut nodes map[int]ui.TextViewNode) {
	if node.kind in [.paragraph, .heading, .table_cell] {
		nodes[node.source_start] = node
	} else if node.kind != .html_block {
		for child in node.children {
			collect_visual_inline_nodes(child, mut nodes)
		}
	}
}

fn pair_visual_blocks(a ui.TextViewNode, b ui.TextViewNode, markdown ui.TextViewDocument, rendered ui.TextViewDocument, inline_markup ui.TextViewDocument, inline_nodes map[int]ui.TextViewNode, mut blocks []VisualBlock, mut empty_items map[int]EmptyEditTarget) {
	if a.kind != b.kind {
		return
	}
	if a.kind == .list_item && a.children.len == 0 && b.children.len == 0 {
		empty_items[b.source_start] = EmptyEditTarget{ offset: a.source_start, kind: .list_item }
	}
	if a.kind in [.paragraph, .heading, .table_cell, .code_block] {
		if a.rendered_end <= a.rendered_start || b.rendered_end <= b.rendered_start
			|| a.kind == .heading && a.level != b.level {
			return
		}
		matches := markdown.text[a.rendered_start..a.rendered_end] == rendered.text[b.rendered_start..b.rendered_end]
		if a.kind == .code_block {
			if !matches {
				return
			}
			spans := code_edit_spans(a, b, markdown.source)
			if spans.len > 0 {
				start := a.children[0].source_start
				line_start := markdown_line_start(markdown.source, start)
				blocks << VisualBlock{
					range:       ui.TextViewRange{ start: b.rendered_start, end: b.rendered_end }
					kind:        .code_block
					spans:       spans
					code_prefix: markdown.source[line_start..start]
					fenced_code: a.fenced
					fence_end:   visual_closed_fence(markdown.source, a)
					fence_start: if a.fenced { a.source_start } else { -1 }
				}
			}
			return
		}
		range := ui.TextViewRange{ start: b.rendered_start, end: b.rendered_end }
		if matches {
			if block := mapped_visual_block(a, range, markdown.spans, 0) {
				blocks << block
			}
		} else if candidate := inline_nodes[a.source_start] {
			if candidate.source_end == a.source_end && candidate.kind == a.kind
				&& inline_markup.text[candidate.rendered_start..candidate.rendered_end] == rendered.text[range.start..range.end] {
				if block := mapped_visual_block(candidate, range, inline_markup.spans, 0) {
					blocks << block
				}
			}
		}
		return
	}
	// HTML adds a section at the end for footnote definitions. At each level
	// align the common prefix, so an unmatched structure never shifts later blocks.
	for i, child in a.children {
		other := b.children[i] or { break }
		if child.kind != other.kind {
			break
		}
		if a.kind == .table_row && child.rendered_start == child.rendered_end
			&& other.rendered_start == other.rendered_end {
			if offset := empty_table_cell_offset(markdown.source[a.source_start..a.source_end].trim_right('\r'), i) {
				empty_items[other.source_start] = EmptyEditTarget{ offset: a.source_start + offset, kind: .table_cell }
			}
		}
		pair_visual_blocks(child, other, markdown, rendered, inline_markup, inline_nodes, mut blocks,
			mut empty_items)
	}
}

fn mapped_visual_block(node ui.TextViewNode, range ui.TextViewRange, source_spans []ui.TextViewSpan, source_start int) ?VisualBlock {
	mut spans := []ui.TextViewSpan{}
	delta := range.start - node.rendered_start
	first := first_visual_span(source_spans, node.rendered_start)
	for span in source_spans[first..] {
		if span.rendered_start >= node.rendered_end {
			break
		}
		if span.rendered_start >= node.rendered_start && span.rendered_end <= node.rendered_end {
			spans << ui.TextViewSpan{
				...span
				rendered_start: span.rendered_start + delta
				rendered_end:   span.rendered_end + delta
				source_start:   span.source_start + source_start
				source_end:     span.source_end + source_start
			}
		}
	}
	if spans.len == 0 {
		return none
	}
	return VisualBlock{ range: range, kind: node.kind, spans: spans }
}

// A citation can also live in a raw HTML paragraph. Its editable text must
// map to the original HTML, and the accepted preview must have the same text.
fn visual_html_citation(raw string, source_start int, rendered ui.TextViewDocument, html_start int, html_end int) ?VisualBlock {
	if !raw.to_lower().contains('<cite') {
		return none
	}
	original := ui.text_view_html(raw)
	node := original.root.children[0] or { return none }
	range := rendered.range_for_source(html_start, html_end)?
	if original.root.children.len != 1 || node.kind != .paragraph
		|| original.text != rendered.text[range.start..range.end] {
		return none
	}
	block := mapped_visual_block(node, range, original.spans, source_start)?
	return VisualBlock{ ...block, html_text: true }
}

fn code_edit_spans(markdown ui.TextViewNode, rendered ui.TextViewNode, source string) []ui.TextViewSpan {
	if markdown.children.len != rendered.children.len {
		return []
	}
	mut spans := []ui.TextViewSpan{}
	for i, line in markdown.children {
		if line.source_start < 0 || line.source_end < line.source_start || line.source_end > source.len
			|| source[line.source_start..line.source_end] != line.text {
			return []
		}
		row := rendered.children[i]
		if i > 0 {
			previous := markdown.children[i - 1]
			// Each rendered newline maps to the complete source separator,
			// including CRLF and any container indentation on the next line.
			spans << ui.TextViewSpan{
				rendered_start: row.rendered_start - 1
				rendered_end:   row.rendered_start
				source_start:   previous.source_end
				source_end:     line.source_start
				verbatim:       line.source_start - previous.source_end == 1
			}
		}
		if line.text != '' {
			spans << ui.TextViewSpan{
				rendered_start: row.rendered_start
				rendered_end:   row.rendered_end
				source_start:   line.source_start
				source_end:     line.source_end
				verbatim:       true
			}
		}
	}
	return spans
}

fn (block VisualBlock) source_position(rendered int) int {
	for span in block.spans {
		if rendered <= span.rendered_end {
			return span_source_position(span, rendered)
		}
	}
	return block.spans.last().source_end
}

// At a formatting boundary, a click on the following run or the start
// of a selection belongs after that run's opening Markdown delimiters.
fn (block VisualBlock) source_position_after_boundary(rendered int) int {
	if span := block.spans[first_visual_span(block.spans, rendered)] {
		return span_source_position(span, rendered)
	}
	return block.spans.last().source_end
}

fn span_source_position(span ui.TextViewSpan, rendered int) int {
	if rendered <= span.rendered_start {
		return span.source_start
	}
	if rendered >= span.rendered_end {
		return span.source_end
	}
	return if span.verbatim {
		span.source_start + rendered - span.rendered_start
	} else {
		span.source_start
	}
}

fn (block VisualBlock) rendered_position(source int) int {
	for span in block.spans {
		if source <= span.source_start {
			return span.rendered_start
		}
		if source < span.source_end {
			return if span.verbatim {
				span.rendered_start + source - span.source_start
			} else {
				span.rendered_start
			}
		}
	}
	return block.range.end
}

fn byte_offset(text string, index int) int {
	mut n := 0
	for i, ch in text {
		if ch & 0xc0 != 0x80 {
			if n >= index {
				return i
			}
			n++
		}
	}
	return text.len
}

fn clamp_index(i int, limit int) int {
	return if i < 0 {
		0
	} else if i > limit {
		limit
	} else {
		i
	}
}

struct VisualChange {
	start int
	end   int
	text  string
}

// Compare at rune boundaries. The caret breaks ties when typing next to
// identical characters on opposite sides of a Markdown delimiter.
fn visual_change(before string, after string, caret int) VisualChange {
	old := before.runes()
	new := after.runes()
	mut start := 0
	for start < old.len && start < new.len && start < caret && old[start] == new[start] {
		start++
	}
	mut end := 0
	for end < old.len - start && end < new.len - start
		&& old[old.len - end - 1] == new[new.len - end - 1] {
		end++
	}
	return VisualChange{
		start: byte_offset(before, start)
		end:   byte_offset(before, old.len - end)
		text:  new[start..new.len - end].string()
	}
}

fn (block VisualBlock) source_change(change VisualChange, source_caret ...int) ?VisualChange {
	begin := block.range.start + change.start
	end := block.range.start + change.end
	if begin == end {
		// One rendered boundary can have a source position on either side
		// of an inline tag. Keep the side the caret was placed on.
		right := block.source_position_after_boundary(begin)
		position := if source_caret.len > 0 && source_caret[0] == right {
			right
		} else {
			block.source_position(begin)
		}
		return VisualChange{
			start: position
			end:   position
			text:  change.text
		}
	}
	mut first := -1
	mut last := -1
	mut seen := begin
	for span in block.spans {
		if span.rendered_end <= begin || span.rendered_start >= end {
			continue
		}
		if span.rendered_start > seen || (last >= 0 && last != span.source_start) {
			return none
		}
		if !span.verbatim && (begin > span.rendered_start || end < span.rendered_end) {
			return none
		}
		if first == -1 {
			first = span_source_position(span, begin)
		}
		last = span_source_position(span, end)
		seen = span.rendered_end
	}
	if first < 0 || seen < end {
		return none
	}
	return VisualChange{first, last, change.text}
}

fn visual_literal(text string) string {
	return escape_visual_literal(text, true)
}

fn escape_visual_literal(text string, escape_periods bool) string {
	mut out := []u8{cap: text.len}
	for ch in text {
		if ch in [`\\`, `*`, `_`, `[`, `]`, `<`, `>`, `#`, `&`, `~`, `|`, `!`, `-`, `+`, `)`, `=`,
			u8(96)] || (escape_periods && ch == `.`) {
			out << `\\`
		}
		out << ch
	}
	return out.bytestr()
}

fn block_at_rendered(blocks []VisualBlock, start int, end int) ?int {
	mut low := 0
	mut high := blocks.len
	for low < high {
		mid := low + (high - low) / 2
		if blocks[mid].range.end <= start {
			low = mid + 1
		} else {
			high = mid
		}
	}
	if low < blocks.len && blocks[low].range.start <= start && end <= blocks[low].range.end {
		return low
	}
	return none
}

fn first_visual_span(spans []ui.TextViewSpan, offset int) int {
	mut low := 0
	mut high := spans.len
	for low < high {
		mid := low + (high - low) / 2
		if spans[mid].rendered_end <= offset {
			low = mid + 1
		} else {
			high = mid
		}
	}
	return low
}
