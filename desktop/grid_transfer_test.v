module main

fn block_test_grid() Grid {
	return Grid{
		cells: [['商品', '金额', '折扣', '目标', '结果'], ['茶', '1200', '120', '', ''],
			['咖啡', '600', '60', '', ''], ['合计', '1320', '', '', '']]
		spec: GridSpec{rows: 4, cols: 5, formulas: {'C2': '=B2/10', 'C3': '=B3/10', 'B4': '=B2+C2'}}
	}
}

fn test_transfer_moves_values_and_updates_dependents() {
	grid := block_test_grid()
	range := TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
	mut moved := grid.transferred(GridTransfer{source: range, target: TableCoordinate{1, 3}}) or { panic(err) }
	assert moved.cells[1] == ['茶', '', '', '1200', '120']
	assert moved.spec.formulas == {'E2': '=D2/10', 'E3': '=D3/10', 'B4': '=D2+E2'}
	moved.calculate() or { panic(err) }
	assert moved.cells[3][1] == '1320'
	assert grid.cells[1][1] == '1200'
}

fn test_transfer_copies_formulas_relative_to_new_block_and_protects_destination() {
	grid := block_test_grid()
	range := TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
	mut copied := grid.transferred(GridTransfer{source: range, target: TableCoordinate{1, 3}, copy: true}) or { panic(err) }
	assert copied.spec.formulas == {'C2': '=B2/10', 'C3': '=B3/10', 'E2': '=D2/10', 'E3': '=D3/10', 'B4': '=B2+C2'}
	copied.calculate() or { panic(err) }
	assert copied.cells[1] == ['茶', '1200', '120', '1200', '120']
	if _ := grid.transferred(GridTransfer{source: range, target: TableCoordinate{1, 0}}) { assert false }
	if _ := grid.transferred(GridTransfer{source: range, target: TableCoordinate{1, 2}, copy: true}) { assert false }
}

fn test_transfer_handles_overlap_and_rejects_partial_formula_ranges() {
	grid := block_test_grid()
	range := TableCellRange{TableCoordinate{1, 1}, TableCoordinate{2, 2}}
	moved := grid.transferred(GridTransfer{source: range, target: TableCoordinate{1, 2}}) or { panic(err) }
	assert moved.cells[1] == ['茶', '', '1200', '120', '']
	assert moved.spec.formulas['B4'] == '=C2+D2'
	mut aggregate := block_test_grid()
	aggregate.spec.formulas['B4'] = '=SUM(B2:D2)'
	if _ := aggregate.transferred(GridTransfer{source: range, target: TableCoordinate{1, 3}}) { assert false }
	aggregate.spec.formulas['C2'] = '=E2'
	if _ := aggregate.transferred(GridTransfer{source: range, target: TableCoordinate{1, 3}, copy: true}) { assert false }
}
