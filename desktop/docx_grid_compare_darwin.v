module main

import vmarkdown

fn return_grids(text string) ![]Grid {
	mut grids := []Grid{}
	doc := doc_ast(text)!
	for node in doc.children {
		if node is vmarkdown.TableNode {
			if !node.span.is_valid() || node.head.len != 1 { return error('Invalid table') }
			mut rows := node.head.clone()
			rows << node.body
			grids << read_grid(text, node.span.start, VisualTableCell{ rows: rows, columns: node.columns })!
		}
	}
	return grids
}

fn grid_axis_values(g &Grid, row bool, index int) []string {
	if row { return g.cells[index].clone() }
	return g.cells.map(it[index])
}

fn return_axis_pairs(a []string, b []string) ![]ReturnPair {
	if a.len == b.len {
		for i, v in b {
			if a[i] != v && v in a { return error('Reordered or ambiguous columns') }
		}
		return []ReturnPair{len: a.len, init: ReturnPair{index, index}}
	}
	mut seen := map[string]int{}
	mut index_of := map[string]int{}
	for i, value in a {
		seen[value]++
		index_of[value] = i
	}
	mut prior := -1
	mut pairs := []ReturnPair{}
	for j, value in b {
		i := index_of[value] or { -1 }
		if i < 0 {
			pairs << ReturnPair{-1, j}
			continue
		}
		if seen[value] != 1 || i <= prior || value == '' { return error('Ambiguous table axis') }
		for k in prior + 1 .. i { pairs << ReturnPair{k, -1} }
		pairs << ReturnPair{i, j}
		prior = i
	}
	for k in prior + 1 .. a.len { pairs << ReturnPair{k, -1} }
	if pairs.any(it.a < 0) && pairs.any(it.b < 0) {
		return error('Ambiguous insertion and deletion')
	}
	return pairs
}

fn return_row_pairs(old &Grid, other &Grid, cols []ReturnPair) ![]ReturnPair {
	if old.spec.rows == other.spec.rows {
		return []ReturnPair{len: old.spec.rows, init: ReturnPair{index, index}}
	}
	mut matches := []ReturnPair{}
	for col in cols {
		if col.a < 0 || col.b < 0 { continue }
		left := grid_axis_values(old, false, col.a)
		right := grid_axis_values(other, false, col.b)
		pairs := return_axis_pairs(left, right) or { continue }
		if pairs.len == 0 || pairs[0] != ReturnPair{0, 0} { continue }
		if matches.len > 0 && matches != pairs { return error('Inconsistent row identifiers') }
		matches = pairs.clone()
	}
	if matches.len == 0 { return error('No unique row identifiers') }
	return matches
}

fn (a GridSpan) same_rectangle(b GridSpan) bool {
	return a.r == b.r && a.c == b.c && a.across == b.across && a.down == b.down
}

// Word styles header cells in bold even when the Markdown header is plain.
fn return_axis_key(value string) string {
	if value.len > 4 && value.starts_with('**') && value.ends_with('**') {
		return value[2..value.len - 2]
	}
	return value
}

// The current axis must be an ordered intermediate step, with no unrelated
// local insertions, deletions or renames. Return local -> original indices.
fn return_resume_axis(src []string, exported []string, current []string, incoming []string) ![]int {
	source := src.map(return_axis_key(it))
	old := exported.map(return_axis_key(it))
	local := current.map(return_axis_key(it))
	remote := incoming.map(return_axis_key(it))
	if source != old || old[0] != local[0] || old[0] != remote[0] {
		return error('Changed table identifiers')
	}
	for axis in [old, local, remote] {
		mut seen := map[string]bool{}
		for key in axis {
			if key.trim_space() == '' || key in seen { return error('Ambiguous table identifiers') }
			seen[key] = true
		}
	}
	longer, shorter := if remote.len >= old.len { remote, old } else { old, remote }
	for pos, axis in [local, shorter] {
		container := if pos == 0 { longer } else { local }
		mut i := 0
		for key in container {
			if i < axis.len && axis[i] == key { i++ }
		}
		if i != axis.len { return error('Unrelated structural change') }
	}
	mut original := map[string]int{}
	for i, key in old { original[key] = i }
	mut indices := []int{}
	for key in local { indices << (original[key] or { -1 }) }
	return indices
}

// These views are used only for comparing cells. All writes and formula
// migrations start from the actual current grid.
fn return_project_base(base Grid, local Grid, rows []int, cols []int) Grid {
	mut cells := local.cells.map(it.clone())
	for y, r in rows {
		if r < 0 { continue }
		for x, c in cols {
			if c >= 0 { cells[y][x] = base.cells[r][c] }
		}
	}
	return Grid{ ...local, cells: cells }
}

fn (mut plan ReturnPlan) compare_grid(number int, source Grid, old Grid, local Grid, remote Grid, line int, zh bool) ! {
	if source.spec.rows != old.spec.rows || source.spec.cols != old.spec.cols {
		return error('Export structure changed')
	}
	if source.spec.rows != local.spec.rows || source.spec.cols != local.spec.cols {
		for g in [source, old, local, remote] {
			if g.spec.spans.len > 0 { return error('Cannot resume across merged cells') }
		}
		cols := return_resume_axis(source.cells[0], old.cells[0], local.cells[0], remote.cells[0])!
		rows := return_resume_axis(grid_axis_values(&source, false, 0), grid_axis_values(&old, false, 0),
			grid_axis_values(&local, false, 0), grid_axis_values(&remote, false, 0))!
		plan.compare_aligned_grid(number, return_project_base(source, local, rows, cols),
			return_project_base(old, local, rows, cols), local, remote, line, zh, rows, cols)!
		return
	}
	plan.compare_aligned_grid(number, source, old, local, remote, line, zh, [], [])!
}

fn (mut plan ReturnPlan) compare_aligned_grid(number int, source Grid, old Grid, local Grid, remote Grid, line int, zh bool, original_rows []int, original_cols []int) ! {
	if remote.cells.any(it.any(it.contains('<img '))) { return error('Unsupported embedded image') }
	if local.spec.spans != source.spec.spans { return error('Local merges changed') }
	cols := return_axis_pairs(old.cells[0], remote.cells[0])!
	if !cols.any(it.a >= 0 && it.b >= 0 && old.cells[0][it.a] == remote.cells[0][it.b]) {
		return error('Unrecognized table')
	}
	rows := return_row_pairs(&old, &remote, cols)!
	table := ReturnGrid{local, remote, rows, cols}
	table_id := plan.tables.len
	mut proposed := []ReturnItem{}
	prefix := if zh { '表 ${number} · ' } else { 'Table ${number} · ' }
	for is_row in [true, false] {
		pairs := if is_row { rows } else { cols }
		for p in pairs {
			if p.a >= 0 && p.b >= 0 { continue }
			insert := p.a < 0
			idx := if insert { p.b } else { p.a }
			addr := if is_row { (idx + 1).str() } else { grid_address(0, idx).trim_right('1') }
			axis := if is_row {
				if zh { '行' } else { 'row ' }
			} else {
				if zh { '列' } else { 'column ' }
			}
			op := if insert {
				if zh { '插入' } else { 'Insert ' }
			} else {
				if zh { '删除' } else { 'Delete ' }
			}
			old_values := if insert {
				''
			} else {
				grid_axis_values(&source, is_row, idx).join('  |  ')
			}
			current := if insert { '' } else { grid_axis_values(&local, is_row, idx).join('  |  ') }
			incoming := if insert {
				grid_axis_values(&remote, is_row, idx).join('  |  ')
			} else {
				''
			}
			kind := if is_row {
				if insert { ReturnGridKind.insert_row } else { ReturnGridKind.delete_row }
			} else {
				if insert { ReturnGridKind.insert_col } else { ReturnGridKind.delete_col }
			}
			mut removed := []string{}
			if !insert {
				for key, formula in local.spec.formulas {
					r, c := grid_coords(key)!
					if (is_row && r == idx) || (!is_row && c == idx) {
						removed << key + ' ' + formula
					}
				}
			}
			note := if removed.len == 0 {
				''
			} else {
				if zh { '同时移除公式\n' } else { 'Also removes formulas\n' } + removed.join('\n')
			}
			desc := if zh { op + '第 ' + addr + ' ' + axis } else { op + axis + addr }
			proposed << ReturnItem{ table: table_id, line: line, label: prefix + desc, base: old_values, local: current, remote: incoming + note, conflict: old_values != current || removed.len > 0, grid: ReturnGridEdit{ kind: kind, r: p.a, c: p.a, y: p.b, x: p.b } }
		}
	}
	mut yr := []int{len: old.spec.rows, init: -1}
	mut xc := []int{len: old.spec.cols, init: -1}
	for p in rows { if p.a >= 0 { yr[p.a] = p.b } }
	for p in cols { if p.a >= 0 { xc[p.a] = p.b } }
	mut covered := map[string]bool{}
	mut unchanged := map[string]bool{}
	for m in old.spec.spans {
		if dest := return_span(m, yr, xc) {
			if remote.spec.spans.any(it.same_rectangle(dest)) {
				unchanged[grid_address(dest.r, dest.c)] = true
				continue
			}
		}
		mut restored := []string{}
		for r in m.r .. m.r + m.down {
			for c in m.c .. m.c + m.across {
				y, x := yr[r], xc[c]
				if y < 0 || x < 0 || remote.spec.spans.any(it.contains(y, x)) { continue }
				key := grid_address(y, x)
				covered[key] = true
				restored << key + '   ' + remote.cells[y][x]
			}
		}
		addr := grid_address(m.r, m.c) + ':' + grid_address(m.r + m.down - 1, m.c + m.across - 1)
		proposed << ReturnItem{
			table:    table_id
			line:     line
			label:    prefix + if zh {
				'拆分 ' + addr
			} else {
				'Split ' + addr
			}
			base:     old.cells[m.r][m.c]
			local:    local.cells[m.r][m.c]
			remote:   restored.join('\n')
			conflict: local.cells[m.r][m.c] != source.cells[m.r][m.c]
			grid:     ReturnGridEdit{ kind: .split, r: m.r, c: m.c, span: m }
		}
	}
	for m in remote.spec.spans {
		if grid_address(m.r, m.c) in unchanged { continue }
		mut originals := []string{}
		mut values := []string{}
		for y in m.r .. m.r + m.down {
			for x in m.c .. m.c + m.across {
				covered[grid_address(y, x)] = true
				r, c := yr.index(y), xc.index(x)
				if r < 0 || c < 0 { continue }
				originals << source.cells[r][c]
				values << local.cells[r][c]
			}
		}
		addr := grid_address(m.r, m.c) + ':' + grid_address(m.r + m.down - 1, m.c + m.across - 1)
		proposed << ReturnItem{
			table:    table_id
			line:     line
			label:    prefix + if zh {
				'合并 ' + addr
			} else {
				'Merge ' + addr
			}
			base:     originals.join(' | ')
			local:    values.join(' | ')
			remote:   remote.cells[m.r][m.c]
			conflict: originals != values
			grid:     ReturnGridEdit{ kind: .merge, y: m.r, x: m.c, span: m }
		}
	}
	for r, y in yr {
		if y < 0 { continue }
		for c, x in xc {
			if x < 0 || grid_address(y, x) in covered { continue }
			value := remote.cells[y][x]
			if old.cells[r][c] == value || local.cells[r][c] == value { continue }
			key := grid_address(r, c)
			if key in local.spec.formulas || value.contains('<img ') {
				plan.skipped++
				continue
			}
			added := original_rows.len > 0 && (original_rows[r] < 0 || original_cols[c] < 0)
			proposed << ReturnItem{
				table:    table_id
				line:     line
				label:    prefix + key + if r != y || c != x {
					' → ' + grid_address(y, x)
				} else {
					''
				}
				base:     if added { '' } else { source.cells[r][c] }
				local:    local.cells[r][c]
				remote:   value
				conflict: added || source.cells[r][c] != local.cells[r][c]
				grid:     ReturnGridEdit{ kind: .value, r: r, c: c, y: y, x: x }
			}
		}
	}
	if proposed.len > 0 {
		plan.tables << table
		plan.items << proposed
	}
}

fn (mut plan ReturnPlan) compare_tables(base ReturnBase, point DecisionPoint, report WordImport, zh bool) ! {
	if !base.word.contains('|') && !report.source.contains('|') { return }
	source := return_grids(base.source)!
	old := return_grids(base.word)!
	local := return_grids(point.text)!
	remote := return_grids(report.source)!
	if source.len != old.len || old.len != local.len || old.len != remote.len {
		plan.skipped++
		return
	}
	for i, g in local {
		mut annotated := false
		for e in point.entries {
			if e.state != .pending { continue }
			if r := e.anchor.locate(point.text) {
				if r.start < g.end && r.end >= g.start {
					annotated = true
					break
				}
			} else if e.anchor.start >= g.start && e.anchor.start < g.end {
				annotated = true
				break
			}
		}
		if annotated || report.entries.any(it.anchor.start < remote[i].end && it.anchor.start + it.anchor.exact.len >= remote[i].start) {
			plan.skipped++
			continue
		}
		plan.compare_grid(i + 1, source[i], old[i], g, remote[i], point.text[..g.start].count('\n') + 1, zh) or { plan.skipped++ }
	}
}
