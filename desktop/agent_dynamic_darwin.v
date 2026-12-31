module main

import ui

// Only validated results can request a finite set of additional checks.
fn task_followups(item string, completed []string) []string {
	options := match item {
		'quotes' { ['totals', 'formulas'] }
		'totals' { ['contract'] }
		'contract' { ['table'] }
		else { []string{} }
	}
	return options.filter(it !in completed)
}

fn task_gap(item string, rows []AgentRow) string {
	if item == 'proof' { return '' }
	if rows.all(it.line == 0) { return item }
	match item {
		'quotes' {
			if rows.any(it.text.contains_any_substr(['没有可核对', '缺少数量',
				'金额无法识别', '数量或单价需人工核对'])) {
				return item
			}
		}
		'totals' {
			if rows.any(it.text.contains_any_substr(['没有带金额', '缺少唯一合计',
				'合计无法识别'])) {
				return item
			}
		}
		'contract' {
			if rows.any(it.text.starts_with('未找到明确的合同总额')) { return item }
			if rows.any(it.text.contains('金额或报价表不唯一')) { return 'ambiguous' }
		}
		else {}
	}
	return ''
}

fn gap_question(gap string, plan []string) string {
	if gap == 'contract' {
		return '合同总额是多少？可输入人民币金额，或跳过此项。'
	}
	label := plan_names[gap] or { '合同金额' }
	if 'table' !in plan && gap != 'table' {
		return '${label}依据不足。要改查表格，还是跳过此项？'
	}
	return '${label}依据不足。要跳过此项，还是结束任务？'
}

fn task_summary(t AgentTurn) AgentTurn {
	if t.done != t.plan.len || t.ask != '' || t.options.len > 0 { return t }
	return AgentTurn{ ...t, answer: t.answer + '\n任务完成 · ${t.done} 步 · 已展示差异 ${t.issues} 项 · 待核实 ${t.gaps} 项' }
}

fn task_branch(prev AgentTurn, result AgentTurn, rows []AgentRow) AgentTurn {
	item := prev.plan[prev.done]
	gap := task_gap(item, rows)
	options := if result.issues > prev.issues {
		task_followups(item, prev.plan[..result.done])
	} else {
		[]string{}
	}
	mut answer := result.answer
	if gap != '' {
		answer += '\n' + gap_question(gap, prev.plan)
	} else if options.len > 0 {
		answer += '\n发现差异，需要调整后续核查。'
	}
	return task_summary(AgentTurn{ ...result, ask: gap, options: options, gaps: prev.gaps, answer: answer })
}

// Preserve the committed prefix, then promote pending checks without replaying any.
fn task_reorder(t AgentTurn, requested []string) ![]string {
	mut next := t.plan[..t.done].clone()
	for item in requested {
		if item !in ['table', 'totals', 'formulas', 'contract'] {
			return error('禁止追加此操作')
		}
		if item !in next { next << item }
	}
	for item in t.plan[t.done..] { if item !in next { next << item } }
	if plan_steps(next)! != next { return error('工具依赖异常') }
	return next
}

fn adjusted_task(t AgentTurn, proposed []string) !AgentTurn {
	if t.ask != '' || t.done < 1 || t.options.len == 0 || t.options != task_followups(t.plan[t.done - 1], t.plan[..t.done]) {
		return error('调整请求已过期')
	}
	use_model := proposed.len == t.options.len && t.options.all(it in proposed)
	steps := task_reorder(t, if use_model { proposed } else { t.options })!
	mut notes := []string{}
	for id in steps[t.done..] {
		if id !in t.options { continue }
		notes << (if id in t.plan { '优先' } else { '追加' }) + plan_names[id]
	}
	return AgentTurn{ tool: 'task:adjust', question: plan_names[t.plan[t.done - 1]] + '出现差异', answer: notes.join('、') + '\n后续 · ' + steps[t.done..].map(plan_names[it]).join(' → '), version: t.version, plan: steps, done: t.done, gaps: t.gaps, issues: t.issues, model: use_model }
}

fn answer_task(t AgentTurn, choice string, input string, source string) !AgentTurn {
	if t.ask == '' || t.version != review_digest(source) { return error('追问已过期') }
	mut plan := t.plan.clone()
	mut gaps := t.gaps + 1
	mut issues := t.issues
	mut note := '已跳过，保留为待核实。'
	if choice == 'end' {
		return AgentTurn{ tool: 'task:end', question: '任务已结束', answer: '未解决的项目仍需核实，未执行剩余步骤。', version: t.version }
	} else if choice == 'table' && 'table' !in plan && t.ask != 'table' {
		plan = task_reorder(t, ['table'])!
		note = '先检查表格原始数据，缺少的依据仍待核实。'
	} else if choice == 'answer' && t.ask == 'contract' {
		amount := audit_cents(input) or { return error('请输入人民币金额，例如 1300.00，或选择跳过') }
		report := audit_report(source)!
		note = '用户补充合同金额 ' + audit_amount(amount)
		if report.sum_cents >= 0 {
			gaps--
			if amount != report.sum_cents {
				issues++
				note += '，与明细不一致'
			} else {
				note += '，与明细一致'
			}
			note += '（明细 ' + audit_amount(report.sum_cents) + '）'
		} else {
			note += '，无法确定唯一明细合计，仍待核实。'
		}
	} else if choice != 'skip' {
		return error('请选择追问的处理方式')
	}
	return task_summary(AgentTurn{ tool: 'task:answer', question: '处理追问', answer: note, version: t.version, plan: plan, done: t.done, gaps: gaps, issues: issues, options: t.options })
}

fn (mut app Desktop) store_step(t AgentTurn) ! {
	mut saved := app.agent.turns.clone()
	saved << t
	if saved.len > 30 { saved.delete(0) }
	save_chats(app.agent.key, saved, app.agent.archives)!
	app.agent.turns = saved
	app.agent.notice = ''
}

fn (mut app Desktop) advance_task(t AgentTurn, resume bool) ! {
	if t.ask != '' { return }
	if t.options.len > 0 {
		if resume || !C.mdx_agent_enabled() {
			adjusted := adjusted_task(t, [])!
			app.store_step(adjusted)!
			app.next_task(adjusted)!
			return
		}
		reason := plan_names[t.plan[t.done - 1]] + '出现差异。请按核查优先级排列所有候选步骤，每项出现一次。'
		req := AgentRequest{ mode: 3, tool: 'plan_task', prompt: reason, rows: [AgentRow{1, t.options.join(' '), 0}], model: unsafe { cstring_to_vstring(C.mdx_agent_model()) }, port: C.mdx_agent_port() }
		app.start_agent(req, t.version, 30, [])!
		return
	}
	if t.done < t.plan.len { app.next_task(t)! }
}

fn (mut app Desktop) resolve_gap(t AgentTurn, choice string) ! {
	result := answer_task(t, choice, ui.text('agent:input:' + app.id).trim_space(), app.source)!
	app.store_step(result)!
	if choice == 'answer' {
		app.agent.draft = ''
	}
	ui.refresh()
	app.advance_task(result, false)!
}
