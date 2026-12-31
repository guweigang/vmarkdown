module main

import math
import vmarkdown
import voffice

fn word_section(prev voffice.Section, design SectionDesign, first bool) voffice.Section {
	pub_opt := design.publication
	return voffice.Section{
		header:      if design.own_header { design.header } else { prev.header }
		footer:      if design.own_footer { design.footer } else { prev.footer }
		facing:      pub_opt.facing
		even_header: pub_opt.even_header
		even_footer: pub_opt.even_footer
		restart:     if first && pub_opt.restart == 0 { prev.restart } else { pub_opt.restart }
		roman:       if pub_opt.style == 0 { prev.roman } else { pub_opt.style }
	}
}

fn word_page(settings string, title string, source string) voffice.Page {
	sheet := sheet_layout(settings, 0)
	opts := sheet.options
	mut first := voffice.Section{ header: opts.header, footer: opts.footer, restart: math.max(1, opts.initial.int()) }
	for note in section_notes(source) {
		if note.ordinal == 0 { first = word_section(first, note.design, true) }
	}
	return voffice.Page{
		width:      int(math.round(sheet.width * 20))
		height:     int(math.round(sheet.height * 20))
		left:       int(math.round(sheet.left * 20))
		top:        int(math.round(sheet.top * 20))
		right:      int(math.round((sheet.width - sheet.left - sheet.body_width) * 20))
		bottom:     int(math.round((sheet.height - sheet.top - sheet.body_height) * 20))
		numbers:    opts.numbers
		hide_first: opts.first != 0
		title:      title
		initial:    first
	}
}

fn word_directories(m DocMarker, zh bool) []voffice.Block {
	names := if zh {
		['目录', '图目录', '表目录']
	} else {
		['Contents', 'List of Figures', 'List of Tables']
	}
	mut result := []voffice.Block{}
	for i, seq in [voffice.Sequence.headings, .figure, .table] {
		if m.number.contains((i + 1).str()) || (i == 0 && m.number == '') {
			result << voffice.Block{ runs: [voffice.Run{ text: names[i], bold: true }] }
			result << voffice.Block{ kind: .directory, sequence: seq }
		}
	}
	return result
}

fn (mut w WordDocument) caption(n vmarkdown.ParagraphNode, t DocTarget) !voffice.Block {
	seq := match t.kind {
		'fig' { voffice.Sequence.figure }
		'table' { voffice.Sequence.table }
		else { voffice.Sequence.equation }
	}
	prefix := doc_prefix(t.kind, t.number)
	mut runs := w.inline_content(n.children, '')
	if runs.len == 0 || !runs[0].text.starts_with(prefix) {
		return error('题注格式已改变 / Invalid caption')
	}
	runs[0] = voffice.Run{ ...runs[0], text: runs[0].text.trim_string_left(prefix) }
	return voffice.Block{ kind: .caption, bookmark: w.targets[t.id], sequence: seq, number: t.number.int(), runs: runs }
}

fn (mut w WordDocument) grid(source string, n vmarkdown.TableNode) !voffice.Block {
	mut spec := GridSpec{}
	if n.span.is_valid() {
		_, stored := grid_metadata(source, markdown_line_start(source, n.span.start))!
		spec = stored
	}
	if spec.rows != 0 && (spec.rows != n.head.len + n.body.len || spec.cols != n.columns) {
		return error('表格尺寸已改变 / Table dimensions changed')
	}
	if spec.formulas.len > 0 {
		w.warn(if w.zh {
			'单元格公式导出为当前值'
		} else {
			'Cell formulas export as current values'
		})
	}
	mut rows := w.table(n).rows.clone()
	for m in spec.spans {
		mut cells := rows[m.r].cells.clone()
		if m.c >= cells.len { return error('表格列缺失 / Missing column') }
		cells[m.c] = voffice.Cell{ ...cells[m.c], across: m.across, down: m.down }
		rows[m.r] = voffice.Row{ ...rows[m.r], cells: cells }
	}
	if spec.rows > 0 && !spec.repeat_head && rows.len > 0 {
		rows[0] = voffice.Row{ ...rows[0], no_repeat: true }
	}
	return voffice.Block{ kind: .table, rows: rows }
}

fn (w &WordDocument) bookmark_pages(source string) !map[int]string {
	app := Desktop{ source: source, path: w.path }
	paper := app.paper_snapshot()!
	mut sheet := sheet_layout(w.settings, 0)
	flow := publication_flow(paper.layout(sheet.print_width, sheet.print_height), sheet.print_height,
		paper.marker, !w.allow_orphans, paper.anchors, ...paper.figure_captions)
	sheet.sections = page_sections(flow.pages, paper.sections)
	targets := page_targets(flow.layout, flow.pages, paper.anchors)
	mut labels := map[int]string{}
	for id, key in w.targets {
		if target := targets[field_link + id] {
			labels[key] = sheet.page_label(target.page)
		}
	}
	return labels
}

fn (mut w WordDocument) render(input string) !voffice.Document {
	source, _ := refresh_fields(input, 0, '', w.zh)!
	ast := doc_ast(source)!
	idx := doc_index(source, ast)!
	page := word_page(w.settings, w.title, source)
	mut current := page.initial
	mut by_line := map[int]DocTarget{}
	for i, t in idx.targets {
		if t.id != '' { w.targets[t.id] = i + 1 }
		by_line[t.line] = t
	}
	mut blocks := []voffice.Block{}
	mut in_toc := false
	for node in ast.children {
		if node is vmarkdown.RawHtmlBlockNode {
			raw := node.html.trim_space()
			if m := parse_doc_marker(raw) {
				if m.kind == 'toc' {
					in_toc = true
					blocks << word_directories(m, source.contains('**目录**') || source.contains('**图目录**') || source.contains('**表目录**'))
				} else if m.kind == 'stop' {
					in_toc = false
				}
				continue
			}
			if design := parse_section(raw) {
				current = word_section(current, design, false)
				blocks << voffice.Block{ kind: .section, layout: current }
				continue
			}
		}
		if in_toc { continue }
		span := node.source_span()
		line := if span.is_valid() { markdown_line_start(source, span.start) } else { -1 }
		target := by_line[line] or { DocTarget{} }
		if node is vmarkdown.TableNode {
			blocks << w.grid(source, node)!
		} else if node is vmarkdown.HeadingNode {
			blocks << voffice.Block{ kind: .heading, level: node.level, bookmark: w.targets[target.id], runs: w.inline_content(node.children, '') }
		} else if node is vmarkdown.ParagraphNode {
			if target.kind in ['fig', 'table', 'eq'] {
				blocks << w.caption(node, target)!
			} else {
				d := preceding_design(source, line) or { ParagraphDesign{} }
				layout := voffice.ParagraphLayout{ left: int(d.left * 20), right: int(d.right * 20), first: int(d.first * 20), before: int(d.before * 20), after: int(d.after * 20), line: int(d.leading * 240) }
				mut runs := w.inline_content(node.children, '')
				if d.size > 0 {
					for i, run in runs {
						runs[i] = voffice.Run{ ...run, size_half_points: int(d.size * 2) }
					}
				}
				blocks << voffice.Block{ bookmark: w.targets[target.id], runs: runs, paragraph: layout }
			}
		} else {
			blocks << w.blocks([node], 0)
		}
	}
	if in_toc { return error('目录缺少结束标记 / Unclosed contents') }
	for i, b in blocks {
		if b.runs.len != 1 || b.runs[0].kind != .image || b.runs[0].wrap == .inline_image {
			continue
		}
		mut at := i + 1
		if at < blocks.len && blocks[at].kind == .caption { at++ }
		if at >= blocks.len || blocks[at].kind != .paragraph || !blocks[at].runs.any(it.kind == .text) || b.runs[0].width * 15 + 1440 > page.width - page.left - page.right {
			blocks[i] = voffice.Block{ ...b, runs: [voffice.Run{ ...b.runs[0], wrap: .inline_image }] }
			w.warn(if w.zh {
				'部分图片缺少环绕空间或锚定正文，已改为独占一行'
			} else {
				'Some pictures have insufficient room or no following text and will be inline'
			})
		}
	}
	if blocks.any(it.kind == .directory) || source.contains(page_link) {
		labels := w.bookmark_pages(source) or { map[int]string{} }
		for i, block in blocks {
			if label := labels[block.bookmark] {
				blocks[i] = voffice.Block{ ...block, page_label: label }
			}
		}
	}
	return voffice.Document{ blocks: blocks, lists: w.lists, page: page }
}
