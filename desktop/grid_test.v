module main

const grid_sample = '| Name | Qty | Price | Total |\n| --- | --- | --- | --- |\n| A | 10 | 3 | 0 |\n| B | 2 | 4 | 0 |'

fn sample_grid() !Grid {
	return read_grid(grid_sample, 2, visual_table_cell(grid_sample, 2) or { return error('parse') })
}

fn test_grid_data() ! {
	mut g := sample_grid()!
	g.execute(1, 1, GridCommand{ op: 'asc' })!
	assert g.cells[1][0] == 'B'
	g.execute(1, 3, GridCommand{ op: 'formula', formula: '=B2*C2+(2-1)' })!
	assert g.cells[1][3] == '9'
	g.execute(2, 3, GridCommand{ op: 'formula', formula: '=B3*C3' })!
	g.execute(1, 3, GridCommand{ op: 'sum' })!
	assert g.cells.last()[3] == '39'
	for bad in ['=B2/0', '=D4', '=X9', '=SCRIPT(A1:B2)'] {
		mut failed := false
		g.execute(1, 3, GridCommand{ op: 'formula', formula: bad }) or { failed = true }
		assert failed
	}
}

fn test_grid_builtin_formulas_survive_save_and_reload() ! {
	for formula, expected in {
		'= sum(a1:c3) + -2': '17'
		'=AVERAGE(B2:C3)':    '4.75'
		'=MIN(B2:C3)':        '2'
		'=MAX(B2:C3)':        '10'
		'=COUNT(A1:C3)':      '4'
		'=MIN(A1:A3)':        '0'
		'=MAX(A1:A3)':        '0'
	} {
		mut g := sample_grid()!
		g.execute(1, 3, GridCommand{ op: 'formula', formula: formula })!
		src, pos := g.store(grid_sample, 1, 3)!
		mut reopened := read_grid(src, pos, visual_table_cell(src, pos) or { panic('cell') })!
		assert reopened.spec.formulas['D2'] == formula
		reopened.calculate()!
		assert reopened.cells[1][3] == expected
	}
}

fn test_grid_registry_preserves_errors_and_cached_values() ! {
	for formula, expected in {
		'=AVERAGE(A1:A3)': 'No numbers'
		'=SUM(B2)':        'Expected range'
		'=SUM(B3:B2)':     'Invalid range'
		'=SUM(B2:B9)':     'Invalid range'
		'=SUM(B2:B3,1)':   'Wrong number of arguments'
		'=SUM(D2:D3)':     'Circular reference'
		'=NOT_DEFINED()':  'Unsupported function'
	} {
		mut g := sample_grid()!
		g.spec.formulas['C1'] = '=1'
		g.spec.formulas['D2'] = formula
		g.calculate() or {
			assert err.msg().contains(expected), '${formula}: ${err}'
			assert g.cells == sample_grid()!.cells
			continue
		}
		assert false, 'Expected an error in ${formula}'
	}
}

fn grid_test_weighted_range(args []GridFormulaArgument) !f64 {
	weight := args[0] as f64
	range := args[1] as GridFormulaRange
	assert range.rows == 2 && range.cols == 2
	assert range.cells[0] == none
	assert range.cells[1] or { 0.0 } == 10
	assert range.cells[2] == none
	assert range.cells[3] or { 0.0 } == 2
	return weight * grid_sum(args[1..])!
}

fn test_grid_registry_passes_typed_arguments_to_host_callback() ! {
	mut functions := grid_builtin_functions.clone()
	functions['WEIGHTED_RANGE'] = GridFormulaFunction{
		parameters: [.number, .range]
		evaluate: grid_test_weighted_range
	}
	mut g := sample_grid()!
	g.cells[2][0] = ''
	g.cells[2][1] = 'stale'
	mut calc := GridCalc{
		rows: g.cells
		formulas: {
			'B3': '=C3/2'
			'D2': '=weighted_range((C2+1)/2, A2:B3)+COUNT(B2:B3)'
			'D3': '=WEIGHTED_RANGE(C2:C3)'
		}
		functions: functions
	}
	assert calc.value('D2', 0)! == 26
	if _ := calc.value('D3', 0) {
		assert false, 'Expected scalar argument to reject a range'
	}
	assert 'WEIGHTED_RANGE' !in grid_builtin_functions
}

fn test_formula_catalog_lists_available_functions_and_keeps_examples_outside_target_cell() ! {
	one := InstalledDesktopPlugin{ manifest: DesktopPluginManifest{
		id: 'test.weight'
		name: 'Test provider'
		functions: [DesktopFormulaDeclaration{ name: 'WEIGHT', parameters: ['number', 'range'] }]
	} }
	mut grid := sample_grid()!
	grid.spec.formulas['D2'] = '=WEIGHT(B2, B2:B3)'
	catalog := grid_formula_catalog(grid, 1, 3, '=MISSING(B2)+WEIGHT(C2,B2:B3)', [one], false)
	assert catalog.unavailable == ['MISSING']
	custom := catalog.options.filter(it.name == 'WEIGHT')[0]
	assert custom.signature == 'WEIGHT(number, range)'
	assert custom.example == '=WEIGHT(C2, C2:C3)'
	assert custom.provider == 'Test provider'
	assert catalog.options.filter(it.name == 'SUM')[0].example == '=SUM(C2:C3)'
	duplicate := grid_formula_catalog(grid, 1, 3, grid.spec.formulas['D2'], [one, one], true)
	assert duplicate.unavailable == ['WEIGHT']
	assert duplicate.options.all(it.provider == '')
	single := grid_formula_catalog(Grid{ spec: GridSpec{ rows: 1, cols: 1 } }, 0, 0, '', [one], false)
	assert single.options.filter(it.name == 'SUM')[0].example == ''
}

fn test_grid_diagnostics_attribute_errors_to_the_innermost_formula() ! {
	mut grid := sample_grid()!
	grid.spec.formulas['A2'] = '=SUM(D2:D3)'
	grid.spec.formulas['D2'] = '=NOT_DEFINED(B2)'
	missing := expected_grid_formula_issue(mut grid)
	assert missing.cell == 'D2' && missing.function == 'NOT_DEFINED'
	assert grid.cells == sample_grid()!.cells
	grid.spec.formulas['D2'] = '=SUM(A2:A2)'
	cycle := expected_grid_formula_issue(mut grid)
	assert cycle.cell == 'D2' && cycle.function == 'SUM' && cycle.reference == 'A2'
	assert grid.cells == sample_grid()!.cells
	grid.spec.formulas['A2'] = '=D2'
	grid.spec.formulas['D2'] = '=A3*2'
	nonnumeric := expected_grid_formula_issue(mut grid)
	assert nonnumeric.cell == 'D2' && nonnumeric.function == '' && nonnumeric.reference == 'A3'
}

fn expected_grid_formula_issue(mut grid Grid) GridFormulaIssue {
	grid.calculate() or {
		if err is GridFormulaIssue { return err }
		panic(err)
	}
	panic('Expected a formula error')
}

fn test_grid_dependency_view_keeps_ranges_and_works_without_a_plugin() ! {
	mut grid := sample_grid()!
	grid.spec.formulas['D2'] = '=WEIGHTED(B2, B2:C3) + B2'
	grid.spec.formulas['D3'] = '=D2 + B3'
	refs := grid_formula_references(grid.spec.formulas['D2'])
	assert refs.map(it.label()) == ['B2', 'B2:C3']
	assert grid.formula_dependents('C3') == ['D2']
	assert grid.formula_dependents('B3') == ['D2', 'D3']
	assert grid.formula_dependents('D2') == ['D3']
	assert grid.formula_dependents('A1').len == 0
}

fn test_grid_layout() ! {
	mut g := sample_grid()!
	g.execute(1, 0, GridCommand{ op: 'merge', down: 2, across: 2 })!
	g.execute(1, 0, GridCommand{ op: 'design', height: 80, shade: 2, repeat_head: true })!
	s, pos := g.store(grid_sample, 1, 0)!
	mut app := Desktop{ source: s, mode: .edit }
	app.update_preview()!
	assert !app.preview.doc.text.contains(grid_prefix)
	lay := app.preview_layout(800)
	assert lay.items.any(it.grid_repeat)
	assert lay.items.any(it.grid_band && it.frame.height >= 80)
	assert lay.items.any(it.grid_color == 0xc9dff8)
	mut again := read_grid(s, pos, visual_table_cell(s, pos) or { panic('cell') })!
	again.execute(1, 0, GridCommand{ op: 'split' })!
	assert again.cells == sample_grid()!.cells
}

fn test_grid_repeat() ! {
	mut g := sample_grid()!
	for i in 0 .. 24 {
		g.cells << ['Item' + i.str(), '2', '3', '6']
		g.spec.rows++
	}
	g.execute(1, 0, GridCommand{ op: 'design', repeat_head: true })!
	s, _ := g.store(grid_sample, 1, 0)!
	mut app := Desktop{ source: s, mode: .edit }
	app.update_preview()!
	paper := app.paper_snapshot()!
	flow := publication_flow(paper.layout(410, 190), 190, paper.marker, true, paper.anchors)
	assert flow.pages.len > 2
	for page in flow.pages {
		assert page.items.filter(flow.layout.items[it].text == 'Name').len == 1
	}
}

fn test_excel_clipboard() ! {
	assert spreadsheet_rows('A,"A,B"\r\n1,"foo\nbar"\r\n', 44)! == [['A', 'A,B'], ['1', 'foo bar']]
	assert spreadsheet_rows('"x""y"\tZ\n', 9)! == [['x"y', 'Z']]
	assert sparse_grid({
		'C2': '42'
		'A1': '标题'
	})! == [['标题', '', ''], ['', '', '42']]
}

fn test_grid_refresh_paste_and_structure() ! {
	mut g := sample_grid()!
	g.execute(1, 3, GridCommand{ op: 'formula', formula: '=B2*C2' })!
	s, pos := g.store(grid_sample, 1, 1)!
	cell := visual_table_cell(s, pos) or { panic('no cell') }
	pasted := table_paste(s, pos, cell, '7\t6') or { panic('paste') }
	assert pasted.source.contains('A | 7 | 6 | 42 |')
	if _ := table_paste(s, pos, cell, '1\t2\t3') {
		assert false, 'Invalid rectangle was accepted'
	}
	assert table_edit_source(s, pos, cell, .delete_row) != none
	assert table_edit_source(s, pos, cell, .delete_column) == none
	g.execute(1, 3, GridCommand{ op: 'clear' })!
	g.execute(1, 1, GridCommand{ op: 'height', height: 70 })!
	src, at := g.store(grid_sample, 1, 1)!
	insert := table_edit_source(src, at, visual_table_cell(src, at) or { panic('cell') }, .row_above) or { panic('row') }
	idx := insert.source.index('| Name') or { panic('header') }
	_, spec := grid_metadata(insert.source, idx)!
	assert spec.rows == 4 && spec.heights[2] == 70
}

fn test_grid_insertions_move_formula_cells_and_references() ! {
	spec := GridSpec{
		rows: 4
		cols: 4
		heights: [0, 30, 40]
		formulas: {
			'D2': '=SUM(B2:C4)'
			'D4': '=A1(B4)+D2'
		}
	}
	column := spec.with_grid_insertion(false, 1) or { panic('column') }
	assert column.cols == 5
	assert column.formulas == {'E2': '=SUM(C2:D4)', 'E4': '=A1(C4)+E2'}
	row := column.with_grid_insertion(true, 2) or { panic('row') }
	assert row.rows == 5 && row.heights == [0, 30, 0, 40]
	assert row.formulas == {'E2': '=SUM(C2:D5)', 'E5': '=A1(C5)+E2'}
	assert spec.formulas['D2'] == '=SUM(B2:C4)'

	merged := GridSpec{ rows: 4, cols: 4, spans: [GridSpan{ r: 1, c: 1, down: 2, across: 2 }] }
	assert merged.with_grid_insertion(true, 2) == none
	assert merged.with_grid_insertion(false, 2) == none
	shifted := merged.with_grid_insertion(true, 1) or { panic('merge placement') }
	assert shifted.spans[0].r == 2 && shifted.spans[0].down == 2
}

fn test_grid_visual_edit_and_erase_refresh_totals() ! {
	mut g := sample_grid()!
	g.execute(1, 3, GridCommand{ op: 'formula', formula: '=B2*C2' })!
	src, pos := g.store(grid_sample, 1, 1)!
	mut app := Desktop{ source: src, mode: .edit }
	app.update_preview()!
	assert app.focus_table_position(pos)
	block := app.preview.visual_blocks[app.visual.active]
	assert app.visual_text() == '10'
	app.apply_visual_change(VisualChange{pos, pos + 2, '25'}, VisualChange{0, 2, '25'}, block.range, .table_cell, 2, true)
	assert app.source.contains('A | 25 | 3 | 75 |')
	assert app.erase_visual_block(app.preview.visual_blocks[app.visual.active])
	assert app.source.contains('A |  | 3 | 0 |')
	blank := app.current_blank() or { panic('blank') }
	app.type_in_visual_blank(blank, '6', 1)
	assert app.source.contains('A | 6 | 3 | 18 |')
	total := app.source.index('18 |') or { panic('total') }
	assert app.focus_table_position(total)
	assert !app.erase_visual_block(app.preview.visual_blocks[app.visual.active])
}

fn test_grid_sort_and_delete_preserve_formula_identity() ! {
	mut g := sample_grid()!
	g.execute(1, 3, GridCommand{ op: 'formula', formula: '=B2*C2+1' })!
	g.execute(2, 3, GridCommand{ op: 'formula', formula: '=B3*C3' })!
	g.execute(1, 3, GridCommand{ op: 'asc' })!
	assert g.cells[1] == ['B', '2', '4', '8']
	assert g.spec.formulas['D3'] == '=B3*C3+1'
	s, pos := g.store(grid_sample, 1, 1)!
	cell := visual_table_cell(s, pos) or { panic('cell') }
	change := table_edit_source(s, pos, cell, .delete_row) or { panic('delete') }
	assert change.source.contains('A | 10 | 3 | 31')
	_, spec := grid_metadata(change.source, change.source.index('| Name') or { panic('header') })!
	assert spec.formulas == {'D2': '=B2*C2+1'}
}
