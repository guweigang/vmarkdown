module main

import vmarkdown
import ui

const object_labels = {
	'image': '图片'
	'link': '链接'
	'table': '表格'
	'code_block': '代码块'
	'math': '数学公式'
	'footnote': '脚注'
	'quote': '引用块'
	'list': '列表'
	'task': '任务项'
	'paragraph': '段落'
	'all': '文稿对象'
}

struct ObjectRecord {
	at int
	kind string
	label string
}

fn object_resource_label(label string, url string) string {
	name := if url.starts_with('data:') { '内嵌资源' } else {
		url.all_before('?').all_before('#').trim_right('/').all_after_last('/').all_after_last('\\')
	}
	return [label.trim_space(), name].filter(it != '').join(' · ')
}

fn html_object_records(raw string, at int) []ObjectRecord {
	mut result := []ObjectRecord{}
	mut i := 0
	for i < raw.len {
		start := raw.index_after('<', i) or { break }
		if raw[start..].starts_with('<!--') {
			end := raw.index_after('-->', start + 4) or { break }
			i = end + 3
			continue
		}
		tag := vmarkdown.read_preview_html_tag(raw, start) or {
			i = start + 1
			continue
		}
		i = tag.end
		if tag.closing { continue }
		if tag.name in ['script', 'style', 'template', 'textarea', 'iframe', 'svg'] && !tag.single {
			close := raw.to_lower().index_after('</' + tag.name, i) or { break }
			i = close
			continue
		}
		if tag.name == 'img' {
			result << ObjectRecord{at + start, 'image', object_resource_label(tag.attributes['alt'], tag.attributes['src'])}
		} else if tag.name == 'a' && 'href' in tag.attributes {
			result << ObjectRecord{at + start, 'link', object_resource_label('', tag.attributes['href'])}
		}
	}
	return result
}

fn document_objects(source string, kind string) ![]AgentRow {
	host := MarkdownHost{}
	doc := host.structure(source)!
	empty := macro_empty_images(source, doc)
	mut records := []ObjectRecord{}
	mut output := &records
	doc.walk(fn [source, empty, mut output] (visit vmarkdown.AstVisit) bool {
		n := visit.node
		start := if visit.span.is_valid() { visit.span.start } else { empty[visit.path] or { return true } }
		if start < 0 || start > source.len || visit.span.end > source.len { return true }
		match n {
			vmarkdown.ImageNode {
				label := vmarkdown.Document{ children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{ children: n.alt })] }.to_text()
				output << ObjectRecord{start, 'image', object_resource_label(label, n.url)}
			}
			vmarkdown.LinkNode {
				label := vmarkdown.Document{ children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{ children: n.text })] }.to_text()
				output << ObjectRecord{start, 'link', object_resource_label(label, n.url)}
			}
			vmarkdown.WikiLinkNode { output << ObjectRecord{start, 'link', n.target} }
			vmarkdown.RawHtmlInlineNode { output << html_object_records(n.html, start) }
			vmarkdown.RawHtmlBlockNode { output << html_object_records(n.html, start) }
			vmarkdown.TableNode { output << ObjectRecord{start, 'table', '${n.body.len} × ${n.columns}'} }
			vmarkdown.CodeBlockNode { output << ObjectRecord{start, 'code_block', n.lang + ' ' + n.content.all_before('\n')} }
			vmarkdown.LatexMathNode { output << ObjectRecord{start, 'math', n.content} }
			vmarkdown.FootnoteDefinitionNode { output << ObjectRecord{start, 'footnote', n.label} }
			vmarkdown.ListItemNode {
				if n.is_task { output << ObjectRecord{start, 'task', if n.checked { '☑ ' } else { '☐ ' } + source[start..visit.span.end]} }
			}
			vmarkdown.ListNode { output << ObjectRecord{start, 'list', '${n.items.len} 项'} }
			vmarkdown.BlockquoteNode { output << ObjectRecord{start, 'quote', source[start..visit.span.end]} }
			vmarkdown.ParagraphNode { output << ObjectRecord{start, 'paragraph', vmarkdown.Document{ children: [vmarkdown.BlockNode(n)] }.to_text()} }
			else {}
		}
		return true
	})
	records.sort(a.at < b.at)
	mut rows := []AgentRow{}
	mut line := 1
	mut offset := 0
	for record in records {
		if kind != 'all' && record.kind != kind { continue }
		line += source[offset..record.at].count('\n')
		offset = record.at
		label := agent_clip(record.label.fields().join(' '), 200)
		prefix := if kind == 'all' || label == '' { object_labels[record.kind] + ' ' } else { '' }
		rows << AgentRow{line, prefix + label, 0}
	}
	return rows
}

// Match a unique section and stop at the next peer or ancestor.
fn section_lines(source string, title string) !(int, int) {
	if title == '' { return 1, source.count('\n') + 1 }
	headings := source_headings(source)!
	targets := headings.filter(it.label.to_lower() == title.to_lower())
	if targets.len != 1 { return error('请指定唯一的章节标题 / Specify a unique section title') }
	t := targets[0]
	start := 1 + source[..t.source_offset].count('\n')
	for h in headings {
		if h.source_offset > t.source_offset && h.level <= t.level {
			return start, source[..h.source_offset].count('\n')
		}
	}
	return start, source.count('\n') + 1
}

fn section_evidence(source string, call DocumentCall) ![]AgentRow {
	lines := work_lines(source, ui.TextViewRange{})
	mut result := []AgentRow{}
	names := if call.compare == '' { [call.section] } else { [call.section, call.compare] }
	for title in names {
		first, last := section_lines(source, title)!
		entries := lines.filter(it.line >= first && it.line <= last && it.text.trim_space() != '')
		if entries.len == 0 { return error('章节无可读内容 / Empty section') }
		limit := if names.len > 1 { 4 } else { 8 }
		n := if entries.len < limit { entries.len } else { limit }
		for i in 0 .. n {
			idx := if n == 1 { 0 } else { i * (entries.len - 1) / (n - 1) }
			entry := entries[idx]
			result << AgentRow{entry.line, agent_clip(entry.text, 180), 0}
		}
	}
	return result
}

// Never compute a total from the ranked or sampled question-answer context.
fn calculation_rows(source string, prompt string, call DocumentCall) ![]AgentRow {
	mut out := [AgentRow{0, prompt, 0}]
	if call.scope == 'question' { return out }
	names := if call.compare == '' { [call.section] } else { [call.section, call.compare] }
	lines := work_lines(source, ui.TextViewRange{})
	mut size := 0
	mut count := work_numbers(prompt).len
	for title in names {
		first, last := section_lines(source, title)!
		for raw in source.split('\n')[first - 1..last] {
			if raw.len > 4096 && !raw.trim_space().starts_with('<!--') {
				return error('计算范围内存在超长行，请缩小范围 / Calculation scope includes oversized lines')
			}
		}
		mut found := false
		for row in lines {
			if row.line < first || row.line > last { continue }
			n := work_numbers(row.text).len
			if n == 0 && !row.text.trim_space().starts_with('#') && !row.text.contains('|') { continue }
			if n > 0 { found = true }
			if out.any(it.line == row.line) { return error('章节范围重叠 / Overlapping sections') }
			size += row.text.len
			count += n
			if size > 5500 || count > 80 || out.len > 80 {
				return error('请指定更小的计算范围 / Specify a smaller calculation scope')
			}
			out << AgentRow{row.line, row.text, 0}
		}
		if !found { return error('该范围没有可计算的数值 / No numeric evidence') }
	}
	return out
}
