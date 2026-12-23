module main

import rand
import strings
import ui
import vmarkdown

const field_prefix = '<!-- vmd-d1:'
const field_link = '#vmd-ref-'

struct DocMarker {
	start  int
	end    int
	kind   string
	id     string
	number string
}

struct DocTarget {
	start  int
	line   int
	body   int
	level  int
	kind   string
	id     string
	number string
	title  string
}

struct DocIndex {
mut:
	targets   []DocTarget
	markers   []DocMarker
	toc       ?DocMarker
	notes     int
	numbering bool
}

fn doc_marker(kind string, id string, number string) string {
	return field_prefix + kind + ':' + id + ':' + number + ' -->'
}

fn parse_doc_marker(raw string) ?DocMarker {
	if !raw.starts_with(field_prefix) || !raw.ends_with(' -->') || raw.len > 160 { return none }
	parts := raw[field_prefix.len..raw.len - 4].split(':')
	if parts.len != 3 || parts[0] !in ['h', 'title', 'fig', 'table', 'eq', 'end', 'toc', 'stop',
		'notes', 'lists'] || parts[1].len == 0 || !parts[1].bytes().all(it.is_alnum()) || !parts[2].bytes().all(it.is_digit() || it == `.`) {
		return none
	}
	return DocMarker{ kind: parts[0], id: parts[1], number: parts[2] }
}

fn doc_id() string { return rand.uuid_v4().replace('-', '') }

fn doc_prefix(kind string, number string) string {
	if number == '' { return '' }
	return match kind {
		'fig' { '图 ' + number + '　' }
		'table' { '表 ' + number + '　' }
		'eq' { '公式 ' + number + '　' }
		'end' { '尾注 ' + number + '　' }
		else { number + '　' }
	}
}

fn doc_ast(source string) !vmarkdown.Document {
	return vmarkdown.parse_with_limits(source, vmarkdown.ParseOptions{ ...desktop_parse_options, no_html_blocks: false, no_html_spans: false }, desktop_preview_limits)!
}

fn doc_index(source string, ast vmarkdown.Document) !DocIndex {
	mut idx := DocIndex{ notes: source.len }
	mut ids := map[string]bool{}
	mut by_line := map[int]DocMarker{}
	for visit in ast.find_all(.raw_html_block) {
		if visit.depth != 1 || !visit.span.is_valid() { continue }
		at := visit.span.start
		raw := source[at..visit.span.end].trim_right(' \r\n\t')
		m := parse_doc_marker(raw) or { continue }
		marker := DocMarker{ ...m, start: at, end: at + raw.len }
		if markdown_line_start(source, at) != at { continue }
		idx.markers << marker
		match m.kind {
			'toc' {
				if idx.toc != none { return error('重复的目录 / Duplicate contents') }
				idx.toc = marker
			}
			'notes' { idx.notes = at }
			'stop', 'lists' {}
			else {
				if m.id in ids { return error('重复的引用标识 / Duplicate bookmark') }
				ids[m.id] = true
				mut next := marker.end
				for next < source.len && source[next] in [`\r`, `\n`, ` `, `\t`] { next++ }
				by_line[markdown_line_start(source, next)] = marker
				if m.kind == 'h' { idx.numbering = true }
			}
		}
	}
	for visit in ast.find_all(.heading) {
		if visit.depth != 1 || !visit.span.is_valid() { continue }
		node := visit.node as vmarkdown.HeadingNode
		line := markdown_line_start(source, visit.span.start)
		m := by_line[line] or { DocMarker{ start: line, kind: 'title' } }
		if m.kind !in ['h', 'title'] {
			return error('无效的标题标识 / Invalid heading marker')
		}
		mut body := line
		for body < source.len && source[body] in [` `, `\t`] { body++ }
		for body < source.len && source[body] == `#` { body++ }
		for body < source.len && source[body] in [` `, `\t`] { body++ }
		prefix := doc_prefix(m.kind, m.number)
		title := vmarkdown.Document{ children: [vmarkdown.BlockNode(node)] }.to_text().trim_space()
		if !source[body..].starts_with(prefix) {
			return error('标题编号已被手工修改 / Edited heading number')
		}
		idx.targets << DocTarget{m.start, line, body, node.level, m.kind, m.id, m.number, title.trim_string_left(prefix).fields().join(' ')}
	}
	for visit in ast.find_all(.paragraph) {
		if visit.depth != 1 || !visit.span.is_valid() { continue }
		line := markdown_line_start(source, visit.span.start)
		m := by_line[line] or { continue }
		if m.kind !in ['fig', 'table', 'eq', 'end'] { continue }
		prefix := doc_prefix(m.kind, m.number)
		if !source[line..].starts_with(prefix) {
			return error('题注编号已被手工修改 / Edited caption number')
		}
		node := visit.node as vmarkdown.ParagraphNode
		label := vmarkdown.Document{ children: [vmarkdown.BlockNode(node)] }.to_text().trim_space()
		idx.targets << DocTarget{m.start, line, line, 0, m.kind, m.id, m.number, label.trim_string_left(prefix).fields().join(' ')}
	}
	idx.targets.sort(a.line < b.line)
	return idx
}

fn structure_edits(source string, caret int, edits []VisualChange) !(string, int) {
	mut changes := edits.clone()
	changes.sort(a.start < b.start)
	mut result := strings.new_builder(source.len)
	mut offset := 0
	mut next := caret
	for change in changes {
		if change.start >= offset && change.end <= source.len && change.start <= change.end && source[change.start..change.end] == change.text {
			continue
		}
		if change.start < offset || change.end > source.len || change.end < change.start {
			return error('重叠的域 / Overlapping fields')
		}
		result.write_string(source[offset..change.start])
		result.write_string(change.text)
		if caret >= change.end {
			next += change.text.len - (change.end - change.start)
		} else if caret >= change.start {
			next = result.len
		}
		offset = change.end
		if result.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	}
	result.write_string(source[offset..])
	return result.str(), next
}

fn doc_contents(source string, idx DocIndex, nl string, rows []string, figures []string, tables []string, flags string, zh bool) !VisualChange {
	mut start := 0
	mut end := 0
	mut chinese := zh
	if toc := idx.toc {
		stop := idx.markers.filter(it.kind == 'stop' && it.start > toc.end)
		if stop.len != 1 || review_digest(source[toc.end..stop[0].start].replace('\r\n', '\n')) != toc.id {
			return error('目录已被手工修改，请先检查源码 / Contents edited manually')
		}
		start = toc.start
		end = stop[0].end
		chinese = source[toc.end..end].contains('**目录**') || source[toc.end..end].contains('**图目录**') || source[toc.end..end].contains('**表目录**')
	}
	mut parts := []string{}
	names := if chinese {
		['目录', '图目录', '表目录']
	} else {
		['Contents', 'List of Figures', 'List of Tables']
	}
	for i, entries in [rows, figures, tables] {
		if flags.contains((i + 1).str()) {
			parts << '**' + names[i] + '**' + nl + nl + entries.join('  ' + nl)
		}
	}
	body := nl + nl + parts.join(nl + nl) + nl + nl
	mark := doc_marker('toc', review_digest(body.replace('\r\n', '\n')), flags)
	return VisualChange{start, end, mark + body + doc_marker('stop', 'toc', '') + if end == 0 {
		nl + nl
	} else {
		''
	}}
}

fn doc_link(label string, id string) string {
	return '[' + escape_visual_literal(label, false) + '](' + field_link + id + ')'
}

// Recompute numbers and dependent links in one source transaction. "on" and
// "off" change numbering; "bind" gives previously unmarked headings stable IDs.
fn refresh_fields(source string, caret int, command string, zh bool) !(string, int) {
	if command == '' && !source.contains(field_prefix) && !source.contains(field_link) {
		return source, caret
	}
	ast := doc_ast(source)!
	idx := doc_index(source, ast)!
	nl := markdown_newline(source, 0)
	numbered := command == 'on' || (idx.numbering && command != 'off')
	mut flags := if old := idx.toc {
		if old.number == '' { '1' } else { old.number }
	} else {
		''
	}
	for i, name in ['toc', 'figures', 'tables'] {
		if command == name && !flags.contains((i + 1).str()) { flags += (i + 1).str() }
	}
	toc := flags != ''
	mut figures := []string{}
	mut tables := []string{}
	mut counts := []int{}
	mut levels := []int{}
	mut serial := map[string]int{}
	mut labels := map[string]string{}
	mut edits := []VisualChange{}
	mut rows := []string{}
	if command == 'lists' || idx.markers.any(it.kind == 'lists') {
		edits << list_number_edits(source, ast, command == 'lists', idx.markers)
	}
	for target in idx.targets {
		mut kind := target.kind
		mut number := ''
		if target.level > 0 {
			if !numbered && !toc && command != 'bind' && target.id == '' { continue }
			kind = if numbered { 'h' } else { 'title' }
			if numbered {
				// A skipped level still occupies one place in the visible
				// hierarchy. H1, H3, H2 therefore yields 1, 1.1, 1.2.
				for levels.len > 0 && levels.last() >= target.level { levels.pop() }
				depth := levels.len
				levels << target.level
				if counts.len == depth {
					counts << 1
				} else {
					counts.trim(depth + 1)
					counts[depth]++
				}
				number = counts.map(it.str()).join('.')
			}
		} else {
			serial[kind]++
			number = serial[kind].str()
		}
		id := if target.id == '' { doc_id() } else { target.id }
		prefix := doc_prefix(kind, number)
		label := prefix + target.title
		labels[id] = if target.level > 0 { label } else { prefix.trim_space().trim_right('　') }
		if target.level > 0 && toc { rows << directory_row(id, label, target.level - 1) }
		if kind == 'fig' { figures << directory_row(id, label, 0) }
		if kind == 'table' { tables << directory_row(id, label, 0) }
		if kind != target.kind || target.number != number || target.id == '' {
			before := source[target.line..target.body]
			edits << VisualChange{target.start, target.body + doc_prefix(target.kind, target.number).len, doc_marker(kind, id, number) + nl + nl + before + prefix}
		}
	}
	mut contents := VisualChange{ start: -1, end: -1, text: '' }
	if toc {
		if rows.len == 0 && command == 'toc' {
			return error('请先创建标题 / Add headings first')
		}
		if (command == 'figures' && figures.len == 0) || (command == 'tables' && tables.len == 0) {
			return error('请先插入对应的题注 / Insert captions first')
		}
		contents = doc_contents(source, idx, nl, rows, figures, tables, flags, zh)!
		if contents.end > 0 { edits << contents }
	}
	for visit in ast.find_all(.link) {
		link := visit.node as vmarkdown.LinkNode
		if !link.url.starts_with(field_link) || !visit.span.is_valid() { continue }
		pos := visit.span.start
		if pos >= contents.start && pos < contents.end { continue }
		id := link.url[field_link.len..]
		if id == '' || !id.bytes().all(it.is_alnum()) { continue }
		left := source[..pos].last_index('[') or { continue }
		close := '](' + link.url + ')'
		right := source.index_after(close, pos) or { continue }
		if right != visit.span.end || right > visual_table_line_end(source, pos) || left + 1 != pos {
			continue
		}
		label := labels[id] or { if zh { '引用目标已删除' } else { 'Missing reference' } }
		edits << VisualChange{left, right + close.len, doc_link(label, id)}
	}
	updated, pos := structure_edits(source, caret, edits)!
	if contents.end == 0 {
		cover:=cover_range(updated)!
		where:=cover.end
		return updated[..where]+contents.text+updated[where..],if pos>=where {pos+contents.text.len}else{pos}
	}
	return updated, pos
}

// Move a complete subtree. Only siblings can exchange positions.
fn chapter_move(source string, from_line int, to_line int, zh bool) !(string, int) {
	idx := doc_index(source, doc_ast(source)!)!
	rows := idx.targets.filter(it.level > 0)
	mut from := -1
	mut to := -1
	for i, row in rows {
		if row.line == from_line { from = i }
		if row.line == to_line { to = i }
	}
	if from < 0 || to < 0 || from == to || rows[from].level != rows[to].level {
		return error('请选择同级标题 / Choose sibling headings')
	}
	a := if from < to { from } else { to }
	b := if from < to { to } else { from }
	level := rows[a].level
	mut mid := b
	for i in a + 1 .. b {
		if rows[i].level < level {
			return error('不能跨父章节移动 / Different parent chapters')
		}
		if from < to && mid == b && rows[i].level == level { mid = i }
	}
	mut end := idx.notes
	for i in b + 1 .. rows.len {
		if rows[i].level <= level {
			end = rows[i].start
			break
		}
	}
	start := rows[a].start
	split := rows[mid].start
	if split >= end || end > source.len { return error('无效章节 / Invalid chapter') }
	mut right := source[split..end]
	nl := markdown_newline(source, start)
	if !right.ends_with(nl + nl) { right += if right.ends_with(nl) { nl } else { nl + nl } }
	next := source[..start] + right + source[start..split] + source[end..]
	caret := start + rows[from].body - rows[from].start + if from < to { right.len } else { 0 }
	return refresh_fields(next, caret, '', zh)
}

fn list_number_edits(source string, ast vmarkdown.Document, all_lists bool, markers []DocMarker) []VisualChange {
	mut edits := []VisualChange{}
	mut groups := map[string]bool{}
	for visit in ast.find_all(.list_item) {
		if !visit.span.is_valid() { continue }
		line := markdown_line_start(source, visit.span.start)
		raw := source[line..visual_table_line_end(source, line)]
		p := markdown_line_prefix(raw)
		if p.marker.len < 2 || !p.marker[0].is_digit() || p.quote != '' { continue }
		group := visit.path.all_before('.items[')
		if group !in groups {
			groups[group] = all_lists || markers.any(it.kind == 'lists' && it.end <= line && source[it.end..line].trim_space() == '')
		}
		if !groups[group] { continue }
		n := visit.path.all_after_last('.items[').all_before(']').int() + 1
		start := line + p.marker_start
		edits << VisualChange{start, start + p.marker.len - 1, n.str()}
	}
	return edits
}

fn (app &Desktop) make_ordered_list() !(string, int) {
	pos := app.format_positions()
	if pos.len == 0 { return error('请选择普通段落 / Select body paragraphs') }
	mut edits := []VisualChange{}
	for i, line in pos {
		if preceding_design(app.source, line) != none {
			return error('请先清除段落格式 / Clear paragraph formatting first')
		}
		nl := markdown_newline(app.source, line)
		prefix := if i == 0 { doc_marker('lists', doc_id(), '') + nl + nl } else { '' }
		edits << VisualChange{line, line, prefix + (i + 1).str() + '. '}
	}
	return structure_edits(app.source, app.source_caret(), edits)
}

fn (app &Desktop) set_heading_level(level int) !(string, int) {
	at := app.source_caret()
	i := app.preview.structure.at(at) or { return error('请将光标放在标题或正文 / Select a heading or paragraph') }
	node := app.preview.structure.nodes[i]
	line := markdown_line_start(app.source, node.span.start)
	end := visual_table_line_end(app.source, line)
	if node.parent >= 0 || node.kind !in [.paragraph, .heading] || node.span.end > end || level !in 1 .. 7 || preceding_design(app.source, line) != none {
		return error('请选择单行正文或标题 / Select one plain paragraph or heading')
	}
	mut body := line
	if node.kind == .heading {
		for body < end && app.source[body] in [` `, `\t`] { body++ }
		if body == end || app.source[body] != `#` {
			return error('请在源码中修改下划线式标题 / Edit Setext headings in Source')
		}
		for body < end && app.source[body] == `#` { body++ }
		for body < end && app.source[body] in [` `, `\t`] { body++ }
	}
	return structure_edits(app.source, at, [VisualChange{line, body, '#'.repeat(level) + ' '}])
}

fn insert_annotation(source string, at int, kind string, text string, zh bool) !(string, int) {
	if text.trim_space() == '' || text.contains_any('\r\n') || at < 0 || at > source.len {
		return error('请输入单行文字 / Enter one line')
	}
	nl := markdown_newline(source, at)
	id := doc_id()
	value := visual_literal(text.trim_space())
	if kind in ['fig', 'table', 'eq'] {
		end := visual_table_line_end(source, at)
		add := nl + nl + doc_marker(kind, id, '') + nl + nl + value
		return refresh_fields(source[..end] + add + source[end..], end + add.len, '', zh)
	}
	idx := doc_index(source, doc_ast(source)!)!
	if at >= idx.notes && idx.notes < source.len {
		return error('请在正文插入注释 / Insert notes in the body')
	}
	start := if idx.notes == source.len { doc_marker('notes', 'bottom', '') + nl + nl } else { '' }
	ref := if kind == 'foot' { '[^vmd' + id + ']' } else { doc_link('尾注', id) }
	note := if kind == 'foot' {
		ref + ': ' + value
	} else {
		doc_marker('end', id, '') + nl + nl + value
	}
	next := source[..at] + ref + source[at..] + nl + nl + start + note + nl
	return refresh_fields(next, at + ref.len, '', zh)
}

fn field_anchors(source string, doc ui.TextViewDocument, mut anchors map[string]ui.TextViewRange, mut positions map[string]int) {
	if !source.contains(field_prefix) { return }
	mut offsets := map[string]int{}
	for frag in preview_html_fragments(source) {
		if !frag.block { continue }
		m := parse_doc_marker(source[frag.span.start..frag.span.end].trim_space()) or { continue }
		if m.kind in ['stop', 'toc', 'notes', 'lists'] { continue }
		mut at := frag.span.end
		for at < source.len && source[at] in [` `, `\t`, `\n`, `\r`] { at++ }
		offsets[m.id] = at
	}
	mut cursor := 0
	for node in doc.root.children {
		if node.source_start >= cursor && node.source_start <= doc.source.len && node.rendered_start >= 0 && node.rendered_end > node.rendered_start {
			gap := doc.source[cursor..node.source_start]
			if pos := gap.last_index(field_prefix) {
				raw := gap[pos..]
				if stop := raw.index(' -->') {
					if marker := parse_doc_marker(raw[..stop + 4]) {
						if at := offsets[marker.id] {
							key := field_link + marker.id
							anchors[key] = ui.TextViewRange{ start: node.rendered_start, end: node.rendered_end }
							positions[key] = at
						}
					}
				}
			}
		}
		cursor = node.source_end
	}
}

struct ChapterDrag {
	index  int
	target int
	y      f64
	source string
}
