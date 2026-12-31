module main

import ui
import math
import vmarkdown

struct SmartCheck {
mut:
	parts   []InlinePart
	notes   []string
	tables  int
	total   i64 = -1
	basis   string
	checked int
}

fn check_number(raw string) string {
	return raw.trim_space().trim('* ').trim_string_left('人民币').trim_left('¥￥ ').trim_right('元 ').trim('* ')
}

fn check_format(raw string, cents i64) string {
	mut whole := (cents / 100).str()
	if raw.contains(',') {
		for i := whole.len - 3; i > 0; i -= 3 {
			whole = whole[..i] + ',' + whole[i..]
		}
	}
	if !raw.contains('.') && cents % 100 == 0 { return whole }
	if raw.contains('.') && raw.all_after('.').len == 1 && cents % 10 == 0 {
		return whole + '.' + (cents % 100 / 10).str()
	}
	return whole + '.' + '${cents % 100:02}'
}

fn (mut report SmartCheck) amount(raw string, offset int, expected i64, reason string) ? {
	num := check_number(raw)
	actual := audit_cents(num)?
	report.checked++
	if actual == expected { return }
	start := offset + raw.index(num)?
	report.parts << InlinePart{ start: start, before: num, after: check_format(num, expected), reason: reason }
}

fn (mut report SmartCheck) quote(lines []TableSourceLine, first int, head []string) ? {
	q := head.index('数量')
	u := head.index('单价')
	a := head.index('金额')
	if q < 0 || u < 0 || a < 0 || head.any(it !in ['数量', '单价', '金额', '序号', '商品',
		'名称', '项目', '品名', '单位', '规格', '产品', '物料', '商品名称',
		'产品名称', '采购项目']) {
		return none
	}
	for key in ['数量', '单价', '金额'] {
		if head.filter(it == key).len != 1 { return none }
	}
	mut sum := i64(0)
	mut count := 0
	mut basis := ''
	for i in 2 .. lines.len {
		line := lines[i]
		cells := line.cells()
		span := table_cell_spans(line.text)[a]
		raw := line.text[span.start..span.end]
		at := line.start + span.start
		label := '第 ${first + i} 行 · ' + grid_address(i - 1, a)
		if cells.any(it.trim('* ') in ['合计', '总计', '报价合计']) {
			for j, other in cells {
				if j != a && other.trim('* ') !in ['', '合计', '总计', '报价合计', '-',
					'—'] {
					return none
				}
			}
			if i != lines.len - 1 || count == 0 { return none }
			report.amount(raw, at, sum, label + ' · 按数量 × 单价，' + basis)?
			continue
		}
		if line.text.contains_any_substr(['折扣', '折让', '优惠', '税', '运费', '小计',
			'合计', '总计', '减免', '含费']) {
			return none
		}
		n := cells[q]
		if n.len == 0 || n.len > 6 || !n.bytes().all(it.is_digit()) { return none }
		price := audit_cents(check_number(cells[u]))?
		expected := price * n.i64()
		if expected > 999999999999 - sum { return none }
		report.amount(raw, at, expected, label + ' · ' + n + ' × ' + check_format('0', price) + ' = ' + audit_amount(expected))?
		sum += expected
		count++
		basis = grid_address(1, a) + ' 至 ' + grid_address(i - 1, a) + ' 应合计 ' + audit_amount(sum)
	}
	if count == 0 { return none }
	report.total = sum
	report.basis = '报价表（第 ${first} 行）按数量 × 单价，' + basis
}

fn check_percent(text string) ?int {
	if !text.ends_with('%') { return none }
	s := text[..text.len - 1]
	if s.len < 1 || s.len > 2 || !s.bytes().all(it.is_digit()) || s.int() == 0 { return none }
	return s.int()
}

fn (mut report SmartCheck) terms(row WorkLine) {
	s := row.text.trim_space().trim_string_right('。')
	start := row.at + (row.text.index(s) or { return })
	line := '第 ${row.line} 行'
	for key in ['合同总金额', '合同总价', '合同金额', '合同总额', '合同价款'] {
		if !s.starts_with(key) { continue }
		raw := s[key.len..].trim_left(' ：:为是').all_before('。').all_before('，')
		if report.tables != 1 || report.total < 0 || s.contains_any_substr(['税', '含', '另计',
			'运费', '优惠', '折扣', '不含']) {
			report.notes << line + '合同金额缺少唯一可比报价，请核对。'
			return
		}
		report.amount(raw, start + key.len + (s[key.len..].index(raw) or { return }), report.total, line + '合同金额 · ' + report.basis) or {
			report.notes << line + '合同金额格式需核对。'
		}
		return
	}
	for prefix in ['预付', '预付款', '首付', '首付款', '合同签订后预付'] {
		if !s.starts_with(prefix) { continue }
		terms := s[prefix.len..].split('，')
		if terms.len != 2 { continue }
		first := check_percent(terms[0].trim_space()) or { continue }
		for second in ['尾款', '验收后支付', '验收后付', '余款'] {
			if !terms[1].starts_with(second) { continue }
			raw := terms[1][second.len..].trim_space()
			last := check_percent(raw) or { continue }
			report.checked++
			if first + last != 100 {
				report.parts << InlinePart{ start: start + (s.last_index(raw) or { return }), before: raw, after: '${100 - first}%', reason: line + ' · 两期 ${first}% + ${last}% = ${first + last}%。若首期不变，尾款应为 ${100 - first}%，请确认。' }
			}
			return
		}
	}
	if s.contains('%') && s.contains_any_substr(['付款', '支付', '预付', '尾款', '首付']) {
		report.notes << line + '付款比例需人工核对。'
	}
}

fn smart_check(src string) !SmartCheck {
	mut report := SmartCheck{}
	doc := doc_ast(src)!
	for node in doc.children {
		if node is vmarkdown.TableNode {
			if !node.span.is_valid() || node.head.len != 1 { continue }
			mut rows := node.head.clone()
			rows << node.body
			cell := VisualTableCell{ rows: rows, columns: node.columns }
			lines := table_source_lines(src, node.span.start, cell) or { continue }
			head := lines[0].cells().map(it.trim('* ').trim_string_right('（元）').trim_string_right('(元)'))
			if !head.any(it.contains('金额') || it.contains('单价')) { continue }
			report.tables++
			first := 1 + src[..lines[0].start].count('\n')
			skip := '第 ${first} 行报价表含特殊口径或结构，已跳过，请人工核对。'
			grid := read_grid(src, node.span.start, cell) or {
				report.notes << skip
				continue
			}
			if grid.spec.spans.len > 0 || grid.spec.formulas.len > 0 {
				report.notes << skip
				continue
			}
			mut table := SmartCheck{}
			table.quote(lines, first, head) or {
				report.notes << skip
				continue
			}
			report.checked += table.checked
			report.parts << table.parts
			report.total = table.total
			report.basis = table.basis
		}
	}
	mut days := map[string]string{}
	for row in work_lines(src, ui.TextViewRange{}) {
		if !row.editable && !(row.text.contains('**') && work_prose(row.text.replace('**', ''))) {
			continue
		}
		report.terms(row)
		s := row.text.trim_space().trim_string_right('。')
		if s.starts_with('验收后') && s.ends_with('日内付款') {
			n := s.trim_string_left('验收后').trim_string_right('日内付款').trim_space()
			if n.len in 1 .. 5 && n.bytes().all(it.is_digit()) {
				days[n] = '第 ${row.line} 行 ${n} 日'
			}
		}
	}
	if days.len > 1 {
		report.notes << '验收后付款期限存在不同表述，' + days.values().join('、') + '。请核对适用范围。'
	}
	report.parts.sort(a.start < b.start)
	return report
}

fn (r SmartCheck) summary() string {
	mut lines := [if r.checked == 0 {
		'未找到可自动核对的金额或付款比例。'
	} else if r.parts.len == 0 {
		'已核对 ${r.checked} 项金额与比例，未发现计算差异。'
	} else {
		'已核对 ${r.checked} 项金额与比例，发现 ${r.parts.len} 处差异。'
	}]
	lines << r.notes[..math.min(5, r.notes.len)]
	if r.notes.len > 5 { lines << '另有 ${r.notes.len - 5} 项需人工核对。' }
	return lines.join('\n')
}

fn (mut window DesktopWindow) start_smart_check() ! {
	mut app := window.current()
	if C.mdx_inline_open() || studio_is_key() || visual_has_marked_text() { return }
	app.capture_view()
	if !review_ready(app) { return error(tr(.review_save_first)) }
	if !app.review.loaded { window.load_review_entries(mut app)! }
	check := smart_check(app.source)!
	if check.parts.len > 200 {
		return error('差异超过 200 处，请按报价表拆分后再审校。')
	}
	if check.parts.len == 0 {
		ui.alert('智能审校', check.summary())
		return
	}
	edit := InlineEdit{ id: app.id, path: app.path, source: app.source, full: true, parts: check.parts, baseline: app.review.entries.clone(), check_summary: check.summary() }
	edit.show(mut app, '', true)
	ui.refresh()
	C.mdx_inline_focus()
	ui.after(0.09, fn [edit] () { poll_inline(edit) })
}

fn (e InlineEdit) check_rows() []AgentRow {
	mut rows := []AgentRow{}
	for i, p in e.parts {
		if i >= 12 { break }
		rows << AgentRow{1 + e.source[..p.start].count('\n'), p.reason + ' 原值 ' + p.before + '，建议 ' + p.after, 0}
	}
	return rows
}

fn validate_check(point DecisionPoint, ids []string) ! {
	terms := point.entries.filter(it.id.starts_with('ai-review-term-') && it.id in ids)
	if terms.len>0 {
		mut scan := ProofScan{src:point.text,lines:[0]}
		for i,c in point.text {if c==10 {scan.lines << i+1}}
		scan.prose()
		for term in terms {
			r := term.anchor.locate(point.text) or {return error(tr(.review_changed))}
			if !scan.rows.any(it.group=='术语' && it.start==r.start && it.before==term.anchor.exact && it.after==term.replacement){return error('术语约定已变化，请重新审校。')}
		}
	}
	selected := point.entries.filter(it.id.starts_with('ai-review-check-') && it.id in ids)
	if selected.len == 0 { return }
	check := smart_check(point.text)!
	for entry in selected {
		r := entry.anchor.locate(point.text) or { return error(tr(.review_changed)) }
		if !check.parts.any(it.start == r.start && it.before == entry.anchor.exact && it.after == entry.replacement && entry.message.ends_with(it.reason)) {
			return error('核查依据已变化，请拒绝旧建议并重新审校。')
		}
	}
}
