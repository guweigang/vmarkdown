module main

import json2
import os
import encoding.base64

struct InventoryContext {
	objects DocumentInventory
}

fn test_c1_object_equivalence() ! {
	plugin := os.read_file(os.join_path(@VMODROOT, 'examples/plugins/文稿对象清单.js'))!
	cmd := desktop_plugin_manifest(plugin)!.commands[0]
	assert cmd.object_kinds.len == 8
	for invalid in [plugin.replace('document.objects', 'document.text'),
		plugin.replace('"image"', '"review"'), plugin.replace('"image"', '"heading"')] {
		if _ := desktop_plugin_manifest(invalid) {
			assert false
		}
	}
	procurement := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))!
	mut tech := '# 服务架构与故障排查\n\n'
	for i in 1 .. 181 {
		tech += '## 模块 ' + i.str() + '\n\n数据流与调度。\n\n![拓扑](diagram.png) ![](node.png)\n\n~~~js\n// ## 不计 ![伪图片](x.png)\n~~~\n\n'
	}
	tech += '<img src="https://example.org/a.jpg?token=secret">\n\n' + r'$$x+y$$' + '\n\n## 最后一章\n'
	dir := os.getenv('MDX_C1_DIR')
	if dir != '' { os.write_file(os.join_path(dir, '长篇技术文档.md'), tech)! }
	for i, source in [procurement, tech] {
		context := desktop_plugin_context(cmd, source, none, 'c1', {})!
		assert !context.contains('"source":') && !context.contains('token=secret')
		inv := json2.decode[InventoryContext](context)!.objects
		assert inv.version == 1
		app := Desktop{ source: source }
		mut ids := map[string]bool{}
		for o in inv.items {
			assert !ids[o.id] && o.line == source[..o.start].count('\n') + 1
			ids[o.id] = true
		}
		for kind in cmd.object_kinds {
			expected := inv.items.filter(it.kind == kind)
			tool := match kind {
				'heading' { 'list_headings' }
				'formula' { 'list_formulas' }
				else { 'list_objects' }
			}
			call := DocumentCall{ tool: tool, kind: if tool == 'list_objects' { kind } else { '' }, operation: 'list' }
			req := app.document_request(AgentRequest{}, call)!
			assert req.rows.map(it.line) == expected.map(it.line), kind
			if dir != '' {
				os.write_file(os.join_path(dir, 'request-' + i.str() + '-' + kind + '.json'), json2.encode(req))!
			}
		}
		if i == 0 {
			charts := inv.items.filter(it.kind == 'chart')
			assert charts.len == 2 && charts[0].table_name == 'quotes' && charts[0].series == [
				'报价',
				'交期',
			]
			assert charts[1].chart_type == 'percent'
			tables := inv.items.filter(it.kind == 'table')
			assert tables[0].rows == 3 && tables[0].columns == 5
			assert inv.items.filter(it.kind == 'code_block').len == 0
			assert inv.items.filter(it.kind == 'formula').len == 3
			cells := MarkdownHost{}.inventory(source, ['cell'])!.items
			assert cells.len == 30
			assert cells[3].address == 'D2' && cells[3].value == '1200' && cells[3].formula == '=B2*C2', cells[3].str()
			assert cells.last().table == 2 && cells.last().address == 'E4'
			assert app.document_request(AgentRequest{}, DocumentCall{ tool: 'list_objects', kind: 'chart', operation: 'list', section: '补充报价 · 成本构成' })!.rows.len == 1
		} else {
			assert inv.items.filter(it.kind == 'heading').len == 182
			assert inv.items.filter(it.kind == 'image').len == 361
			assert inv.items.filter(it.kind == 'code_block').len == 180
			assert inv.items.filter(it.kind == 'math').len == 1
			assert inv.items.last().label == '最后一章'
		}
		helper := os.getenv('MDX_C1_SCRIPT')
		if helper != '' {
			reply := desktop_script_reply_at(helper, 'plugin', DesktopScriptRequest{ input: context, command: 'inventory', script: plugin })!
			assert reply.error == '', reply.error
			outcome := desktop_plugin_outcome(cmd, reply.result, 'c1')!
			assert outcome.message.contains(if i == 0 { '图表 2' } else { '图片 361' }), outcome.message
			if dir != '' {
				os.write_file(os.join_path(dir, 'plugin-' + i.str() + '.txt'), outcome.message)!
			}
		}
	}
	note := format_prefix + base64.encode_str(json2.encode(ParagraphDesign{ name: '正文' })) + ' -->'
	assert MarkdownHost{}.inventory(note + '\n\n正文', ['style'])!.items.len == 1
}

// Selection only sees the question. A second helper invocation runs the
// model-selected grant locally and returns Pi's coverage receipt.
fn test_c1_live_inventory_round_trip() ! {
	helper := os.getenv('MDX_C1_LIVE')
	if helper == '' { return }
	tech := '# 运行时设计\n\n' + ('## 调度模块\n\n![图](plan.png) ![](queue.png)\n\n~~~v\n// ## 伪标题\n~~~\n\n').repeat(180) + '## 最后一章\n'
	purchase := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))!
	for i, prompt in [
		'采购报告里有哪些图表？列出图表和绑定的数据列',
		'找出所有二级标题，再统计图片和代码块数量',
		'列出所有单元格公式',
	] {
		app := Desktop{ source: if i == 1 { tech } else { purchase } }
		base := AgentRequest{ prompt: prompt, select_tool: true, model: os.getenv('MARKDOCX_TEST_AGENT_MODEL'), port: 3425 }
		selected := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'select', json2.encode(base),
			helper])
		assert selected.exit_code == 0
		plan := json2.decode[InventoryPlan](selected.output)!
		if i == 1 {
			assert plan.valid() && plan.calls.len == 3, selected.output
		}
		calls := if plan.calls.len > 0 {
			plan.calls
		} else {
			[json2.decode[DocumentCall](selected.output)!]
		}
		mut parts := []AgentTurn{}
		for call in calls {
			assert call.tool in ['list_headings', 'list_objects', 'list_formulas'] && call.operation in [
				'list',
				'count',
			], selected.output
			req := app.document_request(base, call)!
			assert req.direct && req.outline
			executed := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'receipt',
				json2.encode(req), helper])
			assert executed.exit_code == 0
			reply := json2.decode[AgentReply](executed.output)!
			parts << document_outline_turn(req, reply, 'same', true)!
		}
		turn := if calls.len > 1 { plan.combine(parts, 'same', true)! } else { parts[0] }
		if i == 0 {
			assert turn.answer.contains('报价 / 交期') && turn.answer.contains('材料费 / 加工费'), selected.output
		}
		if i == 1 {
			assert turn.answer.contains('最后一章') && turn.answer.contains('图片 (360)') && turn.answer.contains('代码块 (180)'), selected.output
		}
		if i == 2 {
			assert turn.answer.contains('=B2*C2') && turn.answer.contains('=B4*C4'), selected.output
		}
	}
}

fn test_inventory_grants_are_projected() ! {
	source := '# 内部标题\n\n![示意](file:///private/only/plan.png?token=secret)\n\n正文保密\n'
	cmd := DesktopPluginCommand{ id: 'images', name: '图片', reads: ['document.objects'], object_kinds: ['image'] }
	raw := desktop_plugin_context(cmd, source, none, 'k', {})!
	assert !raw.contains('内部标题') && !raw.contains('正文保密') && !raw.contains('private') && !raw.contains('secret')
	inv := json2.decode[InventoryContext](raw)!.objects
	assert inv.items.len == 1 && inv.items[0].label.contains('plan.png')
	assert inv.items[0].id == MarkdownHost{}.inventory(source, ['paragraph', 'heading', 'image'])!.items.filter(it.kind == 'image')[0].id
	assert !desktop_plugin_context(DesktopPluginCommand{ id: 'empty', name: 'empty' }, source, none, 'k', {})!.contains('objects')
	if _ := desktop_plugin_outcome(cmd, '{"snapshot":"k","edits":[{"start":0,"end":1,"text":"X"}]}', 'k') {
		assert false
	}
	for k in ['review', 'all', 'source', 'unknown'] {
		if _ := MarkdownHost{}.inventory(source, [k]) {
			assert false
		}
	}
}
