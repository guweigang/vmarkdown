module main

import ui
import json2
import rand
import os

#include "@VMODROOT/desktop/agent_panel_darwin.h"

fn C.mdx_agent_start(&char, &char) bool
fn C.mdx_agent_draft(&char) &char
fn C.mdx_agent_take(&char) &char
fn C.mdx_agent_stop(&char)
fn C.mdx_agent_enabled() bool
fn C.mdx_agent_model() &char
fn C.mdx_agent_port() int
fn C.mdx_agent_settings(bool)

struct AgentJob {
	id      string
	key     string
	ticket  string
	version string
	request AgentRequest
	step    int
	edits   []WorkEdit
	inventory InventoryPlan
	parts []AgentTurn
}

fn agent_text(zh string, en string) string {
	return if (unsafe { desktop }).preferences.chinese() { zh } else { en }
}

struct ChatSnapshot {
	inventory_progress string
	reply_to  string
	writable  bool
	history   []string
	submitted string
	dark      bool
	id        string
	file      string
	version   string
	turns     []AgentTurn
	draft     string
	mode      int
	busy      bool
	step      int
	preview   string
	notice    string
	pending   bool
	ask       string
	alt       bool
	can_add   bool
	audit     bool
	zh        bool
}

fn C.mdx_chat_unmount(voidptr)
fn C.mdx_chat_render(voidptr, &char, voidptr)

fn chat_event(id &char, action &char, text &char) {
	mut win := unsafe { desktop }
	mut app := win.current()
	if app.id != unsafe { cstring_to_vstring(id) } || !app.sidebar_visible || app.sidebar_tab != .agent {
		return
	}
	name := unsafe { cstring_to_vstring(action) }
	app.agent.draft = unsafe { cstring_to_vstring(text) }
	if name != 'draft' { on_action(name) }
}

fn (app &Desktop) agent_sidebar(width f64, h f64, _ ui.ComponentTheme) ui.Element {
	p := app.agent
	version := if p.turns.len > 0 { review_digest(app.source) } else { '' }
	t := current_plan(p.turns, version) or { AgentTurn{} }
	state := ChatSnapshot{
		inventory_progress: p.inventory_progress
		reply_to:  if p.follow > 0 && p.follow <= p.turns.len {
			p.turns[p.follow - 1].question
		} else {
			''
		}
		writable:  !app.read_only && !app.review.tracking
		history:   p.archives.map(if it.turns.len > 0 {
			agent_clip(it.turns[0].question, 38)
		} else {
			agent_clip(it.draft, 38)
		})
		submitted: p.submitted
		dark:      desktop_is_dark()
		id:        app.id
		file:      os.file_name(app.path)
		version:   version
		turns:     p.turns.map(it.at_version(version))
		draft:     p.draft
		mode:      p.mode
		busy:      p.ticket != ''
		step:      p.step
		preview:   p.preview
		notice:    p.notice
		pending:   t.plan.len > 0 || workflow_pending(p.turns,version)
		ask:       t.ask
		alt:       'table' !in t.plan && t.ask != 'table'
		can_add:   !app.read_only && !app.review.tracking && app.path != '' && !app.dirty()
		audit:     audit_progress(p.turns, version) > 0
		zh:        unsafe { desktop }.preferences.chinese()
	}
	C.mdx_chat_render(ui.native_window_handle(), json2.encode(state).str, voidptr(chat_event))
	return ui.view('agent-panel', ui.rect(0, 0, width, h), ui.BoxStyle{ transparent: true }, [])
}

fn agent_poll(job AgentJob) {
	mut window := unsafe { desktop }
	for mut app in window.documents {
		if app.id != job.id || app.agent.ticket != job.ticket || app.agent.key != job.key {
			continue
		}
		raw := C.mdx_agent_take(job.ticket.str)
		if isnil(raw) {
			draft := unsafe { cstring_to_vstring(C.mdx_agent_draft(job.ticket.str)) }
			if draft != app.agent.preview && job.version == review_digest(app.source) {
				app.agent.preview = draft
				if window.current().id == job.id && app.sidebar_tab == .agent && app.sidebar_visible {
					ui.refresh()
				}
			}
			ui.after(0.18, fn [job] () { agent_poll(job) })
			return
		}
		submitted := app.agent.submitted
		app.agent.ticket = ''
		app.agent.inventory_progress = ''
		app.agent.submitted = ''
		app.agent.preview = ''
		app.agent.step = 0
		text := unsafe { cstring_to_vstring(raw) }
		previous_turns := app.agent.turns.len
		agent_finish(mut app, job, text) or {
			if app.agent.draft == '' && app.agent.turns.len == previous_turns && job.version == review_digest(app.source) {
				app.agent.draft = submitted
			}
			app.agent.notice = err.msg()
		}
		if window.current().id == app.id && app.sidebar_visible && app.sidebar_tab == .agent {
			ui.refresh()
		}
		return
	}
	C.mdx_agent_stop(job.ticket.str)
}

fn agent_finish(mut app Desktop, job AgentJob, text string) ! {
	if agent_key(app.path, app.id) != job.key || review_digest(app.source) != job.version || app.visual.pending_lines > 0 {
		return error(agent_text('文档已变更，结果已丢弃', 'Document changed. Result discarded.'))
	}
	if job.request.tool == 'workflow_step' {
		turn := app.workflow_result(job.request,job.version,json2.decode[AgentReply](text)!)!
		app.store_step(turn)!
		if turn.tool != 'task:end' { app.continue_workflow()! }
		return
	}
	if job.request.select_tool {
		call := json2.decode[DocumentCall](text) or { DocumentCall{} }
		if call.error == 'unsupported' {
			return error(agent_text('现有工具无法完成这项请求，请说明要查看的文稿内容。', 'No matching document tool. Please clarify your request.'))
		}
		if call.error == 'unavailable' {
            return error(agent_text('模型连接或工具响应异常，请检查配置后重试。','Model unavailable or invalid tool response. Check settings and retry.'))
        }
        if call.error == 'quota' {
			return error(agent_text('模型调用已限流或额度已用尽，请稍后重试或选择其他模型。', 'Model rate limit or quota reached. Retry later or select another model.'))
		}
		plan := json2.decode[InventoryPlan](text) or { InventoryPlan{} }
		if call.error == 'split' || plan.calls.len > 0 {
			if call.tool != '' || call.error != '' || !plan.valid() {
				return error(agent_text('请拆分请求。一次可组合 2–6 项正文清单或统计。', 'Split your request into groups of 2–6 independent inventories.'))
			}
			app.next_inventory(job, plan, [])!
			return
		}
		if !call.valid() {
			return error(agent_text('模型未返回可用的工具调用。请检查模型配额和工具调用支持。', 'No valid tool call. Check model quota and tool support.'))
		}
		if call.tool=='document_data' {
			mut window:=unsafe{desktop}
			if window.current().id!=app.id {return error(tr(.review_changed))}
			status:=window.request_data(job.version,call.operation,'Agent')!
			app.append_answer(AgentTurn{tool:call.tool,version:job.version,question:job.request.prompt,answer:status},job.key)!
			return
		}
		req := app.document_request(job.request, call)!
		draft := app.agent.draft
		app.start_agent(req, job.version, 0, [])!
		app.agent.draft = draft
		return
	}
	if job.step >= 10 {
		result := task_result(app.agent.turns, job, text)!
		app.store_step(result)!
		app.advance_task(result, false)!
		return
	}
	reply := json2.decode[AgentReply](text) or { return error(agent_text('未收到完整回答，请重试或检查模型配置', 'Request failed. Check model settings.')) }
	if job.step == 0 && reply.excerpt {
		return error(agent_text('回答无法从文稿中核实，请重新提问。', 'Could not verify the answer against the document.'))
	}
	mut turn := if job.request.outline {
		document_outline_turn(job.request, reply, job.version, (unsafe { desktop }).preferences.chinese())!
	} else {
		agent_reply(app.source, job.request, reply, job.version)!
	}
	if job.inventory.calls.len > 0 {
		mut parts := job.parts.clone()
		parts << turn
		if parts.len < job.inventory.calls.len {
			app.next_inventory(job, job.inventory, parts)!
			return
		}
		turn = job.inventory.combine(parts, job.version, (unsafe { desktop }).preferences.chinese())!
	}
	if job.step > 0 {
		mut answer := turn.answer
		for edit in job.edits { answer += '\nL${edit.line}  ' + edit.before + ' → ' + edit.after }
		turn = AgentTurn{ ...turn, tool: 'audit:${job.step}', answer: answer, edits: job.edits }
	}
	app.append_answer(turn, job.key)!
	if job.step > 0 && job.step < 3 { app.run_audit()! }
}

fn (mut app Desktop) append_answer(turn AgentTurn, key string) ! {
	app.agent.turns << turn
	if app.agent.turns.len > 30 {
		app.agent.turns.delete(0)
		if app.agent.follow > 0 { app.agent.follow-- }
	}
	app.agent.notice = ''
	save_chats(key, app.agent.turns, app.agent.archives) or { return error(agent_text('会话未能保存', 'Could not save chat')) }
}

fn (mut app Desktop) send_agent(prompt string, mode int) ! {
	app.request_answer(prompt, mode, -1)!
}

fn (mut app Desktop) request_answer(prompt string, mode int, retry int) ! {
	if prompt == '' || prompt.runes().len > 240 {
		return error(agent_text('请输入 1–240 字', 'Enter 1–240 characters'))
	}
	if !C.mdx_agent_enabled() {
		return error(agent_text('请先选择可用的模型。', 'Select a model first.'))
	}
	version := review_digest(app.source)
	mut history := []string{}
	if mode == 0 {
		if retry >= 0 {
			history = AgentPane{ turns: app.agent.turns[..retry] }.context(version)
		} else if app.agent.follow > 0 {
			target := app.agent.turns[app.agent.follow - 1] or { return }
			if target.version != version {
				return error(agent_text('正文已改变，请取消引用。', 'Document changed. Clear the reply.'))
			}
			history = [target.question + ' → ' + agent_clip(target.answer, 2400)]
		} else {
			history = app.agent.context(version)
		}
	}
	base := AgentRequest{
		mode: mode
		prompt: prompt
		history: history
		model: unsafe { cstring_to_vstring(C.mdx_agent_model()) }
		port: C.mdx_agent_port()
	}
	req := if mode == 0 {
		AgentRequest{ ...base, select_tool: true, previous: if app.agent.follow > 0 && history.len > 0 { history.last().all_before(' → ') } else { '' } }
	} else {
		app.document_request(base, DocumentCall{ tool: 'read_passages' })!
	}
	draft := app.agent.draft
	app.start_agent(req, version, 0, [])!
	if retry >= 0 { app.agent.draft = draft } else { app.agent.follow = 0 }
}

// Resolve each read capability only after checking the document
// version. Enumeration is exact, while synthesis uses ranked evidence.
fn (app &Desktop) document_request(base AgentRequest, call DocumentCall) !AgentRequest {
	if !call.valid() { return error('Invalid document query') }
	if call.tool == 'propose_changes' { return app.proposal_request(base)! }
	if call.tool == 'analyze_table' {
		if base.mode != 0 { return error('Invalid table grant') }
		cells := analysis_cells(app.source, call.section)!
		if json2.encode(cells).len > 120000 { return error('请缩小表格范围 / Narrow the table range') }
		return AgentRequest{ ...base, select_tool: false, tool: call.tool, history: [],
			cells: cells, rows: [AgentRow{0, base.prompt, 0}] }
	}
	if call.tool == 'calculate' {
		return AgentRequest{ ...base, select_tool: false, tool: call.tool, history: [],
			rows: calculation_rows(app.source, base.prompt, call)! }
	}
	if call.tool == 'read_section' {
		return AgentRequest{ ...base, select_tool: false, tool: call.tool, stream: true,
			rows: section_evidence(app.source, call)!, history: [] }
	}
	if call.tool == 'suggest_edits' {
		if app.read_only { return error(tr(.read_only_mode)) }
		mode := if call.operation == 'rewrite' { 1 } else { 2 }
		rows := agent_rows(app.source, [], 'read_passages', base.prompt, mode)!
		if rows.len == 0 { return error('没有可编辑的段落 / No editable paragraphs') }
		return AgentRequest{ ...base, mode: mode, select_tool: false, tool: call.tool, rows: rows, history: [] }
	}
	outline := call.tool in ['find_text', 'list_objects', 'check_consistency']
		|| (call.tool in ['list_headings', 'list_formulas', 'read_reviews'] && call.operation in ['list', 'count'])
	query := if call.tool == 'list_headings' { '' } else if call.query != '' { call.query } else { base.prompt }
	mut rows := []AgentRow{}
	match call.tool {
		'list_objects' {
			rows = document_objects(app.source, call.kind)!
			if call.state == 'open' { rows = rows.filter(it.text.starts_with('☐')) }
			if call.state == 'done' { rows = rows.filter(it.text.starts_with('☑')) }
		}
		'read_reviews', 'list_formulas' {
			entries := app.review.entries.filter((call.kind in ['', 'all'] || it.kind.str() == call.kind)
				&& (call.state in ['', 'all'] || it.state.str() == call.state))
			rows = collect_agent_rows(app.source, entries, call.tool, query, base.mode, true)!
		}
		'find_text' {
			for row in work_lines(app.source, ui.TextViewRange{}) {
				if row.text.to_lower().contains(call.keyword.to_lower()) { rows << AgentRow{row.line, row.text, 0} }
			}
		}
		'check_consistency' {
			report := audit_report(app.source)!
			rows << report.prices
			rows << report.totals
			rows << report.terms
			rows = rows.filter(it.line > 0)
			rows.sort(a.line < b.line)
		}
		else { rows = agent_rows(app.source, app.review.entries, call.tool, query, base.mode)! }
	}
	if call.section != '' {
		first, last := section_lines(app.source, call.section)!
		rows = rows.filter(it.line >= first && it.line <= last)
	}
	if call.tool in ['list_headings', 'read_reviews', 'list_formulas'] && !outline {
		rows = rows.filter(call.matches(it))
		rows = ranked_agent_rows(rows.map(AgentRow{ ...it, score: agent_score(it.text, base.prompt) }), 0, call.tool)
	}
	if rows.len == 0 && call.tool == 'read_passages' && base.mode == 0 {
		if call.query != '' { rows = agent_rows(app.source, app.review.entries, call.tool, base.prompt, 0)! }
		if rows.len == 0 && base.previous != '' { rows = agent_rows(app.source, app.review.entries, call.tool, base.previous, 0)! }
	}
	if rows.len == 0 && !outline {
		return error(agent_text('没有匹配的文档对象，请换一个问题。', 'No matching objects. Try a different question.'))
	}
	return AgentRequest{ ...base, select_tool: false, tool: call.tool, rows: rows,
		outline: outline, direct: outline, stream: !outline && base.mode == 0,
		kind: call.kind, level: call.level, keyword: call.keyword, operation: call.operation }
}

fn (mut app Desktop) start_agent(req AgentRequest, version string, step int, edits []WorkEdit) ! {
	app.start_agent_job(req, version, step, edits, InventoryPlan{}, [])!
}

fn (mut app Desktop) next_inventory(job AgentJob, plan InventoryPlan, parts []AgentTurn) ! {
	base := AgentRequest{ prompt: job.request.prompt, port: job.request.port, model: job.request.model }
	req := app.document_request(base, plan.calls[parts.len])!
	if !req.outline || !req.direct { return error('Invalid inventory scope') }
	draft := app.agent.draft
	app.start_agent_job(req, job.version, 0, [], plan, parts)!
	app.agent.draft = draft
}

fn (mut app Desktop) start_agent_job(req AgentRequest, version string, step int, edits []WorkEdit, plan InventoryPlan, parts []AgentTurn) ! {
	ticket := rand.uuid_v4()
	job := AgentJob{app.id, app.agent.key, ticket, version, req, step, edits, plan, parts}
	if !C.mdx_agent_start(ticket.str, json2.encode(req).str) {
		return error(agent_text('无法启动文档助手', 'Cannot start document assistant'))
	}
	app.agent.ticket = ticket
	app.agent.inventory_progress = if plan.calls.len > 0 { '${parts.len + 1}/${plan.calls.len}' } else { '' }
	app.agent.step = step
	if step == 0 || step == 10 {
		app.agent.submitted = req.prompt
		app.agent.draft = ''
	}
	app.agent.notice = ''
	ui.refresh()
	ui.after(if step > 0 { 0.85 } else { 0.08 }, fn [job] () { agent_poll(job) })
}

fn (mut window DesktopWindow) agent_action(action string) ! {
	mut app := window.current()
	if visual_has_marked_text() || studio_is_key() { return }
	if action == 'agent:refresh' {
		ui.refresh()
		return
	}
	if action == 'agent:settings' {
		C.mdx_agent_settings(window.preferences.chinese())
		ui.refresh()
		return
	}
	if app.id == '' { return }
	if action == 'agent:show' {
		app.select_sidebar_tab(.agent)
		return
	}
	if !app.sidebar_visible || app.sidebar_tab != .agent { return }
	app.load_agent()
 if action == 'agent:review-queue' {
  app.select_review_section(.proposals)
  ui.refresh()
  return
 }
 if action == 'agent:new' || action.starts_with('agent:history:') {
		app.agent.switch_chat(if action == 'agent:new' {
			-1
		} else {
			action.all_after_last(':').int()
		})!
		ui.refresh()
		return
	}
	if action == 'agent:clear' {
		if !confirm_destructive(agent_text('清空当前对话', 'Clear current chat'), agent_text('其他对话和审阅记录都会保留。', 'Review entries will remain.'), agent_text('清空', 'Clear')) {
			return
		}
		C.mdx_agent_stop(app.agent.ticket.str)
		save_chats(app.agent.key, [], app.agent.archives)!
		app.agent = AgentPane{ key: app.agent.key, archives: app.agent.archives }
		ui.refresh()
		return
	}
	if app.agent.ticket != '' {
		if action == 'agent:send' {
			if app.agent.draft == '' { app.agent.draft = app.agent.submitted }
			C.mdx_agent_stop(app.agent.ticket.str)
			app.agent.ticket = ''
			app.agent.inventory_progress = ''
			app.agent.submitted = ''
			app.agent.preview = ''
			app.agent.step = 0
			app.agent.notice = agent_text('已停止', 'Stopped')
			ui.refresh()
		}
		return
	}
	if action.starts_with('agent:check:') {
		app.agent.check_answer(action)!
		return
	}
	if action == 'agent:unfollow' {
		app.agent.follow = 0
		ui.refresh()
		return
	}
	if action.starts_with('agent:mode:') {
		app.agent.follow = 0
		app.agent.mode = action.all_after_last(':').int()
		ui.refresh()
		return
	}
	if app.visual.pending_lines > 0 || app.review.draft != none {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	if workflow_pending(app.agent.turns,review_digest(app.source)) {
		if action == 'agent:task' {
			app.continue_workflow()!
			return
		}
		if action == 'agent:send' || action.starts_with('agent:example:') || action.starts_with('agent:retry:') || action == 'agent:audit' {
			return error('请继续当前任务或新建对话 / Resume or start a new chat')
		}
	}
	if pending := current_plan(app.agent.turns, review_digest(app.source)) {
		if pending.ask != '' && (action == 'agent:send' || action.starts_with('agent:gap:')) {
			app.resolve_gap(pending, if action == 'agent:send' {
				'answer'
			} else {
				action.all_after_last(':')
			})!
			return
		}
	}
	if action == 'agent:send' && app.agent.mode == 3 {
		if current_plan(app.agent.turns, review_digest(app.source)) != none {
			return error('请继续当前任务或新建对话')
		}
		if app.agent.draft.trim_space() == '' { return error('请输入任务目标') }
		app.begin_workflow(app.agent.draft.trim_space())!
		return
	}
	if action == 'agent:task' {
		if pending := current_plan(app.agent.turns, review_digest(app.source)) {
			app.advance_task(pending, true)!
		} else {
			goal := app.agent.draft.trim_space()
			app.plan_goal(if goal == '' {
				'核对采购报价、合计与合同条款'
			} else {
				goal
			})!
		}
		return
	}
	if action == 'agent:audit' {
		app.run_audit()!
		return
	}
	if action == 'agent:send' || action.starts_with('agent:example:') {
		if action == 'agent:send' {
			prompt := app.agent.draft.trim_space()
			app.send_agent(if prompt == '' && app.agent.mode == 2 {
				agent_text('校对正文', 'Proofread')
			} else {
				prompt
			}, app.agent.mode)!
		} else {
			questions := [agent_text('查看章节大纲', 'List headings'),
				agent_text('查看表格金额', 'Table amounts'),
				agent_text('查看单元格公式', 'List formulas'),
				agent_text('查看审阅记录', 'Show reviews')]
			app.send_agent(questions[action.all_after_last(':').int()] or { return }, 0)!
		}
		return
	}
	turn := app.agent.turns[action.all_after_last(':').int()] or { return }
	if action.starts_with('agent:preview:') {
		window.preview_proposal(action.all_after_last(':').int(), turn)!
		return
	}
	if turn.version != review_digest(app.source) {
		return error(agent_text('正文已改变，请重新提问。', 'Document changed. Ask again.'))
	}
	if turn.tool == 'propose_changes' && !action.starts_with('agent:cell:') && !action.starts_with('agent:locate:') { return }
	if (turn.model || turn.outline) && turn.edits.len == 0 && !turn.tool.starts_with('task:') && !turn.tool.starts_with('audit:') {
		idx := action.all_after_last(':').int()
		if action.starts_with('agent:follow:') {
			app.agent.follow = idx + 1
			app.agent.mode = 0
			ui.refresh()
			return
		}
		if action.starts_with('agent:retry:') {
			app.request_answer(turn.question, 0, idx)!
			return
		}
		if action.starts_with('agent:insert:') || action.starts_with('agent:replace:') {
			window.write_answer(turn, action.starts_with('agent:replace:'))!
			return
		}
	}
	if action.starts_with('agent:cell:') {
		parts := action.split(':')
		if parts.len != 4 || (turn.flow == '' && turn.tool !in ['analyze_table','propose_changes']) || parts[2] !in turn.citations { return }
		cell := analysis_target(app.source, parts[2])!
		if app.mode == .edit && !app.review.tracking && !app.read_only {
			window.follow_grid_report(app.id, app.source, cell.start, GridReportChoice{ address: cell.address }, none)!
		} else {
			app.show_review_target(ui.TextViewRange{ start: cell.start, end: cell.start + cell.value.len })
		}
		return
	}
	if action.starts_with('agent:locate:') {
		parts := action.split(':')
		ref := if parts.len == 4 { parts[2].int() } else { turn.line }
		if ref < 1 || (ref != turn.line && ref !in turn.refs) { return }
		mut start := 0
		for i, line in app.source.split('\n') {
			if i + 1 == ref {
				app.show_review_target(ui.TextViewRange{ start: start, end: start + line.trim_right('\r').len })
				return
			}
			start += line.len + 1
		}
		return
	}
	if !action.starts_with('agent:add:') || turn.edits.len == 0 { return }
	if app.read_only || app.review.tracking || app.dirty() || app.path == '' || app.source != app.original.text {
		return error(tr(.review_save_first))
	}
	before := DecisionPoint{ text: app.source, entries: app.review.entries.clone() }
	snapshot := decision_snapshot(window.review_store, app.path, app.original, before) or { return error(agent_text('原稿或审阅记录已变化，未加入建议。', 'Document or reviews changed. No suggestions added.')) }
	after := work_suggestions(before, work_lines(app.source, ui.TextViewRange{}), WorkResult{ model_name: turn.model_name, model: !turn.tool.starts_with('audit:') && !turn.tool.starts_with('task:'), edits: turn.edits }, ui.TextViewRange{})!
	if after.entries.len == before.entries.len {
		return error(agent_text('没有可安全加入的新建议', 'No new safe suggestions'))
	}
	first := after.entries[before.entries.len].id
	window.apply_decision(mut app, 'agent', first, app.path, app.original, before, snapshot, after)!
	app.review.clear_filters()
	app.review.ai_only = after.entries.last().ai_suggestion()
	window.show_review_tab(mut app)
	ui.refresh()
}
