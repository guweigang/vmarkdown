module main

import os
import json2

fn test_link_generation_and_protection() ! {
	dir := os.join_path(@VMODROOT, 'desktop/tests/sources')
	source := os.read_file(os.join_path(dir, 'template.md'))!
	d := MarkdownHost{}.document_data(source)!
	f := d.template_form('a', '', NativeLayout{})!
	april := os.read_file(os.join_path(dir, 'april.csv'))!
	for ext in ['csv', 'json'] {
		name := 'purchase.' + ext
		file := fill_text_source(name, os.read_file(os.join_path(dir, name))!)!
		mut mapping := f.mapping(d, file)
		assert f.autofill(d, mapping)!.connection == none
		mapping.remember = true
		mapping.path = '/test/' + name
		filled := f.autofill(d, mapping)!
		saved := filled.connection or { panic('missing') }
		raw := saved.updated(mapping.path, saved.bases[0])!
		assert !raw.contains('private-column')
		link := json2.decode[DataConnection](raw)!
		old := link.generate(file)!
		assert old == link.bases[0]
		next := link.generate(fill_text_source('update.csv', april)!)!
		assert next.contains('5370') && next.contains('1920')
		assert link.merged('前言\n\n' + old + '\n\n备注', next)! == '前言\n\n' + next + '\n\n备注'
		if _ := link.merged(old.replace('5250', '0'), next) {
			assert false
		}
		if _ := link.generate(fill_text_source('update.csv', april.replace('数量', '改名'))!) {
			assert false
		}
		more := link.generate(fill_text_source('update.csv', april.trim_space() + '\n新供应商,2,50,7,160,12,2027 年 4 月')!)!
		assert more.contains('5470')
		less := link.generate(fill_text_source('update.csv', april.trim_space().all_before_last('\n'))!)!
		assert less.contains('5220') && !less.contains('西山纸业')
		assert link.generate(file)! == old
	}
}
