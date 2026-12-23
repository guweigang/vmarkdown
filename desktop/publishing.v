module main

import ui
import math

const first_section_prefix = '<!-- vmd-pub1:'
const page_link = '#vmd-page-'
const directory_link = '#vmd-dir-'
const locked_link = '#vmd-lock-'
const locked_page = '#vmd-static-'

struct PublicationOptions {
	restart     int
	style       int
	facing      bool
	even_header string
	even_footer string
}

fn (d PublicationOptions) valid() bool {
	return d.restart >= 0 && d.restart <= 99999 && d.style in 0 .. 4 && d.even_header.len <= 1500 && d.even_footer.len <= 1500 && !d.even_header.contains_any('\r\n\x00') && !d.even_footer.contains_any('\r\n\x00')
}

fn first_section(raw string) ?SectionDesign {
	if !raw.starts_with(first_section_prefix) { return none }
	return parse_section(section_prefix + raw[first_section_prefix.len..])
}

fn page_number_text(n int, style int) string {
	if style !in [2, 3] || n < 1 || n > 3999 { return n.str() }
	mut left := n
	mut result := ''
	symbols := ['M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I']
	for i, value in [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1] {
		for left >= value {
			result += symbols[i]
			left -= value
		}
	}
	return if style == 2 { result.to_lower() } else { result }
}

fn (s SheetLayout) page_label(index int) string {
	mut start := math.max(1, s.options.initial.int())
	mut style := 1
	for i, n in s.sections {
		if i > index { continue }
		opt := n.design.publication
		if opt.restart > 0 { start = opt.restart - i }
		if opt.style > 0 { style = opt.style }
	}
	return page_number_text(start + index, style)
}

fn publication_target(url string) string {
	for prefix in [page_link, directory_link, locked_link, locked_page] {
		if url.starts_with(prefix) { return field_link + url[prefix.len..] }
	}
	return url
}

fn directory_row(id string, title string, indent int) string {
	return '　'.repeat(indent) + doc_link(title, id) + ' [PAGE](' + directory_link + id + ')'
}

struct PageTarget {
	page int
	x    f64
	y    f64
}

fn page_targets(lay ui.TextViewLayout, pages []PaperPage, anchors map[string]ui.TextViewRange) map[string]PageTarget {
	mut targets := map[string]PageTarget{}
	if pages.len == 0 { return targets }
	for key, r in anchors {
		if r.start < 0 || r.end <= r.start { continue }
		if frame := lay.range_rect(r.start, r.start) {
			i := sheet_index(pages, frame.y)
			targets[key] = PageTarget{i, frame.x, frame.y - pages[i].start}
		}
	}
	return targets
}

fn fill_page_fields(lay ui.TextViewLayout, s SheetLayout, targets map[string]PageTarget) ui.TextViewLayout {
	if !lay.document.links.any(it.starts_with(page_link) || it.starts_with(directory_link)) {
		return lay
	}
	mut items := lay.items.clone()
	mut ends := map[int]f64{}
	for i, item in lay.items {
		if item.line < 0 || item.kind != .text { continue }
		url := lay.document.links[item.link] or { '' }
		if !url.starts_with(page_link) && !url.starts_with(directory_link) {
			ends[item.line] = math.max(ends[item.line], item.text_x + item.advance)
			continue
		}
		label := if target := targets[publication_target(url)] {
			s.page_label(target.page)
		} else {
			'??'
		}
		r := item.frame
		dir := url.starts_with(directory_link)
		st := ui.TextStyle{ size: item.size }
		natural := math.max(1, ui.measure_text_width(label, st))
		width := math.min(natural, if dir {
			math.max(r.width, lay.width - ends[item.line] - 4)
		} else {
			r.width
		})
		x := if dir { lay.width - width } else { item.text_x }
		items[i] = ui.TextViewItem{ ...item, text: label, text_x: x, size: item.size * width / natural, advance: width, frame: ui.rect(x, r.y, width, r.height) }
		if dir {
			start := ends[item.line] + 6
			gap := x - start - 6
			step := math.max(2, ui.measure_text_width('.', st))
			if gap > step * 2 {
				count := int(gap / step)
				items << ui.TextViewItem{ kind: .text, text: '.'.repeat(count), text_x: start, size: item.size, advance: count * step, frame: ui.rect(start, r.y, count * step, r.height), role: .muted, line: item.line, link: item.link }
			}
		}
	}
	return ui.TextViewLayout{ ...lay, items: items }
}

struct ManagedField {
	start  int
	end    int
	prefix string
	id     string
	value  string
	label  string
}

fn managed_fields(source string, zh bool) ![]ManagedField {
	ast := doc_ast(source)!
	idx := doc_index(source, ast)!
	mut fields := []ManagedField{}
	mut names := map[string]string{}
	for row in idx.targets {
		if row.id != '' { names[row.id] = doc_prefix(row.kind, row.number) + row.title }
	}
	mut skip := -1
	if toc := idx.toc {
		for m in idx.markers {
			if m.kind == 'stop' && m.start > toc.end {
				skip = m.end
				break
			}
		}
		fields << ManagedField{ start: toc.end, end: skip, label: if zh {
			'自动目录'
		} else {
			'Directories'
		} }
	}
	for v in ast.find_all(.link) {
		if !v.span.is_valid() || v.span.start < skip { continue }
		link := v.node as vmarkdown.LinkNode
		for prefix in [field_link, page_link, locked_link, locked_page] {
			if !link.url.starts_with(prefix) { continue }
			id := link.url[prefix.len..]
			close := '](' + link.url + ')'
			if id == '' || !id.bytes().all(it.is_alnum()) || v.span.start == 0 || source[v.span.start - 1] != `[` || !source[v.span.end..].starts_with(close) {
				continue
			}
			locked := prefix in [locked_link, locked_page]
			kind := if prefix in [page_link, locked_page] {
				if zh { '页码' } else { 'Page' }
			} else {
				if zh { '引用' } else { 'Reference' }
			}
			name := names[id] or { if zh { '⚠ 目标已删除' } else { '⚠ Missing target' } }
			label := kind + if locked { ' 🔒 · ' + name } else { ' · ' + name }
			fields << ManagedField{v.span.start - 1, v.span.end + close.len, prefix, id, source[v.span.start..v.span.end], label}
			break
		}
	}
	return fields
}

fn (field ManagedField) toggle(value string) !string {
	prefix := match field.prefix {
		page_link { locked_page }
		locked_page { page_link }
		field_link { locked_link }
		locked_link { field_link }
		else { return error('请选择正文引用 / Select a body reference') }
	}
	text := if prefix == page_link { 'PAGE' } else { value }
	return '[' + text + '](' + prefix + field.id + ')'
}

fn section_at(source string, caret int) SectionNote {
	mut current := SectionNote{ start: -1 }
	for n in section_notes(source) {
		if n.ordinal == 0 || n.end <= caret { current = n }
	}
	return current
}

fn set_publication(source string, at int, opt PublicationOptions) !(string, int) {
	if !opt.valid() { return error('请检查页码与页眉页脚 / Invalid page settings') }
	n := section_at(source, at)
	design := SectionDesign{ ...n.design, publication: opt }
	mut comment := design.comment()
	if parse_section(comment) == none {
		return error('页眉页脚过长 / Header or footer too long')
	}
	if n.ordinal == 0 { comment = comment.replace(section_prefix, first_section_prefix) }
	if n.start < 0 {
		nl := markdown_newline(source, 0)
		return structure_edits(source, at, [VisualChange{0, 0, comment + nl + nl}])
	}
	return structure_edits(source, at, [VisualChange{n.start, n.end, comment}])
}
