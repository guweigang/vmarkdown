module main

import os
import json2
import vmarkdown

fn test_online_votes() ! {
	dir := os.getenv('MDX_D3_QA')
	src := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-series.md'))! + '\n质保期为十二个月。\n'
	target := proposal_targets(src)!.filter(it.value == '质保期为十二个月。')[0]!
	t := proposal_turn(src, AgentRequest{ tool: 'propose_changes' }, AgentReply{ changes: [
		ProposalItem{ id: 'T1.B2', value: '12' },
		ProposalItem{ id: 'T1.C2', value: '125' },
		ProposalItem{ id: target.id, value: '质保期为十八个月。' },
	] }, review_digest(src))!
	mut book := NativeBook{ text: src, entries: DecisionPoint{src, []ReviewEntry{}}.transfer_proposal(t)!.entries }
	if dir != '' {
		_, actual := native_read(os.join_path(dir, '采购报告.mdocx'))!
		book = actual
	}
	raw := share_with_blocks(book.text, '', map[string]vmarkdown.BlockView{}, ...book.entries)!
	if dir != '' { os.write_file_array(os.join_path(dir, 'raw.json'), raw)! }
	view := json2.decode[ShareProjection](raw.bytestr())!
	assert view.suggestions.len == 3
	assert view.suggestions[0].row == 1 && view.suggestions[0].col == 1
	assert !raw.bytestr().contains('ai_spec')
	k := view.suggestions[0].key
	mut batch := OnlineDiscussion{ link: 'a'.repeat(64), votes: [
		OnlineVote{'1'.repeat(64), k, '采购', true},
		OnlineVote{'2'.repeat(64), k, '财务', false},
	] }
	if dir != '' && os.exists(os.join_path(dir, 'pull.json')) {
		batch = json2.decode[OnlineDiscussion](os.read_file(os.join_path(dir, 'pull.json'))!)!
	}
	mut entries := book.entries.clone()
	n, miss := merge_online_votes(mut entries, book.text, batch.link, batch.votes)
	assert n == 2 && miss == 0 && entries[0].divided()
	again, _ := merge_online_votes(mut entries, book.text, batch.link, batch.votes)
	assert again == 0 && entries[0].ai_votes.len == 2
	base := DecisionPoint{book.text, book.entries}
	decided := base.portable_decide([book.entries[1].id], false, '', '作者')!
	mut history := DecisionHistory{}
	history.push(ReviewDecision{path: 'test', before: base, after: decided})
	mut late := decided.entries.clone()
	merge_online_votes(mut late, book.text, batch.link, batch.votes)
	history.sync_ballots('test', decided, late)
	assert history.undo.last().after.entries == late
	assert history.undo.last().before.entries == entries
	assert base.entries[0].ai_votes.len == 0
	mut fresh := book.entries.clone()
	unsafe_count, _ := merge_online_votes(mut fresh, book.text.replace('| 10 | 120 |', '| 16 | 120 |'), batch.link, batch.votes)
	assert unsafe_count == 0
	out := NativeBook{ ...book, entries: entries }.encode()!
	check := native_decode(out)!
	assert check.text == book.text && check.entries[0].divided()
	if dir != '' { os.write_file_array(os.join_path(dir, '汇总.mdocx'), out)! }
}
