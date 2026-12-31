module main

import json2
import os
import time
import ui
import vmarkdown

#include "@VMODROOT/desktop/proof_center.h"

fn C.mdx_proof_center(&char) &char

struct ProofIssue {
	group   string
	title   string
	start   int
	line    int
	before  string
	after   string
	reason  string
	context string
mut:
	ignored bool
	pending bool
}

struct ProofScan {
	src string
mut:
	rows  []ProofIssue
	lines []int
}

fn (mut scan ProofScan) add(group string, title string, start int, before string, after string, reason string) {
	if start < 0 || start > scan.src.len || !scan.src[start..].starts_with(before) { return }
	mut low, mut high := 0, scan.lines.len
	for low < high {
		mid := (low + high) / 2
		if scan.lines[mid] <= start { low = mid + 1 } else { high = mid }
	}
	context := scan.src[scan.lines[low - 1]..visual_table_line_end(scan.src, start)].trim_space()
	scan.rows << ProofIssue{
		group:   group
		title:   title
		start:   start
		line:    low
		before:  before
		after:   after
		reason:  reason
		context: if context.starts_with('<!--') {
			title
		} else {
			agent_clip(context, 220)
		}
	}
}

struct ProofDate {
	at   int
	text string
	key  int
}

fn proof_date(s string, i int) ?ProofDate {
	if i + 8 > s.len || (i > 0 && s[i - 1].is_alnum()) || !s[i..i + 4].bytes().all(it.is_digit()) {
		return none
	}
	year := s[i..i + 4].int()
	if year < 1 { return none }
	zh := s[i + 4..].starts_with('年')
	if !zh && s[i + 4] !in [45, 47] { return none }
	mut pos := i + if zh { 7 } else { 5 }
	mut values := []int{}
	for k in 0 .. 2 {
		a := pos
		for pos < s.len && s[pos].is_digit() { pos++ }
		if pos == a || pos - a > 2 { return none }
		values << s[a..pos].int()
		if zh {
			if !s[pos..].starts_with(if k == 0 { '月' } else { '日' }) { return none }
			pos += 3
		} else if k == 0 {
			if pos >= s.len || s[pos] != s[i + 4] { return none }
			pos++
		} else if pos < s.len && s[pos].is_alnum() {
			return none
		}
	}
	limit := time.days_in_month(values[0], year) or { 0 }
	key := if values[1] > 0 && values[1] <= limit {
		year * 10000 + values[0] * 100 + values[1]
	} else {
		0
	}
	return ProofDate{i, s[i..pos], key}
}

fn (mut scan ProofScan) prose() {
	mut starts := []ProofDate{}
	mut ends := []ProofDate{}
	mut content := []WorkLine{}
	mut rules := map[string]string{}
	mut mixed := map[string]bool{}
	for row in work_lines(scan.src, ui.TextViewRange{}) {
		if !row.editable { continue }
		s := row.text
		if s.starts_with('统一用语：') {
			pair := s.trim_string_left('统一用语：').trim_string_right('。').split('，不用')
			if pair.len == 2 && pair.all(it.len_utf8() >= 2 && it.len_utf8() <= 20 && !it.contains_any_substr([
				' ',
				'，',
				'。',
				'；',
				'：',
			])) && !pair[0].contains(pair[1]) && !pair[1].contains(pair[0]) {
				rules[pair[1]] = if pair[1] in rules && rules[pair[1]] != pair[0] {
					''
				} else {
					pair[0]
				}
			}
			continue
		}
		content << row
		for word in ['供应商', '供货商', '采购方', '买方'] {
			if s.contains(word) { mixed[word] = true }
		}
		mut prev := ProofDate{}
		for i, c in s {
			if !c.is_digit() { continue }
			date := proof_date(s, i) or { continue }
			at := row.at + i
			if date.key == 0 {
				scan.add('日期', '日期不存在', at, date.text, '', '该日期不符合公历，请对照原始合同确认年月日。')
			} else {
				prefix := s[..i].trim_space().trim_right('：:为 ')
				if prefix in ['合同生效日', '合同开始日期', '合同起始日'] {
					starts << ProofDate{ ...date, at: at }
				}
				if prefix in ['合同到期日', '合同结束日期', '合同截止日'] {
					ends << ProofDate{ ...date, at: at }
				}
				if prev.key > date.key && s[prev.at + prev.text.len..i].trim_space() in [
					'至',
					'到',
					'—',
					'~',
					'～',
					'–',
					'-',
				] {
					scan.add('日期', '起止日期倒置', at, date.text, '', '结束日早于起始日 ' + prev.text + '，请核实区间。')
				}
			}
			prev = date
		}
	}
	if starts.len == 1 && ends.len == 1 && starts[0].key > ends[0].key {
		scan.add('日期', '合同到期早于生效', ends[0].at, ends[0].text, '', '生效日为 ' + starts[0].text + '，请核对合同期限。')
	}
	for pair in [['供应商', '供货商'], ['采购方', '买方']] {
		if pair[0] in mixed && pair[1] in mixed && pair[0] !in rules && pair[1] !in rules {
			rules[pair[1]] = ''
		}
	}
	for row in content {
		for word, preferred in rules {
			mut offset := 0
			for offset < row.text.len {
				i := row.text.index_after(word, offset) or { break }
				offset = i + word.len
				if preferred == '' {
					base := if word == '供货商' {
						'供应商'
					} else if word == '买方' {
						'采购方'
					} else {
						''
					}
					note := if base != '' && base in mixed {
						'与「' + base + '」同时出现，请确认是否指同一主体。'
					} else {
						'统一用语声明不一致，请先确认适用规则。'
					}
					scan.add('术语', '称谓待核实', row.at + i, word, '', note)
				} else {
					scan.add('术语', '未使用约定术语', row.at + i, word, preferred, '文档约定使用「' + preferred + '」，不用「' + word + '」。')
				}
			}
		}
	}
}

fn proof_scan(src string, width f64, anchors map[string]ui.TextViewRange) ![]ProofIssue {
	mut scan := ProofScan{ src: src, lines: [0] }
	for i, c in src { if c == 10 { scan.lines << i + 1 } }
	check := smart_check(src)!
	for part in check.parts {
		title := if part.before.ends_with('%') {
			'付款比例合计异常'
		} else if part.reason.contains('合同金额') {
			'合同金额与复算值不符'
		} else if part.reason.contains('应合计') {
			'报价合计偏差'
		} else {
			'明细金额偏差'
		}
		scan.add(if title.starts_with('合同') || title.starts_with('付款') {
			'合同'
		} else {
			'金额'
		}, title, part.start, part.before, part.after, part.reason)
	}
	for note in check.notes {
		n := note.all_after('第 ').all_before(' 行').int()
		if n < 1 || n > scan.lines.len { continue }
		at := scan.lines[n - 1]
		is_table := note.contains('报价表含')
		scan.add(if is_table { '金额' } else { '合同' }, if is_table {
			'报价需人工复核'
		} else {
			'条款需人工复核'
		}, at, agent_clip(src[at..visual_table_line_end(src, at)], 60), '', note)
	}
	scan.prose()
	ast := doc_ast(src)!
	idx := doc_index(src, ast)!
	mut missing := map[int]bool{}
	for field in managed_fields(src, true)! {
		if field.id == '' || idx.targets.any(it.id == field.id) { continue }
		missing[field.start] = true
		scan.add('引用', '交叉引用目标缺失', field.start + 1, src[field.start + 1..field.end].all_before(']('), '', '目标 ' + field.id + ' 不存在，请重新选择引用对象。')
	}
	for visit in ast.find_all(.link) {
		link := visit.node as vmarkdown.LinkNode
		if !visit.span.is_valid() || !link.url.starts_with('#') || link.url.len < 2 || link.url in anchors || link.url.starts_with('#vmd-') || link.url.contains('%') || src.contains('id="') || src.contains("id='") {
			continue
		}
		if idx.targets.any('#' + it.title == link.url || '#' + it.title.to_lower().replace(' ', '-') == link.url.to_lower()) {
			continue
		}
		scan.add('引用', '未找到内部锚点', visit.span.start, src[visit.span.start..visit.span.end], '', '文档内未找到 ' + link.url + '，请检查目标标题或链接。')
	}
	for f in check_style_source(src, 0, width, true)!.issues {
		if f.at in missing { continue }
		scan.add('格式', f.message.all_before(' · '), f.at, '', '', f.message + '。请在样式或域管理中核对。')
	}
	scan.rows.sort(a.start < b.start)
	return scan.rows
}

struct ProofChoice {
	action  string
	index   int
	ignored []int
}

fn proof_report(name string, src string, rows []ProofIssue) string {
	mut out := ['# 专业审校报告', '', '文件　' + name.replace('\n', ' ').replace('<', '&lt;'),
		'', '版本　' + review_digest(src), '',
		'共 ${rows.len} 项 · 已忽略 ${rows.filter(it.ignored).len} 项', '']
	for i, r in rows {
		state := if r.ignored {
			'已忽略'
		} else if r.pending {
			'待审阅'
		} else if r.after == '' {
			'需人工核对'
		} else {
			'待确认'
		}
		out << '## ${i + 1}. ' + r.group + ' · ' + agent_clip(r.title, 80).replace('<', '&lt;')
		out << ''
		out << '第 ${r.line} 行 · ' + state
		out << ''
		out << '    原文　' + r.context
		out << '    依据　' + r.reason.replace('\n', ' ')
		out << '    建议　' + if r.after == '' {
			'定位原文并人工核实'
		} else {
			r.before + ' → ' + r.after
		}
		out << ''
	}
	return out.join('\n')
}

fn (mut window DesktopWindow) proof_center() ! {
	mut app := window.current()
	if C.mdx_inline_open() || studio_is_key() || visual_has_marked_text() { return }
	app.capture_view()
	if !review_ready(app) { return error(tr(.review_save_first)) }
	if !app.review.loaded { window.load_review_entries(mut app)! }
	src, path, id := app.source, app.path, app.id
	version := review_digest(src)
	if app.proof_version != version {
		app.proof_ignored.clear()
		app.proof_version = version
	}
	for {
		width := sheet_layout(app.paper_options, 0).print_width
		mut rows := proof_scan(src, width, app.preview.anchors)!
		for mut row in rows {
			row.ignored = app.proof_ignored[review_digest(json2.encode(row))]
			for rec in app.review.entries {
				if rec.state != .pending || rec.kind != .replacement || rec.anchor.exact != row.before || rec.replacement != row.after {
					continue
				}
				where := rec.anchor.locate(src) or { continue }
				if where.start == row.start {
					row.pending = true
					break
				}
			}
		}
		raw := C.mdx_proof_center(json2.encode(rows).str)
		if isnil(raw) { return }
		answer := json2.decode[ProofChoice](unsafe { cstring_to_vstring(raw) })!
		if window.current().id != id || app.path != path || app.source != src || !review_ready(app) || visual_has_marked_text() {
			return error(tr(.review_changed))
		}
		app.proof_ignored.clear()
		for i in answer.ignored {
			if i < 0 || i >= rows.len { continue }
			app.proof_ignored[review_digest(json2.encode(ProofIssue{ ...rows[i], ignored: false, pending: false }))] = true
		}
		if answer.action == 'close' { return }
		if read_desktop_document(path)!.text != src { return error(tr(.review_changed)) }
		if answer.action == 'refresh' { continue }
		if answer.action == 'export' {
			for i, mut row in rows { row.ignored = i in answer.ignored }
			paths := ui.save_file_dialog(
				title:    '导出审校报告'
				filename: os.file_name(path).all_before_last('.') + '-审校报告.md'
				filters:  [ui.FileDialogFilter{ name: 'Markdown', extensions: ['md'] }]
			)
			if paths.len > 0 {
				dest := os.real_path(paths[0])
				if os.exists(dest) || window.documents.any(it.path == dest) {
					return error('请使用新的报告文件名，避免覆盖现有文件。')
				}
				create_new_desktop_document(dest, proof_report(os.file_name(path), src, rows))!
			}
			continue
		}
		row := rows[answer.index] or { return }
		if answer.action == 'locate' {
			if row.before == '' {
				app.visual.selection = VisualSelection{}
				app.set_source_caret(row.start)
				app.prepare_visual_editor()
				app.refresh_visual_at_scroll()
				app.restore_visual_selection()
				app.reveal_visual_caret()
			} else {
				app.show_review_target(ui.TextViewRange{ start: row.start, end: row.start + row.before.len })
			}
			ui.refresh()
			return
		}
		if answer.action == 'review' && row.after != '' && !row.pending && answer.index !in answer.ignored {
			part := InlinePart{ start: row.start, before: row.before, after: row.after, reason: row.reason }
			window.submit_ai_review(mut app, InlineEdit{
				id:            id
				path:          path
				source:        src
				parts:         [part]
				full:          true
				baseline:      app.review.entries.clone()
				model:         '专业审校 · ' + row.group
				check_summary: if row.group == '术语' {
					''
				} else {
					'复算'
				}
			})!
		}
		return
	}
}
