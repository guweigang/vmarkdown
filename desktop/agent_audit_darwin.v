module main

import ui

// Reject ambiguous or unsupported amounts instead of rounding or parsing a prefix.
fn audit_cents(input string) ?i64 {
	s := input.trim_space().trim_string_left('人民币').trim_string_left('￥').trim_string_left('¥').trim_string_right('元').trim_space()
	parts := s.split('.')
	if parts.len > 2 || parts[0] == '' { return none }
	groups := parts[0].split(',')
	for i, g in groups {
		if g == '' || !g.bytes().all(it.is_digit()) || (groups.len > 1 && ((i == 0 && g.len > 3) || (i > 0 && g.len != 3))) {
			return none
		}
	}
	whole := groups.join('')
	if whole.len > 10 { return none }
	fraction := if parts.len == 2 { parts[1] } else { '0' }
	if fraction.len !in [1, 2] || !fraction.bytes().all(it.is_digit()) { return none }
	return whole.i64() * 100 + (fraction + '0')[..2].i64()
}

fn audit_amount(n i64) string {
	return '${n / 100}.${n % 100:02} 元'
}

struct AuditReport {
mut:
	sum_cents i64 = -1
	prices    []AgentRow
	totals    []AgentRow
	terms     []AgentRow
	edits     []WorkEdit
}

fn audit_report(src string) !AuditReport {
	mut report := AuditReport{}
	mut sums := []i64{}
	mut tables := 0
	for grid in return_grids(src)! {
		head := grid.cells[0]
		col := head.index('金额')
		if col < 0 { continue }
		tables++
		qty := head.index('数量')
		unit := head.index('单价')
		at := src[grid.start..grid.end].index('|') or { continue }
		first := src[..grid.start + at].count('\n') + 1
		mut sum := i64(0)
		mut count := 0
		mut valid := true
		mut totals := []int{}
		for r, cells in grid.cells {
			if r == 0 { continue }
			line := first + r + 1
			if cells.any(it in ['合计', '总计']) {
				totals << r
				continue
			}
			value := audit_cents(cells[col]) or {
				valid = false
				report.prices << AgentRow{line, '金额无法识别，需人工核对', 0}
				continue
			}
			count++
			sum += value
			mut note := '缺少数量或单价，未验算'
			if qty >= 0 && unit >= 0 {
				n := cells[qty].trim_space()
				price := audit_cents(cells[unit]) or { i64(-1) }
				if price >= 0 && n.len > 0 && n.len <= 6 && n.bytes().all(it.is_digit()) {
					expected := n.i64() * price
					note = if expected == value {
						'数量 × 单价一致'
					} else {
						'报价不一致，应为 ' + audit_amount(expected)
					}
				} else {
					note = '数量或单价需人工核对'
				}
			}
			report.prices << AgentRow{line, cells[..col].join(' ') + ' · ' + audit_amount(value) + ' · ' + note, int(note.contains('不一致'))}
		}
		if valid && count > 0 { sums << sum }
		if totals.len != 1 || !valid || count == 0 {
			report.totals << AgentRow{first, '缺少唯一合计或明细不完整，需人工核对', 0}
			continue
		}
		r := totals[0]
		actual := audit_cents(grid.cells[r][col]) or { i64(-1) }
		mut msg := '明细 ' + audit_amount(sum)
		if actual < 0 {
			msg += '，合计无法识别'
		} else if actual == sum {
			msg += '，合计一致'
		} else {
			msg += '，合计不一致，表内 ' + audit_amount(actual) + '，相差 ' + audit_amount(if sum > actual {
				sum - actual
			} else {
				actual - sum
			})
		}
		report.totals << AgentRow{first + r + 1, msg, int(actual >= 0 && actual != sum)}
	}
	if tables == 1 && sums.len == 1 { report.sum_cents = sums[0] }
	mut found := false
	for row in work_lines(src, ui.TextViewRange{}) {
		if !row.editable { continue }
		for label in ['合同总金额', '合同总价', '合同金额', '合同总额', '合同价款'] {
			if !row.text.contains(label) { continue }
			found = true
			raw := row.text.all_after(label).trim_left(' ：:为是').all_before('。').all_before('，')
			amount := audit_cents(raw) or { i64(-1) }
			mut note := '金额或报价表不唯一，需人工核对'
			if amount >= 0 && tables == 1 && sums.len == 1 {
				note = if amount == sums[0] {
					'合同与明细一致'
				} else {
					'合同与明细不一致，明细 ' + audit_amount(sums[0])
				}
			}
			report.terms << AgentRow{row.line, label + raw + ' · ' + note, int(note.contains('不一致'))}
			break
		}
		if row.text.contains_any_substr(['付款', '支付', '预付', '尾款']) {
			report.terms << AgentRow{row.line, '付款条件需确认 · ' + row.text, 0}
		}
		fixed := row.text.replace('请请', '请').replace('采购购金额', '采购金额').replace('的的', '的')
		if fixed != row.text && report.edits.len < 8 {
			report.edits << WorkEdit{row.line, row.text, fixed, '重复用字，请确认'}
		}
	}
	if !found {
		report.terms << AgentRow{1, '未找到明确的合同总额，无法判定一致性', 0}
	}
	if report.prices.len == 0 { report.prices << AgentRow{1, '没有可核对的报价明细', 0} }
	if report.totals.len == 0 { report.totals << AgentRow{1, '没有带金额列的报价表', 0} }
	return report
}

fn audit_progress(turns []AgentTurn, version string) int {
	for i := turns.len - 1; i >= 0; i-- {
		t := turns[i]
		if t.tool.starts_with('audit:') {
			if t.version != version { return 0 }
			return match t.tool {
				'audit:1' { 1 }
				'audit:2' { 2 }
				else { 0 }
			}
		}
	}
	return 0
}

fn (mut app Desktop) run_audit() ! {
	version := review_digest(app.source)
	step := audit_progress(app.agent.turns, version) + 1
	report := audit_report(app.source)!
	mut rows := match step {
		1 { report.prices.clone() }
		2 { report.totals.clone() }
		else { report.terms.clone() }
	}
	if rows.len > 6 {
		// Prioritize discrepancies. Never imply unlisted rows have passed.
		rows.sort_with_compare(fn (a &AgentRow, b &AgentRow) int {
			return int(b.text.contains('不一致')) - int(a.text.contains('不一致'))
		})
		rows = rows[..5].clone()
		rows << AgentRow{1, '仅列前 5 项，其他项目请人工复核', 0}
	}
	for mut r in rows { r = AgentRow{r.line, agent_clip(r.text, 220), 0} }
	title := ['报价明细', '合计复算', '合同条款'][step - 1]
	req := AgentRequest{
		mode:    0
		prompt:  '采购核查 ${step}/3 · ' + title
		tool:    if step == 3 {
			'read_passages'
		} else {
			'read_table'
		}
		rows:    rows
		offline: true
		model:   'audit'
		port:    8080
	}
	app.start_agent(req, version, step, if step == 3 { report.edits } else { []WorkEdit{} })!
}
