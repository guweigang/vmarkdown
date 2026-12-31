module main

import ui

struct ReturnStructure {
	order     []string
	key       string
	level     int
	paragraph string
	design    ParagraphDesign
}

fn chapter_key(t DocTarget) string {
	return if t.id != '' { '@' + t.id } else { '#' + t.title }
}

fn return_chapters(text string) ![]DocTarget {
	return doc_index(text, doc_ast(text)!)!.targets.filter(it.level > 0)
}

// Only a complete sibling group can be reordered. The slices include
// descendants and the local page/section breaks attached to their headings.
fn chapter_start(text string, h DocTarget) int {
	mut start := h.start
	for start > 0 {
		prev := text[..start].trim_right(' \t\r\n')
		if prev == '' { break }
		line := markdown_line_start(prev, prev.len - 1)
		raw := prev[line..]
		if raw != page_break_marker && parse_section(raw) == none && parse_design(raw) == none {
			break
		}
		start = line
	}
	return start
}

fn chapter_groups(heads []DocTarget) map[string][]string {
	mut groups := map[string][]string{}
	mut stack := []DocTarget{}
	for h in heads {
		for stack.len > 0 && stack.last().level >= h.level { stack.pop() }
		parent := if stack.len == 0 { '' } else { chapter_key(stack.last()) }
		groups[parent] << chapter_key(h)
		stack << h
	}
	return groups
}

fn reorder_return_chapters(text string, order []string) !string {
	heads := return_chapters(text)!
	mut parts := map[string]string{}
	mut slots := []VisualChange{}
	mut at := 0
	for at < heads.len {
		h := heads[at]
		if chapter_key(h) !in order {
			at++
			continue
		}
		start := chapter_start(text, h)
		at++
		for at < heads.len && heads[at].level > h.level { at++ }
		end := if at < heads.len {
			chapter_start(text, heads[at])
		} else {
			doc_index(text, doc_ast(text)!)!.notes
		}
		if end <= start { return error(tr(.review_changed)) }
		body := text[start..end].trim_right('\r\n')
		parts[chapter_key(h)] = body
		slots << VisualChange{start, start + body.len, ''}
	}
	if parts.len != order.len || slots.len != order.len { return error(tr(.review_changed)) }
	mut edits := []VisualChange{}
	for i, key in order {
		body := parts[key] or { return error(tr(.review_changed)) }
		edits << VisualChange{ ...slots[i], text: body }
	}
	result, _ := structure_edits(text, 0, edits)!
	return result
}

fn (mut plan ReturnPlan) compare_chapters(base ReturnBase, point DecisionPoint, report WordImport, mut managed map[string]bool) ! {
	if !base.paragraphs.any(it.level > 0) { return }
	idx := doc_index(base.source, doc_ast(base.source)!)!
	heads := idx.targets.filter(it.level > 0)
	local := return_chapters(point.text)!
	was := base.paragraphs.filter(it.level > 0)
	now := report.paragraphs.filter(it.level > 0)
	if heads.len != was.len || now.len != was.len || local.len != was.len { return }
	mut marks := map[string]string{}
	mut labels := map[string]string{}
	mut by_name := map[string]string{}
	mut current := map[string]DocTarget{}
	for h in local { current[chapter_key(h)] = h }
	for i, h in heads {
		key := chapter_key(h)
		if key in labels || key !in current { return }
		labels[key] = h.title
		if was[i].bookmark != '' { marks[was[i].bookmark] = key }
		by_name[was[i].body] = if was[i].body in by_name { '' } else { key }
	}
	mut remote := []string{}
	mut remote_rows := map[string]WordParagraph{}
	for row in now {
		key := marks[row.bookmark] or { by_name[row.body] }
		if key == '' || key in remote_rows { return }
		remote << key
		remote_rows[key] = row
	}
	original := heads.map(chapter_key(it))
	actual := local.map(chapter_key(it))
	plan.reordered = original != remote || original != actual
	if plan.reordered {
		// Align returned paragraphs by chapter before the generic line diff.
		if original != remote { plan.heading_order = remote.map(original.index(it)) }
		if original != actual { plan.local_order = actual.map(original.index(it)) }
	}
	// Check that descendants travel with their parent. A move across
	// parents must not silently change which heading owns a local subtree.
	mut by_key := map[string]DocTarget{}
	for h in heads { by_key[chapter_key(h)] = h }
	remote_groups := chapter_groups(remote.map(by_key[it]))
	groups := chapter_groups(heads)
	local_groups := chapter_groups(local)
	for parent, group in groups {
		if group.len < 2 { continue }
		desired := remote.filter(it in group)
		if desired == group { continue }
		ours := actual.filter(it in group)
		if ours == desired { continue }
		if remote_groups[parent] != desired || local_groups[parent] != ours || ours.len != group.len {
			plan.skipped++
			continue
		}
		mut valid := true
		for k in group {
			if current[k].level != current[group[0]].level { valid = false }
		}
		if !valid {
			plan.skipped++
			continue
		}
		start := current[ours[0]].line
		plan.items << ReturnItem{
			line:      point.text[..start].count('\n') + 1
			label:     if plan.zh { '章节顺序' } else { 'Chapter order' }
			base:      group.map(labels[it]).join(' → ')
			local:     ours.map(labels[it]).join(' → ')
			remote:    desired.map(labels[it]).join(' → ')
			conflict:  ours != group
			structure: ReturnStructure{ order: desired }
		}
	}
	for i, h in heads {
		key := original[i]
		row := remote_rows[key]
		prev := was[i]
		l := current[key]
		if row.level == prev.level { continue }
		managed[row.line] = true
		managed[prev.line] = true
		if row.body != prev.body || !point.text[l.line..].starts_with('#'.repeat(l.level) + ' ') {
			plan.skipped++
			continue
		}
		if row.level == l.level { continue }
		plan.items << ReturnItem{
			line:      point.text[..l.line].count('\n') + 1
			label:     if plan.zh {
				'标题层级 · ' + l.title
			} else {
				'Heading level · ' + l.title
			}
			base:      'H' + prev.level.str()
			local:     'H' + l.level.str()
			remote:    'H' + row.level.str()
			conflict:  l.level != h.level
			structure: ReturnStructure{ key: key, level: row.level }
		}
	}
}

// Preserve the original byte offsets for incoming comments and revisions.
fn align_return_chapters(rows []ReturnLine, order []int) ![]ReturnLine {
	if order.len == 0 { return rows }
	mut starts := []int{}
	for i, row in rows {
		if row.text.starts_with('#') && row.text.trim_left('#').starts_with(' ') { starts << i }
	}
	if starts.len != order.len {
		return error('无法定位回传标题 / Cannot align returned headings')
	}
	mut aligned := rows[..starts[0]].clone()
	starts << rows.len
	for i in 0 .. order.len {
		j := order.index(i)
		aligned << rows[starts[j]..starts[j + 1]]
	}
	return aligned
}

fn (plan ReturnPlan) apply_structure(point DecisionPoint, edits []ReturnStructure) !DecisionPoint {
	if edits.len == 0 { return point }
	mut text := point.text
	for edit in edits {
		if edit.paragraph != '' { text = apply_return_design(text, edit)! }
	}
	for edit in edits {
		if edit.order.len > 0 { text = reorder_return_chapters(text, edit.order)! }
	}
	if edits.any(it.level > 0 || it.order.len > 0) {
		mut levels := []VisualChange{}
		for h in return_chapters(text)! {
			for edit in edits {
				if edit.level > 0 && chapter_key(h) == edit.key {
					levels << VisualChange{h.line, h.line + h.level, '#'.repeat(edit.level)}
				}
			}
		}
		if levels.len != edits.filter(it.level > 0).len { return error(tr(.review_changed)) }
		text, _ = structure_edits(text, 0, levels)!
		text, _ = refresh_fields(text, 0, '', plan.zh)!
	}
	mut entries := point.entries.clone()
	for mut e in entries {
		if e.state != .pending { continue }
		r := e.anchor.locate(text) or {
			// A move can change the context on both sides of a boundary.
			if e.anchor.exact == '' || point.text.count(e.anchor.exact) != 1 || text.count(e.anchor.exact) != 1 || e.anchor.locate(point.text) == none {
				return error(tr(.review_conflict))
			}
			at := text.index(e.anchor.exact) or { return error(tr(.review_conflict)) }
			ui.TextViewRange{ start: at, end: at + e.anchor.exact.len }
		}
		e = ReviewEntry{ ...e, anchor: make_review_anchor(text, r)! }
	}
	return DecisionPoint{ text: text, entries: entries }
}
