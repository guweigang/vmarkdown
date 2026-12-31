module main

import ui

fn test_proof_dates_and_terms() ! {
	src := '# 采购报告\n\n统一用语：供应商，不用供货商。\n\n供货商交货后，由供货商签字。\n\n合同生效日：2026年5月1日。\n\n合同到期日：2026年4月30日。\n\n2025-02-29 至 2025-06-01\n\n2024/02/29 至 2024/02/27\n\n~~~\n供货商 2026-02-31\n~~~'
	rows := proof_scan(src, 450, map[string]ui.TextViewRange{})!
	assert rows.map(it.group) == ['术语', '术语', '日期', '日期', '日期']
	assert rows[0].start != rows[1].start
	assert rows[1].after == '供应商'
	for row in rows {
		assert src[row.start..].starts_with(row.before)
	}
	p := rows[0]
	base := DecisionPoint{ text: src }
	next := ai_proposals(base, [InlinePart{ start: p.start, before: p.before, after: p.after, reason: p.reason }], '专业审校 · 术语', true)!
	ids := next.entries.map(it.id)
	validate_check(next, ids)!
	assert next.decide(ids, true)!.text == src.replace('供货商交货', '供应商交货')
	assert next.decide(ids, false)!.text == src
	if _ := validate_check(DecisionPoint{ ...next, text: src.replace('统一用语', '曾用名词') }, ids) {
		assert false
	}
	assert proof_report('采购报告.md', src, rows).contains('第 5 行')
}

fn test_proof_no_false_corrections() ! {
	src := '# 采购报告\n\n## 验收\n\n[验收](#验收) 与 [官网](https://example.org)\n\n2024年2月29日至2024年3月1日\n\n合同生效日：2025-01-01\n\n合同到期日：2025-12-31'
	p := build_preview(src)!
	assert proof_scan(src, 450, p.anchors)!.len == 0
	bad := src + '\n\n#### 跳级\n\n[失效](#missing) 与 [图一](#vmd-ref-missing)\n\n采购方与买方'
	rows := proof_scan(bad, 450, p.anchors)!
	assert rows.filter(it.group == '引用').len == 2
	assert rows.any(it.group == '格式')
	assert rows.any(it.group == '术语' && it.after == '')
	assert rows.all(it.after == '')
}
