module main

const smart_sample = '# 采购报告\n\n| 项目 | 数量 | 单价 | 金额 |\n| --- | ---: | ---: | ---: |\n| 纸箱 | 10 | 125 | **1,200.00** |\n| 胶带 | 5 | 20 | 100 |\n| 合计 | | | 1300 |\n\n合同总金额为人民币1,300.00元。\n\n预付30%，尾款60%。\n'

fn test_smart_quote_confirmation() ! {
	for src in [smart_sample, smart_sample.replace('\n', '\r\n')] {
		report := smart_check(src)!
		assert report.parts.map(it.after) == ['1,250.00', '1350', '1,350.00', '70%']
		assert report.parts[0].reason.contains('D2')
		base := DecisionPoint{ text: src }
		pending := reviewed_parts(base, report.parts, 'model', true, true)!
		assert pending.text == src
		ids := pending.entries.map(it.id)
		assert pending.decide(ids, false)!.text == src
		validate_check(pending, ids)!
		one := pending.decide([ids[0]], true)!
		validate_check(one, ids[1..])!
		done := one.decide(ids[1..], true)!
		assert done.text == src.replace('1,200', '1,250').replace('1300', '1350').replace('1,300', '1,350').replace('60%', '70%')
		assert smart_check(done.text)!.parts.len == 0
		if _ := validate_check(DecisionPoint{ ...pending, text: src.replace('125', '120') }, ids) {
			assert false
		}
	}
}

fn test_smart_ambiguity() ! {
	for s in [smart_sample.replace('单价', '含税单价'), smart_sample.replace('纸箱', '折扣'),
		smart_sample.replace('125', '125.001'), smart_sample.replace('125', '9999999999')] {
		assert smart_check(s)!.parts.map(it.after) == ['70%']
	}
	assert smart_check(smart_sample + '\n' + smart_sample)!.parts.len == 6
	assert smart_check('验收后30日内付款。\n\n验收后60日内付款。')!.notes.len == 1
	assert smart_check('预付30%，验收后支付60%，质保金10%。')!.parts.len == 0
	assert smart_check('预付30%，尾款30%。')!.parts[0].start == '预付30%，尾款'.len
}

fn test_check_formats_and_scope() ! {
	assert smart_check(smart_sample.replace('人民币1,300.00元', '**1,300.00**元'))!.parts[2].before == '1,300.00'
	assert smart_check(smart_sample.replace('合计 | | |', '合计 | — | — |'))!.parts.len == 4
	assert smart_check(smart_sample.replace('合计 | | |', '合计 | 含税 | |'))!.parts.len == 1
	assert smart_check(smart_sample.replace('合计 | | | 1300', '合计 | | | 1350'))!.parts.len == 3
	assert smart_check('合同总额为1350元。')!.notes.len == 1
}

fn test_priority_uses_only_existing_evidence() ! {
	mut e := InlineEdit{ check_summary: '已复算', rows: [AgentRow{7, '第 7 行 · D2 · 10 × 125 = 1250.00 元', 0}] }
	e.receive('{"tool":"read_passages","line":123,"answer":"金额不一致"}')!
	assert e.check_answer == ''
	e.receive('{"tool":"read_passages","line":7,"answer":"金额不一致"}')!
	assert e.check_answer == '建议优先复核第 7 行 · D2 · 10 × 125 = 1250.00 元'
}
