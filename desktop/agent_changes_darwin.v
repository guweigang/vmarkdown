module main

import ui
import json2

struct ChangePreview {
	patches []DesktopPluginPatch
	lines   []int
	diff    []string
}

fn proposal_targets(source string) ![]ProposalItem {
	mut targets := []ProposalItem{}
	objects := MarkdownHost{}.inventory(source, ['chart', 'paragraph'])!.items
	mut n := 0
	for o in objects {
		if o.kind == 'chart' {
			n++
			targets << ProposalItem{ id: 'C' + n.str(), value: o.table_name, kind: o.chart_type, theme: o.theme, series: o.series }
		} else if o.start == markdown_line_start(source, o.start) {
			raw := source[o.start..].all_before('\n').trim_right('\r')
			if raw.len <= 1500 && work_prose(raw) && raw == o.label {
				targets << ProposalItem{ id: 'L' + o.line.str(), value: raw }
			}
		}
	}
	return targets
}

fn (app &Desktop) proposal_request(base AgentRequest) !AgentRequest {
	if base.mode != 0 || base.direct || base.outline { return error('Invalid proposal scope') }
	targets := proposal_targets(app.source)!
	cells := analysis_cells(app.source, '')!
	if json2.encode(targets).len > 32000 || json2.encode(cells).len > 120000 {
		return error('请缩小编辑范围 / Narrow the scope')
	}
	mut calculation := ''
	if app.agent.follow > 0 && app.agent.follow <= app.agent.turns.len {
		prev := app.agent.turns[app.agent.follow - 1]
		if prev.version == review_digest(app.source) && prev.tool == 'analyze_table' && prev.question == base.previous {
			calculation = prev.calculation
		}
	}
	return AgentRequest{ ...base, tool: 'propose_changes', select_tool: false, history: [], rows: [AgentRow{0, base.prompt, 0}], targets: targets, cells: cells, calculation: calculation }
}

fn proposal_chart(source string, o DocumentObject, idx BindingIndex, item ProposalItem) !(DesktopPluginPatch, string) {
	table := idx.tables[o.table_name] or { return error('无效图表绑定 / Invalid chart binding') }
	marker := '@table ' + o.table_name
	offset := source.index_after(marker, o.start) or { return error('Missing chart') }
	if source[o.start..offset].count('\n') > 1 || source[offset..].all_before('\n').trim_right('\r') != marker {
		return error('Invalid chart location')
	}
	mut draft := table_chart_draft(source, table.anchor, offset)!
	if item.kind != '' { draft.kind = item.kind }
	if item.theme != '' { draft.theme = item.theme }
	if item.series.len != 0 {
		if item.series.len != 2 { return error('Invalid series') }
		for i, s in item.series {
			col := draft.headers.index(s)
			if col < 0 { return error('Unknown column') }
			draft.fields[i + 1] = col
		}
	}
	next, _ := draft.apply_chart(table.anchor)!
	raw := next[draft.line..].all_before('\n').trim_right('\r')
	label := draft.kind + ' · ' + draft.theme + ' · ' + draft.headers[draft.fields[1]] + ' / ' + draft.headers[draft.fields[2]]
	return DesktopPluginPatch{ start: draft.line, end: draft.line_end, text: raw }, label
}

fn proposal_cell_patch(source string, o DocumentObject, value string) !DesktopPluginPatch {
	mut start := o.start
	for start < source.len && source[start] in [` `, `\t`] { start++ }
	end := start + o.value.len
	if end > source.len || source[start..end] != o.value || (end < source.len && source[end] !in [
		` `,
		`\t`,
		`|`,
		`\n`,
		`\r`,
	]) {
		return error('单元格内容已改变 / Cell changed')
	}
	return DesktopPluginPatch{ start: start, end: end, text: value }
}

// Generate every patch against the original source. Never accept model offsets.
fn preview_changes(source string, items []ProposalItem, citations []string) !ChangePreview {
	invalid := '无法安全应用修改，请检查目标、数值和公式 / Invalid edit target or value'
	if items.len == 0 || items.len > 8 { return error(invalid) }
	targets := proposal_targets(source)!
	charts := MarkdownHost{}.inventory(source, ['chart'])!.items
	cells := MarkdownHost{}.inventory(source, ['cell'])!.items
	mut grids := return_grids(source)!
	idx := binding_index(source, [], {})!
	mut touched := []int{}
	mut affected := map[string]bool{}
	mut patches := []DesktopPluginPatch{}
	mut lines := []int{}
	mut diff := []string{}
	for i, item in items {
		id := item.id
		if id == '' || items[..i].any(it.id == id) || id in citations { return error(invalid) }
		mut old := ''
		mut new_value := item.value
		mut line := 0
		if !id.starts_with('C') && (item.kind != '' || item.theme != '' || item.series.len > 0) {
			return error(invalid)
		}
		if id.starts_with('T') {
			o := cells.filter('T' + it.table.str() + '.' + it.address == id)[0] or { return error(invalid) }
			if o.formula != '' || new_value.len > 24 || !new_value.bytes().all(it.is_digit() || it in [
				`-`,
				`.`,
			]) {
				return error(invalid)
			}
			grid_number(new_value) or { return error(invalid) }
			if o.value != '' { grid_number(o.value) or { return error(invalid) } }
			t := o.table - 1
			if grids[t].spec.spans.len > 0 || grid_has_external_calls(grids[t].spec.formulas) {
				return error(invalid)
			}
			r, c := grid_coords(o.address)!
			grids[t].cells[r][c] = new_value
			affected[id] = true
			if t !in touched { touched << t }
			old = o.value
			line = o.line
			patches << proposal_cell_patch(source, o, new_value)!
		} else if id.starts_with('L') {
			target := targets.filter(it.id == id)[0] or { return error(invalid) }
			if !work_prose(new_value) || new_value.len > 1500 || new_value.trim_space() != new_value {
				return error(invalid)
			}
			line = id[1..].int()
			row := work_lines(source, ui.TextViewRange{}).filter(it.line == line && it.editable)[0] or { return error(invalid) }
			old = row.text
			if old != target.value { return error(invalid) }
			patches << DesktopPluginPatch{ start: row.at, end: row.at + old.len, text: new_value }
		} else if id.starts_with('C') {
			if item.value != '' || !targets.any(it.id == id) { return error(invalid) }
			o := charts[id[1..].int() - 1] or { return error(invalid) }
			patch, summary := proposal_chart(source, o, idx, item)!
			old = o.chart_type + ' · ' + o.theme + ' · ' + o.series.join(' / ')
			new_value = summary
			line = o.line
			patches << patch
		} else {
			return error(invalid)
		}
		if old == new_value { return error('目标已是该值 / No change: ' + id) }
		label := if id.starts_with('L') { id } else { id + ' · L' + line.str() }
		lines << line
		diff << label + '\n− ' + old + '\n+ ' + new_value
	}
	// Limit writeback to transitive dependents. Unrelated stale caches stay untouched.
	for t in touched {
		prefix := 'T' + (t + 1).str() + '.'
		mut pending := items.filter(it.id.starts_with(prefix)).map(it.id.all_after('.'))
		for pending.len > 0 {
			address := pending.pop()
			for child in grids[t].formula_dependents(address) {
				if prefix + child !in affected {
					affected[prefix + child] = true
					pending << child
				}
			}
		}
		grids[t].calculate()!
		for o in cells {
			if o.table != t + 1 || o.formula == '' { continue }
			r, c := grid_coords(o.address)!
			value := grids[t].cells[r][c]
			if value == o.value { continue }
			key := 'T' + o.table.str() + '.' + o.address
			if key !in affected { continue }
			if key in citations { return error(invalid) }
			patches << proposal_cell_patch(source, o, value)!
			diff << key + ' · L' + o.line.str() + '  ' + o.formula + '\n− ' + o.value + '\n+ ' + value
		}
	}
	next, _ := desktop_plugin_apply_to_text(source, patches)!
	if touched.len > 0 {
		after := binding_index(next, [], {})!
		for o in MarkdownHost{}.inventory(next, ['chart'])!.items {
			table := idx.tables[o.table_name] or { continue }
			if cells.any(it.table - 1 in touched && it.start >= table.start && it.start < table.end) {
				proposal_chart(next, o, after, ProposalItem{})!
			}
		}
	}
	return ChangePreview{patches, lines, diff}
}

fn proposal_turn(source string, req AgentRequest, reply AgentReply, version string) !AgentTurn {
	if req.mode != 0 || version != review_digest(source) { return error('Stale proposal') }
	if reply.changes.len == 0 { return analysis_turn(req, reply, version)! }
	preview := preview_changes(source, reply.changes, reply.citations)!
	mut answer := preview.diff.join('\n\n')
	if reply.citations.len > 0 {
		proof := analysis_turn(req, reply, version)!
		answer = proof.answer.replace('**', '').replace('`', '') + '\n\n' + answer
	}
	catalog := edit_catalog(source)!
	mut anchors := []EditAnchor{}
	for item in reply.changes { anchors << catalog.anchor(item.id)! }
	return AgentTurn{ anchors:anchors, proof_digest:catalog.proof_digest(reply.citations), proposal_rows:preview.diff, tool: req.tool, question: req.prompt, answer: answer, model: true, model_name: req.model, version: version, changes: reply.changes, citations: reply.citations, refs: preview.lines, line: preview.lines[0] }
}

// Direct edits precede derived formula changes. Only direct edits have a mask bit.
struct ProposalSelection {
	source string
	items []ProposalItem
	citations []string
}

fn (selection &ProposalSelection) chosen(mask int) []ProposalItem {
	mut items := []ProposalItem{}
	for i, item in selection.items {
		if mask & (1 << i) != 0 { items << item }
	}
	return items
}

// The native picker borrows the immutable snapshot only during runModal.
fn proposal_recalculated(context voidptr, mask int) &char {
	selection := unsafe { &ProposalSelection(context) }
	items := selection.chosen(mask)
	if !items.any(it.id.starts_with('T')) { return c'' }
	preview := preview_changes(selection.source, items, selection.citations) or { return unsafe { nil } }
	return preview.diff[items.len..].join('\n\n').str
}

fn C.mdx_choose_proposal(&char, int, int, int, int, bool, bool, bool, voidptr, fn (voidptr, int) &char) int

fn (app &Desktop) check_proposal(turn AgentTurn) ! {
	turn.pending_selection(app.source)!
	app.guard_proposal(turn)!
}

fn (app &Desktop) guard_proposal(turn AgentTurn) ! {
 if app.transferred(turn) {return error(agent_text('已转入文稿，请在修订中处理。','Already in document revisions.'))}
	if (turn.tool != 'propose_changes' && !(turn.tool == 'task:end' && turn.flow != '' && turn.changes.len > 0)) || app.read_only || app.review.tracking || app.review.draft != none || app.visual.pending_lines > 0 || app.active_table_axis_selection() != none {
		return error('请检查只读、修订、选区或文稿版本 / Check document version and editing state')
	}
}

// Match the document itself, including after native undo/redo. Keep the
// original proposal order even though the picker now has a smaller mask.
fn (turn AgentTurn) at_version(version string) AgentTurn {
	for point in turn.checkpoints {
		if point.version == version {
			return AgentTurn{ ...turn, applied_version: version, applied_mask: point.mask, blocked_mask: point.blocked, actual_formulas: point.formulas, proposal_rows: if point.rows.len > 0 { point.rows } else { turn.proposal_rows } }
		}
	}
	return turn
}

fn (turn AgentTurn) pending_selection(source string) !(ProposalSelection, int) {
	version := review_digest(source)
	active := turn.at_version(version)
	if active.version != version && active.applied_version != version {
		return error('文稿已变化，旧提案已暂停。请重新核对后生成提案。 / Document changed. Recheck before applying.')
	}
	mask := if active.version == version { 0 } else { active.applied_mask }
	mut items := []ProposalItem{}
	for i,item in turn.changes {
		if (mask | turn.rejected_mask) & (1 << i) == 0 { items << item }
	}
	if items.len == 0 { return error('全部修改均已应用 / Already applied') }
	return ProposalSelection{source,items,turn.citations}, mask
}

// Aggregate dependent cells from their original values to the latest result.
fn proposal_formula_totals(previous []string, changes []string) []string {
	mut rows := previous.clone()
	for entry in changes {
		mut found := false
		for i,row in rows {
			if row.all_before(' ') != entry.all_before(' ') { continue }
			found = true
			next := entry.all_after_last('
+ ')
			if row.all_before('
+ ').all_after('
− ') == next {
				rows.delete(i)
			} else {
				rows[i] = row.all_before('
+ ') + '
+ ' + next
			}
			break
		}
		if !found { rows << entry }
	}
	return rows
}

fn (mut app Desktop) commit_proposal(index int, turn AgentTurn, mask int, full ChangePreview, preview ChangePreview) ! {
	app.guard_proposal(turn)!
	if index < 0 || index >= app.agent.turns.len || app.agent.turns[index] != turn {
		return error('会话已变化 / Conversation changed')
	}
	review := turn.review_objects(app.source, true)!
	selection, applied := review.selection, review.applied
	if mask & review.blocked != 0 { return error('不可覆盖受保护对象 / Protected target') }
	if mask <= 0 || mask >= (1 << selection.items.len) { return error('Invalid selection') }
	mut combined := applied
	mut j := 0
	for i in 0 .. turn.changes.len {
		if (applied | turn.rejected_mask) & (1 << i) != 0 { continue }
		if mask & (1 << j) != 0 { combined |= 1 << i }
		j++
	}
	mut points := []ProposalCheckpoint{}
	mut formulas := []string{}
	before := review_digest(app.source)
	active := turn.at_version(before)
	mut rows := if applied == 0 && turn.rejected_mask == 0 && !review.relocated { full.diff.clone() } else { active.proposal_rows.clone() }
	mut blocked := 0
	if review.relocated {
		if rows.len < turn.changes.len { return error('Missing proposal rows') }
		rows = rows[..turn.changes.len].clone()
		mut pending := 0
		for i in 0 .. turn.changes.len {
			if (applied | turn.rejected_mask) & (1 << i) != 0 { continue }
			rows[i] = review.rows[pending]
			if review.blocked & (1 << pending) != 0 { blocked |= 1 << i }
			pending++
		}
	}
	// Undo restores the actual pre-commit content, which can include local
	// edits made between two batches. Keep both sides of each such boundary.
	if before != turn.version {
		for point in turn.checkpoints {
			if point.version == before { break }
			if point.mask & applied == point.mask { points << point }
		}
		if active.applied_version != '' && active.applied_version != before {
			points << ProposalCheckpoint{active.blocked_mask,active.proposal_rows,active.applied_version,applied,active.actual_formulas}
		}
		if active.applied_version == before { formulas = active.actual_formulas.clone() }
		points << ProposalCheckpoint{blocked,rows.clone(),before,applied,formulas.clone()}
	}
	if review.relocated {
		mut pos := 0
		for i in 0 .. turn.changes.len {
			if combined & (1 << i) != 0 && applied & (1 << i) == 0 {
				rows[i] = preview.diff[pos]
				pos++
			}
		}
	}
	totals := proposal_formula_totals(formulas, preview.diff[preview.lines.len..])
	app.apply_desktop_plugin_patches(preview.patches)!
	app.agent.turns[index] = AgentTurn{
		...turn
		applied_version: review_digest(app.source)
		applied_mask: combined
		blocked_mask: blocked
		checkpoints: points
		proposal_rows: rows
		relocated: review.relocated
		actual_formulas: totals
	}
	save_chats(app.agent.key, app.agent.turns, app.agent.archives) or {
		app.agent.notice = agent_text('修改已应用，但会话记录未能保存', 'Changes applied, but chat history could not be saved')
	}
}

fn (mut window DesktopWindow) preview_proposal(index int, turn AgentTurn) ! {
 window.decide_proposal(index,turn,-1,false)!
}

fn (mut window DesktopWindow) decide_proposal(index int, turn AgentTurn, only int, reject bool) ! {
	mut app := window.current()
	if visual_has_marked_text() { return }
	app.capture_view()
	app.guard_proposal(turn)!
	id, key := app.id, app.agent.key
	zh := window.preferences.chinese()
	review := turn.review_objects(app.source,zh)!
	selection := review.selection
	mut initial := if reject { (1 << selection.items.len) - 1 } else { review.defaults() }
 if only >= 0 {
  pos := turn.pending_indices(review.applied).index(only)
  if pos < 0 {return error('建议状态已变化 / Decision changed')}
  initial &= 1 << pos
 }
 selected := selection.chosen(review.defaults())
	full := if selected.len > 0 { preview_changes(app.source, selected, turn.citations)! } else { ChangePreview{} }
	mut rows := if review.relocated { review.rows.clone() } else { full.diff[..selected.len].clone() }
	if !reject {
  chosen := selection.chosen(initial)
  if chosen.len > 0 {
   derived := if initial == review.defaults() {full} else {preview_changes(app.source,chosen,turn.citations)!}
   rows << derived.diff[chosen.len..]
  }
 }
	labels := json2.encode(rows)
	mask := C.mdx_choose_proposal(labels.str, selection.items.len, review.conflicts, review.blocked, initial, reject, zh, desktop_is_dark(), &selection, proposal_recalculated)
	if mask <= 0 { return }
	mut final_app := window.current()
	if final_app.id != id || final_app.agent.key != key || visual_has_marked_text() { return }
	final_app.capture_view()
	if final_app.source != selection.source {
		return error(agent_text('文稿已变化，请重新核对修改。', 'Document changed. Review changes again.'))
	}
	if reject {
  mut bits := 0
  for j,i in turn.pending_indices(review.applied) {
   if mask & (1 << j) != 0 {bits |= 1 << i}
  }
  final_app.record_rejection(index,turn,bits,true)!
  ui.refresh()
  return
 }
 preview := preview_changes(selection.source, selection.chosen(mask), turn.citations)!
	final_app.commit_proposal(index, turn, mask, full, preview)!
	final_app.sync_visual_editor_text()
	final_app.refresh_visual_at_scroll()
	ui.refresh()
}
