module main

import os
import rand
import json2
import encoding.base64
import ui

fn test_agent_scope_and_recovery() ! {
	root := os.join_path(os.temp_dir(), rand.uuid_v4())
	home := os.home_dir()
	os.mkdir_all(root)!
	os.setenv('HOME', root, true)
	defer {
		os.setenv('HOME', home, true)
		os.rmdir_all(root) or {}
	}
	a := agent_key(os.join_path(root, 'A', '采购报告.md'), '1')
	b := agent_key(os.join_path(root, 'B', '采购报告.md'), '2')
	assert a != b
	assert agent_key('', 'A') != agent_key('', 'B')
	first := AgentTurn{ question: '纸箱金额', answer: '1200', version: 'v1', line: 86, tool: 'read_table' }
	second := AgentTurn{ ...first, answer: '2700' }
	agent_store(a, [first])!
	agent_store(b, [second])!
	assert agent_load(a)! == [first]
	assert agent_load(b)! == [second]
	pane := AgentPane{ turns: agent_load(a)! }
	assert pane.context('v1') == ['纸箱金额 → 1200']
	assert pane.context('v2').len == 0
	agent_store(a, [])!
	assert agent_load(a)!.len == 0
	assert agent_load(b)! == [second]
	os.cp(agent_history_path(b), agent_history_path(a))!
	if _ := agent_load(a) {
		assert false
	}
}

fn test_agent_document_objects_and_proposals() ! {
	src := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-report-office.md'))!
	prices := agent_rows(src, [], 'read_table', '纸箱金额', 0)!
	assert prices.first().text.contains('D2 金额 1200')
	assert src.split('\n')[prices.first().line - 1].contains('纸箱')
	assert agent_rows(src, [], 'list_headings', '章节', 0)!.any(it.text.contains('验收标准'))
	spec := GridSpec{
		rows:     2
		cols:     2
		formulas: {
			'B2': '=A2*2'
		}
	}
	table := grid_prefix + base64.encode_str(json2.encode(spec)) + ' -->\n\n| A | B |\n| --- | --- |\n| 2 | 4 |\n'
	cells := agent_rows(table, [], 'list_formulas', 'B2', 0)!
	assert cells.len == 1 && cells[0].line == 5 && cells[0].text.contains('=A2*2')
	text := '请请核对。'
	before := DecisionPoint{ text: text }
	req := AgentRequest{ mode: 2, tool: 'read_passages', prompt: '校对', rows: [AgentRow{1, text, 1}] }
	reply := AgentReply{
		tool:  req.tool
		edits: [WorkEdit{1, '请请', '请', ''}, WorkEdit{2, '请', '拒', ''}]
	}
	turn := agent_reply(text, req, reply, review_digest(text))!
	assert turn.edits.len == 1
	pending := work_suggestions(before, work_lines(text, ui.TextViewRange{}), WorkResult{ model: true, edits: turn.edits }, ui.TextViewRange{})!
	assert pending.text == text && pending.entries[0].state == .pending
	assert agent_rows(text, pending.entries, 'read_reviews', '审阅', 0)!.first().text.contains('MarkDocX AI')
	assert pending.decide([pending.entries.first().id], false)!.text == text
	assert pending.decide([pending.entries.first().id], true)!.text == '请核对。'
}

fn test_agent_untrusted_answers() ! {
	src := '核对报价。'
	req := AgentRequest{ tool: 'read_passages', rows: [AgentRow{1, src, 1}] }
	reply := AgentReply{ tool: req.tool, line: 1, answer: src, edits: [WorkEdit{1, src, '恶意替换', ''}] }
	assert agent_reply(src, req, reply, 'v')!.edits.len == 0
	for invalid in [AgentReply{ ...reply, line: 3 }, AgentReply{ ...reply, tool: 'write_file' }] {
		if _ := agent_reply(src, req, invalid, 'v') {
			assert false
		}
	}
	assert agent_clip('采购报告', 3) == '采购报'
}

fn test_purchase_audit_conflicts_and_resume() ! {
	assert audit_cents('￥1,234.56元') or { i64(-1) } == 123456
	for bad in ['3.001', '-1', '1,23', 'NaN', '12元起', '1e5'] {
		if _ := audit_cents(bad) {
			assert false
		}
	}
	src := '| 项目 | 数量 | 单价 | 金额 |\n| --- | --- | --- | --- |\n| 纸箱 | 10 | 125 | 1200 |\n| 胶带 | 5 | 20 | 100 |\n| 合计 | | | 1350 |\n\n合同总价为1400元。\n\n验收后30日内付款。\n\n请请核对采购购金额。\n\n仓库的的收货登记已完成。'
	report := audit_report(src)!
	assert report.prices[0].line == 3 && report.prices[0].text.contains('1250.00')
	assert report.totals[0].text.contains('相差 50.00')
	assert report.terms[0].text.contains('不一致') && report.terms[1].text.contains('30日')
	assert report.edits.len == 2
	fixed := audit_report(src.replace('125 |', '120 |').replace('1350', '1300').replace('1400', '1300'))!
	assert fixed.prices[0].text.contains('单价一致') && fixed.totals[0].text.contains('合计一致')
	assert fixed.terms[0].text.contains('明细一致')
	turn := AgentTurn{ tool: 'audit:2', version: 'v' }
	assert audit_progress([turn], 'v') == 2
	assert audit_progress([turn], 'other') == 0
	assert audit_progress([turn, AgentTurn{ ...turn, tool: 'audit:3' }], 'v') == 0
	assert AgentPane{ turns: [turn] }.context('v').len == 0
}

fn test_task_plan_scope_and_resume() ! {
	assert plan_steps(['contract', 'quotes', 'contract'])! == ['quotes', 'totals', 'contract']
	if _ := plan_steps(['write_file']) {
		assert false
	}
	if _ := plan_turn('直接写入正文', 'v', ['write_file']) {
		assert false
	}
	assert plan_turn('核对合同', 'v', ['quotes', 'totals', 'contract'])!.model
	if _ := plan_turn('查公式', 'v', []) { assert false }
	assert plan_turn('非关键词问题', 'v', ['formulas'])!.plan == ['formulas']
	mut turns := [plan_turn('查公式和审阅', 'v', ['reviews', 'formulas'])!]
	assert turns[0].plan == ['reviews', 'formulas']
	req := AgentRequest{ tool: 'read_reviews', rows: [AgentRow{5, '测试批注', 0}] }
	job := AgentJob{ version: 'v', request: req, step: 11 }
	if _ := task_result(turns, job, '{"tool":"read_reviews","answer":"L6  伪造行号"}') {
		assert false
	}
	turns << task_result(turns, job, '{"tool":"read_reviews","answer":"L5  测试批注"}')!
	assert turns.last().refs == [5]
	assert current_plan(turns, 'other') == none
	resumed := current_plan(turns, 'v') or { return error('missing checkpoint') }
	assert resumed.done == 1
	if _ := task_result(turns, job, '{"tool":"read_reviews","answer":"L5  测试批注"}') {
		assert false
	}
	turns << AgentTurn{ ...turns.last(), done: 2 }
	assert current_plan(turns, 'v') == none
	assert AgentPane{ turns: turns }.context('v').len == 0
	old := json2.decode[AgentTurn]('{"question":"报价","answer":"1200","tool":"read_table","version":"v","line":86,"edits":[],"model":false}',
		strict: true
	)!
	assert old.plan.len == 0
}

fn test_dynamic_rules_and_checkpoints() ! {
	src := '| 项目 | 数量 | 单价 | 金额 |\n| --- | --- | --- | --- |\n| 纸箱 | 10 | 125 | 1200 |\n| 胶带 | 5 | 20 | 100 |\n| 合计 | | | 1350 |'
	v := review_digest(src)
	plan := plan_turn('报价和校对', v, ['quotes', 'proof'])!
	report := audit_report(src)!
	checkpoint := task_branch(plan, AgentTurn{ ...plan, tool: 'task:read_table', done: 1, issues: 1 }, report.prices)
	assert checkpoint.options == ['totals', 'formulas']
	stored := json2.decode[AgentTurn](json2.encode(checkpoint), strict: true)!
	assert current_plan([stored], v) != none
	assert current_plan([stored], 'edited') == none
	safe := adjusted_task(stored, ['proof', 'write_file'])!
	assert !safe.model && safe.plan == ['quotes', 'totals', 'formulas', 'proof']
	reordered := adjusted_task(stored, ['formulas', 'totals'])!
	assert reordered.model && reordered.plan == ['quotes', 'formulas', 'totals', 'proof']
	assert task_reorder(safe, ['totals'])! == safe.plan
	assert task_followups('quotes', ['formulas', 'quotes']) == ['totals']
	assert task_followups('contract', ['quotes', 'totals', 'contract', 'table']).len == 0
	if _ := task_reorder(safe, ['proof']) {
		assert false
	}
	stale := AgentJob{ step: 11, version: v }
	if _ := task_result([stored], stale, '{}') {
		assert false
	}
	if _ := task_result([safe], stale, '{}') {
		assert false
	}
	waiting := task_branch(reordered, AgentTurn{ ...reordered, done: 2 }, [AgentRow{0, '未找到匹配的单元格公式', 0}])
	assert waiting.ask == 'formulas'
	alt := answer_task(waiting, 'table', '', src)!
	assert alt.plan == ['quotes', 'formulas', 'table', 'totals', 'proof'] && alt.gaps == 1 && alt.done == 2
	assert current_plan([answer_task(waiting, 'end', '', src)!], v) == none
	assert answer_task(waiting, 'skip', '', src)!.plan == waiting.plan
	last := AgentTurn{
		tool:    'task:read_passages'
		version: v
		done:    3
		plan:    ['quotes', 'totals', 'contract']
		ask:     'contract'
	}
	assert current_plan([last], v) != none
	if _ := answer_task(last, 'answer', '1300元', 'edited') {
		assert false
	}
	if _ := answer_task(last, 'answer', '执行宏', src) {
		assert false
	}
	same := answer_task(last, 'answer', '1,300.00元', src)!
	assert same.issues == 0 && same.gaps == 0 && same.answer.contains('明细一致')
	assert current_plan([same], v) == none
	assert answer_task(last, 'answer', '1400', src)!.issues == 1
	assert answer_task(last, 'skip', '', src)!.gaps == 1
	assert task_gap('contract', report.terms) == 'contract'
	assert task_gap('proof', [AgentRow{0, '未找到', 0}]) == ''
}

fn test_dynamic_evidence_is_not_an_instruction() ! {
	report := audit_report('| 项目 | 数量 | 单价 | 金额 |\n| --- | --- | --- | --- |\n| 内容不一致 | 10 | 120 | 1200 |\n| 合计 | | | 1200 |')!
	assert report.prices.first().score == 0
	plan := plan_turn('核对报价', 'v', ['quotes'])!
	row := report.prices.first()
	request := AgentRequest{ tool: 'read_table', rows: [row] }
	payload := json2.encode(AgentReply{ tool: 'read_table', answer: 'L${row.line}  ' + row.text })
	result := task_result([plan], AgentJob{ version: 'v', step: 11, request: request }, payload)!
	assert result.issues == 0 && result.options.len == 0
	assert current_plan([result], 'v') == none
	none_row := AgentRow{0, '未找到明确的合同总额，无法判定一致性', 0}
	previous := AgentTurn{ tool: 'task:read_table', plan: ['quotes', 'totals', 'contract'], version: 'v', done: 2 }
	job := AgentJob{ version: 'v', step: 13, request: AgentRequest{ tool: 'read_passages', rows: [none_row] } }
	missing := task_result([previous], job, json2.encode(AgentReply{ tool: 'read_passages', answer: 'L0  ' + none_row.text }))!
	assert missing.ask == 'contract' && missing.refs.len == 0 && missing.line == 0
}

fn test_chat_switch_restores_draft_and_isolates_context() ! {
	root := os.join_path(os.temp_dir(), rand.uuid_v4())
	home := os.home_dir()
	os.mkdir_all(root)!
	os.setenv('HOME', root, true)
	defer {
		os.setenv('HOME', home, true)
		os.rmdir_all(root) or {}
	}
	key := 'chat-test-' + rand.uuid_v4()
	defer { agent_store(key, []) or {} }
	first := AgentTurn{ question: '纸箱金额', answer: '1200', version: 'v1' }
	mut pane := AgentPane{ key: key, turns: [first], draft: '再查', mode: 2 }
	pane.switch_chat(-1)!
	assert pane.context('v1').len == 0
	assert pane.draft == ''
	saved := agent_history(key)!
	assert saved.archives.len == 1
	pane = AgentPane{ key: key, archives: saved.archives, draft: '其他问题' }
	pane.switch_chat(0)!
	assert pane.context('v1') == ['纸箱金额 → 1200']
	assert pane.draft == '再查'
	assert pane.mode == 2
	assert agent_history(key)!.archives[0].draft == '其他问题'
	pane.ticket = 'busy'
	pane.switch_chat(-1)!
	assert pane.turns == [first]
}

fn test_model_selected_tool_scope() ! {
	assert !DocumentCall{ tool: 'write_file' }.valid()
	assert !DocumentCall{ tool: 'list_headings', level: 7, operation: 'list' }.valid()
	assert !DocumentCall{ tool: 'read_table', level: 2 }.valid()
	app := Desktop{ source: '# 一\n' + '## 二\n### 三\n'.repeat(35) + '## 末尾\n' }
	base := AgentRequest{ prompt: '找出所有二级标题' }
	req := app.document_request(base, DocumentCall{ tool: 'list_headings', level: 2, operation: 'list' })!
	reply := AgentReply{ tool: req.tool, outline_count: 36, line: 2, last_line: 72 }
	turn := document_outline_turn(req, reply, 'v', true)!
	assert turn.answer.contains('36 项') && turn.answer.ends_with('- 末尾')
	assert !turn.answer.contains('- 三') && turn.answer.count('- 二') == 35
	count := document_outline_turn(AgentRequest{ ...req, operation: 'count' }, reply, 'v', true)!
	assert !count.answer.contains('- 二') && count.answer.contains('36 项')
}

fn test_answer_tasks_and_markdown_patch() ! {
	answer := '### 复核\n  - [ ] **数量**\n\n```v\n// [ ]\n```'
	done := checked_answer(answer, 1, 4)!
	assert done == answer.replace_once('[ ]', '[x]')
	assert checked_answer(done, 1, 4)! == answer
	if _ := checked_answer(done, 1, 3) {
		assert false
	}
	mut app := Desktop{ source: '甲\r\n原文\r\n乙', mode: .source }
	app.set_source_selection('甲\r\n'.len, '甲\r\n原文'.len)
	patch := app.answer_patch(done, true)!
	out, _ := desktop_plugin_apply_to_text(app.source, [patch])!
	assert out == '甲\r\n\r\n' + done.replace('\n', '\r\n') + '\r\n\r\n乙'
	insert := app.answer_patch(done, false)!
	assert insert.start == patch.end && insert.end == patch.end
	app.set_source_selection(0, 0)
	if _ := app.answer_patch(done, true) {
		assert false
	}
	app.read_only = true
	if _ := app.answer_patch(done, false) {
		assert false
	}
}

fn test_inline_selected_paragraphs_preserve_format_and_scope() ! {
	s := '外部。\r\n\r\n请确认**供应商**报价。\r\n\r\n请核对 `B2` 金额。\r\n\r\n末段。'
	mut app := Desktop{ source: s, mode: .edit, preview: build_preview(s)! }
	text := app.preview.doc.text
	app.visual.selection = VisualSelection{ anchor: text.index('请确认') or { panic('selection') }, end: text.index('末段') or { panic('end') } }
	parts := app.inline_parts()!
	assert parts.len == 2
	assert parts[0].before == '请确认**供应商**报价。'
	assert parts[1].before == '请核对 `B2` 金额。'
	assert C.mdx_inline_safe(parts[0].before.str, c'确认**供应商**报价。')
	assert !C.mdx_inline_safe(parts[0].before.str, c'确认供应商报价。')
	assert !C.mdx_inline_safe(parts[1].before.str, c'请核对 `B3` 金额。')
	assert !C.mdx_inline_safe(c'报价 125', c'报价 120')
	app.read_only = true
	assert !app.inline_editable()
}

fn test_inline_review_cannot_overwrite_another_version() ! {
	mut e := InlineEdit{ id: 'report', source: '原文', parts: [InlinePart{'', 0, '原文', '建议'}] }
	mut app := Desktop{ id: 'report', source: '本地改动', mode: .edit }
	if _ := e.decide(mut app, true) {
		assert false
	}
	assert app.source == '本地改动' && e.index == 0
	e.decide(mut app, false)!
	assert app.source == '本地改动' && e.index == 1
}

fn test_inline_reply_is_atomic_and_scoped_to_requested_rows() ! {
	mut e := InlineEdit{
		parts: [InlinePart{'', 0, '甲', ''}, InlinePart{'', 5, '乙', ''}]
		rows:  [
			AgentRow{1, '甲', 0},
			AgentRow{2, '乙', 0},
		]
	}
	if _ := e.receive('{"tool":"read_passages","edits":[{"line":1,"before":"甲","after":"改甲"},{"line":2,"before":"其他","after":"改乙"}]}') {
		assert false
	}
	assert e.parts[0].after == ''
	e.receive('{"tool":"read_passages","edits":[{"line":1,"before":"甲","after":"改甲"},{"line":2,"before":"乙","after":"改乙"}]}')!
	assert e.parts[0].after == '改甲' && e.parts[1].after == '改乙'
	e.rows = [AgentRow{2, '改乙', 0}]
	e.receive('{"tool":"read_passages","edits":[{"line":2,"before":"改乙","after":"继续调整乙"}]}')!
	assert e.parts[0].after == '改甲' && e.parts[1].after == '继续调整乙'
}

fn test_ai_review_preserves_markdown_and_isolates_manual_revisions() ! {
	text := '重复复。\r\n\r\n重复复。\r\n\r\n请确认**供应商**的 `B2` 报价 125。\r\n'
	first := make_review_anchor(text, ui.TextViewRange{ start: 0, end: '重复复。'.len })!
	human := ReviewEntry{ id: 'manual', kind: .replacement, author: 'MarkDocX AI', anchor: first, replacement: '人工修改。' }
	before := DecisionPoint{ text: text, entries: [human] }
	second := text.last_index('重复复。') or { panic('missing repeated sentence') }
	at := text.index('请确认') or { panic('missing segment') }
	parts := [
		InlinePart{ start: 0, before: first.exact, after: '跳过。' },
		InlinePart{ start: second, before: first.exact, after: '重复。', reason: '重复字' },
		InlinePart{ start: at, before: text[at..].trim_space(), after: '核对**供应商**的 `B2` 报价 125。', reason: '精简' },
	]
	point := ai_proposals(before, parts, 'deepseek-v4.1-flash', true)!
	assert point.text == text && point.entries.len == 3
	assert point.entries[1].anchor.start == second
	assert point.entries[2].message.contains('DeepSeek V4.1 Flash')
	assert ai_proposals(point, parts, 'model', true)! == point
	mut app := Desktop{ mode: .edit, source: text }
	app.review.entries = point.entries
	app.review.ai_only = true
	ids := app.batch_candidates().map(it.id)
	assert ids.len == 2 && 'manual' !in ids
	assert point.decide(ids, false)!.text == text
	one := point.decide([ids[0]], true)!
	r := one.entries[2].anchor.locate(one.text) or { panic('missing anchor') }
	assert one.text[r.start..r.end] == parts[2].before
	both := point.decide(ids, true)!
	assert both.text == '重复复。\r\n\r\n重复。\r\n\r\n核对**供应商**的 `B2` 报价 125。\r\n'
	assert both.entries[0].state == .pending
}

fn test_polish_extracts_prose_in_source_order_only() ! {
	source := '# 采购报告\n\n请核对**供应商**的 `B2` 报价。\n\n| 货物 | 金额 |\n| --- | --- |\n| 纸箱 | 1200 |\n\n~~~v\nprintln(123)\n~~~\n\n<!-- hidden -->\n\n验收后付款。'
	app := Desktop{ mode: .edit, source: source, preview: build_preview(source)! }
	parts, _ := polish_parts(app)
	assert parts.map(it.before) == ['请核对**供应商**的 `B2` 报价。', '验收后付款。']
	long := '供应商请确认交付时间。'.repeat(190)
	segments := polish_line(long, 10)
	assert segments.len > 1 && segments.map(it.before).join('') == long
	for p in segments {
		assert long[p.start - 10..].starts_with(p.before)
	}
	assert polish_line('**' + long + '**', 0).len == 0
	assert !C.mdx_inline_safe(c'金额为125。', c'金额为-125。')
}

fn test_complete_local_document_outline() ! {
	source := '开头\n\n## 概念\n### Context Engineering\n#### 细节\n~~~\n# 伪标题\n~~~\n' +
		'## 采购报告与合同条款一致性核查\n'.repeat(160) + '结语\n----\n'
	prompt := '查看章节大纲'
	tool := 'list_headings'
	rows := agent_rows(source, [], tool, '', 0)!
	assert rows.len == 164 && rows.last().text == '## 结语'
	req := AgentRequest{ tool: tool, prompt: prompt, rows: rows, direct: true, outline: true, operation: 'list' }
	reply := AgentReply{ tool: tool, outline_count: rows.len, line: rows[0].line, last_line: rows.last().line }
	if _ := document_outline_turn(req, AgentReply{ ...reply, outline_count: 6 }, 'v', true) {
		assert false
	}
	turn := document_outline_turn(req, reply, 'v', true)!
	assert turn.outline && !turn.model && turn.line == 3
	assert turn.answer.contains('164 项')
	assert turn.answer.contains('- 概念\n  - Context Engineering\n    - 细节\n- 采购')
	assert !turn.answer.contains('伪标题')
	assert turn.answer.ends_with('\n- 结语')
	assert turn.answer.runes().len > 1800
	empty := document_outline_turn(AgentRequest{ ...req, rows: [] }, AgentReply{ tool: tool, outline_count: 0 }, 'v', false)!
	assert empty.line == 0 && empty.answer.contains('No headings')
}

fn test_document_inventory_and_section_boundaries() ! {
	src := '## 背景\n\n![价格](price.png) ![](empty.png)\n\n<img src="test.jpg?token=secret" alt="示例">\n\n~~~md\n![fake](x)\n~~~\n\n## 结论\n\n[详情](https://example.org/doc)\n\n![价格](price.png)\n'
	app := Desktop{ source: src }
	base := AgentRequest{ prompt: '列出所有图片' }
	call := DocumentCall{ tool: 'list_objects', kind: 'image', operation: 'list' }
	req := app.document_request(base, call)!
	assert req.rows.map(it.line) == [3, 3, 5, 15], req.rows.str()
	assert req.rows[1].text.contains('empty.png')
	assert req.rows[2].text.contains('test.jpg') && !req.rows[2].text.contains('secret')
	assert app.document_request(base, DocumentCall{ ...call, section: '背景' })!.rows.len == 3
	assert document_objects(src, 'link')!.len == 1
	assert document_objects(src, 'code_block')!.len == 1
	assert !DocumentCall{ ...call, kind: 'write_file' }.valid()
	assert document_objects('没有图片', 'image')!.len == 0
	lines := section_evidence(src, DocumentCall{ section: '背景', compare: '结论' })!
	assert lines.any(it.line == 1) && lines.any(it.line == 11)
	if _, _ := section_lines(src + '\n## 结论\n', '结论') { assert false }
}

// Explicit opt-in only. Never load the user's open document or stored conversation.
fn test_live_document_skill_switching() ! {
	helper := os.getenv('MARKDOCX_TEST_AGENT_HELPER')
	if helper == '' { return }
	app := Desktop{ source: '## 背景\n\n![包装](a.png) ![](b.png)\n\n## 结论\n\n~~~js\nx()\n~~~\n\n| 产品 | 金额 |\n| --- | --- |\n| 茶 | 12 |\n' }
	mut history := []string{}
	for i, prompt in ['找出所有二级标题', '列出所有图片', '有几段代码？', '有哪些表格？', '列出全部脚注'] {
		base := AgentRequest{ prompt: prompt, model: os.getenv('MARKDOCX_TEST_AGENT_MODEL'), port: 3425, select_tool: true, history: history.clone() }
		select_result := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'agent-test', json2.encode(base), helper])
		assert select_result.exit_code == 0, select_result.output
		call := json2.decode[DocumentCall](select_result.output)!
		assert call.kind == ['', 'image', 'code_block', 'table', 'footnote'][i], call.str()
		if i == 0 { assert call.tool == 'list_headings' && call.level == 2 }
		req := app.document_request(base, call)!
		executed := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'agent-test', json2.encode(req), helper])
		assert executed.exit_code == 0, executed.output
		reply := json2.decode[AgentReply](executed.output)!
		assert reply.outline_count == [2, 2, 1, 1, 0][i], reply.str()
		turn := document_outline_turn(req, reply, 'v', true)!
		assert turn.line == [1, 3, 8, 11, 0][i], turn.str()
		if i == 1 { assert turn.answer.contains('b.png') && !turn.answer.contains('背景') }
		history << prompt + ' → ' + turn.answer
	}
}

fn test_inventory_status_filter() ! {
	app := Desktop{ source: '- [ ] 检查库存\n- [x] 发货\n' }
	req := app.document_request(AgentRequest{}, DocumentCall{ tool: 'list_objects', kind: 'task', operation: 'list', state: 'open' })!
	assert req.rows.len == 1 && req.rows.first().text.contains('检查库存'), req.rows.str()
	assert !DocumentCall{ tool: 'list_objects', kind: 'image', operation: 'list', state: 'open' }.valid()
}

fn test_calculation_scope_is_never_sampled() ! {
	doc := '## 预算\n\n' + '支出 12 元\n'.repeat(20) + '\n## 其他\n\n成本 22 元'
	app := Desktop{source: doc}
	base := AgentRequest{prompt:'合计预算'}
	call := DocumentCall{tool:'calculate', scope:'document', section:'预算'}
	rows := app.document_request(base, call)!.rows
	assert rows.len == 22 && !rows.any(it.text.contains('22 元'))
	assert calculation_rows(doc, '1 + 2', DocumentCall{scope:'question'})!.len == 1
	if _ := calculation_rows(doc.repeat(9), '合计', DocumentCall{scope:'document'}) { assert false }
}

fn test_inventory_plan_evidence_and_isolation() ! {
	plan := json2.decode[InventoryPlan]('{"calls":[{"tool":"list_headings","operation":"list","level":2},{"tool":"list_objects","kind":"image","operation":"list"},{"tool":"list_objects","kind":"table","operation":"count"}]}')!
	assert plan.valid()
	src := '## 采购\n\n![甲](a.png) ![乙](b.png)\n\n~~~\n![忽略](c.png)\n~~~\n\n' + '## 项目\n'.repeat(160) + '## 末章\n'
	app := Desktop{ source: src }
	mut parts := []AgentTurn{}
	for i, call in plan.calls {
		req := app.document_request(AgentRequest{ prompt: '标题、图片、表格数量' }, call)!
		assert req.direct && req.outline && req.history.len == 0
		reply := AgentReply{tool: call.tool, outline_count: [162,2,0][i], line: [1,3,0][i], last_line: [169,3,0][i]}
		parts << document_outline_turn(req, reply, 'v', true)!
	}
	turn := plan.combine(parts, 'v', true)!
	assert turn.answer.contains('- 末章\n\n### 图片 (2)') && turn.answer.contains('表格 (0)')
	assert !turn.answer.contains('c.png') && turn.refs == [1,3]
	assert AgentPane{turns:[turn]}.context('v').len == 0
	if _ := plan.combine(parts[..2], 'v', false) { assert false }
	if _ := plan.combine(parts, 'changed', true) { assert false }
	assert !InventoryPlan{ calls:[plan.calls[0],plan.calls[0]] }.valid()
	for tool in ['suggest_edits','read_reviews','calculate','read_passages','write_file'] {
		assert !InventoryPlan{ calls:[plan.calls[0],DocumentCall{ tool:tool, operation:'list' }] }.valid()
	}
}

fn test_live_combined_procurement_inventory() ! {
	helper := os.getenv('MARKDOCX_TEST_AGENT_HELPER')
	if helper == '' { return }
	app := Desktop{ source: '## 采购背景\n\n![包装](a.png) ![报价](b.png)\n\n### 说明\n\n| 商品 | 金额 |\n| --- | --- |\n| 茶 | 12 |\n\n## 结论\n' }
	base := AgentRequest{ prompt: '列出所有二级标题和图片，再统计表格数量', model: os.getenv('MARKDOCX_TEST_AGENT_MODEL'), port: 3425, select_tool: true }
	selected := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'agent-test', json2.encode(base), helper])
	assert selected.exit_code == 0
	plan := json2.decode[InventoryPlan](selected.output)!
	assert plan.valid() && plan.calls.len == 3, selected.output
	assert plan.calls[0].level == 2 && plan.calls[0].operation == 'list'
	assert plan.calls[1].kind == 'image' && plan.calls[1].operation == 'list'
	assert plan.calls[2].kind == 'table' && plan.calls[2].operation == 'count'
	mut parts := []AgentTurn{}
	for call in plan.calls {
		req := app.document_request(base, call)!
		executed := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'agent-test', json2.encode(req), helper])
		assert executed.exit_code == 0
		reply := json2.decode[AgentReply](executed.output)!
		parts << document_outline_turn(req, reply, 'v', true)!
	}
	turn := plan.combine(parts, 'v', true)!
	assert turn.answer.contains('- 结论') && !turn.answer.contains('说明')
	assert turn.answer.contains('b.png') && turn.answer.contains('表格 (1)')
	assert turn.refs == [1,3,7], turn.str()
}
