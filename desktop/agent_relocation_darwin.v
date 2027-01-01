module main

import json2

// Store fingerprints, not a copy of the document. An address alone cannot
// identify a cell after a sort or a paragraph after an insertion.
struct EditAnchor {
	key string
	value string
	context string
	formulas string
}

struct EditCatalog {
	sections map[string]string
	confirmed map[string]string
	targets []ProposalItem
	cells []AnalysisCell
	names []string
	lines []string
	charts []DocumentObject
}

fn edit_catalog(source string) !EditCatalog {
	grids := return_grids(source)!
	idx := binding_index(source, [], {})!
	mut names := []string{}
	for g in grids {
		mut name := ''
		for k,t in idx.tables {
			if t.anchor >= g.start && t.anchor < g.end { name = k }
		}
		names << if name != '' { name } else { '#' + review_digest(json2.encode(g.cells[0])) }
	}
	// Use the parsed heading path, never a line interval or a raw "#" scan.
	mut sections := map[string]string{}
	mut path := []string{len:6}
	mut section := review_digest(json2.encode(path))
	for obj in MarkdownHost{}.inventory(source,['heading','paragraph'])!.items {
		if obj.kind == 'heading' && obj.level >= 1 && obj.level <= 6 {
			path[obj.level-1] = obj.label
			for i in obj.level .. 6 { path[i] = '' }
			section = review_digest(json2.encode(path))
		} else if obj.kind == 'paragraph' {
			sections['L'+obj.line.str()] = section
		}
	}
	return EditCatalog{sections,map[string]string{},proposal_targets(source)!,analysis_cells(source,'')!,names,source.split_into_lines(),MarkdownHost{}.inventory(source,['chart'])!.items}
}

fn (c EditCatalog) neighbors(line int) string {
	mut before := ''
	mut after := ''
	for i := line-2; i >= 0; i-- {
		if c.lines[i].trim_space() != '' { before = c.lines[i]; break }
	}
	for i := line; i < c.lines.len; i++ {
		if c.lines[i].trim_space() != '' { after = c.lines[i]; break }
	}
	return review_digest(before + '\n' + after)
}

fn (c EditCatalog) label_header(cell AnalysisCell) string {
	for candidate in c.cells {
		if candidate.line == cell.line { return candidate.column }
	}
	return ''
}

fn (c EditCatalog) cell_key(cell AnalysisCell) string {
	t := cell.id.all_before('.')[1..].int()-1
	return review_digest(json2.encode([c.names[t],cell.label,cell.column]))
}

// Include every downstream expression and its input graph. A change in an
// unrelated row must not block a safe edit.
fn (c EditCatalog) graph(id string) string {
	// Compare formula tokens by row and column identity. Reordering a supplier
	// and updating its A1 references must not look like a new calculation.
	mut keys := map[string]string{}
	mut counts := map[string]int{}
	for cell in c.cells {
		key := c.cell_key(cell)
		keys[cell.id] = key
		counts[key]++
	}
	for cell in c.cells {
		if counts[keys[cell.id]] > 1 || cell.column == '' || cell.label == '' {
			keys[cell.id] += ':' + cell.id
		}
	}
	mut seen := [id]
	mut evidence := []string{}
	for i := 0; i < seen.len; i++ {
		current := seen[i]
		for cell in c.cells {
			if current in cell.deps && cell.id !in seen { seen << cell.id }
		}
	}
	for i := 0; i < seen.len; i++ {
		for cell in c.cells {
			if cell.id != seen[i] { continue }
			for dep in cell.deps {
				if dep !in seen { seen << dep }
			}
			if cell.id != id {
				mut value := c.confirmed[cell.id] or { cell.stored }
				if cell.formula != '' {
					prefix := cell.id.all_before('.') + '.'
					mut parser := GridParser{text:grid_formula_expression(cell.formula)}
					mut tokens := []string{}
					for parser.i < parser.text.len {
						word := parser.token()
						if word == '' {
							tokens << parser.text[parser.i..parser.i+1]
							parser.i++
						} else if prefix+word in keys && !(parser.i < parser.text.len && parser.text[parser.i] == `(`) {
							tokens << '@' + keys[prefix+word]
						} else {
							tokens << word
						}
					}
					// Include range interiors and ordering, not only endpoints.
					value = json2.encode(tokens) + json2.encode(cell.deps.map(keys[it]))
				}
				evidence << json2.encode([keys[cell.id],(cell.formula != '').str(),value])
			}
		}
	}
	evidence.sort()
	return review_digest(json2.encode(evidence))
}

fn (c EditCatalog) anchor(id string) !EditAnchor {
	if id.starts_with('T') {
		cell := c.cells.filter(it.id == id)[0]!
		key := c.cell_key(cell)
		unique := c.cells.filter(c.cell_key(it) == key).len == 1 && cell.label != '' && cell.column != ''
		return EditAnchor{if unique { key } else { '' },cell.stored,c.label_header(cell),c.graph(id)}
	}
	t := c.targets.filter(it.id == id)[0]!
	if id.starts_with('L') {
		section := c.sections[id] or { return error('Missing paragraph section') }
		unique := c.targets.filter(it.id.starts_with('L') && c.sections[it.id] == section && it.value == t.value).len == 1
		return EditAnchor{if unique { section } else { '' },t.value,c.neighbors(id[1..].int()),''}
	}
	chart := c.charts[id[1..].int()-1]!
	key := if c.charts.filter(it.table_name == chart.table_name).len == 1 { chart.table_name } else { '' }
	raw := c.lines[chart.line+1] or { return error('Invalid chart') }
	return EditAnchor{key,chart.label,review_digest(raw.trim_space()),''}
}

fn (c EditCatalog) locate(item ProposalItem, a EditAnchor) !(ProposalItem,string) {
	if a.key == '' { return error('missing') }
	mut id := ''
	mut reason := ''
	if item.id.starts_with('L') {
		texts := c.targets.filter(it.id.starts_with('L') && c.sections[it.id] == a.key)
		mut matches := texts.filter(it.value == a.value)
		if matches.len > 1 { return error('missing') }
		if matches.len == 1 && texts.any(it.id != matches[0].id && c.neighbors(it.id[1..].int()) == a.context) {
			return error('missing')
		}
		if matches.len == 0 {
			if texts.any(it.value == item.value) { return error('same') }
			matches = texts.filter(c.neighbors(it.id[1..].int()) == a.context)
			if matches.len != 1 { return error('missing') }
		}
		id = matches[0].id
		if matches[0].value == item.value { return error('same') }
		if matches[0].value != a.value { reason = 'local' }
	} else if item.id.starts_with('T') {
		matches := c.cells.filter(c.cell_key(it) == a.key)
		if matches.len != 1 { return error('missing') }
		cell := matches[0]
		if a.context != '' && c.label_header(cell) != a.context { return error('missing') }
		id = cell.id
		if cell.formula != '' { return error('protected') }
		if cell.stored == item.value { return error('same') }
		if cell.stored != a.value { reason = 'local' }
		if c.graph(id) != a.formulas { reason = if reason == 'local' { 'both' } else { 'formula' } }
	} else {
		charts := c.targets.filter(it.id.starts_with('C') && it.value == a.key)
		if charts.len != 1 { return error('missing') }
		id = charts[0].id
		if (c.anchor(id)!).context != a.context { reason = 'local' }
	}
	return ProposalItem{...item,id:id},reason
}

struct ObjectReview {
	selection ProposalSelection
	applied int
	conflicts int
	blocked int
	rows []string
	relocated bool
}

fn (r ObjectReview) defaults() int {
	return ((1 << r.selection.items.len)-1) & ~(r.conflicts | r.blocked)
}

fn edit_reason(code string, zh bool) string {
	return match code {
		'local' { if zh { '冲突 · 已手动修改' } else { 'Conflict · Locally edited' } }
		'both' { if zh { '冲突 · 本地值和公式输入均已变化' } else { 'Conflict · Value and dependencies changed' } }
		'formula' { if zh { '冲突 · 公式或输入已变化' } else { 'Conflict · Formula or inputs changed' } }
		'protected' { if zh { '已改为公式，禁止覆盖' } else { 'Protected formula' } }
		'same' { if zh { '已是建议值，无需应用' } else { 'Already up to date' } }
		'proof' { if zh { '计算依据已变化，请重新核算' } else { 'Evidence changed. Recalculate first.' } }
		'invalid' { if zh { '当前目标无法安全修改，请重新核查' } else { 'Recheck this target' } }
		else { if zh { '目标缺失或不唯一，请重新定位' } else { 'Missing or ambiguous target' } }
	}
}

fn (turn AgentTurn) review_objects(source string, zh bool) !ObjectReview {
	version := review_digest(source)
	active := turn.at_version(version)
	if turn.version == version || (active.applied_version == version && !turn.relocated) || turn.anchors.len != turn.changes.len {
		selection, mask := turn.pending_selection(source)!
		return ObjectReview{selection:selection,applied:mask}
	}
	catalog := edit_catalog(source)!
	// Compare against the original dependency graph, normalizing only inputs
	// that still match the exact value explicitly approved in an earlier round.
	mut confirmed := map[string]string{}
	for i,item in turn.changes {
		if active.applied_mask & (1 << i) == 0 || !item.id.starts_with('T') { continue }
		anchor := turn.anchors[i]
		matches := catalog.cells.filter(catalog.cell_key(it) == anchor.key)
		if matches.len == 1 && matches[0].formula == '' && matches[0].stored == item.value {
			confirmed[matches[0].id] = anchor.value
		}
	}
	c := EditCatalog{...catalog,confirmed:confirmed}
	mut items := []ProposalItem{}
	mut rows := []string{}
	mut blocked := 0
	mut conflicts := 0
	proof_changed := turn.citations.len > 0 && turn.proof_digest != c.proof_digest(turn.citations)
	for i,item in turn.changes {
		if (active.applied_mask | turn.rejected_mask) & (1 << i) != 0 { continue }
		bit := 1 << items.len
		resolved, reason := c.locate(item,turn.anchors[i]) or {
			blocked |= bit
			items << item
			rows << item.id + '\n' + edit_reason(err.msg(),zh)
			continue
		}
		items << resolved
		location := resolved.id + if resolved.id != item.id { '  ←  ' + item.id } else { '' }
		if proof_changed && item.id.starts_with('L') {
			blocked |= bit
			rows << location + '\n' + edit_reason('proof',zh)
			continue
		}
		single := preview_changes(source,[resolved],turn.citations) or {
			blocked |= bit
			rows << location + '\n' + edit_reason(if err.msg().contains('No change') { 'same' } else { 'invalid' },zh)
			continue
		}
		if reason != '' { conflicts |= bit }
		rows << location + if reason == '' { '' } else { '  ·  ' + edit_reason(reason,zh) } + '\n' + single.diff[0].all_after('\n')
	}
	if items.len == 0 { return error('全部修改均已应用 / Already applied') }
	return ObjectReview{ProposalSelection{source,items,turn.citations},active.applied_mask,conflicts,blocked,rows,true}
}

fn (c EditCatalog) proof_digest(ids []string) string {
	mut data := []string{}
	for cell in c.cells {
		if cell.id in ids {
			data << json2.encode([cell.id,c.cell_key(cell),cell.formula,cell.value,cell.stored,cell.issue])
		}
	}
	return review_digest(json2.encode(data))
}
