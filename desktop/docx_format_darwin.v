module main

// Keep text identity separate from formatting. Never use this key as
// replacement text, or match inside a fence, table, generated TOC or link.
fn return_format_key(body string) string {
	if body.contains_any('[]|`\\') || body.contains('<!--') { return '' }
	value := body.replace_each(['<u>', '', '</u>', '', '<em>', '', '</em>', '', '<del>', '', '</del>',
		'', '<strong>', '', '</strong>', '', '~~', '', '*', ''])
	if value.contains_any('<>') { return '' }
	return value
}

fn return_paragraphs(text string) !map[string]ReturnLine {
	mut out := map[string]ReturnLine{}
	ast := doc_ast(text)!
	for visit in ast.find_all(.paragraph) {
		if visit.depth != 1 || !visit.span.is_valid() { continue }
		at := markdown_line_start(text, visit.span.start)
		end := visual_table_line_end(text, at)
		if text[visit.span.start..visit.span.end].trim_right('\r\n').contains('\n') { continue }
		body := text[at..end]
		key := return_format_key(body)
		if key == '' || body.starts_with(' ') { continue }
		out[key] = if key in out { ReturnLine{} } else { ReturnLine{body, at, 0} }
	}
	return out
}

fn apply_return_design(text string, edit ReturnStructure) !string {
	line := return_paragraphs(text)![edit.paragraph] or { return error(tr(.review_changed)) }
	if line.text == '' || !edit.design.valid() { return error(tr(.review_changed)) }
	nl := markdown_newline(text, line.at)
	if note := design_at(text, format_notes(text), line.at) {
		return text[..note.start] + edit.design.comment() + text[note.end..]
	}
	return text[..line.at] + edit.design.comment() + nl + nl + text[line.at..]
}

fn design_summary(d ParagraphDesign, zh bool) string {
	if d == ParagraphDesign{} { return if zh { '默认' } else { 'Default' } }
	size := if d.size == 0 { '–' } else { d.size.str() + ' pt' }
	return if zh {
		'${d.name}  字号 ${size}  行距 ${d.leading}  段前后 ${d.before}/${d.after} pt\n左、首行、右缩进 ${d.left} / ${d.first} / ${d.right} pt'
	} else {
		'${d.name}  Size ${size}  Line ${d.leading}  Spacing ${d.before}/${d.after} pt\nLeft, first, right ${d.left} / ${d.first} / ${d.right} pt'
	}
}

fn design_values(d ParagraphDesign) []f64 {
	return [d.left, d.first, d.right, d.before, d.after, d.leading, d.size]
}

fn merge_return_design(old ParagraphDesign, remote ParagraphDesign, source ParagraphDesign, local ParagraphDesign) (ParagraphDesign, bool) {
	original := design_values(source)
	prev := design_values(old)
	mut values := design_values(local)
	mut conflict := false
	for i, value in design_values(remote) {
		if prev[i] == value || value == values[i] { continue }
		if original[i] != values[i] { conflict = true }
		values[i] = value
	}
	mut name := local.name
	if old.name != remote.name && remote.name != name {
		conflict = conflict || name != source.name
		name = remote.name
	}
	return ParagraphDesign{ ...local, name: name, left: values[0], first: values[1], right: values[2], before: values[3], after: values[4], leading: values[5], size: values[6] }, conflict
}

fn (mut plan ReturnPlan) compare_formats(base ReturnBase, point DecisionPoint, report WordImport, mut managed map[string]bool) ! {
	if base.paragraphs.len == 0 || base.word == report.source && base.paragraphs == report.paragraphs {
		return
	}
	plan.compare_numbering(base, point, report, mut managed)!
	mut previous := map[string]WordParagraph{}
	mut incoming := map[string]WordParagraph{}
	for p in base.paragraphs {
		if p.level != 0 || p.list { continue }
		key := return_format_key(p.body)
		if key != '' { previous[key] = if key in previous { WordParagraph{} } else { p } }
	}
	for p in report.paragraphs {
		if p.level != 0 || p.list { continue }
		key := return_format_key(p.body)
		if key != '' { incoming[key] = if key in incoming { WordParagraph{} } else { p } }
	}
	source := return_paragraphs(base.source)!
	current := return_paragraphs(point.text)!
	for key, old in previous {
		p := incoming[key] or { continue }
		if old.body == '' || p.body == '' || (old.body == p.body && old.design == p.design) {
			continue
		}
		if old.body != p.body {
			managed[old.line] = true
			managed[p.line] = true
		}
		a, b := source[key], current[key]
		if a.text == '' || b.text == '' {
			plan.skipped++
			continue
		}
		if old.body != p.body && b.text != p.body {
			plan.object_edit(point, b.at, b.at + b.text.len, p.body, ReturnItem{
				label:    if plan.zh { '字体格式' } else { 'Text formatting' }
				base:     a.text
				local:    b.text
				remote:   p.body
				conflict: a.text != b.text
			})!
		}
		if old.design == p.design { continue }
		src := preceding_design(base.source, a.at) or { ParagraphDesign{} }
		local := preceding_design(point.text, b.at) or { ParagraphDesign{} }
		next, conflict := merge_return_design(old.design, p.design, src, local)
		if next == local { continue }
		if !next.valid() || !fits_style(next, 504) {
			plan.skipped++
			continue
		}
		plan.items << ReturnItem{
			label:     if plan.zh {
				'段落样式 · ' + key.limit(48)
			} else {
				'Paragraph · ' + key.limit(48)
			}
			line:      point.text[..b.at].count('\n') + 1
			base:      design_summary(src, plan.zh)
			local:     design_summary(local, plan.zh)
			remote:    design_summary(next, plan.zh)
			conflict:  conflict
			structure: ReturnStructure{ paragraph: key, design: next }
		}
	}
}

struct ReturnList {
	start int
	end   int
	text  string
}

fn return_lists(text string) !map[string]ReturnList {
	mut out := map[string]ReturnList{}
	for visit in doc_ast(text)!.find_all(.list) {
		if visit.depth != 1 || !visit.span.is_valid() { continue }
		start := markdown_line_start(text, visit.span.start)
		raw := text[start..visit.span.end].trim_right('\r\n')
		mut items := []string{}
		for line in raw.split_into_lines() {
			p := markdown_line_prefix(line)
			if p.marker == '' || p.indent != '' || p.task != '' || p.quote != '' || p.body >= line.len {
				break
			}
			items << line[p.body..]
		}
		if items.len == 0 || items.len != raw.count('\n') + 1 { continue }
		key := items.join('\n')
		out[key] = if key in out {
			ReturnList{}
		} else {
			ReturnList{start, start + raw.len, raw}
		}
	}
	return out
}

fn (mut plan ReturnPlan) compare_numbering(base ReturnBase, point DecisionPoint, report WordImport, mut managed map[string]bool) ! {
	if !base.paragraphs.any(it.list) { return }
	source := return_lists(base.source)!
	old := return_lists(base.word)!
	local := return_lists(point.text)!
	incoming := return_lists(report.source)!
	for key, prev in old {
		next := incoming[key] or { continue }
		if prev.text == '' || next.text == '' || prev.text == next.text { continue }
		for line in prev.text.split_into_lines() { managed[line] = true }
		for line in next.text.split_into_lines() { managed[line] = true }
		a, b := source[key], local[key]
		if a.text == '' || b.text == '' {
			plan.skipped++
			continue
		}
		value := next.text.split_into_lines().join(markdown_newline(point.text, b.start))
		if value == b.text { continue }
		plan.object_edit(point, b.start, b.end, value, ReturnItem{
			label:    if plan.zh { '列表编号' } else { 'List numbering' }
			base:     a.text
			local:    b.text
			remote:   value
			conflict: a.text != b.text
		})!
	}
}
