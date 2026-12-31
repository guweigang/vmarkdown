module main

import ui

struct AgentRow {
	line  int
	text  string
	score int
}

struct AgentRequest {
	mode    int
	tool    string
	prompt  string
	rows    []AgentRow
	history []string
	model   string
	port    int
	offline bool
	stream  bool
	outline bool @[omitempty]
}

struct AgentReply {
	steps   []string
	tool    string
	line    int
	answer  string
	edits   []WorkEdit
	excerpt bool
	outline_count int = -1
	last_line int
}

fn agent_route(prompt string, mode int) string {
	if mode != 0 { return 'read_passages' }
	if wants_document_outline(prompt) { return 'list_headings' }
	q := prompt.to_lower()
	if q.contains_any_substr(['公式', 'formula']) { return 'list_formulas' }
	if q.contains_any_substr(['审阅', '修订', '批注', 'review', 'comment']) {
		return 'read_reviews'
	}
	// A formatting request such as “用三级小标题” does not request the outline.
	subject := q.replace('小标题', '').replace('级标题', '').replace('markdown heading', '')
	if subject.contains_any_substr(['章节', '大纲', '目录', '标题', 'heading', 'outline']) {
		return 'list_headings'
	}
	if q.contains_any_substr(['表格', '金额', '单价', '合计', '数量', '报价', '多少钱',
		'table', 'price', 'total', 'amount']) {
		return 'read_table'
	}
	if q.contains_any_substr(['小标题', '级标题', 'heading']) { return 'list_headings' }
	return 'read_passages'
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
	mut rows := []AgentRow{}
	match tool {
		'list_headings' {
			// Use the editor AST for both tool scopes. Only a complete outline
			// bypasses the relevance budget, and it stays in the local runtime.
			full := mode == 0 && wants_document_outline(prompt)
			mut offset := 0
			mut line := 1
			for h in source_headings(source)! {
				if h.source_offset < offset || h.source_offset > source.len { continue }
				line += source[offset..h.source_offset].count('\n')
				offset = h.source_offset
				text := '#'.repeat(h.level) + ' ' + h.label
				rows << AgentRow{line, text, if full { 0 } else { agent_score(h.label, prompt) }}
			}
			if full { return rows }
		}
		'read_table', 'list_formulas' {
			for i, grid in return_grids(source)! {
				// Grid.start may point to its metadata. Resolve the actual header.
				region := source[grid.start..grid.end]
				at := region.index('|') or { continue }
				first := source[..grid.start + at].count('\n') + 1
				for r, cells in grid.cells {
					if r == 0 && tool == 'read_table' { continue }
					line := first + r + if r == 0 { 0 } else { 1 }
					mut values := []string{}
					mut score := agent_score(cells.join(' '), prompt)
					for c, value in cells {
						address := grid_address(r, c)
						formula := grid.spec.formulas[address]
						if tool == 'list_formulas' && formula == '' { continue }
						if prompt.to_upper().contains(address) { score += 100 }
						caption := grid.cells[0][c]
						values << '${address} ${caption} ${value}' + if formula != '' {
							' (' + formula + ')'
						} else {
							''
						}
					}
					if values.len > 0 {
						rows << AgentRow{line, 'T${i + 1} · ' + values.join(' | '), score}
					}
				}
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
	mut line := reply.line
	mut answer := agent_clip(reply.answer, 1800)
	mut edits := []WorkEdit{}
	if request.mode == 0 {
		if answer == '' || !request.rows.any(it.line == line) { return error('Invalid citation') }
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
	return AgentTurn{ model_name: if request.offline { '' } else { request.model }, question: request.prompt, answer: answer, tool: request.tool, version: version, line: line, edits: edits, model: !request.offline }
}

fn wants_document_outline(prompt string) bool {
	q := prompt.to_lower().trim_space().trim_right('。？?!！.').replace(' ', '')
	if q in ['listheadings', 'listallheadings', 'showoutline', 'showdocumentoutline',
		'tableofcontents', 'listchapters', 'listallchapters', 'showtheoutline', 'showallheadings',
		'有哪些章节', '有哪些标题', '这篇文档有哪些章节', '文章有哪些章节', '全文有哪些章节',
		'本文有哪些章节', '这篇文章有哪些章节', '文档有哪些章节'] {
		return true
	}
	name := q.trim_string_left('请').trim_string_left('帮我').trim_string_left('查看')
		.trim_string_left('显示').trim_string_left('列出').trim_string_left('这篇文章')
		.trim_string_left('这份文档').trim_string_left('全文').trim_string_left('的')
		.trim_string_left('全部').trim_string_left('所有')
	return name in ['章节', '标题', '目录', '大纲', '章节目录', '章节大纲', '文档大纲', '文稿目录', '文档目录', '章节结构']
}

// Pi returns a receipt for the full result. Render the exact immutable rows
// supplied to the tool instead of echoing long documents over the reply pipe.
fn document_outline_turn(req AgentRequest, reply AgentReply, version string, zh bool) !AgentTurn {
	headings := req.rows
	if !req.outline || !req.offline || req.mode != 0 || req.tool != 'list_headings'
		|| reply.tool != req.tool || reply.outline_count != headings.len
		|| (headings.len > 0 && (reply.line != headings[0].line || reply.last_line != headings.last().line))
		|| (headings.len == 0 && (reply.line != 0 || reply.last_line != 0)) {
		return error('Incomplete heading tool result')
	}
	mut lines := [if zh { '### 章节大纲（共 ${headings.len} 项）' } else { '### Outline (${headings.len} headings)' }]
	mut levels := []int{}
	for heading in headings {
		level := heading.text.all_before(' ').len
		for levels.len > 0 && levels.last() >= level {
			levels.pop()
		}
		label := heading.text.all_after(' ').replace('[', '\\[').replace(']', '\\]')
		lines << '  '.repeat(levels.len) + '- ' + label
		levels << level
	}
	if headings.len == 0 {
		lines << if zh { '当前文稿没有标题。' } else { 'No headings in this document.' }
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
