module main

import os

fn test_fill_source_snapshot() ! {
	dir := os.join_path(@VMODROOT, 'desktop/tests/sources')
	source := os.read_file(os.join_path(dir, 'template.md'))!
	d := MarkdownHost{}.document_data(source)!
	f := d.template_form('a', '', NativeLayout{})!
	for ext in ['csv', 'json'] {
		name := 'purchase.' + ext
		file := fill_text_source(name, os.read_file(os.join_path(dir, name))!)!
		m := f.mapping(d, file)
		assert m.details
		next := f.autofill(d, m)!
		result := next.preview or { panic('result') }
		assert result.text.contains('| 合计 |  |  | 5250 |')
		assert result.text.contains('2027 年 3 月')
		assert !result.text.contains('private-column')
		assert next.autofill(d, m)!.rows.len == 2
		assert f.rows.len == 0
		assert f.values['quantity'] == '10'
		assert f.source == source
	}
	for raw in ['a,A\n1,2', 'a,b\n1', 'a,b\n"x,2', 'a,b\n,'] {
		if _ := fill_text_source('x.csv', raw) {
			assert false
		}
	}
	for raw in ['[{"x":1,"x":2}]', '[{"a":{}}]', '[]', '["text"]', 'null', '{"x":1} bad'] {
		if _ := fill_text_source('x.json', raw) {
			assert false
		}
	}
	quoted := fill_text_source('sample.csv', '\ufeffmonth,code\r\n"2027, Q2",0012\r\n')!
	assert quoted.rows[0] == ['2027, Q2', '0012']
	too_many := fill_text_source('many.csv', '供应商,数量,单价,交期\n' + 'a,1,1,1\n'.repeat(51))!
	if _ := f.autofill(d, f.mapping(d, too_many)) {
		assert false
	}
	stale := MarkdownHost{}.document_data(source + '\nnew paragraph')!
	if _ := f.autofill(stale, f.mapping(d, quoted)) {
		assert false
	}
	single := fill_text_source('x.json', '{"month":"2027-04","quantity":12,"price":140}')!
	assert !f.mapping(d, single).details
	x := f.autofill(d, f.mapping(d, single))!
	p := x.preview or { panic('no preview') }
	assert !p.text.contains('需经财务复核')
	assert p.text.contains('4780')
	for raw in ['price\n100\n200', 'price\n300', 'price\n100.002',
		'供应商,数量,单价,交期\na,5,50,1\na,8,25,1', '供应商,数量,单价,交期\na,5,50,',
		'供应商,数量,单价,交期\na,5,50.123,2', '供应商\na', 'unknown\n5'] {
		file := fill_text_source('a.csv', raw)!
		if _ := f.autofill(d, f.mapping(d, file)) {
			assert false, raw
		}
	}
	assert f.source == source
}
