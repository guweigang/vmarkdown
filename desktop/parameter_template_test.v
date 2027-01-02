module main

import os

fn test_template_preview_protection() ! {
	src := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-template.md'))!
	host := MarkdownHost{}
	d := host.document_data(src)!
	f := d.template_form('sample', '', NativeLayout{})!
	assert f.fields == ['month', 'quantity', 'price']
	assert d.template_preview(f.values)!.text == src
	mut values := f.values.clone()
	values['price'] = '150'
	values['quantity'] = '12'
	values['month'] = '2027 年 2 月'
	result := d.template_preview(values)!
	assert result.results == [['quotes · D2', '1200 → 1800'], ['quotes · D5', '4300 → 4900']]
	assert result.text.contains('150 元，采购数量为 12 件')
	assert d.source == src
	second := host.document_data(result.text)!
	assert second.template_preview(f.values)!.text.contains('120 元，采购数量为 10 件')
	for invalid in ['', '0.015', 'NaN', '20|30'] {
		values['price'] = invalid
		if _ := d.template_preview(values) {
			assert false
		}
	}
	values.delete('price')
	if _ := d.template_preview(values) {
		assert false
	}
	for invalid in [src.replace('1200 |', '1201 |'), src.replace('10 件', '11 件'),
		src.replace('南桥实业', '海川包装')] {
		other := host.document_data(invalid)!
		if _ := other.template_preview(f.values) {
			assert false
		}
	}
}
