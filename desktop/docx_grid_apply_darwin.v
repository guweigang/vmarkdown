module main

import ui

enum ReturnGridKind {
	value
	insert_row
	insert_col
	delete_row
	delete_col
	merge
	split
}

struct ReturnGridEdit {
	kind ReturnGridKind
	r    int
	c    int
	y    int
	x    int
	span GridSpan
}

struct ReturnGrid {
	local  Grid
	remote Grid
	rows   []ReturnPair
	cols   []ReturnPair
}

struct ReturnAxis {
	order  []ReturnPair
	local  []int
	remote []int
}

fn return_axis(pairs []ReturnPair, size int, incoming int, row bool, edits []ReturnGridEdit) ReturnAxis {
	mut order := []ReturnPair{}
	mut local := []int{len: size, init: -1}
	mut remote := []int{len: incoming, init: -1}
	for p in pairs {
		if p.a < 0 && !edits.any((row && it.kind == .insert_row && it.y == p.b) || (!row && it.kind == .insert_col && it.x == p.b)) {
			continue
		}
		if p.b < 0 && edits.any((row && it.kind == .delete_row && it.r == p.a) || (!row && it.kind == .delete_col && it.c == p.a)) {
			continue
		}
		if p.a >= 0 { local[p.a] = order.len }
		if p.b >= 0 { remote[p.b] = order.len }
		order << p
	}
	return ReturnAxis{order, local, remote}
}

fn return_reference_failure(key string) IError {
	return error('将删除仍被引用的单元格 ${key}，请保留相关行列。 / Cannot remove formula or referenced cell ${key}.')
}

fn return_address(key string, rows []int, cols []int) !string {
	r, c := grid_coords(key)!
	if r >= rows.len || c >= cols.len || rows[r] < 0 || cols[c] < 0 {
		return return_reference_failure(key)
	}
	return grid_address(rows[r], cols[c])
}

// Ranges shrink to the surviving endpoints. New cells inside them are included.
fn return_interval(axis []int, first int, last int, key string) !(int, int) {
	if last >= axis.len || first > last { return return_reference_failure(key) }
	mut lo := first
	mut hi := last
	for lo <= hi && axis[lo] < 0 { lo++ }
	for hi >= lo && axis[hi] < 0 { hi-- }
	if lo > hi { return return_reference_failure(key) }
	return axis[lo], axis[hi]
}

fn return_formula(formula string, rows []int, cols []int) !string {
	expr := grid_formula_expression(formula)
	mut p := GridParser{ text: expr }
	mut out := ''
	for p.i < expr.len {
		token := p.token()
		if token == '' {
			out += expr[p.i..p.i + 1]
			p.i++
		} else if p.i < expr.len && expr[p.i] == `(` {
			out += token
		} else if r, c := grid_coords(token) {
			if p.take(`:`) {
				last := p.token()
				y, x := grid_coords(last)!
				top, bottom := return_interval(rows, r, y, token + ':' + last)!
				left, right := return_interval(cols, c, x, token + ':' + last)!
				out += grid_address(top, left) + ':' + grid_address(bottom, right)
			} else {
				out += return_address(token, rows, cols)!
			}
		} else {
			out += token
		}
	}
	if out == expr { return formula }
	return if formula.trim_space().starts_with('=') { '=' + out } else { out }
}

fn return_span(span GridSpan, rows []int, cols []int) ?GridSpan {
	r := rows[span.r] or { return none }
	c := cols[span.c] or { return none }
	if r < 0 || c < 0 { return none }
	for i in 0 .. span.down { if rows[span.r + i] != r + i { return none } }
	for i in 0 .. span.across { if cols[span.c + i] != c + i { return none } }
	return GridSpan{ ...span, r: r, c: c }
}

fn grid_dependency() IError {
	return error('合并区域与所选行列不兼容，请同时采用相关拆分或插入操作。 / Incompatible merge. Include the required split or insertion.')
}

fn (t &ReturnGrid) updated(edits []ReturnGridEdit) !Grid {
	rows := return_axis(t.rows, t.local.spec.rows, t.remote.spec.rows, true, edits)
	cols := return_axis(t.cols, t.local.spec.cols, t.remote.spec.cols, false, edits)
	mut old := Grid{ ...t.local, cells: t.local.cells.map(it.clone()), spec: GridSpec{ ...t.local.spec, spans: t.local.spec.spans.clone() } }
	for e in edits {
		if e.kind != .split { continue }
		old.apply_command(e.r, e.c, GridCommand{ op: 'split' })!
		// A Word split redistributes the original paragraphs. Restore the
		// complete result as one decision, even if the local backup differs.
		for r in e.r .. e.r + e.span.down {
			for c in e.c .. e.c + e.span.across {
				if rows.local[r] < 0 || cols.local[c] < 0 { continue }
				y, x := rows.order[rows.local[r]].b, cols.order[cols.local[c]].b
				if y < 0 || x < 0 || t.remote.spec.spans.any(it.contains(y, x)) { continue }
				old.cells[r][c] = t.remote.cells[y][x]
			}
		}
	}
	mut spec := GridSpec{ ...old.spec, rows: rows.order.len, cols: cols.order.len, spans: []GridSpan{}, heights: []int{}, formulas: map[string]string{} }
	if !spec.valid() || rows.local[0] != 0 { return grid_dependency() }
	for span in old.spec.spans {
		spec.spans << return_span(span, rows.local, cols.local) or { return grid_dependency() }
	}
	if old.spec.heights.len > 0 {
		for p in rows.order {
			spec.heights << if p.a >= 0 && p.a < old.spec.heights.len {
				old.spec.heights[p.a]
			} else {
				0
			}
		}
	}
	for key, formula in old.spec.formulas {
		r, c := grid_coords(key)!
		// Removing the owner removes its formula. Surviving dependents are
		// validated independently, including ranges with a removed endpoint.
		if rows.local[r] < 0 || cols.local[c] < 0 { continue }
		dest := return_address(key, rows.local, cols.local)!
		spec.formulas[dest] = return_formula(formula, rows.local, cols.local)!
	}
	mut cells := [][]string{}
	for y in rows.order {
		mut values := []string{}
		for x in cols.order {
			values << if y.a >= 0 && x.a >= 0 {
				old.cells[y.a][x.a]
			} else if y.b >= 0 && x.b >= 0 {
				t.remote.cells[y.b][x.b]
			} else {
				''
			}
		}
		cells << values
	}
	mut delim := old.delim
	if cols.order.len != old.spec.cols || cols.order.any(it.a < 0) {
		parts := TableSourceLine{ text: old.delim }.cells()
		mut aligned := []string{}
		for x in cols.order { aligned << if x.a < 0 { '---' } else { parts[x.a] } }
		delim = '| ' + aligned.join(' | ') + ' |'
	}
	mut grid := Grid{ ...old, cells: cells, spec: spec, delim: delim }
	for e in edits {
		if e.kind != .value { continue }
		r, c := rows.local[e.r], cols.local[e.c]
		if r < 0 || c < 0 || grid.spec.spans.any(it.contains(r, c) && (it.r != r || it.c != c)) {
			return grid_dependency()
		}
		key := grid_address(r, c)
		if key in grid.spec.formulas {
			return error('请保留本地公式 / Keep local formula ' + key)
		}
		grid.cells[r][c] = t.remote.cells[e.y][e.x]
	}
	for e in edits {
		if e.kind != .merge { continue }
		span := return_span(e.span, rows.remote, cols.remote) or { return grid_dependency() }
		grid.apply_command(span.r, span.c, GridCommand{ op: 'merge', down: span.down, across: span.across })!
		grid.cells[span.r][span.c] = t.remote.cells[e.y][e.x]
	}
	if !grid.spec.valid() { return grid_dependency() }
	if grid_has_external_calls(grid.spec.formulas) {
		return error('请先处理自定义函数 / Custom functions require manual review')
	}
	grid.calculate()!
	return grid
}

fn (t &ReturnGrid) patch(text string, edits []ReturnGridEdit) !ReviewEntry {
	grid := t.updated(edits)!
	updated, _ := grid.store(text, 0, 0)!
	// Validate the generated table with the same parser used to open it.
	tables := return_grids(updated)!
	check := tables.filter(it.start == grid.start)[0] or { return error('Invalid table round trip') }
	if check.cells != grid.cells || check.spec != grid.spec {
		return error('表格回读失败 / Invalid table round trip')
	}
	anchor := make_review_anchor(text, ui.TextViewRange{ start: grid.start, end: grid.end })!
	return ReviewEntry{ id: 'table-' + grid.start.str(), kind: .replacement, author: 'Word', anchor: anchor, replacement: updated[grid.start..updated.len - (text.len - grid.end)] }
}
