module main

import ui

struct AgentRow {
	line  int
	text  string
	score int
}

struct AgentRequest {
	prior_status string @[omitempty]
	remaining_ids []string @[omitempty]
	applied_ids []string @[omitempty]
	flow string @[omitempty]
	records []WorkflowReceipt @[omitempty]
	targets []ProposalItem @[omitempty]
	calculation string @[omitempty]
	cells []AnalysisCell @[omitempty]
	mode    int
	tool    string
	prompt  string
	rows    []AgentRow
	history []string
	model   string
	port    int
	kind string @[omitempty]
	select_tool bool @[omitempty]
	operation string @[omitempty]
	level int @[omitempty]
	keyword string @[omitempty]
	previous string @[omitempty]
	direct bool @[omitempty]
	stream  bool
	outline bool @[omitempty]
}

struct AgentReply {
	receipt WorkflowReceipt
	changes []ProposalItem @[omitempty]
	calculation string @[omitempty]
	citations []string @[omitempty]
	refs []int @[omitempty]
	steps   []string
	tool    string
	line    int
	answer  string
	edits   []WorkEdit
	excerpt bool
	outline_count int = -1
	last_line int
}

struct DocumentCall {
	scope string
	state string
	kind string
	section string
	compare string
	error string
	tool string
	operation string
	level int
	keyword string
	query string
}

fn (call DocumentCall) valid() bool {
	if call.error != '' || call.section.runes().len > 120 || call.compare.runes().len > 120
		|| call.keyword.runes().len > 120 || call.keyword.contains_any('\r\n') { return false }
	match call.tool {
        'document_data' { return call.operation in data_operations && call==DocumentCall{tool:'document_data',operation:call.operation} }
        'propose_changes', 'analyze_table' { return call.scope=='' && call.compare=='' && call.operation=='' && call.kind=='' && call.level==0 && call.state=='' && call.keyword=='' && call.query=='' }
		'calculate' { return (call.scope == 'question' && call.section == '' && call.compare == '')
			|| (call.scope == 'document' && (call.compare == '' || (call.section != '' && call.section != call.compare))) }
		'list_objects' { return call.kind in object_labels && call.kind !in ['heading','formula'] && (call.state in ['', 'all'] || (call.kind == 'task' && call.state in ['open', 'done'])) && call.operation in ['list', 'count'] }
		'find_text' { return call.keyword.trim_space() != '' && call.operation in ['list', 'count'] }
		'read_section' { return call.compare == '' || (call.section != '' && call.section != call.compare) }
		'check_consistency' { return true }
		'suggest_edits' { return call.operation in ['rewrite', 'proofread'] }
		else {}
	}
	if call.tool in ['list_formulas', 'read_reviews'] {
		return call.query.runes().len <= 120 && call.operation in ['', 'analyze', 'count', 'list']
			&& (if call.tool == 'read_reviews' { call.kind in ['', 'all', 'comment', 'replacement'] && call.state in ['', 'all', 'pending', 'accepted', 'rejected'] } else { call.kind == '' && call.state == '' })
	}
	if call.tool == 'list_headings' {
		return call.operation in ['list', 'count', 'analyze'] && call.level >= 0 && call.level <= 6
			&& call.keyword.runes().len <= 120 && !call.keyword.contains_any('\n\r')
	}
	return call.tool in ['read_passages', 'read_table']
		&& call.query.runes().len <= 120 && call.operation == '' && call.level == 0 && call.keyword == ''
}

fn (call DocumentCall) matches(row AgentRow) bool {
	if call.tool != 'list_headings' {
		return call.keyword == '' || row.text.to_lower().contains(call.keyword.to_lower())
	}
	return (call.level == 0 || row.text.all_before(' ').len == call.level)
		&& (call.keyword == '' || row.text.all_after(' ').to_lower().contains(call.keyword.to_lower()))
}

fn agent_score(text string, query string) int {
	s := text.to_lower()
	q := query.to_lower()
	if q == '' { return 0 }
	if s.contains(q) { return 1000 }
	mut n := 0
	for word in q.fields() {
		if word.len > 1 && s.contains(word) { n += 10 }
	}
	chars := q.runes()
	for i := 1; i < chars.len; i++ {
		if chars[i - 1] >= 0x4e00 && chars[i - 1] <= 0x9fff && s.contains(chars[i - 1..i + 1].string()) {
			n += 2
		}
	}
	return n
}

fn agent_rows(source string, entries []ReviewEntry, tool string, prompt string, mode int) ![]AgentRow {
	return collect_agent_rows(source, entries, tool, prompt, mode, false)!
}

fn collect_agent_rows(source string, entries []ReviewEntry, tool string, prompt string, mode int, exhaustive bool) ![]AgentRow {
	mut rows := []AgentRow{}
	match tool {
		'list_headings' {
			// Use the editor AST for both tool scopes. Only a complete outline
			// bypasses the relevance budget, and it stays in the local runtime.
			full := mode == 0 && prompt == ''
            inv:=MarkdownHost{}.inventory(source,['heading'])!
            for h in inv.items {
                text:='#'.repeat(h.level)+' '+h.label
                rows<<AgentRow{h.line,text,if full {0} else {agent_score(h.label,prompt)}}
            }
            if full {return rows}
        }
        'read_table','list_formulas' {
            kind:=if tool=='list_formulas' {'formula'} else {'cell'}
            inv:=MarkdownHost{}.inventory(source,[kind])!
            mut last:=-1
            upper:=prompt.to_upper()
            for item in inv.items {
                if exhaustive && kind=='formula' {
                    rows<<AgentRow{item.line,item.label,0}
                    continue
                }
                score:=agent_score(item.value,prompt)+if upper.contains(item.address) {100} else {0}
                if item.line==last {
                    prev:=rows.last()
                    rows[rows.len-1]=AgentRow{item.line,prev.text+' | '+item.label.all_after(' · '),prev.score+score}
                } else {
                    rows<<AgentRow{item.line,item.label,score}
                }
                last=item.line
            }
        }
		'read_reviews' {
			for e in entries {
				r := e.anchor.locate(source) or { continue }
				detail := if e.kind == .replacement {
					e.anchor.exact + ' → ' + e.replacement
				} else {
					e.message
				}
				s := '${e.author} · ${e.kind} · ${e.state} · ' + detail
				rows << AgentRow{1 + source[..r.start].count('\n'), s, agent_score(s, prompt)}
			}
		}
		else {
			for row in work_lines(source, ui.TextViewRange{}) {
				if mode != 0 && !row.editable { continue }
				score := if mode == 1 && prompt.contains('第${row.line}行') {
					1000
				} else if mode == 2 && row.text.contains_any_substr(['请请', '采购购', '的的',
					'。。', '，，']) {
					100
				} else {
					agent_score(row.text, prompt)
				}
				rows << AgentRow{row.line, row.text, score}
			}
		}
	}
	if exhaustive {
		rows.sort(a.line < b.line)
		return rows
	}
	return ranked_agent_rows(rows, mode, tool)
}

fn ranked_agent_rows(input []AgentRow, mode int, tool string) []AgentRow {
	mut rows := input.clone()
	rows.sort_with_compare(fn (a &AgentRow, b &AgentRow) int {
		if a.score != b.score { return b.score - a.score }
		return a.line - b.line
	})
	mut chosen := []AgentRow{}
	mut remaining := 1400
	for row in rows {
		if chosen.len >= if mode == 0 { 6 } else { 12 } || remaining <= 0 { break }
		if row.score == 0 && rows[0].score > 0 && (mode == 0 || (mode == 1 && rows[0].score == 1000)) {
			break
		}
		if row.score == 0 && mode == 0 && tool == 'read_passages' { continue }
		size := row.text.runes().len
		if size > remaining { continue }
		chosen << row
		remaining -= size + 15
	}
	return chosen
}

fn agent_reply(source string, request AgentRequest, reply AgentReply, version string) !AgentTurn {
	if reply.tool != request.tool || request.rows.len == 0 { return error('Invalid document tool') }
	if request.tool == 'propose_changes' { return proposal_turn(source,request,reply,version)! }
	if request.tool == 'analyze_table' {
		return analysis_turn(request, reply, version)!
	}
	mut line := reply.line
	mut answer := if request.tool == 'calculate' { reply.answer } else { agent_clip(reply.answer, 1800) }
	mut edits := []WorkEdit{}
	if request.mode == 0 {
		if answer == '' || (request.tool != 'calculate' && !request.rows.any(it.line == line)) || (request.tool == 'calculate' && line != 0 && !request.rows.any(it.line == line)) { return error('Invalid citation') }
		if reply.excerpt { answer = '原文 · ' + answer }
	} else {
		for edit in reply.edits {
			if edits.len >= 8 { break }
			if edit.before == '' || edit.before == edit.after || edit.after.len > 4096 || !request.rows.any(it.line == edit.line && it.text.contains(edit.before)) {
				continue
			}
			edits << edit
		}
		if edits.len > 0 {
			line = edits[0].line
			answer = edits.map('L${it.line}  ' + it.before + ' → ' + it.after).join('\n')
		} else {
			line = 0
			answer = '没有可定位的新建议 / No grounded edits'
		}
	}
	if reply.refs.len > 80 { return error('Invalid source references') }
	for ref in reply.refs {
		if ref < 1 || !request.rows.any(it.line == ref) { return error('Invalid source reference') }
	}
	return AgentTurn{ refs: reply.refs, model_name: if request.direct { '' } else { request.model }, question: request.prompt, answer: answer, tool: request.tool, version: version, line: line, edits: edits, model: !request.direct }
}

// Pi returns a receipt for the full result. Render the exact immutable rows
// supplied to the tool instead of echoing long documents over the reply pipe.
fn document_outline_turn(req AgentRequest, reply AgentReply, version string, zh bool) !AgentTurn {
	call := DocumentCall{ tool: req.tool, kind: req.kind, level: req.level, keyword: req.keyword, operation: req.operation }
	headings := req.rows.filter(call.matches(it))
	if !call.valid() || call.operation == 'analyze' || !req.outline || !req.direct || req.mode != 0 || req.tool !in ['list_headings', 'list_objects', 'find_text', 'check_consistency', 'read_reviews', 'list_formulas']
		|| reply.tool != req.tool || reply.outline_count != headings.len
		|| (headings.len > 0 && (reply.line != headings[0].line || reply.last_line != headings.last().line))
		|| (headings.len == 0 && (reply.line != 0 || reply.last_line != 0)) {
		return error('Incomplete heading tool result')
	}
	if req.tool != 'list_headings' {
		title := match req.tool {
			'read_reviews' { if zh { '可定位审阅记录' } else { 'Anchored reviews' } }
			'list_formulas' { if zh { '单元格公式' } else { 'Cell formulas' } }
			'find_text' { if zh { '匹配行' } else { 'Matching lines' } }
			'check_consistency' { if zh { '金额与条款核查' } else { 'Amount and contract checks' } }
			else { if zh { object_labels[req.kind] } else { req.kind.replace('_', ' ').capitalize() } }
		}
		mut items := ['### ${title} (${headings.len})']
		mut refs := []int{}
		for row in headings {
			if req.operation == 'count' { break }
			if refs.len < 10 && row.line !in refs { refs << row.line }
			label := row.text.replace('[', '\\[').replace(']', '\\]')
			items << '- L${row.line} · ' + label
		}
		if headings.len == 0 {
			items << if zh { '未找到匹配的文稿对象。' } else { 'No matching objects.' }
		}
		return AgentTurn{ question: req.prompt, tool: req.tool, outline: true, version: version,
			line: reply.line, refs: refs, answer: items.join('\n') }
	}
	title := if req.level > 0 {
		if zh { '${req.level} 级标题' } else { 'H${req.level} headings' }
	} else if zh { '章节大纲' } else { 'Outline' }
	mut lines := [if zh { '### ${title}（共 ${headings.len} 项）' } else { '### ${title} (${headings.len})' }]
	mut levels := []int{}
	for heading in headings {
		if req.operation == 'count' { break }
		level := heading.text.all_before(' ').len
		for levels.len > 0 && levels.last() >= level {
			levels.pop()
		}
		label := heading.text.all_after(' ').replace('[', '\\[').replace(']', '\\]')
		lines << '  '.repeat(levels.len) + '- ' + label
		levels << level
	}
	if headings.len == 0 {
		lines << if zh { '未找到符合条件的标题。' } else { 'No headings matched.' }
	}
	return AgentTurn{
		outline: true
		tool: 'list_headings'
		version: version
		question: req.prompt
		answer: lines.join('\n')
		line: reply.line
	}
}

// A plan is local to one in-flight job. Never serialize prior results into the
// next tool request, or commit a prefix of an interrupted inventory.
struct InventoryPlan {
	calls []DocumentCall
}

fn (p InventoryPlan) valid() bool {
	if p.calls.len < 2 || p.calls.len > 6 { return false }
	for i, c in p.calls {
		if !c.valid() || c.tool !in ['list_headings', 'list_objects', 'find_text', 'list_formulas']
			|| c.operation !in ['list', 'count'] || c in p.calls[..i] || c.scope != '' || c.compare != ''
			|| (c.tool != 'list_headings' && c.level != 0)
			|| (c.tool != 'list_objects' && (c.kind != '' || c.state != ''))
			|| c.query != '' { return false }
	}
	return true
}

fn (p InventoryPlan) combine(parts []AgentTurn, version string, zh bool) !AgentTurn {
	if !p.valid() || parts.len != p.calls.len { return error('Incomplete inventory') }
	mut answers := []string{}
	mut refs := []int{}
	for i, part in parts {
		c := p.calls[i]
		if !part.outline || part.version != version || part.tool != c.tool || part.edits.len != 0
			|| part.question != parts[0].question { return error('Inventory changed') }
		mut filters := []string{}
		if c.section != '' { filters << c.section }
		if c.keyword != '' { filters << c.keyword }
		if c.state == 'open' { filters << if zh { '未完成' } else { 'Open' } }
		if c.state == 'done' { filters << if zh { '已完成' } else { 'Done' } }
		suffix := if filters.len == 0 { '' } else { ' · ' + filters.join(' · ') }
		answers << if part.answer.contains('\n') {
			part.answer.replace_once('\n', suffix + '\n')
		} else {
			part.answer + suffix
		}
		if part.line > 0 && part.line !in refs { refs << part.line }
	}
	for part in parts {
		for line in part.refs {
			if refs.len < 10 && line !in refs { refs << line }
		}
	}
	return AgentTurn{
		question: parts[0].question
		answer: answers.join('\n\n')
		version: version
		tool: 'inventory'
		plan: p.calls.map(it.tool)
		outline: true
		line: if refs.len > 0 { refs[0] } else { 0 }
		refs: refs
	}
}
