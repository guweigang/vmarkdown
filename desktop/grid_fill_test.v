module main

fn fill_test_grid() Grid {
	return Grid{
		cells: [['项', '金额', '折扣'], ['甲', '100', '10'], ['乙', '150', '15'],
			['丙', '', ''], ['丁', '', '']]
		spec: GridSpec{rows: 5, cols: 3, formulas: {'C2': '=B2/10', 'C3': '=B3/10'}}
	}
}

fn test_grid_fill_recalculates_formulas_and_number_series() {
	grid := fill_test_grid()
	seed := TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
	fill := grid_fill_toward(seed, TableCoordinate{4, 2}) or { panic('missing fill') }
	mut next := grid.filled(fill.values(&grid) or { panic(err) }) or { panic(err) }
	next.calculate() or { panic(err) }
	assert next.cells[3] == ['丙', '200', '20']
	assert next.cells[4] == ['丁', '250', '25']
	assert next.spec.formulas['C4'] == '=B4/10' && next.spec.formulas['C5'] == '=B5/10'
	assert grid.spec.formulas.len == 2 && grid.cells[3][1] == ''
}

fn test_grid_fill_protects_formulas_values_and_header() {
	grid := fill_test_grid()
	cell := TableCoordinate{1, 1}
	seed := TableCellRange{cell, cell}
	for target in [TableCoordinate{1, 2}, TableCoordinate{2, 1}, TableCoordinate{0, 1}] {
		fill := grid_fill_toward(seed, target) or { panic('missing protected fill') }
		if _ := fill.values(&grid) { assert false, 'Protected fill accepted at ${target}' }
		assert grid.cells[1][1] == '100'
	}
}

fn test_grid_fill_repeats_patterns_and_continues_dates_and_ids() {
	dates := grid_fill_series(['2024-02-28', '2024-02-29'])
	assert (dates.value(2) or { panic(err) }) == '2024-03-01'
	assert (dates.value(-1) or { panic(err) }) == '2024-02-27'
	assert grid_fill_series(['2025-02-29', '2025-03-01']).kind == .repeat
	ids := grid_fill_series(['PO-007', 'PO-009', 'PO-011'])
	assert (ids.value(3) or { panic(err) }) == 'PO-013'
	assert (ids.value(-2) or { panic(err) }) == 'PO-003'
	assert grid_fill_series(['PO-001', 'PO-002', 'PO-010']).kind == .repeat
	grid := Grid{cells: [['项', '一', '二', '三', '四'], ['甲', '', '现货', '订购', '']],
		spec: GridSpec{rows: 2, cols: 5}}
	seed := TableCellRange{TableCoordinate{1, 2}, TableCoordinate{1, 3}}
	for target in [TableCoordinate{1, 1}, TableCoordinate{1, 4}] {
		fill := grid_fill_toward(seed, target) or { panic('missing repeat fill') }
		changes := fill.values(&grid) or { panic(err) }
		assert changes[0].text == if target.col == 1 { '订购' } else { '现货' }
	}
}

fn test_grid_fill_rejects_shifted_reference_outside_table_and_merged_coverage() {
	mut grid := fill_test_grid()
	grid.cells[1][2] = ''
	grid.spec.formulas = {'C3': '=A1'}
	source := TableCoordinate{2, 2}
	fill := grid_fill_toward(TableCellRange{source, source}, TableCoordinate{1, 2}) or { panic('missing upward fill') }
	if _ := fill.values(&grid) { assert false, 'An upward formula fill cannot reference row zero' }
	grid.spec.spans = [GridSpan{r: 3, c: 1, down: 1, across: 2, saved: ['', '']}]
	fill_down := grid_fill_toward(TableCellRange{source, source}, TableCoordinate{3, 2}) or { panic('missing downward fill') }
	if _ := fill_down.values(&grid) { assert false, 'A fill cannot write inside a merged region' }
}

fn test_grid_auto_fill_stops_at_first_gap_or_protected_row() {
	grid := fill_test_grid()
	seed := TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
	plan := grid_fill_down(&grid, seed) or { panic(err) }
	assert plan.target == TableCellRange{TableCoordinate{3, 1}, TableCoordinate{4, 2}}
	mut protected := fill_test_grid()
	protected.spec.formulas['C5'] = '=B2'
	assert (grid_fill_down(&protected, seed) or { panic(err) }).target.bottom() == 3
	protected.spec.formulas.delete('C5')
	protected.cells[4][0] = ''
	assert (grid_fill_down(&protected, seed) or { panic(err) }).target.bottom() == 3
	protected.cells[3][1] = '保留'
	if _ := grid_fill_down(&protected, seed) {
		assert false, 'Filled into the first occupied row'
	} else {
		assert err.msg() == tr(.table_fill_no_space)
	}
}

fn test_grid_auto_fill_prefers_left_neighbor_and_uses_formula_as_data() {
	mut grid := fill_test_grid()
	grid.cells[1][0] = ''
	grid.cells[1][1] = '12'
	grid.cells[2][0] = ''
	grid.cells[2][1] = ''
	grid.cells[2][2] = ''
	grid.cells[3][2] = '到此'
	grid.cells[4][2] = '仍有数据'
	seed := TableCellRange{TableCoordinate{1, 1}, TableCoordinate{1, 1}}
	assert (grid_fill_down(&grid, seed) or { panic(err) }).target.bottom() == 4
	grid.cells[1][0] = '甲'
	grid.cells[2][0] = '乙'
	grid.cells[3][0] = ''
	assert (grid_fill_down(&grid, seed) or { panic(err) }).target.bottom() == 2
}

fn test_grid_fill_modes_reuse_the_same_seeds() {
	grid := fill_test_grid()
	seed := TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
	plan := grid_fill_down(&grid, seed) or { panic(err) }
	values := plan.values(&grid, .values) or { panic(err) }
	assert values.map(it.text) == ['100', '150', '10', '15']
	assert values.all(it.formula == '')
	series := plan.values(&grid, .series) or { panic(err) }
	assert series.map(it.text) == ['200', '250', '20', '25']
	assert series.all(it.formula == '')
	formulas := plan.values(&grid, .formulas) or { panic(err) }
	assert formulas.map(it.formula) == ['', '', '=B4/10', '=B5/10']
	assert formulas[0].text == '100'
	assert (grid_fill_series(['PO-007'], true).value(1) or { panic(err) }) == 'PO-008'
}
