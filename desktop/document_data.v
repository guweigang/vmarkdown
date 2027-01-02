module main

import encoding.base64
import json2
import vmarkdown

const data_prefix = '<!-- vmd-data1:'

struct DataTarget {
	name   string
	table  string
	row    string
	column string
	before string
	after  string
}

struct DataSchema {
mut:
	types   map[string]string
	targets []DataTarget
}

struct DocumentData {
	source string
	index  BindingIndex
mut:
	design      TemplateDesign
	design_meta VisualChange
	schema      DataSchema
	meta        VisualChange
	paragraphs  []VisualChange
	charts      map[string]int
	refs        map[string]int
	table_cells map[int]VisualTableCell
}

fn data_conflict() IError {
	return error('绑定内容已改变或不唯一，请检查后重新绑定 / Changed or ambiguous binding')
}

fn (host MarkdownHost) document_data(source string) !DocumentData {
	doc := host.structure(source)!
	mut data := DocumentData{ source: source, index: binding_index_from(source, doc, [], {})! }
	for n in doc.children {
		if n is vmarkdown.RawHtmlBlockNode {
			raw := n.html.trim_space()
			if raw.starts_with(design_prefix) {
				payload := layout_payload(raw, design_prefix) or { return data_conflict() }
				if data.design_meta.end != 0 || n.span.start < 0 || !source[n.span.start..].starts_with(raw) {
					return data_conflict()
				}
				data.design_meta = VisualChange{n.span.start, n.span.start + raw.len, raw}
				data.design = json2.decode[TemplateDesign](payload, strict: true)!
			} else if raw.starts_with(data_prefix) {
				payload := layout_payload(raw, data_prefix) or { return data_conflict() }
				if data.meta.end != 0 || n.span.start < 0 || !source[n.span.start..].starts_with(raw) {
					return data_conflict()
				}
				data.meta = VisualChange{n.span.start, n.span.start + raw.len, raw}
				data.schema = json2.decode[DataSchema](payload, strict: true)!
			} else if raw.starts_with('<!-- vmd-var:') && binding_marker(raw) {
				if raw[13..].all_before('=').trim_space() !in data.index.variables {
					return data_conflict()
				}
			}
		} else if n is vmarkdown.ParagraphNode {
			if n.span.start < 0 || n.span.end > source.len || n.span.end <= n.span.start {
				continue
			}
			body := source[n.span.start..n.span.end].trim_right('\r\n')
			data.paragraphs << VisualChange{n.span.start, n.span.start + body.len, body}
		} else if n is vmarkdown.TableNode {
			if n.head.len == 0 || n.head[0].cells.len == 0 { continue }
			mut rows := n.head.clone()
			rows << n.body
			data.table_cells[n.head[0].cells[0].span.start] = VisualTableCell{ rows: rows, columns: n.columns }
		} else if n is vmarkdown.CodeBlockNode {
			refs := binding_refs(n.content) or { continue }
			for ref in refs {
				if ref.starts_with('@var ') { data.refs[ref.all_after(' ')]++ }
				if n.lang == 'mdx-chart' && ref.starts_with('@table ') {
					data.charts[ref.all_after(' ')]++
				}
			}
		}
	}
	for name, kind in data.schema.types {
		if name !in data.index.variables || kind !in ['text', 'number', 'money'] {
			return data_conflict()
		}
	}
	for target in data.schema.targets {
		if target.name !in data.index.variables { return data_conflict() }
	}
	return data
}

fn check_data_value(kind string, value string) ! {
	if value == '' || value.len > 1024 || value.trim_space() != value || value.contains('--') || value.bytes().any(it < 32) {
		return error('请输入有效的单行内容 / Enter a non-empty single line')
	}
	if kind == 'text' { return }
	if kind !in ['number', 'money'] { return data_conflict() }
	number := value.trim_string_left('-')
	parts := number.split('.')
	if parts.len > 2 || parts.any(it == '' || !it.bytes().all(it.is_digit())) || (kind == 'money' && parts.len == 2 && parts[1].len > 2) || grid_number(value) == none {
		return error('请输入数字，金额最多两位小数 / Enter a number, at most two decimals for money')
	}
}

fn (d &DocumentData) paragraph_binding(t DataTarget, value string) !VisualChange {
	body := t.before + value + t.after
	mut start := -1
	for p in d.paragraphs {
		if p.text != body { continue }
		if start >= 0 { return data_conflict() }
		start = p.start + t.before.len
	}
	if start < 0 { return data_conflict() }
	return VisualChange{start, start + value.len, value}
}

fn (d &DocumentData) table_data(name string) !(Grid, []TableSourceLine) {
	table := d.index.tables[name] or { return data_conflict() }
	pos := table.anchor
	cell := d.table_cells[pos] or { return data_conflict() }
	g := read_grid(d.source, pos, cell)!
	if g.spec.spans.len > 0 || grid_has_external_calls(g.spec.formulas) || g.cells.len * g.spec.cols > 8192 {
		return error('仅支持普通表格和内置公式 / Use a regular table with built-in formulas')
	}
	lines := table_source_lines(d.source, pos, cell) or { return data_conflict() }
	return g, lines
}

fn (t DataTarget) coords(g &Grid) !(int, int) {
	if t.row == '' || t.column == '' || g.cells.len < 2 || g.cells[0].filter(it == t.column).len != 1 {
		return data_conflict()
	}
	c := g.cells[0].index(t.column)
	mut r := -1
	for i, row in g.cells {
		if i == 0 || row[0] != t.row { continue }
		if r != -1 { return data_conflict() }
		r = i
	}
	if c < 1 || r < 1 || grid_address(0, c) in g.spec.formulas || grid_address(r, c) in g.spec.formulas || grid_address(r, 0) in g.spec.formulas {
		return data_conflict()
	}
	return r, c
}

fn data_field_change(lines []TableSourceLine, r int, c int, value string) !VisualChange {
	line := lines[table_line_index(r)] or { return data_conflict() }
	span := table_cell_spans(line.text)[c] or { return data_conflict() }
	raw := line.text[span.start..span.end]
	at := line.start + span.start + raw.len - raw.trim_left(' \t').len
	return VisualChange{at, at + raw.trim(' \t').len, value}
}

// Compute every replacement against one immutable snapshot. Never execute plugin formulas.
fn (d &DocumentData) changes(values map[string]string) ![]VisualChange {
	mut edits := []VisualChange{}
	mut groups := map[string][]DataTarget{}
	mut paragraphs := map[string][]VisualChange{}
	for name, value in values {
		old := d.index.variables[name] or { return data_conflict() }
		if old.text == value { continue }
		check_data_value(d.schema.types[name] or { 'text' }, value)!
		edits << VisualChange{old.start, old.end, value}
		for t in d.schema.targets {
			if t.name != name { continue }
			if !data_literal(value) {
				return error('绑定内容不能包含 Markdown 控制符 / Use plain text for bindings')
			}
			if t.table == '' {
				at := d.paragraph_binding(t, old.text)!
				edits << VisualChange{at.start, at.end, value}
				paragraphs[t.before + old.text + t.after] << VisualChange{t.before.len, t.before.len + old.text.len, value}
			} else {
				groups[t.table] << t
			}
		}
	}
	// Keep the other anchors on the same paragraph valid even when UTF-8 lengths change.
	mut schema := DataSchema{ types: d.schema.types.clone(), targets: d.schema.targets.clone() }
	mut rebase := false
	for i, t in d.schema.targets {
		if t.table != '' { continue }
		old := d.index.variables[t.name].text
		body := t.before + old + t.after
		changes := paragraphs[body] or { continue }
		mut left := []VisualChange{}
		mut right := []VisualChange{}
		end := t.before.len + old.len
		for ch in changes {
			if ch.end <= t.before.len {
				left << ch
			} else if ch.start >= end {
				right << VisualChange{ch.start - end, ch.end - end, ch.text}
			} else if ch.start != t.before.len || ch.end != end {
				return data_conflict()
			}
		}
		if left.len + right.len == 0 { continue }
		before, _ := structure_edits(t.before, 0, left)!
		after, _ := structure_edits(t.after, 0, right)!
		schema.targets[i] = DataTarget{ ...t, before: before, after: after }
		rebase = true
	}
	if rebase {
		revised := DocumentData{ ...d, schema: schema }
		edits << revised.schema_change('')!
	}
	for name, targets in groups {
		mut g, lines := d.table_data(name)!
		// A manual edit to a cached result must not be overwritten silently.
		if g.spec.formulas.len > 0 {
			g.calculate()!
			for cached in g.result_edits(lines)! {
				if d.source[cached.start..cached.end] != cached.text {
					return error('公式结果已改变，请先重算表格 / Recalculate the table before applying changes')
				}
			}
		}
		for t in targets {
			r, c := t.coords(g)!
			if g.cells[r][c] != d.index.variables[t.name].text { return data_conflict() }
			g.cells[r][c] = values[t.name]
			edits << data_field_change(lines, r, c, values[t.name])!
		}
		g.calculate()!
		edits << g.result_edits(lines)!
	}
	return edits
}

fn data_literal(s string) bool {
	return s != '' && !s.bytes().any(it in [u8(92), u8(96), u8(124), u8(60), u8(62), u8(38), u8(35),
		u8(42), u8(95), u8(91), u8(93), u8(126), u8(33)])
}

fn (d &DocumentData) validate_targets(names []string) ! {
	mut seen := map[string]bool{}
	mut ranges := []VisualChange{}
	for t in d.schema.targets {
		if t.name !in names { continue }
		value := d.index.variables[t.name].text
		if !data_literal(value) { return data_conflict() }
		mut key := ''
		if t.table == '' {
			at := d.paragraph_binding(t, value)!
			if ranges.any(it.start < at.end && it.end > at.start) { return data_conflict() }
			ranges << at
			key = at.start.str()
		} else {
			g, _ := d.table_data(t.table)!
			r, c := t.coords(g)!
			if g.cells[r][c] != value { return data_conflict() }
			key = t.table + '.' + grid_address(r, c)
		}
		if key in seen { return data_conflict() }
		seen[key] = true
	}
}

fn (d &DocumentData) schema_change(extra string) !VisualChange {
	raw := data_prefix + base64.encode_str(json2.encode(d.schema)) + ' -->'
	if raw.len > 16384 { return error('绑定过多 / Too many bindings') }
	nl := markdown_newline(d.source, 0)
	if d.meta.end > 0 { return VisualChange{d.meta.start, d.meta.end, raw + extra} }
	return VisualChange{d.source.len, d.source.len, nl + nl + raw + extra + nl}
}

struct DataInspector {
mut:
	pending_refresh ?DataRefresh
 snapshot  ?DocumentData
	form      ?TemplateForm
	designer  ?TemplateDesigner
	selected  string
	new_field bool
	kind      int
	name      string
	value     string
	link_key  string
	links     [][]string
}

fn (d &DocumentData) inspect_links(name string, zh bool) ![][]string {
	mut rows := [][]string{}
	mut tables := map[string]bool{}
	value := d.index.variables[name].text
	for t in d.schema.targets {
		if t.name != name { continue }
		if t.table == '' {
			change := d.paragraph_binding(t, value)!
			line := d.source[..change.start].count('\n') + 1
			rows << [if zh { '正文' } else { 'Text' }, if zh {
				'第 ${line} 行'
			} else {
				'Line ${line}'
			}]
			continue
		}
		if tables[t.table] { continue }
		tables[t.table] = true
		g, _ := d.table_data(t.table)!
		mut queue := []string{}
		for link in d.schema.targets {
			if link.name != name || link.table != t.table { continue }
			r, c := link.coords(g)!
			if g.cells[r][c] != value { return data_conflict() }
			addr := grid_address(r, c)
			queue << addr
			rows << [if zh { '表格' } else { 'Table' }, t.table + ' · ' + addr]
		}
		for i := 0; i < queue.len && i < 128; i++ {
			for addr in g.formula_dependents(queue[i]) {
				if queue.len >= 128 { return error('依赖较多 / Too many dependencies') }
				if addr in queue { continue }
				queue << addr
				r, c := grid_coords(addr)!
				rows << [addr, g.spec.formulas[addr] + '   →   ' + g.cells[r][c]]
			}
		}
		if d.charts[t.table] > 0 {
			rows << [if zh { '图表' } else { 'Charts' },
				t.table + '   × ' + d.charts[t.table].str()]
		}
	}
	if d.refs[name] > 0 {
		rows << [if zh { '组件' } else { 'Blocks' }, '@var ' + name + '   × ' + d.refs[name].str()]
	}
	return rows
}
