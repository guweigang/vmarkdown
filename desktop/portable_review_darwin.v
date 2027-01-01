module main

import ui
import json2
import rand

struct PortableEdit {
	item       ProposalItem
	object_key string
	citations  []string
	proof      string
}

fn proposal_group(t AgentTurn) string {
	return review_digest(t.version + json2.encode(t.changes) + json2.encode(t.citations))
}

fn (app &Desktop) transferred(t AgentTurn) bool {
	if !native_path(app.path) { return false }
	group := proposal_group(t)
	return app.review.entries.any(it.ai_group == group)
}

fn (point DecisionPoint) transfer_proposal(t AgentTurn) !DecisionPoint {
	group := proposal_group(t)
	if point.entries.any(it.ai_group == group) { return error(tr(.review_changed)) }
	review := t.review_objects(point.text, true)!
	if review.conflicts != 0 || review.blocked != 0 { return error(tr(.review_conflict)) }
	items := review.selection.items
	preview := preview_changes(point.text, items, t.citations)!
	catalog := edit_catalog(point.text)!
	mut entries := point.entries.clone()
	for i, item in items {
		p := preview.patches[i]
		a := make_review_anchor(point.text, ui.TextViewRange{ start: p.start, end: p.end })!
		for other in entries {
			if other.kind != .replacement || other.state != .pending { continue }
			r := other.anchor.locate(point.text) or { continue }
			if r.start == p.start || (r.start < p.end && r.end > p.start) {
				return error(tr(.review_conflict))
			}
		}
		obj := catalog.anchor(item.id)!
		spec := PortableEdit{item, review_digest(obj.key), t.citations, catalog.proof_digest(t.citations)}
		entries << ReviewEntry{ id: 'ai-review-agent-' + group + '-' + i.str(), ai_group: group, ai_spec: json2.encode(spec), kind: .replacement, author: 'MarkDocX AI', message: ai_model_title(t.model_name) + ' · ' + item.id, anchor: a, replacement: p.text }
	}
	return DecisionPoint{point.text, entries}
}

fn (mut window DesktopWindow) transfer_review(mut app Desktop, t AgentTurn) ! {
	app.guard_proposal(t)!
	if !native_path(app.path) || !review_ready(app) || app.native_round != '' {
		return error(tr(.review_save_first))
	}
	if !app.review.loaded { window.load_review_entries(mut app)! }
	before := DecisionPoint{app.source, app.review.entries.clone()}
	snapshot := decision_snapshot(window.review_store, app.path, app.original, before)!
	after := before.transfer_proposal(t)!
	window.apply_decision(mut app, 'ai-review', after.entries[before.entries.len].id, app.path, app.original, before, snapshot, after)!
	app.select_review_section(.revisions)
	app.review.clear_filters()
	app.review.ai_only = true
	ui.scroll_to_offset(review_scroll_id, 0)
	ui.refresh()
}

// Validate package input against the live host. Never apply offsets supplied by a file.
fn (point DecisionPoint) portable_decide(ids []string, accept bool, round string, who string) !DecisionPoint {
	chosen := point.entries.filter(it.id in ids && it.ai_group != '')
	if chosen.len == 0 { return point.decide(ids, accept) }
	if chosen.len != ids.len || chosen.any(it.kind != .replacement || it.state != .pending) {
		return error('请分开处理普通修订与 Agent 建议 / Review Agent changes separately')
	}
	mut entries := point.entries.clone()
	if round != '' {
		mut changed := false
		for mut e in entries {
			if e.id !in ids { continue }
			if e.ai_votes.any(it.round == round && it.who == who) { continue }
			e.ai_votes = e.ai_votes.clone()
			e.ai_votes << ReviewVote{rand.uuid_v4(), round, who, accept}
			changed = true
		}
		if !changed {
			return error('已记录本轮意见，可通过审阅撤销更改 / Already voted in this round')
		}
		return DecisionPoint{point.text, entries}
	}
	for mut e in entries {
		if e.id in ids { e.ai_decider = who }
	}
	if !accept { return DecisionPoint{point.text, entries}.decide(ids, false) }
	catalog := edit_catalog(point.text)!
	mut items := []ProposalItem{}
	mut citations := []string{}
	for e in chosen {
		spec := json2.decode[PortableEdit](e.ai_spec, strict: true)!
		if !spec.item.id.starts_with('T') && !spec.item.id.starts_with('L') && !spec.item.id.starts_with('C') {
			return error(tr(.review_conflict))
		}
		if spec.citations.len > 0 && spec.proof != catalog.proof_digest(spec.citations) {
			return error(tr(.review_conflict))
		}
		items << spec.item
		citations << spec.citations
	}
	preview := preview_changes(point.text, items, citations)!
	mut all := ids.clone()
	for i, p in preview.patches {
		if i < chosen.len {
			e := chosen[i]
			r := e.anchor.locate(point.text) or { return error(tr(.review_conflict)) }
			spec := json2.decode[PortableEdit](e.ai_spec)!
			key := catalog.anchor(items[i].id)!
			if r.start != p.start || r.end != p.end || p.text != e.replacement || spec.object_key != review_digest(key.key) {
				return error(tr(.review_conflict))
			}
		} else {
			id := rand.uuid_v4()
			all << id
			entries << ReviewEntry{ id: id, kind: .replacement, anchor: make_review_anchor(point.text, ui.TextViewRange{ start: p.start, end: p.end })!, replacement: p.text }
		}
	}
	// Temporary derived patches participate in anchor mapping only.
	result := DecisionPoint{point.text, entries}.decide(all, true)!
	return DecisionPoint{result.text, result.entries[..point.entries.len].clone()}
}

fn merge_votes(base ReviewEntry, local ReviewEntry, remote ReviewEntry, round string) !(ReviewEntry, bool) {
	if base.ai_group == '' || local.ai_group != base.ai_group || remote.ai_group != base.ai_group || remote.ai_spec != base.ai_spec || local.ai_spec != base.ai_spec || remote.kind != base.kind || remote.replacement != base.replacement || remote.anchor.exact != base.anchor.exact || remote.state != base.state || remote.ai_decider != base.ai_decider {
		return error(tr(.review_conflict))
	}
	mut votes := local.ai_votes.clone()
	for vote in remote.ai_votes {
		if vote in base.ai_votes || vote in votes { continue }
		if vote.round != round || vote.id.len != 36 || vote.who.trim_space() == '' || vote.who.len > 512 || votes.any(it.id == vote.id) {
			return error(tr(.review_conflict))
		}
		votes << vote
	}
	mut replies := local.replies.clone()
	for reply in remote.replies {
		if reply in base.replies || reply in replies { continue }
		if replies.any(it.id == reply.id) { return error(tr(.review_conflict)) }
		replies << reply
	}
	merged := ReviewEntry{ ...local, ai_votes: votes, replies: replies }
	return merged, merged.divided() || local.state != base.state
}
