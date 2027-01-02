module main

import os

fn purchase_data_source() !string {
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-data.md'))!
	return source
}

fn test_data_update_and_conflicts() ! {
	source := purchase_data_source()!
	host := MarkdownHost{}
	d := host.document_data(source)!
	assert d.charts['quotes'] == 1
	assert d.index.variables['price'].text == '120'
	d.validate_targets(['price'])!
	edits := d.changes({
		'price': '150'
	})!
	next, _ := structure_edits(source, 0, edits)!
	assert next.contains('本期单价为 150 元')
	assert next.contains('| 海川包装 | 10 | 150 | 1500 |')
	assert next.contains('| 合计 |  |  | 4600 |')
	assert component_sources(next, {
		'@table quotes': true
	})!.tables['quotes'].rows[1][3] == '1500'
	reopened := host.document_data(next)!
	reopened.validate_targets(['price'])!
	assert reopened.changes({
		'price': '150'
	})!.len == 0
	for value in ['', '1.001', 'NaN', '1|2', '200\n', '--1', '123e4'] {
		if _ := d.changes({
			'price': value
		}) {
			assert false
		}
	}
	for bad in [source.replace('1200 |', '9999 |'),
		source.replace('本期单价为 120', '本期单价为 137'),
		source.replace('10 | 120', '10 | 130'), source.replace('南桥实业', '海川包装')] {
		x := host.document_data(bad)!
		if _ := x.changes({
			'price': '140'
		}) {
			assert false
		}
	}
	if _ := host.document_data(source + '\n\n<!-- vmd-var:price=150 -->\n') {
		assert false
	}
	assert host.document_data('~~~md\n<!-- vmd-var:price=9 -->\n~~~\n\n' + source)!.index.variables['price'].text == '120'
}

fn test_data_rebase_companion_fields_and_legacy_form() ! {
	host := MarkdownHost{}
	source := '<!-- vmd-var:item=纸箱 -->\n\n<!-- vmd-var:cost=20 -->\n\n纸箱的价格为 20 元。\n'
	mut d := host.document_data(source)!
	d.schema.targets = [
		DataTarget{ name: 'item', after: '的价格为 20 元。' },
		DataTarget{ name: 'cost', before: '纸箱的价格为 ', after: ' 元。' },
	]
	initial, _ := structure_edits(source, 0, [d.schema_change('')!])!
	ready := host.document_data(initial)!
	x, _ := structure_edits(initial, 0, ready.changes({
		'item': '防潮纸箱'
	})!)!
	reopened := host.document_data(x)!
	reopened.validate_targets(['item', 'cost'])!
	y, _ := structure_edits(x, 0, reopened.changes({
		'cost': '150'
		'item': '茶叶'
	})!)!
	assert y.contains('茶叶的价格为 150 元。')
	host.document_data(y)!.validate_targets(['item', 'cost'])!
	assert host.document_data(source)!.schema.targets.len == 0
}

fn test_data_reordered_rows_and_cycle() ! {
	host := MarkdownHost{}
	source := purchase_data_source()!
	reordered := source.replace('海川包装 | 10 | 120 | 1200', '中转 | 10 | 120 | 1200').replace('南桥实业 | 10 | 165 | 1650', '海川包装 | 10 | 120 | 1200').replace('中转 | 10 | 120 | 1200', '南桥实业 | 10 | 165 | 1650')
	model := host.document_data(reordered)!
	next, _ := structure_edits(reordered, 0, model.changes({
		'price': '180'
	})!)!
	assert next.contains('| 海川包装 | 10 | 180 | 1800 |')
	assert next.contains('| 南桥实业 | 10 | 165 | 1650 |')
	mut grid, _ := model.table_data('quotes')!
	grid.spec.formulas['D4'] = '=D5'
	bad, _ := grid.store(reordered, 1, 1)!
	cycle := host.document_data(bad)!
	if _ := cycle.changes({
		'price': '300'
	}) {
		assert false
	}
}

fn test_data_legacy_component_updates() ! {
	source := purchase_data_source()! + '\n~~~sample\n@var price\n~~~\n'
	mut idx := binding_index(source, [], {})!
	idx.blocks[0] = BindingBlock{ start: source.index('@var price') or { panic('ref') }, refs: ['@var price'] }
	edits := idx.changes(source, 0, BindingUpdates{ refs: ['@var price'], vars: {
		'price': '140'
	} })!
	next, _ := structure_edits(source, 0, edits)!
	assert next.contains('本期单价为 140 元')
	assert next.contains('| 海川包装 | 10 | 140 | 1400 |')
	assert next.contains('| 合计 |  |  | 4500 |')
}
