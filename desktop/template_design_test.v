module main

import os

fn test_template_rules() ! {
	src := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-template.md'))! + '\n需经财务复核。\n'
	host := MarkdownHost{}
	d := host.document_data(src)!
	g, _ := d.table_data('quotes')!
	spec := TemplateDesign{
		fields:     {
			'price': TemplateField{ label: '单价', initial: '150', low: '100', high: '200' }
			'month': TemplateField{ optional: true }
		}
		clauses:    [TemplateClause{'price', 3, '150', '需经财务复核。'}]
		repeat_row: TemplateRepeat{'quotes', 1, g.cells[0], g.cells[1][0]}
	}
	base, _ := structure_edits(src, 0, [d.design_edit(spec)!])!
	doc := host.document_data(base)!
	mut form := doc.template_form('x', '', NativeLayout{})!
	form.values['month'] = ''
	form.values['quantity'] = '12'
	added := [['东城', '2', '100', '', '8'], ['西山', '3', '50', '', '9']]
	result := doc.filled_preview(form.values, added)!
	assert result.text.contains('需经财务复核。')
	assert !result.text.contains(design_prefix)
	assert result.text.contains('2027 年 1 月')
	assert result.text.contains('| 东城 | 2 | 100 | 200 |')
	assert result.text.contains('| 合计 |  |  | 5250 |')
	final := host.document_data(result.text)!
	final.validate_targets(form.fields)!
	grid, _ := final.table_data('quotes')!
	assert grid.spec.formulas['D4'] == '=B4*C4'
	assert grid.spec.formulas['D7'] == '=SUM(D2:D6)'
	form.values['price'] = '149'
	assert !doc.template_preview(form.values)!.text.contains('需经财务复核。')
	if _ := doc.filled_preview(form.values, [added[0], added[0]]) {
		assert false
	}
	if _ := doc.filled_preview(form.values, [['新供应商', '1', '125.001', '', '4']]) {
		assert false
	}
	for changed in [base + '\n需经财务复核。\n',
		base.replace('需经财务复核。', '待核对。'),
		base.replace('供应商 | 数量', '供应商 | 总数量')] {
		stale := host.document_data(changed)!
		if _ := stale.template_preview(form.values) {
			assert false
		}
	}
	last := TemplateDesign{ ...spec, repeat_row: TemplateRepeat{'quotes', 3, g.cells[0], g.cells[3][0]} }
	last_src, _ := structure_edits(src, 0, [d.design_edit(last)!])!
	last_doc := host.document_data(last_src)!
	last_result := last_doc.filled_preview(form.values, added)!
	assert last_result.text.contains('| 合计 |  |  | 5238 |')
	form.values['price'] = '201'
	if _ := doc.template_preview(form.values) {
		assert false
	}
	date := TemplateField{ mode: 1 }
	date.validate('text', '2028-02-29')!
	if _ := date.validate('text', '2027-02-29') {
		assert false
	}
	enum_field := TemplateField{ mode: 2, options: ['月结', '预付'] }
	enum_field.validate('text', '月结')!
	if _ := enum_field.validate('text', '现金') {
		assert false
	}
}
