module main

import os
import rand

fn test_portable_review_round() ! {
	dir := os.getenv('MDX_D2_QA')
	text := if dir == '' {
		os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))! + '\n质保期为十二个月。\n'
	} else {
		os.read_file(os.join_path(dir, '长篇采购报告.md'))!
	}
	original := NativeBook{ text: text, history_id: rand.uuid_v4() }
	if dir != '' {
		os.write_file_array(os.join_path(dir, '采购报告.mdocx'), original.encode()!)!
	}
	target := proposal_targets(text)!.filter(it.value == '质保期为十二个月。')[0]!
	items := [ProposalItem{ id: 'T1.B2', value: '12' }, ProposalItem{ id: 'T1.C2', value: '125' },
		ProposalItem{ id: target.id, value: '质保期为十八个月。' }]
	t := proposal_turn(text, AgentRequest{ tool: 'propose_changes', prompt: 'private-qa-only' }, AgentReply{ changes: items }, review_digest(text))!
	staged := DecisionPoint{text, []ReviewEntry{}}.transfer_proposal(t)!
	mut local := NativeBook{ ...original, entries: staged.entries }
	if dir != '' && os.exists(os.join_path(dir, '实际建议.mdocx')) {
		local = native_read_qa(os.join_path(dir, '实际建议.mdocx'))!
	}
	assert local.entries.len >= 3 && local.text == text
	base := native_decode(NativeBook{ ...local, round_id: rand.uuid_v4(), history_id: '' }.encode()!)!
	assert base.entries.all(it.ai_suggestion() && !it.message.contains('private-qa-only') && it.anchor.locate(text) != none)
	before := DecisionPoint{text, base.entries}
	ids := base.entries.map(it.id)
	a := before.portable_decide(ids, true, base.round_id, '采购部')!
	b := before.portable_decide([ids[0]], false, base.round_id, '财务部')!
	assert b.text == text && a.text == text && before.entries[0].ai_votes.len == 0
	first := native_decode(NativeBook{ ...base, entries: a.entries }.encode()!)!
	second := native_decode(NativeBook{ ...base, entries: b.entries }.encode()!)!
	rows := native_items(base, local, first)!
	assert rows.len == ids.len
	one := native_result(local, first, rows, []int{len: rows.len, init: 1})!
	assert native_items(base, one, first)!.len == 0
	conflict := native_items(base, one, second)!
	assert conflict.len == 1 && conflict[0].row.conflict
	assert native_result(one, second, conflict, [2])!.entries == one.entries
	merged := native_decode(native_result(one, second, conflict, [1])!.encode()!)!
	assert merged.text == text && merged.entries[0].divided() && merged.entries[0].ai_votes.len == 2
	assert native_items(base, merged, second)!.len == 0 && native_items(base, merged, first)!.len == 0
	if dir != '' {
		for name, book in {
			'分享副本':   base
			'采购部回传': first
			'财务部回传': second
			'意见汇总':   merged
		} {
			os.write_file_array(os.join_path(dir, name + '.mdocx'), book.encode()!)!
		}
	}
	point := DecisionPoint{text, merged.entries}
	accepted := point.portable_decide(ids, true, '', '原稿作者')!
	assert accepted.text.contains('| 12 | 125 | 1500 |') && accepted.text.contains('质保期为十八个月。')
	assert native_decode(NativeBook{ ...merged, text: accepted.text, entries: accepted.entries }.encode()!)!.entries == accepted.entries
	partial := point.portable_decide([ids[0]], true, '', '原稿作者')!
	assert partial.text.contains('| 12 | 120 | 1440 |')
	declined := partial.portable_decide([ids[1]], false, '', '原稿作者')!
	assert declined.text == partial.text && declined.entries[1].state == .rejected
	changed := DecisionPoint{text.replace('| 10 | 120 |', '| 10 | 130 |'), merged.entries}
	if _ := changed.portable_decide([ids[1]], true, '', '作者') {
		assert false
	}
	mut bad := second.entries.clone()
	bad[0] = ReviewEntry{ ...bad[0], replacement: '9999' }
	if _ := native_items(base, one, NativeBook{ ...second, entries: bad }) {
		assert false
	}
}

fn native_read_qa(path string) !NativeBook {
	_, book := native_read(path)!
	return book
}
