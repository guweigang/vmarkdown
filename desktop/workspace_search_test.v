module main

import ui

fn workspace_search_test_results(panel ui.Element) ui.Element {
	mut results := panel.children.last()
	if results.id == 'workspace-search-results-surface' {
		results = results.children.last()
	}
	assert results.id == workspace_results_id
	return results
}

fn test_workspace_search_mounts_results_around_the_scroll_position() {
	mut pane := WorkspaceSearchPane{ query: '队列' }
	pane.result.hits = workspace_buffer_hits(SearchBuffer{
		source: '任务队列\n'.repeat(workspace_search_limit)
	}, pane.query, workspace_search_limit)
	frame := ui.rect(0, 0, 1080, 760)
	theme := ui.component_theme_default_set().theme(false)
	first := workspace_search_test_results(pane.overlay('/tmp', frame, theme))
	assert first.children.any(it.id == 'workspace-search-hit:0')
	assert first.children.len < 35
	last_y := workspace_group_height + (workspace_search_limit - 1) * workspace_hit_step
	pane.scroll_y = last_y - workspace_search_height(frame.height) + workspace_hit_step
	pane.selected = workspace_search_limit - 1
	last := workspace_search_test_results(pane.overlay('/tmp', frame, theme))
	assert !last.children.any(it.id == 'workspace-search-hit:0')
	assert last.children.len < 35
	final_hit := last.children.filter(it.id == 'workspace-search-hit:${workspace_search_limit - 1}')[0]
	assert final_hit.frame.y == last_y && final_hit.box.border_top > 0
	assert last.children.last().frame.y == last_y + workspace_hit_step - 1
}

fn test_workspace_search_excerpt_highlights_literal_matches_in_both_themes() {
	style := ui.TextStyle{ size: 13 }
	hits := workspace_buffer_hits(SearchBuffer{ source: '前缀队列🙂队列' }, '队列', 4)
	caption, matches := workspace_hit_excerpt(hits[1], '队列', 500, style)
	assert caption == '1   前缀队列🙂队列'
	assert matches.map(caption[it.start..it.end]) == ['队列', '队列']
	for dark in [false, true] {
		color := workspace_match_background(dark)
		marks := workspace_hit_labels(caption, matches, style, color).filter(it.kind == .view)
		assert marks.len == 2
		assert marks.all(it.box.bg == color && it.children[0].text == '队列')
	}
	numeric, numbers := workspace_hit_excerpt(WorkspaceHit{ line: 42, text: '42' }, '42', 500, style)
	assert numeric == '42   42'
	assert numbers == [ui.TextViewRange{ start: 5, end: 7 }]
}

fn test_workspace_search_excerpt_keeps_a_late_match_in_a_narrow_row() {
	style := ui.TextStyle{ size: 13 }
	hit := workspace_buffer_hits(SearchBuffer{
		source: '前'.repeat(150) + '队列' + '后'.repeat(150)
	}, '队列', 1)[0]
	caption, matches := workspace_hit_excerpt(hit, '队列', 125, style)
	assert caption.starts_with('1   …') && caption.ends_with('…')
	assert ui.measure_text_width(caption, style) <= 125
	assert matches.map(caption[it.start..it.end]) == ['队列']
}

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
