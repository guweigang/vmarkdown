module main

import rand
import ui

fn test_native_review_copy() ! {
	text := '供应商确认交付。\n\n合同金额为 1200 元。\n\n验收后 30 日内付款。\n'
	at := text.index('30') or {panic('fixture')}
	mut base := NativeBook{
		text:    text
		layout:  NativeLayout{'{"header":"采购部"}', true}
		entries: [
			ReviewEntry{ id: 'c1', kind: .comment, anchor: make_review_anchor(text, ui.TextViewRange{ start: 0, end: '供应商'.len })!, replies: [ReviewReply{'r1', '采购', '初审'}] },
			ReviewEntry{ id: 'r2', kind: .replacement, anchor: make_review_anchor(text, ui.TextViewRange{ start: at, end: at + 2 })!, replacement: '45' },
		]
	}
	base.round_id = rand.uuid_v4()
	mut a := native_decode(base.encode()!)!
	mut b := native_decode(base.encode()!)!
	a.text = '本地备注\n' + a.text.replace('合同金额为 1200', '合同金额为 1250')
	b.text = b.text.replace('合同金额为 1200', '合同金额为 1300') + '回传补充。\n'
	a.entries[0].replies << ReviewReply{'x', '采购', '本地回复'}
	b.entries[0].replies << ReviewReply{'y', '财务', '远程回复'}
	b.layout = NativeLayout{base.layout.paper.replace('采购部', '财务部'), false}
	b.macros = []
	a = native_aligned(base, a)!
	b = native_aligned(base, b)!
	items := native_items(base, a, b)!
	assert items.filter(it.row.conflict).len == 1
	assert items.len == 4
	mut choices := items.map(if it.row.conflict { 2 } else { 1 })
	result := native_result(a, b, items, choices)!
	assert result.text == a.text + '回传补充。\n'
	assert result.macros == a.macros
	assert result.layout == b.layout
	assert result.entries[0].replies.len == 3
	assert result.entries[1].anchor.locate(result.text) != none
	assert native_items(base, result, b)!.len == 1
	choices[0] = 1
	merged := native_result(a, b, items, choices)!
	assert merged.text == '本地备注\n' + b.text
	assert native_items(base, merged, b)!.len == 0
	assert native_decode(merged.encode()!)!.entries == merged.entries
	b.round_id = rand.uuid_v4()
	if _ := native_items(base, a, b) {
		assert false
	}
}

fn test_native_patch_groups() ! {
	for triple in [['A\nB\nC', 'A\nL\nB\nC', 'A\nB\nR', 'A\nL\nB\nR'],
		['A\nB\nC', 'A\nC', 'A\nB\nX', 'A\nX'], ['A\nB', 'A\n左\nB', 'A\n右\nB', 'A\n左\nB'],
		['', '左', '右', '左']] {
		base := NativeBook{ text: triple[0], round_id: 'id' }
		a, b := NativeBook{ text: triple[1] }, NativeBook{ text: triple[2], round_id: 'id' }
		items := native_items(base, a, b)!
		out := native_result(a, b, items, items.map(if it.row.conflict { 2 } else { 1 }))!
		assert out.text == triple[3]
	}
}
