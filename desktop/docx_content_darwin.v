module main

import vmarkdown
import voffice

struct WordDocument {
	path     string
	settings string
	allow_orphans bool
	title    string
	zh       bool
mut:
	targets     map[string]int
	images      [][]u8
	media       map[string]int
	media_bytes int
	warnings    []string
	lists       []voffice.List
}

fn (w &WordDocument) resources() voffice.Resources {
	return voffice.Resources{ images: w.images }
}

fn (mut w WordDocument) warn(message string) {
	if w.warnings.len < 10 && message !in w.warnings { w.warnings << message }
}

fn word_run(text string, style string) voffice.Run {
	return voffice.Run{ text: text, bold: style.contains('b'), italic: style.contains('i'), strike: style.contains('s'), underline: style.contains('u'), code: style.contains('c'), highlight: style.contains('h'), superscript: style.contains('+'), subscript: style.contains('-') }
}

fn (mut w WordDocument) inline_content(nodes []vmarkdown.InlineNode, base string) []voffice.Run {
	mut out := []voffice.Run{}
	mut style := base
	for n in nodes {
		if n is vmarkdown.RawHtmlInlineNode {
			tag := n.html.to_lower()
			if flag := {
				'<u>':      'u'
				'<strong>': 'b'
				'<del>':    's'
				'<em>':     'i'
				'<code>':   'c'
				'<s>':      's'
				'<b>':      'b'
				'<i>':      'i'
			}[tag.replace('</', '<')] {
				if tag.starts_with('</') {
					if style.len > base.len && style.ends_with(flag) {
						style = style[..style.len - 1]
					}
				} else {
					style += flag
				}
				continue
			}
		}
		match n {
			vmarkdown.TextNode { out << word_run(n.text, style) }
			vmarkdown.SoftBreakNode { out << word_run(' ', style) }
			vmarkdown.HardBreakNode { out << voffice.Run{ kind: .line_break } }
			vmarkdown.StrongNode { out << w.inline_content(n.children, style + 'b') }
			vmarkdown.EmphasisNode { out << w.inline_content(n.children, style + 'i') }
			vmarkdown.UnderlineNode { out << w.inline_content(n.children, style + 'u') }
			vmarkdown.StrikethroughNode {
				out << w.inline_content(n.children, style + 's')
			}
			vmarkdown.CodeSpanNode { out << word_run(n.text, style + 'c') }
			vmarkdown.LatexMathNode { out << word_run(n.content, style + 'c') }
			vmarkdown.InlineStyleNode {
				extra := match n.kind {
					.highlight { 'h' }
					.superscript { '+' }
					.subscript { '-' }
					.insertion { 'u' }
					.spoiler { '' }
				}
				out << w.inline_content(n.children, style + extra)
			}
			vmarkdown.LinkNode {
				url := n.url
				if url.starts_with(field_link) || url.starts_with(page_link) {
					id := publication_target(url).trim_string_left(field_link)
					label := vmarkdown.Document{ children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{ children: n.text })] }.to_text()
					if target := w.targets[id] {
						out << voffice.Run{ kind: if url.starts_with(page_link) {
							voffice.RunKind.page_reference
						} else {
							voffice.RunKind.reference
						}, target: target, text: if url.starts_with(page_link) {
							'…'
						} else {
							label
						} }
					} else {
						w.warn(if w.zh {
							'交叉引用目标缺失'
						} else {
							'Missing reference target'
						})
						out << word_run(label, style)
					}
				} else if voffice.valid_link(url) {
					for run in w.inline_content(n.text, style + 'u') {
						out << voffice.Run{ ...run, link: url }
					}
				} else {
					w.warn(if w.zh {
						'内部引用和本地链接保留为文字'
					} else {
						'Internal references and local links become text'
					})
					out << w.inline_content(n.text, style)
				}
			}
			vmarkdown.WikiLinkNode { out << w.inline_content(n.text, style) }
			vmarkdown.ImageNode {
				alt := vmarkdown.Document{ children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{ children: n.alt })] }.to_text()
				out << w.image(LocalObject{ url: n.url, body: alt })
			}
			vmarkdown.FootnoteReferenceNode {
				out << word_run('[${n.number}]', style + '+')
			}
			vmarkdown.RawHtmlInlineNode {
				if run := w.html_run(n.html) { out << run }
			}
		}
	}
	return out
}

fn (mut w WordDocument) html_run(raw string) ?voffice.Run {
	tag := raw.trim_space()
	if tag == page_break_marker || parse_section(tag) != none {
		return voffice.Run{ kind: .page_break }
	}
	if tag.starts_with('<!--') && tag.ends_with('-->') { return none }
	if tag in ['<br>', '<br/>', '<br />'] { return voffice.Run{ kind: .line_break } }
	if img := editable_image(tag, 0) { return w.image(img) }
	w.warn(if w.zh {
		'未识别的 HTML 以源码显示'
	} else {
		'Unsupported HTML appears as source text'
	})
	return word_run(raw, '')
}

fn (mut w WordDocument) table(t vmarkdown.TableNode) voffice.Block {
	mut rows := []voffice.Row{}
	for group, source in [t.head, t.body] {
		for row in source {
			mut cells := []voffice.Cell{}
			for cell in row.cells {
				align := match cell.alignment {
					.center { voffice.Alignment.center }
					.right { voffice.Alignment.right }
					else { voffice.Alignment.left }
				}
				cells << voffice.Cell{ alignment: align, runs: w.inline_content(cell.children, '') }
			}
			rows << voffice.Row{ header: group == 0, cells: cells }
		}
	}
	return voffice.Block{ kind: .table, rows: rows }
}

fn (mut w WordDocument) list(n vmarkdown.ListNode, depth int) []voffice.Block {
	w.lists << voffice.List{ ordered: n.is_ordered, start: n.start, depth: depth }
	id := w.lists.len
	mut out := []voffice.Block{}
	for item in n.items {
		mut runs := []voffice.Run{}
		if item.is_task { runs << word_run(if item.checked { '☑ ' } else { '☐ ' }, '') }
		mut at := 0
		if item.children.len > 0 && item.children[0] is vmarkdown.ParagraphNode {
			p := item.children[0] as vmarkdown.ParagraphNode
			runs << w.inline_content(p.children, '')
			at = 1
		}
		out << voffice.Block{ kind: .list_item, list_id: id, runs: runs }
		out << w.blocks(item.children[at..], depth + 1)
	}
	return out
}

fn (mut w WordDocument) blocks(nodes []vmarkdown.BlockNode, depth int) []voffice.Block {
	mut out := []voffice.Block{}
	for n in nodes {
		match n {
			vmarkdown.HeadingNode {
				out << voffice.Block{ kind: .heading, level: n.level, runs: w.inline_content(n.children, '') }
			}
			vmarkdown.ParagraphNode {
				out << voffice.Block{ runs: w.inline_content(n.children, '') }
			}
			vmarkdown.BlockquoteNode, vmarkdown.AdmonitionNode {
				out << w.blocks(n.children, depth)
			}
			vmarkdown.CodeBlockNode { out << voffice.Block{ runs: [word_run(n.content, 'c')] } }
			vmarkdown.HorizontalRuleNode { out << voffice.Block{ kind: .rule } }
			vmarkdown.ListNode { out << w.list(n, depth) }
			vmarkdown.TableNode { out << w.table(n) }
			vmarkdown.RawHtmlBlockNode {
				if run := w.html_run(n.html) { out << voffice.Block{ runs: [run] } }
			}
			vmarkdown.FootnoteDefinitionNode {
				mut runs := [word_run('[${n.number}] ', '')]
				runs << w.inline_content(n.children, '')
				out << voffice.Block{ runs: runs }
			}
			vmarkdown.MetaNode, vmarkdown.BlankLinesNode {}
		}
	}
	return out
}
