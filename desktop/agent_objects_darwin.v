module main

import ui

fn document_objects(source string, kind string) ![]AgentRow {
    inv:=MarkdownHost{}.inventory(source,if kind=='all' {object_labels.keys().filter(it !in ['all','cell','formula'])} else {[kind]})!
    mut rows:=[]AgentRow{}
    for item in inv.items {
        prefix:=if kind=='all' || item.label=='' {object_labels[item.kind]+' '} else {''}
        rows<<AgentRow{item.line,prefix+item.label,0}
    }
    return rows
}

// Match a unique section and stop at the next peer or ancestor.
fn section_lines(source string, title string) !(int, int) {
	if title == '' { return 1, source.count('\n') + 1 }
	headings := MarkdownHost{}.inventory(source,['heading'])!.items
	targets := headings.filter(it.label.to_lower() == title.to_lower())
	if targets.len != 1 { return error('请指定唯一的章节标题 / Specify a unique section title') }
	t := targets[0]
	start := t.line
	for h in headings {
		if h.start > t.start && h.level <= t.level {
			return start, h.line-1
		}
	}
	return start, source.count('\n') + 1
}

fn section_evidence(source string, call DocumentCall) ![]AgentRow {
	lines := work_lines(source, ui.TextViewRange{})
	mut result := []AgentRow{}
	names := if call.compare == '' { [call.section] } else { [call.section, call.compare] }
	for title in names {
		first, last := section_lines(source, title)!
		entries := lines.filter(it.line >= first && it.line <= last && it.text.trim_space() != '')
		if entries.len == 0 { return error('章节无可读内容 / Empty section') }
		limit := if names.len > 1 { 4 } else { 8 }
		n := if entries.len < limit { entries.len } else { limit }
		for i in 0 .. n {
			idx := if n == 1 { 0 } else { i * (entries.len - 1) / (n - 1) }
			entry := entries[idx]
			result << AgentRow{entry.line, agent_clip(entry.text, 180), 0}
		}
	}
	return result
}

// Never compute a total from the ranked or sampled question-answer context.
fn calculation_rows(source string, prompt string, call DocumentCall) ![]AgentRow {
	mut out := [AgentRow{0, prompt, 0}]
	if call.scope == 'question' { return out }
	names := if call.compare == '' { [call.section] } else { [call.section, call.compare] }
	lines := work_lines(source, ui.TextViewRange{})
	mut size := 0
	mut count := work_numbers(prompt).len
	for title in names {
		first, last := section_lines(source, title)!
		for raw in source.split('\n')[first - 1..last] {
			if raw.len > 4096 && !raw.trim_space().starts_with('<!--') {
				return error('计算范围内存在超长行，请缩小范围 / Calculation scope includes oversized lines')
			}
		}
		mut found := false
		for row in lines {
			if row.line < first || row.line > last { continue }
			n := work_numbers(row.text).len
			if n == 0 && !row.text.trim_space().starts_with('#') && !row.text.contains('|') { continue }
			if n > 0 { found = true }
			if out.any(it.line == row.line) { return error('章节范围重叠 / Overlapping sections') }
			size += row.text.len
			count += n
			if size > 5500 || count > 80 || out.len > 80 {
				return error('请指定更小的计算范围 / Specify a smaller calculation scope')
			}
			out << AgentRow{row.line, row.text, 0}
		}
		if !found { return error('该范围没有可计算的数值 / No numeric evidence') }
	}
	return out
}
