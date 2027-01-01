module main

import json2
import vmarkdown

struct OnlineSuggestion {
	key         string
	label       string
	block       int
	row         int
	col         int
	quote       string
	replacement string
}

struct OnlineVote {
	id      string
	key     string
	author  string
	approve bool
}

fn (entry ReviewEntry) online_key() string {
	return review_digest(json2.encode([entry.id, entry.ai_group, entry.ai_spec, entry.anchor.exact,
		entry.replacement]))
}

// Only plain whole fields have a lossless correspondence on both platforms.
fn online_suggestions(source string, view vmarkdown.Reading, entries []ReviewEntry) []OnlineSuggestion {
	mut result := []OnlineSuggestion{}
	for e in entries {
		if !e.ai_suggestion() || e.ai_group == '' || e.state != .pending || e.anchor.exact == '' || e.replacement == '' || e.replacement.len > 5000 {
			continue
		}
		spec := json2.decode[PortableEdit](e.ai_spec, strict: true) or { continue }
		if !spec.item.id.starts_with('T') && !spec.item.id.starts_with('L') { continue }
		if spec.item.value != e.replacement { continue }
		r := e.anchor.locate(source) or { continue }
		for f in view.fields {
			if f.text != e.anchor.exact || (f.row >= 0) != spec.item.id.starts_with('T') {
				continue
			}
			span := f.locate(0, f.text.len) or { continue }
			if span.start != r.start || span.end != r.end { continue }
			result << OnlineSuggestion{e.online_key(), spec.item.id, f.block, f.row, f.col, f.text, e.replacement}
			break
		}
	}
	return result
}

fn merge_online_votes(mut entries []ReviewEntry, source string, link string, votes []OnlineVote) (int, int) {
	mut added, mut skipped := 0, 0
	if votes.len == 0 { return 0, 0 }
	mut keys := map[string]int{}
	for i, e in entries {
		if e.ai_group != '' && e.ai_suggestion() { keys[e.online_key()] = i }
	}
	for v in votes {
		i := keys[v.key] or {
			skipped++
			continue
		}
		if link.len != 64 || v.id.len != 64 || v.author.trim_space() == '' || v.author.len > 512 {
			skipped++
			continue
		}
		id := 'web-' + review_digest(link + v.id)[..32]
		if entries[i].ai_votes.any(it.id == id) { continue }
		if entries[i].state != .pending || entries[i].anchor.locate(source) == none {
			skipped++
			continue
		}
		mut next := entries[i].ai_votes.clone()
		next << ReviewVote{id, 'web-' + link, v.author, v.approve}
		entries[i].ai_votes = next
		added++
	}
	return added, skipped
}

// A ballot belongs to the proposal, independent of the author's undo stack.
// Carry only newly verified ballots, never copy anchors or decisions across versions.
fn (point DecisionPoint) with_online_ballots(delta map[string][]ReviewVote) DecisionPoint {
	mut entries := point.entries.clone()
	for mut entry in entries {
		if entry.ai_group == '' { continue }
		votes := delta[entry.online_key()] or { continue }
		mut combined := entry.ai_votes.clone()
		for vote in votes {
			if !combined.any(it.id == vote.id) { combined << vote }
		}
		entry.ai_votes = combined
	}
	return DecisionPoint{point.text, entries}
}

fn (mut history DecisionHistory) sync_ballots(path string, before DecisionPoint, entries []ReviewEntry) {
	mut delta := map[string][]ReviewVote{}
	for i, entry in entries {
		n := before.entries[i].ai_votes.len
		if entry.ai_votes.len > n {
			delta[entry.online_key()] = entry.ai_votes[n..].clone()
		}
	}
	if delta.len == 0 { return }
	for mut step in history.undo {
		if step.path != path { continue }
		step = ReviewDecision{ ...step, before: step.before.with_online_ballots(delta), after: step.after.with_online_ballots(delta) }
	}
	for mut step in history.redo {
		if step.path != path { continue }
		// A previously undone decision on this very proposal needs a fresh confirmation.
		for e in step.after.entries {
			if e.ai_group != '' && e.state != .pending && e.online_key() in delta {
				history.redo.clear()
				return
			}
		}
		step = ReviewDecision{ ...step, before: step.before.with_online_ballots(delta), after: step.after.with_online_ballots(delta) }
	}
}
