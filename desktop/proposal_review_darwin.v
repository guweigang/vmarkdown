module main

import ui
import json2

fn (turn AgentTurn) pending_indices(applied int) []int {
	mut indices := []int{}
	for i in 0 .. turn.changes.len {
		if ((applied | turn.rejected_mask) & (1 << i)) == 0 { indices << i }
	}
	return indices
}

fn (mut app Desktop) record_rejection(index int, turn AgentTurn, bits int, reject bool) ! {
	app.guard_proposal(turn)!
	if index < 0 || index >= app.agent.turns.len || app.agent.turns[index] != turn || app.agent.ticket != '' || bits <= 0 || bits >= 1 << turn.changes.len {
		return error('建议已变化 / Proposal changed')
	}
	version := review_digest(app.source)
	applied := if turn.version == version { 0 } else { turn.at_version(version).applied_mask }
	if applied & bits != 0 { return error('已应用 / Already applied') }
	mask := if reject { turn.rejected_mask | bits } else { turn.rejected_mask & ~bits }
	mut updated := app.agent.turns.clone()
	updated[index] = AgentTurn{ ...turn, rejected_mask: mask }
	save_chats(app.agent.key, updated, app.agent.archives)!
	app.agent.turns = updated
}

fn proposal_key(key string, turn AgentTurn) string {
	return review_digest(key + json2.encode(turn))[..20]
}

fn (app &Desktop) proposal_cards(width f64, theme ui.ComponentTheme) []ui.Element {
	mut rows := []ui.Element{}
	version := review_digest(app.source)
	mut y := 8.0
	w := width - 24
	can_edit := !app.read_only && !app.review.tracking && app.agent.ticket == '' && app.review.draft == none
	for i := app.agent.turns.len - 1; i >= 0; i-- {
		origin := app.agent.turns[i]
		if origin.changes.len == 0 || origin.changes.len > 8 { continue }
		t := origin.at_version(version)
		applied := if t.version == version { 0 } else { t.applied_mask }
		pending := t.pending_indices(applied)
		key := i.str() + ':' + proposal_key(app.agent.key, origin)
		rows << ui.with_tooltip(ui.label('', agent_clip(t.question, 34), ui.rect(12, y, w, 36), ui.TextStyle{ size: 13, bold: true, color: theme.foreground, lines: 2 }), t.question)
		y += 37
		rows << ui.label('', agent_clip(t.model_name.all_after_last('/'), 24) + ' · ' + pending.len.str() + agent_text(' 项待处理', ' pending'), ui.rect(12, y, w, 19), ui.TextStyle{ size: 11, color: theme.muted_foreground })
		y += 24
		if app.transferred(origin) {
   rows << review_tool('review:section:revisions',agent_text('已加入文稿 · 查看修订','View document revisions'),'',ui.rect(12,y,w,27),theme,true)
   y+=38
   continue
  }
  if pending.len>0 && can_edit && native_path(app.path) && app.native_round=='' {
   rows << review_tool('review:ai:transfer:'+key+':-1',agent_text('加入文稿修订','Add to document revisions'),agent_text('保存待处理建议，分享时不包含聊天记录','Save pending changes without chat history'),ui.rect(12,y,w,27),theme,true)
   y+=33
  }
  if pending.len > 0 && can_edit {
			rows << review_tool('review:ai:apply:' + key + ':-1', agent_text('审阅修改…', 'Review…'), agent_text('勾选并确认', 'Choose changes'), ui.rect(12, y, w / 2 - 3, 27), theme, true)
			rows << review_tool('review:ai:reject:' + key + ':-1', agent_text('批量拒绝…', 'Reject…'), agent_text('保留原文', 'Keep original'), ui.rect(15 + w / 2, y, w / 2 - 3, 27), theme, false)
			y += 34
		}
		for j, item in t.changes {
			bit := 1 << j
			done := applied & bit != 0
			rejected := !done && t.rejected_mask & bit != 0
			stale := t.version != version && t.applied_version != version
			row := t.proposal_rows[j] or { item.id }
			parts := row.split('\n')
			suffix := key + ':' + j.str()
			caption := if done {
				agent_text('已应用', 'Applied')
			} else if rejected {
				agent_text('已拒绝', 'Rejected')
			} else if stale {
				agent_text('需核对', 'Recheck')
			} else {
				agent_text('待处理', 'Pending')
			}
			if !done && !rejected {
				rows << review_tool('review:ai:locate:' + suffix, item.id + ' ↗', parts[0], ui.rect(12, y, 86, 25), theme, true)
			} else {
				rows << ui.label('', item.id, ui.rect(14, y, 86, 25), ui.TextStyle{ size: 12, bold: true, color: theme.foreground })
			}
			rows << ui.label('', caption, ui.rect(width - 99, y, 85, 25), ui.TextStyle{ size: 11, align: .right, color: if done {
				theme.primary
			} else {
				theme.muted_foreground
			} })
			y += 28
			if parts.len >= 3 {
				diff := review_card_diff(parts[1].trim_string_left('− '), parts[2].trim_string_left('+ '), ui.rect(12, y, w, 0), theme, desktop_is_dark(), true)
				rows << diff
				y += diff.frame.height + 3
			} else if parts.len > 1 {
				rows << ui.label('', parts[1], ui.rect(12, y, w, 34), ui.TextStyle{ size: 11, lines: 2, color: theme.muted_foreground })
				y += 36
			}
			if !done && can_edit {
				if rejected {
					rows << review_tool('review:ai:restore:' + suffix, agent_text('恢复待处理', 'Reopen'), caption, ui.rect(width - 119, y, 107, 25), theme, false)
				} else {
					rows << review_tool('review:ai:apply:' + suffix, agent_text('接受…', 'Accept…'), parts[0], ui.rect(width - 158, y, 72, 25), theme, true)
					rows << review_tool('review:ai:reject:' + suffix, agent_text('拒绝…', 'Reject…'), parts[0], ui.rect(width - 84, y, 72, 25), theme, false)
				}
				y += 27
			}
			y += 10
		}
		y += 10
	}
	if rows.len == 0 {
		rows << ui.label('', agent_text('当前会话暂无 AI 修改建议', 'No proposed changes in this chat'), ui.rect(12, y, w, 42), ui.TextStyle{ size: 12, lines: 2, color: theme.muted_foreground })
	}
	return rows
}

fn (mut window DesktopWindow) proposal_action(action string) ! {
	mut app := window.current()
	if app.sidebar_tab != .review || app.review.section != .proposals || visual_has_marked_text() {
		return
	}
	app.capture_view()
	p := action.split(':')
	if p.len != 6 { return }
	i := p[3].int()
	t := app.agent.turns[i] or { return }
	j := p[5].int()
	if p[4] != proposal_key(app.agent.key, t) || j < -1 || j >= t.changes.len { return }
	if p[2] == 'locate' && j >= 0 {
		review := t.review_objects(app.source, window.preferences.chinese())!
		pos := t.pending_indices(review.applied).index(j)
		if pos < 0 || review.blocked & (1 << pos) != 0 {
			return error(agent_text('目标已变化或不唯一，请重新核对。', 'Target changed or ambiguous.'))
		}
		item := review.selection.items[pos]
		if item.id.starts_with('T') {
			cell := analysis_target(app.source, item.id)!
			app.show_review_target(ui.TextViewRange{ start: cell.start, end: cell.start + cell.value.len })
		} else {
			preview := preview_changes(app.source, [item], t.citations)!
			patch := preview.patches[0]
			app.show_review_target(ui.TextViewRange{ start: patch.start, end: patch.end })
		}
		return
	}
	if app.agent.ticket != '' { return }
	if p[2]=='transfer' && j == -1 {
  window.transfer_review(mut app,t)!
 }else if p[2] == 'restore' && j >= 0 {
		app.record_rejection(i, t, 1 << j, false)!
		ui.refresh()
	} else if p[2] in ['apply', 'reject'] {
		window.decide_proposal(i, t, j, p[2] == 'reject')!
	}
}
