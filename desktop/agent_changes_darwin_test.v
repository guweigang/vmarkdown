module main

import os
import json2

fn test_proposal_purchase() ! {
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))! + '\n报价合计待确认。\n'
	mut app := Desktop{ source: source, mode: .edit }
	req := app.document_request(AgentRequest{ prompt: '修改', port: 3425, model: 'workbuddy-ai/deepseek-v4.1-flash' }, DocumentCall{ tool: 'propose_changes' })!
	dir := os.getenv('MDX_C3_DIR')
	if dir != '' { os.write_file(os.join_path(dir, 'request.json'), json2.encode(req))! }
	target := req.targets.filter(it.value == '报价合计待确认。')[0]!
	items := [ProposalItem{ id: 'T1.C2', value: '125' },
		ProposalItem{ id: target.id, value: '报价合计待核实。' },
		ProposalItem{ id: 'C1', kind: 'lines', theme: 'forest' }]
	preview := preview_changes(source, items, [])!
	assert preview.patches.len == 4
	assert preview.lines.len == 3 && preview.diff.len == 4
	assert preview.diff[0].starts_with('T1.C2 · L11\n− 120\n+ 125')
	assert preview.diff.last().contains('=B2*C2\n− 1200\n+ 1250')
	stale := source.replace('| 1450 |', '| 9999 |')
	one := preview_changes(stale, items[..1], [])!
	fresh, _ := desktop_plugin_apply_to_text(stale, one.patches)!
	assert fresh.contains('| 125 | 1250 |') && fresh.contains('| 9999 |')
	assert preview_changes(source.replace('\n', '\r\n'), items, [])!.patches.len == 4
	assert app.source == source && app.visual.history.undo.len == 0
	partial := preview_changes(source, items[1..], [])!
	assert partial.diff.len == 2 && !partial.diff.any(it.starts_with('T1.'))
	text, _ := desktop_plugin_apply_to_text(source, partial.patches)!
	assert text.contains('| 120 | 1200 |') && text.contains('报价合计待核实。') && text.contains('"forest"')
	app.apply_desktop_plugin_patches(preview.patches)!
	assert app.source.contains('| 125 | 1250 |')
	assert app.visual.history.undo.len == 1
	changed := app.source
	app.undo_visual_edit(false)!
	assert app.source == source
	app.undo_visual_edit(true)!
	assert app.source == changed
	turn := AgentTurn{ tool: 'propose_changes', version: review_digest(source), changes: items }
	if _ := app.check_proposal(turn) {
		assert false
	}
	app.undo_visual_edit(false)!
	app.read_only = true
	if _ := app.check_proposal(turn) {
		assert false
	}
	for bad in [ProposalItem{ id: 'T1.D2', value: '1' }, ProposalItem{ id: 'T3.D2', value: '4' },
		ProposalItem{ id: 'C1', series: ['报价', '报价'] },
		ProposalItem{ id: target.id, value: '<!-- vmd-test -->' }] {
		if _ := preview_changes(source, [bad], []) {
			assert false
		}
	}
	if _ := preview_changes(source, items, ['T1.D2', 'T1.C2']) {
		assert false
	}
}

fn test_proposal_receipts() ! {
	dir := os.getenv('MDX_C3_RECEIPTS')
	if dir == '' { return }
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))! + '\n报价合计待确认。\n'
	app := Desktop{ mode: .edit, source: source }
	req := app.proposal_request(AgentRequest{ model: 'workbuddy-ai/deepseek-v4.1-flash' })!
	for i in 0 .. 5 {
		reply := json2.decode[AgentReply](os.read_file(os.join_path(dir, 'live' + i.str() + '.json'))!)!
		turn := proposal_turn(source, req, reply, review_digest(source))!
		restored := json2.decode[AgentTurn](json2.encode(turn), strict: true)!
		if i >= 3 {
			assert restored.changes.len == 0
			continue
		}
		p := preview_changes(source, restored.changes, restored.citations)!
		result, _ := desktop_plugin_apply_to_text(source, p.patches)!
		if i == 1 {
			assert result.contains('| 125 | 1250 |') && result.contains('45') && result.contains('"combo"')
		} else {
			assert result.contains('4300') && restored.citations.len == 9
			if i == 0 {
				assert result.contains('"forest"') && result.contains('"lines"')
			}
		}
	}
}

fn test_long_purchase_diff_selection() ! {
	base := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))!
	terms := '本次采购覆盖华东、华南及西南三个区域的配送中心，供应商须在发货前完成包装强度、批次编号和物流追溯信息核验。' +
		'对首批送达的纸箱，验收人员应核对外观、尺寸及含水率，并将异常情况记录在双方签字的验收单上。' +
		'采购负责人收到完整验收材料后，应在五个工作日内形成书面意见，归档至采购系统并通知供应商。'
	revised := terms.replace('发货前', '装车前').replace('五个工作日', '三个工作日')
	mut source := base + '\n## 交付与验收\n\n' + terms + '\n\n'
	for i in 1 .. 25 {
		source += '### 第${i}批交付记录\n\n第${i}批物料已完成到货登记。' + terms + '\n\n'
	}
	source += '## 付款与质保\n\n质保期为十二个月。\n'
	targets := proposal_targets(source)!
	first := targets.filter(it.value == terms)[0]!
	last := targets.filter(it.value == '质保期为十二个月。')[0]!
	items := [ProposalItem{id:first.id,value:revised}, ProposalItem{id:'T1.B2',value:'12'},
		ProposalItem{id:'T1.C2',value:'125'}, ProposalItem{id:'T1.C3',value:'150'},
		ProposalItem{id:'T2.E2',value:'8'}, ProposalItem{id:'C1',kind:'lines',theme:'forest'},
		ProposalItem{id:'C2',theme:'ocean'}, ProposalItem{id:last.id,value:'质保期为十八个月。'}]
	full := preview_changes(source, items, [])!
	assert full.diff.len == 10
	assert full.diff[0] == first.id + '\n− ' + terms + '\n+ ' + revised
	selection := ProposalSelection{source,items,[]}
	assert selection.chosen(0).len == 0
	for mask, expected in {2:'1440',4:'1250',6:'1500'} {
		raw := proposal_recalculated(&selection, mask)
		assert unsafe { cstring_to_vstring(raw) }.contains('1200\n+ ' + expected)
	}
	chosen := selection.chosen(255 - 4 - 8 - 64)
	partial := preview_changes(source, chosen, [])!
	assert partial.diff.len == 6
	assert partial.diff.last().ends_with('1200\n+ 1440')
	next, _ := desktop_plugin_apply_to_text(source, partial.patches)!
	assert next.contains('| 12 | 120 | 1440 |') && next.contains('| 10 | 145 | 1450 |')
	assert next.contains(revised) && next.ends_with('质保期为十八个月。\n')
	turn := proposal_turn(source, AgentRequest{tool:'propose_changes',prompt:'更新采购报价、交期、图表、验收及质保条款。'},AgentReply{changes:items},review_digest(source))!
	mut app := Desktop{source:source,mode:.edit,agent:AgentPane{key:'draft-long',turns:[turn]}}
	app.commit_proposal(0, turn, 179, full, partial)!
	receipt := json2.decode[AgentTurn](json2.encode(app.agent.turns[0]), strict: true)!
	assert receipt.applied_mask == 179
	shifted := receipt.review_objects('新增说明。\n\n' + next,true)!
	assert shifted.defaults() == 7 && shifted.conflicts == 0
	local := receipt.review_objects(next.replace('12 | 120 | 1440','12 | 130 | 1560'),true)!
	assert local.conflicts == 1 && local.rows[0].contains('已手动修改')
	changed_input := receipt.review_objects(next.replace('12 | 120 | 1440','13 | 120 | 1560'),true)!
	assert changed_input.conflicts == 1 && changed_input.rows[0].contains('公式或输入')
	assert receipt.proposal_rows == full.diff
	assert receipt.actual_formulas == [partial.diff.last()]
	assert receipt.applied_version == review_digest(next) && receipt.applied_version != receipt.version
	assert app.source == next && app.visual.history.undo.len == 1
	app.undo_visual_edit(false)!
	assert app.source == source
	assert review_digest(app.source) == receipt.version
	app.undo_visual_edit(true)!
	assert app.source == next
	assert review_digest(app.source) == receipt.applied_version
	status, pending, applied := app.agent.prior_proposal(receipt.applied_version)
	assert status == 'pending' && pending == ['T1.C2','T1.C3','C2'] && applied.len == 5
	selection2, mask := receipt.pending_selection(app.source)!
	assert mask == 179
	rest := preview_changes(app.source, selection2.items, [])!
	assert rest.diff.any(it.ends_with('1440\n+ 1500'))
	second := preview_changes(app.source, selection2.chosen(1), [])!
	app.commit_proposal(0, receipt, 1, rest, second)!
	record := json2.decode[AgentTurn](json2.encode(app.agent.turns[0]),strict:true)!
	assert record.applied_mask == 183
	assert record.actual_formulas[0].ends_with('1200\n+ 1500')
	assert app.source.contains('| 12 | 125 | 1500 |')
	if _, _ := record.pending_selection(app.source + '手动修改') { assert false }
	app.undo_visual_edit(false)!
	assert app.source == next
	assert record.at_version(review_digest(app.source)).applied_mask == 179
	app.undo_visual_edit(true)!
	selection3, _ := record.pending_selection(app.source)!
	assert selection3.items.map(it.id) == ['T1.C3','C2']
	last_preview := preview_changes(app.source, selection3.items, [])!
	app.commit_proposal(0, record, 3, last_preview, last_preview)!
	final := app.agent.turns[0]
	assert final.applied_mask == 255 && final.actual_formulas.len == 2
	if _, _ := final.pending_selection(app.source) { assert false }
	app.undo_visual_edit(false)!
	assert final.at_version(review_digest(app.source)).applied_mask == 183
	app.undo_visual_edit(false)!
	assert final.at_version(review_digest(app.source)).applied_mask == 179
	if dir := os.getenv_opt('MDX_LONG_FIXTURE') {
		path := os.join_path(dir, '采购报告.md')
		os.write_file(path,source)!
		os.write_file(os.join_path(dir,'expected.md'), next)!
		os.write_file(os.join_path(dir,'baseline.md'), source)!

		assert turn.answer == full.diff.join('\n\n')
		key := agent_key(path,'')
		os.write_file(os.join_path(dir,key+'.json'),json2.encode(AgentHistory{key:key,turns:[turn]}))!
	}
}

fn test_object_conflicts_relocate_and_protect_formulas() ! {
	base := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))!
	source := base + '\n## 质保\n\n质保期为十二个月。\n'
	last := proposal_targets(source)!.filter(it.value == '质保期为十二个月。')[0]!
	items := [ProposalItem{id:'T1.B2',value:'12'},ProposalItem{id:'T1.C2',value:'125'},
		ProposalItem{id:last.id,value:'质保期为十八个月。'}, ProposalItem{id:'T2.E2',value:'8'}]
	turn := proposal_turn(source,AgentRequest{tool:'propose_changes'},AgentReply{changes:items},review_digest(source))!
	moved := '新增段落。\n\n' + source
	unrelated := turn.review_objects(moved,true)!
	assert unrelated.defaults() == 15
	assert unrelated.selection.items[2].id == 'L' + (last.id[1..].int()+2).str()
	changed := moved.replace('十二个月','九个月').replace('120 | 1200','130 | 1300')
	r := turn.review_objects(changed,true)!
	assert r.conflicts == 7 && r.blocked == 0 && r.defaults() == 8
	assert r.rows[2].contains('九个月')
	mut app := Desktop{mode:.edit,source:changed,agent:AgentPane{key:'draft-rebase',turns:[turn]}}
	preview := preview_changes(changed,r.selection.chosen(8),[])!
	app.commit_proposal(0,turn,8,preview,preview)!
	assert app.source == changed.replace('1560 | 7','1560 | 8')
	saved := json2.decode[AgentTurn](json2.encode(app.agent.turns[0]),strict:true)!
	remaining := saved.review_objects(app.source,true)!
	assert remaining.selection.items.len == 3 && remaining.conflicts == 7
	one := preview_changes(app.source,remaining.selection.chosen(1),[])!
	app.commit_proposal(0,saved,1,one,one)!
	assert app.source.contains('12 | 130 | 1560') && app.source.contains('九个月')
	app.undo_visual_edit(false)!
	assert app.source == changed.replace('1560 | 7','1560 | 8')
	app.undo_visual_edit(false)!
	assert app.source == changed
	mut grid := return_grids(source)![0]
	grid.spec.formulas['D2'] = '=B2*C2+10'
	grid.calculate()!
	with_formula, _ := grid.store(source,1,1)!
	f := turn.review_objects(with_formula,true)!
	assert f.conflicts == 3 && f.defaults() == 12
	recalc := preview_changes(with_formula,f.selection.chosen(1),[])!
	assert recalc.diff.last().ends_with('1210\n+ 1450')
	grid.spec.formulas['C2'] = '=60+60'
	grid.calculate()!
	protected, _ := grid.store(source,1,1)!
	assert turn.review_objects(protected,true)!.blocked & 2 != 0
	assert turn.review_objects(source.replace('质保期为十二个月。',''),true)!.blocked & 4 != 0
	assert turn.review_objects(source.replace('120 | 1200','125 | 1250'),true)!.blocked & 2 != 0
	assert turn.review_objects(source.replace('远山纸业','海川包装'),true)!.blocked & 3 == 3
}

fn test_relocate_sorted_supplier_and_duplicate_sections() ! {
	base := os.read_file(os.join_path(@VMODROOT,'desktop/tests/purchase-series.md'))!
	a := '## 国内\n\n质保期为十二个月。\n\n'
	b := '## 海外\n\n质保期为十二个月。\n\n'
	source := base + '\n' + a + b
	paragraph := proposal_targets(source)!.filter(it.value == '质保期为十二个月。')[0]!
	changes := [ProposalItem{id:'T1.C2',value:'125'},ProposalItem{id:paragraph.id,value:'质保期为十八个月。'},ProposalItem{id:'T2.E2',value:'8'}]
	turn := proposal_turn(source,AgentRequest{tool:'propose_changes'},AgentReply{changes:changes},review_digest(source))!
	mut grid := return_grids(source)![0]
	grid.cells[1], grid.cells[3] = grid.cells[3].clone(), grid.cells[1].clone()
	grid.cells.insert(1,['测试','1','88','88','7'])
	grid.spec.rows++
	for i,mut row in grid.cells {
		row.insert(1, if i == 0 { '地区' } else { '华东' })
	}
	grid.spec.cols++
	grid = Grid{...grid,delim: '| --- | --- | --- | --- | --- | --- |'}
	grid.spec.formulas = {'E2':'=C2*D2','E3':'=C3*D3','E4':'=C4*D4','E5':'=C5*D5'}
	grid.calculate()!
	reordered, _ := grid.store(source,1,1)!
	moved := reordered.replace(a+b,b+a)
	r := turn.review_objects(moved,true) or { panic("sorted: "+err.msg()) }
	assert r.defaults() == 7
	assert r.selection.items[0].id == 'T1.D5'
	assert r.selection.items[1].id != paragraph.id
	assert turn.review_objects(moved.replace(a,''),true)!.blocked & 2 != 0
	assert turn.review_objects(moved.replace(a,a+a),true)!.blocked & 2 != 0
	assert turn.review_objects(moved.replace('海川包装 | 华东','其他 | 华东'),true)!.blocked & 1 != 0
	assert turn.review_objects(moved.replace('单价','其他'),true)!.blocked & 1 != 0
	mut app := Desktop{source:moved,mode:.edit,agent:AgentPane{key:'draft-sorted',turns:[turn]}}
	full := preview_changes(moved,r.selection.items,[])!
	selected := preview_changes(moved,r.selection.chosen(3),[])!
	app.commit_proposal(0,turn,3,full,selected)!
	expected := moved.replace('华东 | 10 | 120 | 1200','华东 | 10 | 125 | 1250').replace(a,a.replace('十二','十八'))
	assert app.source == expected
	saved := json2.decode[AgentTurn](json2.encode(app.agent.turns[0]),strict:true)!
	assert saved.review_objects(expected,true)!.selection.items.map(it.id) == ['T2.E2']
	app.undo_visual_edit(false)!
	assert app.source == moved && saved.review_objects(app.source,true)!.defaults() == 7
	assert saved.at_version(review_digest(moved)).proposal_rows[0].starts_with('T1.D5')
	app.undo_visual_edit(true)!
	assert app.source == expected && saved.review_objects(app.source,true)!.applied == 3
	mut removed := return_grids(moved)![0]
	removed.cells.delete(4)
	removed.spec.rows--
	removed.spec.formulas.delete('E5')
	deleted, _ := removed.store(moved,1,1)!
	del := turn.review_objects(deleted,true) or { panic("deleted: "+err.msg()) }
	assert del.blocked == 1 && del.defaults() == 6
	mut after_delete := Desktop{source:deleted,mode:.edit,agent:AgentPane{key:'draft-deleted',turns:[turn]}}
	safe := preview_changes(deleted,del.selection.chosen(6),[])!
	after_delete.commit_proposal(0,turn,6,safe,safe)!
	blocked := after_delete.agent.turns[0]
	assert blocked.blocked_mask == 1 && blocked.applied_mask == 6
	status, pending, applied := after_delete.agent.prior_proposal(review_digest(after_delete.source))
	assert status == 'blocked' && pending.len == 0 && applied.len == 2
	after_delete.undo_visual_edit(false)!
	assert after_delete.source == deleted
	assert blocked.at_version(review_digest(deleted)).blocked_mask == 1
	removed = return_grids(moved)![0]
	for mut row in removed.cells { row.delete(3) }
	removed.spec.cols--
	removed.spec.formulas.clear()
	removed = Grid{...removed,delim: '| --- | --- | --- | --- | --- |'}
	without_col, _ := removed.store(moved,1,1)!
	assert turn.review_objects(without_col,true)!.blocked & 1 != 0
}

fn test_d1_shared_decisions_and_relocation() ! {
 source := os.read_file(os.join_path(@VMODROOT,'desktop/tests/purchase-series.md'))! + '\n质保期为十二个月。\n'
 id := proposal_targets(source)!.filter(it.value == '质保期为十二个月。')[0]!.id
 items := [ProposalItem{id:'T1.B2',value:'12'},ProposalItem{id:'T1.C2',value:'125'},ProposalItem{id:id,value:'质保期为十八个月。'}]
 version:=review_digest(source)
 t:=proposal_turn(source,AgentRequest{tool:'propose_changes'},AgentReply{changes:items},version)!
 mut app:=Desktop{source:source,mode:.edit,agent:AgentPane{key:'draft-d1',turns:[t]}}
 app.record_rejection(0,t,2,true)!
 rejected:=json2.decode[AgentTurn](json2.encode(app.agent.turns[0]),strict:true)!
 assert app.source==source && app.visual.history.undo.len==0
 assert rejected.pending_indices(0)==[0,2]
 status,pending,_:=app.agent.prior_proposal(version)
 assert status=='pending' && pending==['T1.B2',id]
 if _:=app.record_rejection(0,t,4,true) {assert false}
 review:=rejected.review_objects(source,true)!
 assert review.selection.items.map(it.id)==pending
 full:=preview_changes(source,review.selection.items,[])!
 app.commit_proposal(0,rejected,3,full,full)!
 saved:=app.agent.turns[0]
 assert saved.applied_mask==5 && saved.rejected_mask==2 && saved.proposal_rows[1]==t.proposal_rows[1]
 assert app.source.contains('| 12 | 120 | 1440 |') && app.source.contains('质保期为十八个月。')
 app.undo_visual_edit(false)!
 assert app.source==source
 assert saved.review_objects(app.source,true)!.selection.items.len==2
 app.undo_visual_edit(true)!
 assert app.source.contains('1440')
 app.record_rejection(0,saved,2,false)!
 restored:=app.agent.turns[0]
 assert restored.review_objects(app.source,true)!.selection.items[0].id=='T1.C2'
 app.read_only=true
 if _:=app.record_rejection(0,restored,2,true) {assert false}
 app.read_only=false
 app.record_rejection(0,restored,2,true)!
 assert app.agent.turns[0].pending_indices(5).len==0
 app.source=source.replace('质保期为十二个月。','质保期为十个月。')
 changed:=rejected.review_objects(app.source,true)!
 assert changed.conflicts & 2 != 0 && changed.defaults()==1
}
