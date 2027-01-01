module main

import json2
import rand

const workflow_limit = 8

fn workflow_pending(turns []AgentTurn, version string) bool {
	if turns.len == 0 { return false }
	last := turns.last()
	return last.flow != '' && last.version == version && last.tool in ['task:plan', 'task:flow']
}

fn workflow_root(goal string, version string, model string, port int) !AgentTurn {
	if goal.trim_space() == '' || goal.runes().len > 240 || model == '' {
		return error('请明确任务目标并选择模型 / Specify a goal and model')
	}
	return AgentTurn{
		flow:       rand.uuid_v4()
		tool:       'task:plan'
		model_name: model
		flow_port:  port
		version:    version
		question:   goal
		answer:     '根据文稿证据逐步核查，最多 8 步。修改需预览确认。'
	}
}

fn (mut app Desktop) begin_workflow(goal string) ! {
	if !C.mdx_agent_enabled() { return error('请先选择可用的模型 / Select a model') }
	root := workflow_root(goal, review_digest(app.source), unsafe { cstring_to_vstring(C.mdx_agent_model()) }, C.mdx_agent_port())!
	app.store_step(root)!
	app.agent.draft = ''
	app.agent.follow = 0
	app.continue_workflow()!
}

// Rebuild only the consecutive committed prefix of this task, never archived turns.
fn workflow_prefix(turns []AgentTurn, version string) !(AgentTurn, []WorkflowReceipt) {
	invalid := '任务已结束或文稿已变化 / Task finished or stale'
	if !workflow_pending(turns, version) { return error(invalid) }
	last := turns.last()
	if last.done < 0 || last.done >= workflow_limit || last.done >= turns.len {
		return error(invalid)
	}
	begin := turns.len - 1 - last.done
	root := turns[begin]
	if root.tool != 'task:plan' || root.done != 0 || root.version != version || root.flow != last.flow {
		return error(invalid)
	}
	mut records := []WorkflowReceipt{}
	for i in begin + 1 .. turns.len {
		t := turns[i]
		if t.tool != 'task:flow' || t.flow != root.flow || t.version != version || t.done != i - begin || t.records.len != 1 {
			return error(invalid)
		}
		r := t.records[0]
		if r.action !in ['compute', 'inspect_cells', 'verify_claim'] || r.signature == '' || records.any(it.signature == r.signature) {
			return error(invalid)
		}
		records << r
	}
	return root, records
}

// Share only the disposition and object IDs. The model never rewrites
// previously confirmed values when continuing an existing proposal.
fn (pane AgentPane) prior_proposal(version string) (string, []string, []string) {
	for i := pane.turns.len - 1; i >= 0; i-- {
		turn := pane.turns[i].at_version(version)
		if turn.changes.len == 0 { continue }
		if turn.anchors.len != turn.changes.len && turn.version != version && turn.applied_version != version { return 'changed', []string{}, []string{} }
		mut remaining := []string{}
		mut applied := []string{}
		mut skipped := false
		for j,item in turn.changes {
			if turn.rejected_mask & (1 << j) != 0 && (turn.version == version || turn.applied_mask & (1 << j) == 0) { continue }
			if turn.applied_version == version && turn.blocked_mask & (1 << j) != 0 {
				skipped = true
				continue
			}
			if turn.version == version || turn.applied_mask & (1 << j) == 0 {
				remaining << item.id
			} else {
				applied << item.id
			}
		}
		if skipped && remaining.len == 0 { return 'blocked', remaining, applied }
		return if remaining.len == 0 { 'complete' } else { 'pending' }, remaining, applied
	}
	return '', []string{}, []string{}
}

fn (app &Desktop) workflow_request(model string, port int) !AgentRequest {
	root, records := workflow_prefix(app.agent.turns, review_digest(app.source))!
	if root.model_name != model || root.flow_port != port {
		return error('请切回任务开始时的模型 / Restore the original model')
	}
	if app.visual.pending_lines > 0 || app.review.draft != none || app.agent.ticket != '' {
		return error('工作区尚未就绪 / Workspace busy')
	}
	base := app.proposal_request(AgentRequest{ model: model, port: port, prompt: root.question })!
	status, remaining, applied := app.agent.prior_proposal(root.version)
	req := AgentRequest{ ...base, prior_status: status, remaining_ids: remaining, applied_ids: applied, tool: 'workflow_step', flow: root.flow, records: records, calculation: '' }
	if json2.encode(req).len > 160000 {
		return error('请缩小任务范围 / Narrow the task scope')
	}
	return req
}

fn (mut app Desktop) continue_workflow() ! {
	if !C.mdx_agent_enabled() { return error('请先选择可用的模型 / Select a model') }
	req := app.workflow_request(unsafe { cstring_to_vstring(C.mdx_agent_model()) }, C.mdx_agent_port())!
	app.start_agent(req, review_digest(app.source), 40 + req.records.len, [])!
}

fn (app &Desktop) workflow_result(req AgentRequest, version string, reply AgentReply) !AgentTurn {
	invalid := '任务进度或证据不符，已暂停 / Invalid task evidence or progress'
	root, records := workflow_prefix(app.agent.turns, version)!
	if review_digest(app.source) != version || req.flow != root.flow || req.records != records || req.prompt != root.question || req.model != root.model_name || req.port != root.flow_port || req.tool != 'workflow_step' || reply.tool != req.tool {
		return error(invalid)
	}
	r := reply.receipt
	if r.signature == '' || r.signature.len > 512 || records.any(it.signature == r.signature) || r.summary.len > 4000 || reply.answer.len > 32000 {
		return error(invalid)
	}
	done := records.len + 1
	title := match r.action {
		'compute' { '计算核验' }
		'inspect_cells' { '读取单元格' }
		'verify_claim' { '核对正文' }
		'propose' { '修改提案 · 待确认' }
		'resume_remaining' { '继续核对上次提案' }
		'finish' { '核查完成' }
		'need_data' { '依据不足' }
		else { return error(invalid) }
	}
	if (r.action == 'propose') != (reply.changes.len > 0) { return error(invalid) }
	terminal := r.action in ['propose', 'finish', 'need_data', 'resume_remaining']
	mut base := AgentTurn{ answer: reply.answer }
	if r.action == 'resume_remaining' {
		status, remaining, applied := app.agent.prior_proposal(version)
		if status == '' || status != req.prior_status || remaining != req.remaining_ids || applied != req.applied_ids { return error(invalid) }
		mut message := match status {
			'changed' { '文稿已变化，旧提案已暂停。请按当前正文重新核查，避免覆盖手动修改。' }
			'blocked' { '已排除 ${applied.len} 项已应用修改。其余目标已跳过，没有可继续应用的修改。' }
			'complete' { '上次提案已全部处理，无需重复执行。' }
			else { '剩余 ${remaining.len} 项 · ' + remaining.join('、') + '\n已排除 ${applied.len} 项已应用修改。确认前不会写入文稿。' }
		}
		if status == 'pending' {
			for i := app.agent.turns.len-1; i >= 0; i-- {
				previous := app.agent.turns[i]
				if previous.changes.len == 0 { continue }
				review := previous.review_objects(app.source,true)!
				if review.relocated {
					mut safe := []string{}
					mut conflicts := []string{}
					mut skipped := []string{}
					for j,item in review.selection.items {
						if review.blocked & (1<<j) != 0 { skipped << item.id }
						else if review.conflicts & (1<<j) != 0 { conflicts << item.id }
						else { safe << item.id }
					}
					mut lines := []string{}
					if safe.len > 0 { lines << '可继续 · ' + safe.join('、') }
					if conflicts.len > 0 { lines << '冲突，需单独确认 · ' + conflicts.join('、') }
					if skipped.len > 0 { lines << '已跳过 · ' + skipped.join('、') }
					lines << '已排除 ${applied.len} 项已应用修改。确认前不会写入文稿。'
					message = lines.join('\n')
				}
				break
			}
		}
		base = AgentTurn{answer:message, resume_version:if status == 'pending' { version } else { '' }}
	} else if r.action == 'propose' {
		if reply.citations.len > 0 && !records.any(it.action == 'compute' && it.citations == reply.citations && it.scalar != '') {
			return error(invalid)
		}
		base = proposal_turn(app.source, req, reply, version)!
	} else if r.action in ['compute', 'inspect_cells'] {
		if reply.citations.len == 0 || (r.action == 'compute' && r.citations != reply.citations) {
			return error(invalid)
		}
		base = analysis_turn(req, reply, version)!
	} else if r.action == 'verify_claim' {
		n := r.result.trim_string_left('R').int()
		if n < 1 || n > records.len || r.result != 'R' + n.str() || records[n - 1].scalar == '' || reply.refs.len != 1 || reply.refs[0] < 1 || r.paragraph != 'L' + reply.refs[0].str() || r.claim == '' || !req.targets.any(it.id == r.paragraph && it.value.contains(r.claim)) {
			return error(invalid)
		}
		base = AgentTurn{ ...base, line: reply.refs[0], refs: reply.refs }
	}
	if base.answer.trim_space() == '' { return error(invalid) }
	exhausted := !terminal && done >= workflow_limit
	return AgentTurn{
		...base
		question:   'R' + done.str() + ' · ' + title
		version:    version
		flow:       root.flow
		model_name: root.model_name
		done:       done
		tool:       if terminal || exhausted { 'task:end' } else { 'task:flow' }
		records:    [r]
		answer:     base.answer.replace('**', '').replace('`', '') + if exhausted {
			'\n已达到步数上限，未写入文稿。'
		} else {
			''
		}
	}
}
