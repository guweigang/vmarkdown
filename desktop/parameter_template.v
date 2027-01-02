module main

struct TemplatePreview {
	text      string
	results   [][]string
	decisions [][]string
}

struct TemplateForm {
	id         string
	path       string
	source     string
	layout     NativeLayout
	fields     []string
	input_cols []int
mut:
	values     map[string]string
	preview    ?TemplatePreview
	epoch      int
	rows       [][]string
	mapped     ?FillMapping
	connection ?DataConnection
}

fn (d &DocumentData) template_form(id string, path string, layout NativeLayout) !TemplateForm {
	if d.index.variables.len == 0 {
		return error('请先在文稿数据中创建变量 / Create document variables first')
	}
	mut ordered := []VisualChange{}
	for name, v in d.index.variables { ordered << VisualChange{v.start, v.end, name} }
	ordered.sort(a.start < b.start)
	fields := ordered.map(it.text)
	mut values := map[string]string{}
	for name in fields { values[name] = d.initial_value(name) }
	mut cols := []int{}
	if d.design.repeat_row.table != '' {
		g := d.repeat_grid()!
		for c in 0 .. g.spec.cols {
			if grid_address(d.design.repeat_row.row, c) !in g.spec.formulas { cols << c }
		}
	}
	return TemplateForm{ input_cols: cols, id: id, path: path, source: d.source, layout: layout, fields: fields, values: values }
}

fn (d &DocumentData) template_preview(values map[string]string) !TemplatePreview {
	return d.filled_preview(values, [])!
}

fn (d &DocumentData) filled_preview(input map[string]string, rows [][]string) !TemplatePreview {
	if input.len == 0 || input.len != d.index.variables.len { return data_conflict() }
	values := d.normalized(input)!
	d.validate_targets(values.keys())!
	mut edits := d.changes(values)!
	mut decisions := [][]string{}
	if d.design_meta.end > 0 { edits << VisualChange{d.design_meta.start, d.design_meta.end, ''} }
	mut clauses := map[string]bool{}
	for c in d.design.clauses {
		if clauses[c.body] { return data_conflict() }
		clauses[c.body] = true
		at := d.condition_target(c.body)!
		show := d.applies(c, values)!
		decisions << [if show { '+' } else { '−' }, c.body]
		if !show { edits << VisualChange{at.start, at.end, ''} }
	}
	mut next, _ := structure_edits(d.source, 0, edits)!
	rule := d.design.repeat_row
	if rule.table != '' {
		mut interim := MarkdownHost{}.document_data(next)!
		interim.design = d.design
		next = interim.expanded(rows, mut decisions)!
	} else if rows.len != 0 {
		return data_conflict()
	}
	if next.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	generated := MarkdownHost{}.document_data(next)!
	generated.validate_targets(values.keys())!
	for key, v in values {
		if key !in generated.index.variables || generated.index.variables[key].text != v {
			return data_conflict()
		}
	}
	mut results := [][]string{}
	mut seen := map[string]bool{}
	mut tables := generated.schema.targets.map(it.table)
	tables << rule.table
	for name in tables {
		if name == '' || seen[name] { continue }
		seen[name] = true
		mut g, lines := generated.table_data(name)!
		g.calculate()!
		for cached in g.result_edits(lines)! {
			if next[cached.start..cached.end] != cached.text {
				return error('请先重算表格 / Recalculate the table first')
			}
		}
		old, _ := d.table_data(name)!
		mut addresses := g.spec.formulas.keys()
		addresses.sort()
		for address in addresses {
			r, c := grid_coords(address)!
			if name == rule.table && r > rule.row && r <= rule.row + rows.len { continue }
			old_row := if name == rule.table && r > rule.row { r - rows.len } else { r }
			if g.cells[r][c] != old.cells[old_row][c] {
				results << [name + ' · ' + address, old.cells[old_row][c] + ' → ' + g.cells[r][c]]
			}
		}
	}
	return TemplatePreview{ text: next, results: results, decisions: decisions }
}
