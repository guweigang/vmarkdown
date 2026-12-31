module main

import json2

const plan_names = {
	'headings': '章节大纲'
	'table':    '表格内容'
	'formulas': '单元格公式'
	'reviews':  '审阅记录'
	'quotes':   '报价明细'
	'totals':   '复算合计'
	'contract': '核对合同'
	'proof':    '重复字校对'
}

fn local_steps(goal string) []string {
	q := goal.to_lower()
	mut steps := []string{}
	if q.contains_any_substr(['章节', '目录', '标题', '大纲', 'heading', 'outline']) {
		steps << 'headings'
	}
	if q.contains_any_substr(['表格', 'table']) { steps << 'table' }
	if q.contains_any_substr(['公式', 'formula']) { steps << 'formulas' }
	if q.contains_any_substr(['审阅', '修订', '批注', 'review', 'comment']) {
		steps << 'reviews'
	}
	if q.contains_any_substr(['报价', '单价', '明细', 'quote', 'price']) { steps << 'quotes' }
	if q.contains_any_substr(['合计', '总额', '金额', 'total']) { steps << 'totals' }
	if q.contains_any_substr(['合同', '付款', '条款', 'contract', 'payment']) {
		steps << 'contract'
	}
	if q.contains_any_substr(['校对', '错字', '重复字', '错别字', 'proofread', 'typo']) {
		steps << 'proof'
	}
	if steps.len == 0 && q.contains_any_substr(['采购', 'purchase']) { steps << 'contract' }
	return steps
}

fn plan_steps(raw []string) ![]string {
	if raw.len > 8 { return error('计划超出工具数量上限') }
	mut steps := []string{}
	for item in raw {
		if item !in plan_names { return error('计划包含未授权的操作') }
		if item in ['totals', 'contract'] && 'quotes' !in steps { steps << 'quotes' }
		if item == 'contract' && 'totals' !in steps { steps << 'totals' }
		if item !in steps { steps << item }
	}
	return steps
}

fn current_plan(turns []AgentTurn, version string) ?AgentTurn {
	for i := turns.len - 1; i >= 0; i-- {
		t := turns[i]
		if !t.tool.starts_with('task:') { continue }
		if t.version != version || t.done < 0 || t.done > t.plan.len || (t.done == t.plan.len && t.ask == '' && t.options.len == 0) {
			return none
		}
		valid := plan_steps(t.plan) or { return none }
		if valid != t.plan { return none }
		return t
	}
	return none
}

fn (mut app Desktop) plan_goal(goal string) ! {
	if goal.runes().len > 240 { return error('任务目标不能超过 240 字') }
	req := AgentRequest{ mode: 3, tool: 'plan_task', prompt: goal, rows: [AgentRow{1, 'headings table formulas reviews quotes totals contract proof', 0}], model: unsafe { cstring_to_vstring(C.mdx_agent_model()) }, port: C.mdx_agent_port(), offline: !C.mdx_agent_enabled() }
	app.start_agent(req, review_digest(app.source), 10, [])!
}

fn plan_turn(goal string, version string, proposed []string) !AgentTurn {
	required := plan_steps(local_steps(goal))!
	mut steps := plan_steps(proposed) or { []string{} }
	// Do not add unrelated document queries when the user named specific checks.
	if required.len > 0 && (steps.len != required.len || steps.any(it !in required)) { steps = [] }
	if 'proof' in steps && 'proof' !in required { steps = [] }
	model := steps.len > 0
	if !model { steps = required.clone() }
	if steps.len == 0 {
		return error('无法拆解，请明确要检查的项目，如报价、合同或公式')
	}
	return AgentTurn{ question: goal, tool: 'task:plan', version: version, plan: steps, model: model, answer: '执行计划 · ' + steps.map(plan_names[it]).join(' → ') }
}

fn (mut app Desktop) next_task(t AgentTurn) ! {
	item := t.plan[t.done]
	mut tool := match item {
		'headings' { 'list_headings' }
		'table', 'quotes', 'totals' { 'read_table' }
		'formulas' { 'list_formulas' }
		'reviews' { 'read_reviews' }
		else { 'read_passages' }
	}
	mut rows := []AgentRow{}
	mut edits := []WorkEdit{}
	if item in ['quotes', 'totals', 'contract', 'proof'] {
		report := audit_report(app.source)!
		match item {
			'quotes' { rows = report.prices.clone() }
			'totals' { rows = report.totals.clone() }
			'contract' { rows = report.terms.clone() }
			else {
				for e in report.edits {
					edits << e
					rows << AgentRow{e.line, e.before + ' → ' + e.after, 0}
					if edits.len == 6 { break }
				}
			}
		}
	} else {
		rows = agent_rows(app.source, app.review.entries, tool, '', 0)!
	}
	rows.sort_with_compare(fn (a &AgentRow, b &AgentRow) int {
		diff := b.score - a.score
		if diff != 0 { return diff }
		return int(a.text.starts_with('付款条件')) - int(b.text.starts_with('付款条件'))
	})
	if item == 'reviews' && app.review.entries.len > rows.len {
		rows << AgentRow{0, '另有 ${app.review.entries.len - rows.len} 条记录未能展示或定位，请查看审阅窗格', 0}
	}
	if rows.len == 0 { rows << AgentRow{0, '未找到匹配的' + plan_names[item], 0} }
	if rows.len > 6 {
		rows = rows[..5].clone()
		rows << AgentRow{0, '仅展示前五项，请复核其余内容', 0}
	}
	for mut row in rows {
		// Synthetic absence findings have no source location.
		line := if row.line == 1 && row.text in [
			'未找到明确的合同总额，无法判定一致性',
			'没有可核对的报价明细',
			'没有带金额列的报价表',
		] {
			0
		} else {
			row.line
		}
		flag := if item in ['quotes', 'totals', 'contract'] { row.score } else { 0 }
		row = AgentRow{line, agent_clip(row.text, 220).replace('\n', ' '), flag}
	}
	req := AgentRequest{ tool: tool, rows: rows, prompt: '${t.done + 1}/${t.plan.len} · ' + plan_names[item], model: 'task', port: 8080, offline: true }
	app.start_agent(req, t.version, 11 + t.done, edits)!
}

fn task_result(turns []AgentTurn, job AgentJob, text string) !AgentTurn {
	if job.step == 10 {
		reply := json2.decode[AgentReply](text) or { AgentReply{} }
		return plan_turn(job.request.prompt, job.version, if reply.tool == 'plan_task' && !job.request.offline {
			reply.steps
		} else {
			[]string{}
		})
	}
	prev := current_plan(turns, job.version) or { return error('任务已过期') }
	if prev.ask != '' { return error('请先处理追问') }
	if job.step == 30 {
		response := json2.decode[AgentReply](text) or { AgentReply{} }
		return adjusted_task(prev, if response.tool == 'plan_task' {
			response.steps
		} else {
			[]string{}
		})
	}
	if prev.options.len > 0 || job.step != prev.done + 11 { return error('任务进度已变化') }
	reply := json2.decode[AgentReply](text)!
	if reply.tool != job.request.tool || reply.answer != job.request.rows.map('L${it.line}  ' + it.text).join('\n') {
		return error('工具返回与文档证据不符，已暂停')
	}
	mut refs := []int{}
	mut lines := []string{}
	for r in job.request.rows {
		if r.line > 0 && r.line !in refs { refs << r.line }
		lines << if r.line > 0 { 'L${r.line}  ' + r.text } else { r.text }
	}
	done := prev.done + 1
	issues := prev.issues + job.request.rows.filter(it.score == 1).len
	return task_branch(prev, AgentTurn{ tool: 'task:' + job.request.tool, version: job.version, question: job.request.prompt, answer: lines.join('\n'), plan: prev.plan, done: done, issues: issues, refs: refs, line: refs[0] or { 0 }, edits: job.edits }, job.request.rows)
}
