module vmarkdown

import encoding.html

pub const reading_options = ParseOptions{ admonitions: true, footnotes: true }

// Resource references and byte offsets stay local. Only the resolved display
// blocks can be sent to the sharing service.
pub struct ReadingBlock {
pub:
	kind string
	text string     @[omitempty]
	rows [][]string @[omitempty]
}

pub struct Reading {
pub mut:
	speaker_notes  map[int]string @[skip]
	component_keys map[int]string @[skip]
	blocks         []ReadingBlock
	missing        int
	fields         []ReadingField
}

pub struct ReadingField {
pub:
	block  int
	row    int
	col    int
	text   string
	start  int
	pieces []ReadingPiece
}

pub struct ReadingPiece {
	from int
	to   int
	span SourceSpan
}

// Both inputs are UTF-8 bytes in the projected field. Never extend a selection
// across a skipped delimiter or a generated list marker.
pub fn (field ReadingField) locate(start int, end int) ?SourceSpan {
	if start < 0 || end > field.text.len || start >= end { return none }
	if field.text[start] & 0xc0 == 0x80 || (end < field.text.len && field.text[end] & 0xc0 == 0x80) {
		return none
	}
	mut first := -1
	mut last := -1
	mut pos := start + field.start
	stop := end + field.start
	for p in field.pieces {
		if p.to <= pos { continue }
		if p.from > pos || !p.span.is_valid() { return none }
		until := if p.to < stop { p.to } else { stop }
		linear := p.to - p.from == p.span.len()
		if !linear && (p.from != pos || p.to != until) { return none }
		left := p.span.start + pos - p.from
		if first < 0 {
			first = left
		} else if last != left {
			return none
		}
		last = if linear { left + until - pos } else { p.span.end }
		pos = until
		if pos == stop { return SourceSpan{first, last} }
	}
	return none
}

struct ReadingBuilder {
	presentation bool
	views        map[string]BlockView
	src          string
mut:
	out     Reading
	parts   []string
	pieces  []ReadingPiece
	length  int
	in_cell bool
	opaque  string
	toc     bool
}

fn (mut b ReadingBuilder) append(s string, span SourceSpan) {
	if s == '' { return }
	b.parts << s
	b.pieces << ReadingPiece{b.length, b.length + s.len, span}
	b.length += s.len
}

// Match the parser's decoded punctuation to its original source bytes.
fn (mut b ReadingBuilder) literal(text string, span SourceSpan, decode bool) {
	if !span.is_valid() || span.end > b.src.len {
		b.append(text, SourceSpan{})
		return
	}
	raw := b.src[span.start..span.end]
	if raw == text && (!decode || !text.contains('&')) {
		b.append(text, span)
		return
	}
	mut i := 0
	mut j := 0
	mut run := 0
	for i < raw.len && j < text.len {
		if raw[i] == text[j] && (!decode || raw[i] != 38) {
			i++
			j++
			continue
		}
		b.append(text[run..j], SourceSpan{span.start + i - (j - run), span.start + i})
		start := i
		if decode && raw[i] == 38 && text[j] == 38 {
			mut k := i + 1
			for k < raw.len && k - i < 36 && (raw[k].is_alnum() || raw[k] == 35) { k++ }
			if k < raw.len && raw[k] == 59 && text[j..].starts_with(raw[i..k + 1]) {
				b.append(html.unescape(raw[i..k + 1], all: true), SourceSpan{span.start + i, span.start + k + 1})
				j += k + 1 - i
				i = k + 1
				run = j
				continue
			}
		} else if i + 1 < raw.len && ((raw[i] == 92 && raw[i + 1] == text[j]) || (raw[i] == 13 && raw[i + 1] == 10 && text[j] == 10)) {
			i++
		} else {
			b.append(text[j..], SourceSpan{})
			return
		}
		i++
		b.append(text[j..j + 1], SourceSpan{span.start + start, span.start + i})
		j++
		run = j
	}
	b.append(text[run..j], SourceSpan{span.start + i - (j - run), span.start + i})
	if j < text.len { b.append(text[j..], SourceSpan{}) }
}

fn (mut b ReadingBuilder) finish(kind string, row int, col int) string {
	raw := b.parts.join('')
	text := if kind == 'pre' { raw } else { raw.trim_space() }
	if text != '' {
		b.out.fields << ReadingField{b.out.blocks.len, row, col, text, if kind == 'pre' {
			0
		} else {
			raw.len - raw.trim_left(' \t\n\r').len
		}, b.pieces.clone()}
		if row < 0 { b.out.blocks << ReadingBlock{ kind: kind, text: text } }
	}
	b.parts.clear()
	b.pieces.clear()
	b.length = 0
	return text
}

fn (mut b ReadingBuilder) image(url string, kind string) {
	if b.in_cell {
		b.out.missing++
		b.append('〔图片未包含〕', SourceSpan{})
		return
	}
	b.finish(kind, -1, -1)
	b.out.blocks << ReadingBlock{ kind: 'img', text: url }
}

fn (mut b ReadingBuilder) raw(content string, span SourceSpan, kind string) ! {
	raw := if span.is_valid() && span.end <= b.src.len {
		b.src[span.start..span.end]
	} else {
		content
	}
	mut i := 0
	for i < raw.len {
		if raw[i..].starts_with('<!--') {
			stop := raw.index_after('-->', i + 4) or { return error('未闭合的 HTML 注释') }
			tag := raw[i..stop + 3]
			if b.presentation && !b.toc && b.opaque == '' && tag.starts_with('<!-- speaker:') && b.out.blocks.len > 0 {
				at := b.out.blocks.len - 1
				note := tag['<!-- speaker:'.len..tag.len - 3].trim_space()
				if note != '' {
					b.out.speaker_notes[at] = (b.out.speaker_notes[at] + '\n' + note).trim_space()
				}
			}
			if tag.starts_with('<!-- vmd-d1:toc:') {
				if b.toc { return error('目录标记重复') }
				b.toc = true
			}
			if tag == '<!-- vmd-d1:stop:toc: -->' { b.toc = false }
			i = stop + 3
			continue
		}
		if raw[i] == 60 {
			tag := read_preview_html_tag(raw, i) or { return error('分享预览无法安全处理此 HTML 标签') }
			i = tag.end
			if b.opaque != '' {
				if tag.closing && tag.name == b.opaque { b.opaque = '' }
				continue
			}
			if b.toc { continue }
			if tag.name in ['script', 'style', 'iframe', 'object', 'template', 'svg', 'textarea',
				'title', 'math', 'xmp'] && !tag.closing && !tag.single {
				b.opaque = tag.name
			}
			if tag.name == 'img' && !tag.closing {
				b.image(html.unescape(tag.attributes['src'], all: true), kind)
			}
			if tag.name == 'br' { b.append('\n', SourceSpan{}) }
			if tag.name in ['p', 'div', 'li', 'tr', 'center'] && !b.in_cell {
				b.finish(kind, -1, -1)
			}
			continue
		}
		next := raw.index_after('<', i) or { raw.len }
		if !b.toc && b.opaque == '' {
			b.literal(raw[i..next], SourceSpan{span.start + i, span.start + next}, true)
		}
		i = next
	}
}

fn (mut b ReadingBuilder) inlines(nodes []InlineNode, kind string) ! {
	for n in nodes {
		if n is RawHtmlInlineNode {
			b.raw(n.html, n.span, kind)!
			continue
		}
		if b.toc || b.opaque != '' { continue }
		match n {
			TextNode { b.literal(n.text, n.span, true) }
			CodeSpanNode { b.literal(n.text, n.span, false) }
			ImageNode { b.image(n.url, kind) }
			LinkNode, WikiLinkNode { b.inlines(n.text, kind)! }
			SoftBreakNode, HardBreakNode { b.append('\n', n.span) }
			StrongNode, EmphasisNode, InlineStyleNode, UnderlineNode, StrikethroughNode {
				b.inlines(n.children, kind)!
			}
			LatexMathNode { b.literal(n.content, n.span, false) }
			FootnoteReferenceNode { b.append('[${n.number}]', SourceSpan{}) }
			else {}
		}
	}
}

fn (mut b ReadingBuilder) walk(nodes []BlockNode, context string) ! {
	for n in nodes {
		if b.out.blocks.len > 3000 { return error('分享内容超过 3000 个区块') }
		if n is RawHtmlBlockNode {
			b.raw(n.html, n.span, context)!
			b.finish(context, -1, -1)
			continue
		}
		if b.toc || b.opaque != '' { continue }
		match n {
			HorizontalRuleNode {
				if b.presentation { b.out.blocks << ReadingBlock{ kind: 'hr' } }
			}
			HeadingNode {
				kind := 'h${n.level}'
				b.inlines(n.children, kind)!
				b.finish(kind, -1, -1)
			}
			ParagraphNode, FootnoteDefinitionNode {
				b.inlines(n.children, context)!
				b.finish(context, -1, -1)
			}
			BlockquoteNode, AdmonitionNode { b.walk(n.children, 'blockquote')! }
			CodeBlockNode {
				if b.views.len > 0 {
					if view := b.views[block_input(n.lang, n.content).key()] {
						if view.valid() {
							// Generated text has no linear mapping to the raw fence.
							if view.typ == 'composition' {
								b.out.component_keys[b.out.blocks.len] = block_input(n.lang, n.content).key()
							}
							b.append(view.summary(), SourceSpan{})
							b.finish('blockquote', -1, -1)
							continue
						}
					}
				}
				b.literal(n.content.trim_string_right('\n'), n.span, false)
				b.finish('pre', -1, -1)
			}
			ListNode {
				for i, item in n.items {
					b.append(if item.is_task {
						if item.checked { '☑ ' } else { '☐ ' }
					} else if n.is_ordered {
						'${n.start + i}. '
					} else {
						'• '
					}, SourceSpan{})
					b.walk(item.children, context)!
					b.finish(context, -1, -1)
				}
			}
			TableNode {
				mut rows := [][]string{}
				b.in_cell = true
				for row in reading_table_rows(n) {
					mut cells := []string{}
					for cell in row.cells {
						b.inlines(cell.children, 'p')!
						cells << b.finish('cell', rows.len, cells.len)
					}
					rows << cells
				}
				b.in_cell = false
				b.out.blocks << ReadingBlock{ kind: 'table', rows: rows }
			}
			else {}
		}
	}
}

fn reading_table_rows(n TableNode) []TableRowNode {
	mut rows := n.head.clone()
	rows << n.body
	return rows
}

pub fn reading_projection(source string) !Reading {
	return reading_with_blocks(source, map[string]BlockView{})
}

pub fn reading_with_blocks(source string, views map[string]BlockView) !Reading {
	return project_reading(source, views, false)
}

pub fn presentation_projection(source string, views map[string]BlockView) !Reading {
	return project_reading(source, views, true)
}

fn project_reading(source string, views map[string]BlockView, presentation bool) !Reading {
	if source.len > 2000000 { return error('文稿过大') }
	mut start := if source.starts_with('\ufeff') { 3 } else { 0 }
	if source[start..].starts_with('---\n') || source[start..].starts_with('---\r\n') {
		mut offset := start
		for line in source[start..].split('\n') {
			if offset > start && line.trim_right('\r') == '---' {
				start = offset + line.len
				break
			}
			offset += line.len + 1
		}
	}
	body := if start > 0 { '\n'.repeat(start) + source[start..] } else { source }
	doc := parse_with_limits(body, reading_options, ParseLimits{ max_input_bytes: 2000000, max_nodes: 120000, max_nesting_depth: 96 })!
	mut b := ReadingBuilder{ src: body, views: views, presentation: presentation }
	b.walk(doc.children, 'p')!
	if b.toc || b.opaque != '' { return error('请先补全文稿中的目录或 HTML 标记') }
	if b.out.blocks.len == 0 || b.out.blocks.len > 3000 {
		return error('可分享内容为空或超过 3000 个区块')
	}
	return b.out
}
