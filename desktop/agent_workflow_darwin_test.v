module main

import os
import json2

fn test_workflow_recovery() ! {
	model := 'workbuddy-ai/deepseek-v4.1-flash'
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))! + '\n第一张表报价合计为 4200 元。\n'
	version := review_digest(source)
	root := workflow_root('核查第一张表的报价合计是否和文末一致。如果有误，修正正文合计，同时把第二张表海川包装交期改为8，并把第一张图表改为森林主题折线图。', version, model, 3425)!
	mut app := Desktop{ mode: .edit, source: source, agent: AgentPane{ key: 'draft-flow', turns: [root] } }
	req := app.workflow_request(model, 3425)!
	if _ := app.workflow_request('other', 3425) {
		assert false
	}
	if _ := app.workflow_request(model, 3426) {
		assert false
	}
	first := AgentReply{ tool: 'workflow_step', line: 11, answer: '1200', citations: ['T1.D2'], receipt: WorkflowReceipt{ action: 'inspect_cells', signature: 'inspect_cells::T1.D2', summary: '1200' } }
	t := app.workflow_result(req, version, first)!
	app.store_step(t)!
	if _ := app.workflow_result(req, version, first) {
		assert false
	}
	saved := json2.encode(AgentHistory{ key: app.agent.key, turns: app.agent.turns })
	app.agent.turns = json2.decode[AgentHistory](saved, strict: true)!.turns
	resumed := app.workflow_request(model, 3425)!
	assert resumed.records.len == 1 && resumed.records[0].signature == first.receipt.signature
	if _ := app.workflow_result(resumed, version, first) {
		assert false
	}
	app.source += ' changed'
	if _ := app.workflow_request(model, 3425) {
		assert false
	}
	if _ := app.workflow_result(resumed, version, first) {
		assert false
	}
	app.source = source
	app.agent.turns = [workflow_root('新任务', version, model, 3425)!]
	if _ := app.workflow_result(req, version, first) {
		assert false
	}
	dir := os.getenv('MDX_C4_DIR')
	if dir == '' { return }
	os.write_file(os.join_path(dir, 'request.json'), json2.encode(req))!
	for j in 0 .. 3 {
		app.agent.turns = [root]
		for i in 0 .. workflow_limit {
			step := app.workflow_request(model, 3425)!
			reply := json2.decode[AgentReply](os.read_file(os.join_path(dir, 'next${j}-${i}.json'))!)!
			result := app.workflow_result(step, version, reply)!
			app.store_step(result)!
			assert app.source == source && app.visual.history.undo.len == 0
			for key in result.citations {
				obj := analysis_target(source, key)!
				if result.changes.len == 0 {
					assert obj.line in result.refs
				}
			}
			app.agent.turns = json2.decode[AgentHistory](json2.encode(AgentHistory{ turns: app.agent.turns }),
				strict: true
			)!.turns
			if !workflow_pending(app.agent.turns, version) { break }
		}
		final_turn := app.agent.turns.last()
		assert final_turn.tool == 'task:end'
		if j == 1 {
			assert final_turn.records[0].action == 'need_data' && final_turn.changes.len == 0
		}
		if j == 2 {
			assert final_turn.records[0].action == 'finish' && final_turn.changes.len == 0
		}
		if j != 0 { continue }
		assert final_turn.changes.len == 3
		assert app.agent.turns.any(it.answer.contains('不一致') && 39 in it.refs)
		app.check_proposal(final_turn)!
		partial := preview_changes(source, final_turn.changes.filter(it.id == 'C1'), final_turn.citations)!
		single, _ := desktop_plugin_apply_to_text(source, partial.patches)!
		assert single.contains('4200') && single.contains('1560 | 7') && single.contains('"forest"')
		all := preview_changes(source, final_turn.changes, final_turn.citations)!
		assert app.source == source
		app.apply_desktop_plugin_patches(all.patches)!
		assert app.source.contains('4300') && app.source.contains('1560 | 8') && app.source.contains('"lines"')
		changed := app.source
		if _ := app.check_proposal(final_turn) {
			assert false
		}
		app.undo_visual_edit(false)!
		assert app.source == source
		app.undo_visual_edit(true)!
		assert app.source == changed
		app.undo_visual_edit(false)!
		app.visual.history = VisualEditHistory{}
	}
}

fn test_workflow_disk_checkpoint() ! {
	dir := os.getenv('MDX_C4_DIR')
	if dir == '' || !os.exists(os.join_path(dir, 'resume0.json')) { return }
	home := os.getenv('HOME')
	isolated := os.join_path(dir, 'qa-home')
	os.mkdir_all(isolated)!
	os.setenv('HOME', isolated, true)
	defer { os.setenv('HOME', home, true) }
	if !os.home_dir().starts_with(isolated) { return error('Expected isolated HOME') }
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))! + '\n第一张表报价合计为 4200 元。\n'
	path := os.join_path(isolated, 'purchase.md')
	os.write_file(path, source)!
	key := agent_key(path, 'doc')
	version := review_digest(source)
	request := json2.decode[AgentRequest](os.read_file(os.join_path(dir, 'request.json'))!)!
	root := workflow_root(request.prompt, version, request.model, request.port)!
	agent_store(key, [root])!
	for i in 0 .. workflow_limit {
		mut restored := Desktop{ mode: .edit, path: path, source: os.read_file(path)! }
		restored.load_agent()
		req := restored.workflow_request(request.model, request.port)!
		assert req.records.len == i && req.flow == root.flow
		reply := json2.decode[AgentReply](os.read_file(os.join_path(dir, 'resume${i}.json'))!)!
		next := restored.workflow_result(req, version, reply)!
		restored.store_step(next)!
		assert os.read_file(path)! == source
		if next.tool == 'task:end' { break }
	}
	history := agent_load(key)!
	assert history.last().changes.len == 3
	assert history.filter(it.records.len > 0 && it.records[0].action == 'compute').len == 1
	assert !workflow_pending(history, version)
}
