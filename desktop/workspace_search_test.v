module main

fn test_workspace_search_uses_exact_live_byte_positions_for_repeated_chinese_hits() {
	source := '# 名称\r\n\r\n前缀匹配🙂匹配\r\n'
	hits := workspace_buffer_hits(SearchBuffer{ source: source }, '匹配', 3)
	assert hits.len == 2
	assert hits[0].line == 3
	assert hits[0].column == '前缀'.len
	assert hits[1].column == '前缀匹配🙂'.len
	assert workspace_hit_offset(source, hits[1], '匹配')? == '# 名称\r\n\r\n前缀匹配🙂'.len
	assert workspace_hit_offset('# 名称\n\n已改变', hits[1], '匹配') == none
}

fn test_workspace_search_passes_patterns_as_literal_arguments() {
	query := '-[work] "引用"'
	assert workspace_rg_args(query).last() == '.'
	args := workspace_rg_args(query)
	assert args[args.len - 3..] == ['--', query, '.']
	assert '--fixed-strings' in workspace_rg_args(query)
}

fn test_rendered_workspace_search_projects_markup_and_entities() {
	source := '# Example\n\n**匹配** &amp; [site](https://example.com)\n'
	preview := build_preview(source)!
	marked := source.index('**匹配**')?
	range := preview.workspace_rendered_hit(marked, marked + '**匹配**'.len)?
	assert preview.doc.text[range.start..range.end] == '匹配'
	entity := source.index('&amp;')?
	encoded := preview.workspace_rendered_hit(entity, entity + '&amp;'.len)?
	assert preview.doc.text[encoded.start..encoded.end] == '&'
	link := source.index('https://')?
	assert preview.workspace_rendered_hit(link, link + 'https://example.com'.len) == none
}
