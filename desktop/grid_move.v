module main

struct GridMove {
	row   bool
	first int
	last  int
	step  int
}

// Build both views of the same permutation. Formula references use the
// destination of an old cell, while the table is written in new order.
struct GridPermutation {
	move GridMove
	order []int
	destinations []int
}

fn (move GridMove) permutation(size int) !GridPermutation {
	minimum := if move.row { 1 } else { 0 }
	if move.step == 0 || move.first < minimum || move.last < move.first
		|| move.last >= size || move.first + move.step < minimum || move.last + move.step >= size {
		return error(tr(.table_move_boundary))
	}
	indices := []int{len: size, init: index}
	mut order := []int{cap: size}
	if move.step < 0 {
		start := move.first + move.step
		order << indices[..start]
		order << indices[move.first..move.last + 1]
		order << indices[start..move.first]
		order << indices[move.last + 1..]
	} else {
		end := move.last + move.step + 1
		order << indices[..move.first]
		order << indices[move.last + 1..end]
		order << indices[move.first..move.last + 1]
		order << indices[end..]
	}
	mut destinations := []int{len: size}
	for new, old in order { destinations[old] = new }
	return GridPermutation{move, order, destinations}
}

fn (p GridPermutation) coordinate(cell TableCoordinate) !TableCoordinate {
	index := if p.move.row { cell.row } else { cell.col }
	dest := p.destinations[index] or { return error(tr(.table_move_reference)) }
	if dest < 0 { return error(tr(.table_move_reference)) }
	if p.move.row { return TableCoordinate{dest, cell.col} }
	return TableCoordinate{cell.row, dest}
}

// A range argument preserves both its cells and their order. A permutation
// that cannot be represented by a single A1 rectangle is rejected.
fn (p GridPermutation) preserves_range(first TableCoordinate, last TableCoordinate) bool {
	lo := if p.move.row { first.row } else { first.col }
	hi := if p.move.row { last.row } else { last.col }
	start := p.destinations[lo] or { return false }
	if start < 0 || hi < lo || hi >= p.destinations.len { return false }
	for i in lo .. hi + 1 {
		if p.destinations[i] != start + i - lo { return false }
	}
	return true
}

fn (p GridPermutation) address(text string, spec GridSpec) !TableCoordinate {
	r, c := grid_coords(text)!
	if r >= spec.rows || c >= spec.cols { return error(tr(.table_move_reference)) }
	return TableCoordinate{r, c}
}

fn (p GridPermutation) formula(formula string, spec GridSpec) !string {
	expr := grid_formula_expression(formula)
	mut parser := GridParser{text: expr}
	mut result := ''
	for parser.i < expr.len {
		start := parser.i
		token := parser.token()
		if token == '' {
			parser.i++
			result += expr[start..parser.i]
		} else if parser.i < expr.len && expr[parser.i] == `(` {
			result += token
		} else if _, _ := grid_coords(token) {
			first := p.address(token, spec)!
			moved := p.coordinate(first)!
			result += grid_address(moved.row, moved.col)
			if parser.take(`:`) {
				last := p.address(parser.token(), spec)!
				if !p.preserves_range(first, last) { return error(tr(.table_move_reference)) }
				tail := p.coordinate(last)!
				result += ':' + grid_address(tail.row, tail.col)
			}
		} else {
			result += token
		}
	}
	if expr == result { return formula }
	return if formula.trim_space().starts_with('=') { '=' + result } else { result }
}

fn (spec GridSpec) reordered(p GridPermutation) !GridSpec {
	mut next := GridSpec{
		...spec
		formulas: map[string]string{}
		spans: []GridSpan{cap: spec.spans.len}
	}
	if p.move.row { next.rows = p.order.len } else { next.cols = p.order.len }
	for address, formula in spec.formulas {
		from := p.address(address, spec)!
		// Discard only formulas owned by a deleted cell. Surviving references
		// to a deleted cell must fail through coordinate(), including ranges.
		axis := if p.move.row { from.row } else { from.col }
		if p.destinations[axis] == -1 { continue }
		to := p.coordinate(from)!
		next.formulas[grid_address(to.row, to.col)] = p.formula(formula, spec)!
	}
	for span in spec.spans {
		first := TableCoordinate{span.r, span.c}
		last := TableCoordinate{span.r + span.down - 1, span.c + span.across - 1}
		if !p.preserves_range(first, last) { return error(tr(.table_move_merge)) }
		to := p.coordinate(first)!
		next.spans << GridSpan{...span, r: to.row, c: to.col}
	}
	if p.move.row && spec.heights.len != 0 {
		next.heights = p.order.map(spec.heights[it] or { 0 })
	}
	if !next.valid() { return error(tr(.table_move_reference)) }
	return next
}

fn (g Grid) reordered(p GridPermutation) !Grid {
	mut next := Grid{
		...g
		cells: [][]string{cap: g.spec.rows}
		spec: g.spec.reordered(p)!
	}
	if p.move.row {
		for index in p.order { next.cells << g.cells[index] }
	} else {
		for row in g.cells { next.cells << p.order.map(row[it]) }
		fields := table_cell_spans(g.delim)
		if fields.len != g.spec.cols { return error(tr(.table_move_boundary)) }
		next = Grid{...next, delim: '|' + p.order.map(g.delim[fields[it].start..fields[it].end]).join('|') + '|'}
	}
	return next
}

fn (p GridPermutation) selection(selected TableAxisSelection) !TableAxisSelection {
	if rect := selected.cells {
		return TableAxisSelection{...selected, cells: TableCellRange{p.coordinate(rect.anchor)!, p.coordinate(rect.end)!}}
	}
	return TableAxisSelection{...selected, index: p.destinations[selected.index]}
}
