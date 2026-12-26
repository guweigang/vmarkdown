module main

import ui

fn test_move_rows_keeps_data_heights_formula_identity_and_range_order() {
	grid := Grid{
		cells: [['项目', '金额'], ['甲', '1'], ['乙', '2'], ['丙', '3'], ['合计', '4']]
		spec: GridSpec{rows: 5, cols: 2, heights: [0, 24, 32, 40], formulas: {'B5': '=SUM(B2:B3)'}}
	}
	move := GridMove{row: true, first: 1, last: 2, step: 1}.permutation(5) or { panic(err) }
	next := grid.reordered(move) or { panic(err) }
	assert next.cells.map(it[0]) == ['项目', '丙', '甲', '乙', '合计']
	assert next.spec.heights == [0, 40, 24, 32, 0]
	assert next.spec.formulas['B5'] == '=SUM(B3:B4)'
	assert grid.cells[1][0] == '甲'
	bad := GridMove{row: true, first: 2, last: 2, step: 1}.permutation(5) or { panic(err) }
	if _ := grid.reordered(bad) { assert false, 'a discontinuous dependency must be rejected' }
	header := GridMove{row: true, first: 1, last: 1, step: -1}
	if _ := header.permutation(5) { assert false, 'header row must stay fixed' }
}

fn test_move_columns_updates_formula_cells_alignment_and_merges() {
	grid := Grid{
		delim: '| :-------- | ----: | :---: |'
		cells: [['项目', '金额', '折扣'], ['茶', '1200', '96'], ['咖啡', '600', '24']]
		spec: GridSpec{rows: 3, cols: 3, formulas: {
			'C2': '=TIERED_DISCOUNT(B2)'
			'C3': '=C2+B3'
		}, spans: [GridSpan{r: 1, c: 0, down: 2, across: 1, saved: ['茶', '咖啡']}]}
	}
	move := GridMove{first: 2, last: 2, step: -1}.permutation(3) or { panic(err) }
	next := grid.reordered(move) or { panic(err) }
	assert next.delim == '| :-------- | :---: | ----: |'
	assert next.spec.spans == grid.spec.spans
	assert next.spec.formulas == {'B2': '=TIERED_DISCOUNT(C2)', 'B3': '=B2+C3'}
	assert next.cells[1] == ['茶', '96', '1200']
	merged := Grid{...grid, spec: GridSpec{rows: 3, cols: 3, spans: [
		GridSpan{r: 1, c: 0, down: 1, across: 2, saved: ['茶', '1200']},
	]}}
	if _ := merged.reordered(move) { assert false, 'a split merge must be rejected' }
}

fn test_table_axis_drop_moves_groups_over_multiple_slots() {
	drag := TableAxisDrag{row: true, first: 1, last: 2}
	assert drag.move_at(1) == none && drag.move_at(3) == none
	move := drag.move_at(8) or { panic('missing downstream move') }
	permutation := move.permutation(9) or { panic(err) }
	assert permutation.order == [0, 3, 4, 5, 6, 7, 1, 2, 8]
	spec := GridSpec{rows: 9, cols: 3, formulas: {'C2': '=B2/10', 'C9': '=SUM(B2:B3)+C2'}}
	updated := spec.reordered(permutation) or { panic(err) }
	assert updated.formulas == {'C7': '=B7/10', 'C9': '=SUM(B7:B8)+C7'}
	reverse := GridMove{row: true, first: 6, last: 7, step: -5}.permutation(9) or { panic(err) }
	assert reverse.order == [0, 6, 7, 1, 2, 3, 4, 5, 8]
	mut restored := []int{}
	for index in reverse.order { restored << permutation.order[index] }
	assert restored == [0, 1, 2, 3, 4, 5, 6, 7, 8]
}


fn test_zoomed_table_axes_keep_logical_row_borders() {
	layout := ui.TextViewLayout{
		items: [
			ui.TextViewItem{kind: .fill, frame: ui.rect(30, 10, 1, 64), grid_col: 0, container: -1},
			ui.TextViewItem{kind: .fill, frame: ui.rect(110, 10, 1, 64), grid_col: 1, container: -1},
			ui.TextViewItem{kind: .fill, frame: ui.rect(190, 10, 1, 64), grid_col: 2, container: -1},
			ui.TextViewItem{kind: .fill, frame: ui.rect(30, 10, 162, 1), grid_row: 0, container: -1},
			ui.TextViewItem{kind: .fill, frame: ui.rect(30, 42, 162, 1), grid_row: 1, container: -1},
			ui.TextViewItem{kind: .fill, frame: ui.rect(30, 74, 162, 1), grid_row: 2, container: -1},
		]
	}
	axes := table_axes_at(layout, 40, 70) or { panic('missing zoomed table axes') }
	assert axes.rows.map(it.index) == [0, 1, 2]
	assert (table_axis_index(axes.rows, 70) or { panic('missing zoomed row') }) == 1
}
