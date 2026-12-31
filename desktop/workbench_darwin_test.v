module main

import ui

fn test_workbench_anchor_and_decisions() ! {
	text := '采购报告\n\n请请核对采购购金额。\n\n仓库的的收货登记已完成。\n\n请请核对采购购金额。'
	before := DecisionPoint{ text: text }
	rows := work_lines(text, ui.TextViewRange{})
	edits := [WorkEdit{3, '请请', '请', '重复'}, WorkEdit{3, '采购购', '采购', '错字'},
		WorkEdit{5, '的的', '的', '重复'}]
	answer := WorkResult{ model: true, edits: edits }
	point := work_suggestions(before, rows, answer, ui.TextViewRange{})!
	assert point.entries.len == 3
	assert point.text == text
	assert point.entries[0].author == 'MarkDocX AI'
	assert work_suggestions(point, rows, answer, ui.TextViewRange{})! == point
	first := point.decide([point.entries[0].id], true)!
	assert first.text.ends_with('请请核对采购购金额。')
	anchored := first.entries[1].anchor.locate(first.text) or { panic('anchor') }
	at := first.text.index('采购购') or { panic('text') }
	assert anchored.start == at
	second := first.decide([point.entries[1].id], false)!
	assert second.text == first.text
	last := second.decide([point.entries[2].id], true)!
	assert last.text.contains('请核对采购购金额。\n\n仓库的收货登记已完成。')
}

fn test_workbench_protects_structure_and_selection() ! {
	text := '# 标题\n\n项目 1300 元\n| 合计 | 1300 |\n```\n金额额\n```\n检查 `金额额`\n<!-- vmd-d1:金额额 -->\n请请对的的。\n请请与请请。'
	start := text.index('请请') or { panic('fixture') }
	selection := ui.TextViewRange{ start: start, end: start + '请请'.len }
	rows := work_lines(text, selection)
	assert rows.filter(it.selected != '').len == 1
	assert rows.filter(it.editable).map(it.line) == [3, 10, 11]
	edits := [WorkEdit{3, '1300', '1400', ''}, WorkEdit{3, ' 元', '%', ''},
		WorkEdit{4, '合计', '小计', ''}, WorkEdit{6, '金额额', '金额', ''},
		WorkEdit{8, '金额额', '金额', ''}, WorkEdit{10, '请请', '<b>', ''},
		WorkEdit{10, '请请', 'a\nb', ''}, WorkEdit{11, '请请', '请', ''},
		WorkEdit{500, '请', '请你', ''}]
	point := DecisionPoint{ text: text }
	assert work_suggestions(point, rows, WorkResult{ edits: edits }, selection)! == point
	scoped := WorkResult{
		selection: true
		edits:     [WorkEdit{10, '请请', '请', ''}, WorkEdit{10, '的的', '的', ''}]
	}
	assert work_suggestions(point, rows, scoped, selection)!.entries.len == 1
}
