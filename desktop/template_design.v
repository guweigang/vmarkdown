module main

import encoding.base64
import json2
import time

const design_prefix = '<!-- vmd-template1:'

struct TemplateField {
	label    string
	hint     string
	initial  string
	optional bool
	mode     int
	options  []string
	low      string
	high     string
}

struct TemplateClause {
	key  string
	op   int
	test string
	body string
}

struct TemplateRepeat {
	table   string
	row     int
	headers []string
	key     string
}

struct TemplateDesign {
mut:
	fields     map[string]TemplateField
	clauses    []TemplateClause
	repeat_row TemplateRepeat
}

fn (d &DocumentData) design_edit(spec TemplateDesign) !VisualChange {
	raw := design_prefix + base64.encode_str(json2.encode(spec)) + ' -->'
	if raw.len > 16384 { return error('模板规则过多 / Too many rules') }
	if d.design_meta.end > 0 { return VisualChange{d.design_meta.start, d.design_meta.end, raw} }
	nl := markdown_newline(d.source, 0)
	return VisualChange{d.source.len, d.source.len, nl + nl + raw + nl}
}

fn (f TemplateField) title(key string) string {
	return if f.label == '' { key } else { f.label }
}

fn (d &DocumentData) initial_value(key string) string {
	f := d.design.fields[key]
	return if f.initial == '' { d.index.variables[key].text } else { f.initial }
}

fn (f TemplateField) validate(kind string, v string) ! {
	check_data_value(kind, v)!
	if f.mode !in 0 .. 3 || (kind != 'text' && f.mode != 0) || f.label.len > 128 || f.hint.len > 512 {
		return data_conflict()
	}
	if kind != 'text' {
		for n in [f.low, f.high] { if n != '' { check_data_value(kind, n)! } }
		if (f.low != '' && v.f64() < f.low.f64()) || (f.high != '' && v.f64() > f.high.f64()) {
			return error('超出允许范围 / Outside allowed range')
		}
	}
	if f.mode == 1 {
		if v.len != 10 || v[4] != 45 || v[7] != 45 || !v.replace('-', '').bytes().all(it.is_digit()) {
			return error('请输入有效日期 / Invalid date')
		}
		date := time.parse_format(v, 'YYYY-MM-DD') or { return error('请输入有效日期 / Invalid date') }
		if date.year < 1 || date.custom_format('YYYY-MM-DD') != v || date.month < 1 || date.month > 12 || date.day < 1 || date.day > time.days_in_month(date.month, date.year)! {
			return error('请输入有效日期 / Invalid date')
		}
	}
	if f.mode == 2 {
		if v !in f.options || f.options.len < 2 || f.options.len > 20 {
			return error('请配置 2–20 个选项并选择有效值 / Choose from 2–20 options')
		}
		mut seen := map[string]bool{}
		for item in f.options {
			check_data_value('text', item)!
			if seen[item] { return data_conflict() }
			seen[item] = true
		}
	}
}

fn (d &DocumentData) normalized(values map[string]string) !map[string]string {
	mut out := values.clone()
	for key, _ in d.design.fields { if key !in d.index.variables { return data_conflict() } }
	for key, _ in d.index.variables {
		f := d.design.fields[key]
		if key !in out { return data_conflict() }
		if out[key] == '' && f.optional { out[key] = d.initial_value(key) }
		f.validate(d.schema.types[key] or { 'text' }, out[key]) or { return error(f.title(key) + ' · ' + err.msg()) }
	}
	return out
}

fn (d &DocumentData) condition_target(body string) !VisualChange {
	hits := d.paragraphs.filter(it.text == body)
	if hits.len != 1 || body.contains_any('\r\n') || body.trim_space() == '' {
		return data_conflict()
	}
	for t in d.schema.targets {
		if t.table == '' && t.before + d.index.variables[t.name].text + t.after == body {
			return error('请使用没有变量绑定的独立段落 / Select an unbound paragraph')
		}
	}
	return hits[0]
}

fn (d &DocumentData) applies(c TemplateClause, values map[string]string) !bool {
	value := values[c.key] or { return data_conflict() }
	kind := d.schema.types[c.key] or { 'text' }
	check_data_value(kind, c.test)!
	if c.op !in 0 .. 6 || (kind == 'text' && c.op > 1) { return data_conflict() }
	if kind == 'text' { return if c.op == 0 { value == c.test } else { value != c.test } }
	a, b := value.f64(), c.test.f64()
	return match c.op {
		0 { a == b }
		1 { a != b }
		2 { a > b }
		3 { a >= b }
		4 { a < b }
		else { a <= b }
	}
}

fn (d &DocumentData) repeat_grid() !Grid {
	rule := d.design.repeat_row
	mut g, lines := d.table_data(rule.table)!
	r := rule.row
	if r < 1 || r >= g.cells.len || g.cells[0] != rule.headers || rule.key == '' || g.cells[r][0] != rule.key || g.cells.filter(it[0] == rule.key).len != 1 || grid_address(r, 0) in g.spec.formulas {
		return data_conflict()
	}
	g.calculate()!
	for e in g.result_edits(lines)! {
		if d.source[e.start..e.end] != e.text { return data_conflict() }
	}
	return g
}

// Inserting just after a range normally leaves the range unchanged. For a detail
// template extend totals below the repeated row through the last new line.
fn extend_detail_range(formula string, row int, count int) string {
	mut parser := GridParser{ text: formula }
	mut out := ''
	for parser.i < formula.len {
		start := parser.i
		tok := parser.token()
		if tok == '' {
			parser.i++
			out += formula[start..parser.i]
			continue
		}
		if formula[..start].trim_right(' \t').ends_with(':') {
			if r, c := grid_coords(tok) {
				if r == row {
					out += grid_address(r + count, c)
					continue
				}
			}
		}
		out += tok
	}
	return out
}

fn (d &DocumentData) expanded(rows [][]string, mut results [][]string) !string {
	rule := d.design.repeat_row
	mut g := d.repeat_grid()!
	if rows.len == 0 { return d.source }
	if rows.len > 50 || (g.cells.len + rows.len) * g.spec.cols > 8192 {
		return error('明细过多 / Too many rows')
	}
	r := rule.row
	original := g.spec
	mut keys := map[string]bool{}
	for line in g.cells { keys[line[0]] = true }
	for i, values in rows {
		if values.len != g.spec.cols || keys[values[0]] {
			return error('请填写唯一的首列名称 / Use a unique row name')
		}
		keys[values[0]] = true
		mut cells := values.clone()
		for col, v in values {
			if grid_address(r, col) in original.formulas {
				cells[col] = ''
				continue
			}
			mut kind := if grid_number(g.cells[r][col]) != none { 'number' } else { 'text' }
			for t in d.schema.targets {
				if t.table == rule.table && t.row == rule.key && t.column == rule.headers[col] {
					kind = d.schema.types[t.name] or { kind }
				}
			}
			check_data_value(kind, v) or { return error('${i + 1} · ' + rule.headers[col] + ' · ' + err.msg()) }
			if !data_literal(v) { return data_conflict() }
		}
		at := r + 1 + i
		g.spec = g.spec.with_grid_insertion(true, at) or { return data_conflict() }
		g.cells.insert(at, cells)
	}
	for addr, expr in g.spec.formulas.clone() {
		rr, _ := grid_coords(addr)!
		if rr > r + rows.len { g.spec.formulas[addr] = extend_detail_range(expr, r, rows.len) }
	}
	for i, _ in rows {
		at := r + 1 + i
		transfer := GridTransfer{TableCellRange{TableCoordinate{r, 0}, TableCoordinate{r, g.spec.cols - 1}}, TableCoordinate{at, 0}, true}
		for c in 0 .. g.spec.cols {
			if expr := original.formulas[grid_address(r, c)] {
				g.spec.formulas[grid_address(at, c)] = transfer.formula(expr, g.spec)!
			}
		}
	}
	if !g.spec.valid() { return data_conflict() }
	g.calculate()!
	for i, row in rows { results << [row[0], g.cells[r + 1 + i][1..].join(' · ')] }
	next, _ := g.store(d.source, r, 0)!
	return next
}

struct TemplateDesigner {
	key string
mut:
	page     int
	mode     int
	optional bool
	op       int
	files    []string
}
