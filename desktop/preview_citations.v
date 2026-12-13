module main

import ui
import vmarkdown

struct CitationFence {
	span  vmarkdown.SourceSpan
	quote string
}

// Standalone citation tags enclose Markdown blocks in the desktop editor.
// Blank their bytes for Markdown parsing, so the source map still points to
// the real document. The HTML-token pass excludes code and escaped tags.
fn project_block_citations(source string) (string, []vmarkdown.SourceSpan) {
	if !source.contains('<') {
		return source, []vmarkdown.SourceSpan{}
	}
	lower := source.to_lower()
	if !lower.contains('<cite') || !lower.contains('</cite') {
		return source, []vmarkdown.SourceSpan{}
	}
	ast := vmarkdown.parse_with_options(source, vmarkdown.ParseOptions{
		...desktop_parse_options
		no_html_spans: false
	}) or { return source, []vmarkdown.SourceSpan{} }
	raw_blocks := preview_html_fragments(source).filter(it.block)
	mut fences := []CitationFence{}
	mut citations := []vmarkdown.SourceSpan{}
	mut opaque := []string{}
	mut projected := []u8{}
	mut block := 0
	for visit in ast.find_all(.raw_html_inline) {
		span := visit.span
		if !span.is_valid() || span.end > source.len {
			continue
		}
		raw := source[span.start..span.end]
		if !allow_preview_html_inline(raw, mut opaque) {
			continue
		}
		tag := read_preview_html_tag(raw, 0) or { continue }
		if tag.name != 'cite' || tag.single || tag.end != raw.len {
			continue
		}
		start := markdown_line_start(source, span.start)
		end := source.index_after('\n', span.end) or { source.len }
		prefix := markdown_line_prefix(source[start..span.start])
		if prefix.body != span.start - start || prefix.marker != ''
			|| source[span.end..end].trim_space() != '' {
			continue
		}
		for block < raw_blocks.len && raw_blocks[block].span.end <= span.start {
			block++
		}
		if !tag.closing {
			if enclosing := raw_blocks[block] {
				// Leave citations within raw HTML in the existing HTML pipeline.
				if enclosing.span.start < start && span.start < enclosing.span.end && fences.len == 0 {
					continue
				}
			}
			fences << CitationFence{ span: span, quote: prefix.quote }
			continue
		}
		opening := fences[fences.len - 1] or { continue }
		if opening.quote != prefix.quote {
			continue
		}
		fences.pop()
		if projected.len == 0 {
			projected = source.bytes().clone()
		}
		for i in opening.span.start .. opening.span.end {
			projected[i] = u8(32)
		}
		for i in span.start .. span.end {
			projected[i] = u8(32)
		}
		citations << vmarkdown.SourceSpan{ start: opening.span.end, end: span.start }
	}
	return if projected.len > 0 { projected.bytestr() } else { source }, citations
}

fn style_block_citations(root ui.TextViewNode, blocks []VisualBlock, citations []vmarkdown.SourceSpan) ui.TextViewNode {
	mut ranges := map[int]int{}
	for block in blocks {
		if block.kind != .code_block && citations.any(block.spans[0].source_start >= it.start
			&& block.spans.last().source_end <= it.end) {
			ranges[block.range.start] = block.range.end
		}
	}
	return emphasize_citation_nodes(root, ranges)
}

fn emphasize_citation_nodes(node ui.TextViewNode, ranges map[int]int) ui.TextViewNode {
	if node.kind in [.paragraph, .heading, .table_cell] && node.rendered_end > node.rendered_start
		&& ranges[node.rendered_start] == node.rendered_end {
		return ui.TextViewNode{
			...node
			children: [ui.TextViewNode{
				kind:           .emphasis
				children:       node.children
				rendered_start: node.rendered_start
				rendered_end:   node.rendered_end
			}]
		}
	}
	if node.children.len == 0 {
		return node
	}
	return ui.TextViewNode{ ...node, children: node.children.map(emphasize_citation_nodes(it, ranges)) }
}
