module main

struct GridTransfer {
	source TableCellRange
	target TableCoordinate
	copy   bool
}

fn (t GridTransfer) row_delta() int { return t.target.row - t.source.top() }
fn (t GridTransfer) col_delta() int { return t.target.col - t.source.left() }

fn (t GridTransfer) translate(at TableCoordinate) TableCoordinate {
	return TableCoordinate{at.row + t.row_delta(), at.col + t.col_delta()}
}

fn (t GridTransfer) destination() TableCellRange {
	return TableCellRange{t.translate(t.source.anchor), t.translate(t.source.end)}
}

fn (r TableCellRange) contains(at TableCoordinate) bool {
	return at.row >= r.top() && at.row <= r.bottom() && at.col >= r.left() && at.col <= r.right()
}

fn (r TableCellRange) overlaps(other TableCellRange) bool {
	return r.top() <= other.bottom() && r.bottom() >= other.top()
		&& r.left() <= other.right() && r.right() >= other.left()
}

fn (r TableCellRange) fits_grid(spec GridSpec) bool {
	return r.top() >= 0 && r.left() >= 0 && r.bottom() < spec.rows && r.right() < spec.cols
}

fn (t GridTransfer) formulas(grid &Grid) !map[string]string {
	src := t.source
	dest := t.destination()
	if src.top() == 0 || dest.top() <= 0 || !src.fits_grid(grid.spec) || !dest.fits_grid(grid.spec) {
		return error(tr(.table_transfer_boundary))
	}
	if t.copy && src.overlaps(dest) { return error(tr(.table_transfer_overlap)) }
	for span in grid.spec.spans {
		merge := TableCellRange{TableCoordinate{span.r, span.c},
			TableCoordinate{span.r + span.down - 1, span.c + span.across - 1}}
		if merge.overlaps(src) || merge.overlaps(dest) { return error(tr(.table_transfer_merge)) }
	}
	for r in dest.top() .. dest.bottom() + 1 {
		for c in dest.left() .. dest.right() + 1 {
			if !t.copy && src.contains(TableCoordinate{r, c}) { continue }
			if grid.cells[r][c] != '' || grid_address(r, c) in grid.spec.formulas {
				return error(tr(.table_transfer_occupied))
			}
		}
	}
	mut formulas := map[string]string{}
	for key, formula in grid.spec.formulas {
		r, c := grid_coords(key)!
		at := TableCoordinate{r, c}
		if t.copy {
			formulas[key] = formula
			if !src.contains(at) { continue }
		}
		next := if src.contains(at) { t.translate(at) } else { at }
		formulas[grid_address(next.row, next.col)] = t.formula(formula, grid.spec)!
	}
	return formulas
}

fn (t GridTransfer) formula(formula string, spec GridSpec) !string {
	expr := grid_formula_expression(formula)
	mut parser := GridParser{text: expr}
	mut result := ''
	for parser.i < expr.len {
		start := parser.i
		token := parser.token()
		if token == '' {
			parser.i++
			result += expr[start..parser.i]
			continue
		}
		if parser.i < expr.len && expr[parser.i] == `(` {
			result += token
			continue
		}
		row, col := grid_coords(token) or {
			result += token
			continue
		}
		mut first := TableCoordinate{row, col}
		mut last := first
		range := parser.take(`:`)
		if range {
			r, c := grid_coords(parser.token())!
			last = TableCoordinate{r, c}
		}
		bounds := TableCellRange{first, last}
		if t.copy || bounds.overlaps(t.source) {
			if !t.copy && (!t.source.contains(first) || !t.source.contains(last)) {
				return error(tr(.table_move_reference))
			}
			first, last = t.translate(first), t.translate(last)
			if !(TableCellRange{first, last}).fits_grid(spec) {
				return error(tr(.table_move_reference))
			}
		}
		result += grid_address(first.row, first.col)
		if range { result += ':' + grid_address(last.row, last.col) }
	}
	if expr == result { return formula }
	return if formula.trim_space().starts_with('=') { '=' + result } else { result }
}

fn (g Grid) transferred(transfer GridTransfer) !Grid {
	formulas := transfer.formulas(&g)!
	mut next := Grid{...g, cells: g.cells.map(it.clone()), spec: GridSpec{...g.spec, formulas: formulas}}
	src := transfer.source
	dest := transfer.destination()
	for r in src.top() .. src.bottom() + 1 {
		for c in src.left() .. src.right() + 1 {
			at := TableCoordinate{r, c}
			target := transfer.translate(at)
			next.cells[target.row][target.col] = g.cells[r][c]
			if !transfer.copy && !dest.contains(at) { next.cells[r][c] = '' }
		}
	}
	if !next.spec.valid() { return error(tr(.table_move_reference)) }
	return next
}

fn grid_edit_result(grid Grid, source string, anchor TableCoordinate) !TableEditResult {
	next, caret := grid.store(source, anchor.row, anchor.col)!
	raw := grid.cells[anchor.row][anchor.col]
	return TableEditResult{ source: next, caret: caret, blank: raw == '', cell_end: caret + raw.len }
}
