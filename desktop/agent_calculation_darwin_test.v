module main

import os
import encoding.base64
import json2

fn test_analysis_snapshot() ! {
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))!
	app := Desktop{ source: source }
	req := app.document_request(AgentRequest{ model: 'workbuddy-ai/deepseek-v4.1-flash', port: 3425, prompt: '第一张表的报价合计' }, DocumentCall{ tool: 'analyze_table' })!
	assert req.cells.len == 30
	if os.getenv('MDX_C1_DIR') != '' {
		os.write_file(os.join_path(os.getenv('MDX_C1_DIR'), 'purchase.json'), json2.encode(req))!
	}
	for cell in req.cells {
		target := analysis_target(source, cell.id)!
		assert target.line == cell.line
		pos := visual_table_cell(source, target.start) or { return error(cell.id) }
		assert grid_address(pos.row, pos.column) == target.address
	}
	d := req.cells[8]
	assert d.id == 'T1.D3' && d.value == '1450' && d.line == 12
	assert d.deps == ['T1.B3', 'T1.C3']
	stale := analysis_cells(source.replace('| 1450 |', '| 9999 |'), '')![8]
	assert stale.value == '1450' && stale.stored == '9999'
	reply := AgentReply{ tool: req.tool, line: 12, answer: '1450', citations: [d.id, 'T1.B3', 'T1.C3'] }
	assert agent_reply(source, req, reply, 'v')!.refs == [12]
	for bad in [['T1.B2'], ['T1.D3', 'T9.C1'], ['T1.D3', 'T1.D3']] {
		if _ := agent_reply(source, req, AgentReply{ ...reply, citations: bad }, 'v') {
			assert false
		}
	}
}

fn test_analysis_range_and_invalid_formulas() ! {
	body := '\n\n| 名称 | 金额 | 汇总 | 结果 |\n| --- | --- | --- | --- |\n| 甲 | 10 | 0 | 0 |\n| 乙 | 20 | 0 | 0 |\n'
	for formula in ['=SUM(B2:B3)', '=D2', '=B9', '=UNKNOWN(B2)', '=B2/0'] {
		spec := GridSpec{
			rows:     3
			cols:     4
			formulas: {
				'C2': formula
				'D2': '=C2*2'
			}
		}
		source := grid_prefix + base64.encode_str(json2.encode(spec)) + ' -->' + body
		cells := analysis_cells(source, '')!
		if formula.starts_with('=SUM') {
			assert cells[2].deps == ['T1.B2', 'T1.B3']
			assert cells[3].deps == ['T1.C2']
			assert cells[3].value == '60'
		} else {
			assert cells[2].issue != ''
		}
	}
}

fn test_analysis_live_package() ! {
	helper := os.getenv('MDX_C2_LIVE')
	if helper == '' { return }
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))!
	app := Desktop{ source: source }
	for i, prompt in ['第一张表三家供应商的报价合计是多少？',
		'追踪第一张表 D3 的公式依赖，解释报价怎么算出来的',
		'第一张表运费合计是多少？', '报价列的平均值是多少？'] {
		base := AgentRequest{ prompt: prompt, model: 'workbuddy-ai/deepseek-v4.1-flash', port: 3425, select_tool: true }
		selected := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'select', json2.encode(base),
			helper])
		assert selected.exit_code == 0
		call := json2.decode[DocumentCall](selected.output)!
		assert call.tool == 'analyze_table', selected.output
		req := app.document_request(base, call)!
		result := os.exec(['/bin/sh', '-c', 'printf %s "\$1" | "\$2"', 'receipt', json2.encode(req),
			helper])
		assert result.exit_code == 0
		reply := json2.decode[AgentReply](result.output)!
		turn := agent_reply(source, req, reply, review_digest(source))!
		restored := json2.decode[AgentTurn](json2.encode(turn), strict: true)!
		assert restored.citations == turn.citations
		assert restored.version != review_digest(source + ' changed')
		for key in restored.citations {
			assert analysis_target(source, key)!.line in restored.refs
		}
		if i == 0 {
			assert restored.answer.contains('= 4300') && restored.refs == [11, 12, 13] && restored.citations.len == 9, result.output
		} else if i == 1 {
			assert restored.answer.contains('=B3*C3') && restored.citations == ['T1.D3', 'T1.B3',
				'T1.C3'], result.output
		} else {
			assert restored.line == 0 && restored.citations.len == 0, result.output
		}
	}
}
