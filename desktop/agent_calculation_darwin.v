module main

struct AnalysisCell {
	id      string
	line    int
	column  string
	label   string
	value   string
	stored  string
	formula string
	deps    []string
	issue   string
}

fn analysis_dependencies(prefix string, formula string, grid Grid) ![]string {
	mut deps := []string{}
	for ref in grid_formula_references(formula) {
		r, c := grid_coords(ref.first)!
		last, col := grid_coords(if ref.last == '' { ref.first } else { ref.last })!
		if r < 1 || last < r || col < c || last >= grid.cells.len || col >= grid.cells[0].len {
			return error('无效引用 / Invalid reference ' + ref.label())
		}
		for i in r .. last + 1 {
			for j in c .. col + 1 {
				key := prefix + grid_address(i, j)
				if key !in deps { deps << key }
				if deps.len > 80 { return error('请缩小范围 / Narrow the range') }
			}
		}
	}
	return deps
}

fn analysis_cells(source string, section string) ![]AnalysisCell {
	first, last := section_lines(source, section)!
	items := MarkdownHost{}.inventory(source, ['cell'])!.items.filter(it.line >= first && it.line <= last)
	if items.len > 512 {
		return error('请选择较小的表格范围 / Select a smaller table range')
	}
	grids := return_grids(source)!
	mut cells := []AnalysisCell{}
	for i, grid in grids {
		// An isolated built-in registry never invokes a plugin.
		mut calc := GridCalc{ rows: grid.cells, formulas: grid.spec.formulas }
		prefix := 'T' + (i + 1).str() + '.'
		for o in items {
			if o.table != i + 1 { continue }
			r, c := grid_coords(o.address)!
			if grid.cells[r][c] != o.value { return error('Table snapshot mismatch') }
			if grid.cells[0][c].len > 200 || grid.cells[r][0].len > 200 || o.value.len > 1024 {
				return error('表格字段过长 / Table field too long')
			}
			mut value := o.value
			mut issue := ''
			mut deps := []string{}
			if o.formula != '' {
				deps = analysis_dependencies(prefix, o.formula, grid) or {
					issue = err.msg()
					[]string{}
				}
				if issue == '' {
					if v := calc.value(o.address, 0) {
						value = '${v:.14g}'
					} else {
						issue = err.msg()
					}
				}
			}
			cells << AnalysisCell{prefix + o.address, o.line, grid.cells[0][c], grid.cells[r][0], value, o.value, o.formula, deps, issue}
		}
	}
	if cells.len != items.len { return error('Table snapshot mismatch') }
	return cells
}

fn analysis_target(source string, key string) !DocumentObject {
	for o in MarkdownHost{}.inventory(source, ['cell'])!.items {
		if 'T' + o.table.str() + '.' + o.address == key {
			mut pos := o.start
			for pos < source.len && source[pos] in [` `, `\t`] { pos++ }
			return DocumentObject{ ...o, start: pos }
		}
	}
	return error('Missing cell')
}

fn analysis_turn(request AgentRequest, reply AgentReply, version string) !AgentTurn {
	if request.mode != 0 || reply.answer.trim_space() == '' || reply.answer.len > 32000
		|| reply.citations.len > 80 || (reply.citations.len == 0 && reply.line != 0) {
		return error('Invalid analysis')
	}
	mut refs := []int{}
	for i, key in reply.citations {
		mut line := 0
		for cell in request.cells {
			if cell.id == key { line = cell.line }
		}
		if line <= 0 || reply.citations.index(key) != i || (i == 0 && line != reply.line) {
			return error('Invalid citation')
		}
		if line !in refs { refs << line }
	}
	return AgentTurn{
		calculation: reply.calculation
		tool:       request.tool
		model_name: request.model
		question:   request.prompt
		model:      true
		answer:     reply.answer
		version:    version
		line:       reply.line
		refs:       refs
		citations:  reply.citations
	}
}
