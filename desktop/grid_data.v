module main

import encoding.base64
import json2

const grid_prefix = '<!-- vmd-grid1:'

struct GridSpan {
	r      int
	c      int
	down   int
	across int
	saved  []string
}

fn (s GridSpan) contains(r int, c int) bool {
	return r >= s.r && r < s.r + s.down && c >= s.c && c < s.c + s.across
}

struct GridSpec {
mut:
	rows        int
	cols        int
	spans       []GridSpan
	heights     []int
	formulas    map[string]string
	repeat_head bool
	border      int
	shade       int
}

struct Grid {
	start int
	end   int
	delim string
	nl    string
mut:
	cells [][]string
	spec  GridSpec
}

struct GridCommand {
	op          string
	down        int = 1
	across      int = 1
	formula     string
	height      int
	border      int
	shade       int
	repeat_head bool
}

fn (s GridSpec) valid() bool {
	if s.rows < 1 || s.cols < 1 || s.rows > 10000 || s.cols > 256 || s.rows * s.cols > 100000 || s.heights.len > s.rows || s.heights.any(it < 0 || it > 480) || s.border !in 0 .. 3 || s.shade !in 0 .. 4 {
		return false
	}
	mut used := map[string]bool{}
	for m in s.spans {
		if m.r < 0 || m.c < 0 || m.down < 1 || m.across < 1 || m.down > s.rows - m.r || m.across > s.cols - m.c || (m.r == 0 && m.down > 1) || m.saved.len != m.down * m.across {
			return false
		}
		for r in m.r .. m.r + m.down {
			for c in m.c .. m.c + m.across {
				k := grid_address(r, c)
				if k in used || k in s.formulas { return false }
				used[k] = true
			}
		}
	}
	for k, f in s.formulas {
		r, c := grid_coords(k) or { return false }
		if r >= s.rows || c >= s.cols || f.len > 256 { return false }
	}
	return true
}

fn grid_metadata(src string, at int) !(int, GridSpec) {
	mut end := at
	for end > 0 && src[end - 1] in [10, 13, 32, 9] { end-- }
	start := markdown_line_start(src, end)
	raw := src[start..end]
	if !raw.starts_with(grid_prefix) { return at, GridSpec{} }
	data := layout_payload(raw, grid_prefix) or { return error('表格属性损坏 / Invalid grid metadata') }
	spec := json2.decode[GridSpec](data, strict: true)!
	if !spec.valid() { return error('无效表格属性 / Invalid grid settings') }
	return start, spec
}

fn read_grid(src string, pos int, cell VisualTableCell) !Grid {
	lines := table_source_lines(src, pos, cell) or { return error('无法定位表格 / Table moved') }
	start, stored := grid_metadata(src, lines[0].start)!
	mut spec := stored
	if spec.rows != 0 && (spec.rows != cell.rows.len || spec.cols != cell.columns) {
		return error('表格尺寸已改变，请检查源码 / Table dimensions changed')
	}
	spec.rows = cell.rows.len
	spec.cols = cell.columns
	if !spec.valid() { return error('表格过大 / Table too large') }
	mut values := [][]string{}
	for i, line in lines {
		if line.prefix != '' || line.cells().len != cell.columns {
			return error('请选择完整的顶层矩形表格 / Select a rectangular top-level table')
		}
		if i != 1 { values << line.cells() }
	}
	return Grid{ start: start, end: lines.last().end, delim: lines[1].text, nl: lines[0].newline, cells: values, spec: spec }
}

fn (mut g Grid) calculate(registry ...map[string]GridFormulaFunction) ! {
	mut calc := GridCalc{
		rows: g.cells
		formulas: g.spec.formulas
		functions: registry[0] or { grid_builtin_functions }
	}
	mut addresses := g.spec.formulas.keys()
	addresses.sort()
	for key in addresses {
		calc.value(key, 0)!
	}
	for key, v in calc.done {
		r, c := grid_coords(key)!
		g.cells[r][c] = '${v:.14g}'
	}
}

struct GridKey {
	i       int
	text    string
	numeric bool
	value   f64
}

fn (a GridKey) < (b GridKey) bool {
	if a.numeric != b.numeric { return a.numeric }
	if a.numeric { return a.value < b.value }
	return a.text < b.text
}

fn (mut g Grid) execute(r int, c int, cmd GridCommand) ! {
	g.apply_command(r, c, cmd)!
	g.calculate()!
}

fn (mut g Grid) apply_command(r int, c int, cmd GridCommand) ! {
	if r < 0 || c < 0 || r >= g.spec.rows || c >= g.spec.cols {
		return error('无效地址 / Invalid address')
	}
	key := grid_address(r, c)
	match cmd.op {
		'merge' {
			if cmd.across < 1 || cmd.down < 1 || cmd.across > g.spec.cols - c || cmd.down > g.spec.rows - r || cmd.down * cmd.across < 2 || (r == 0 && cmd.down > 1) {
				return error('请选择同一区域内至少两个单元格 / Invalid merge range')
			}
			mut saved := []string{}
			for y in r .. r + cmd.down {
				for x in c .. c + cmd.across {
					if g.spec.spans.any(it.contains(y, x)) || grid_address(y, x) in g.spec.formulas {
						return error('范围包含公式或已有合并 / Overlap or formula')
					}
					saved << g.cells[y][x]
				}
			}
			for y in r .. r + cmd.down {
				for x in c .. c + cmd.across { g.cells[y][x] = '' }
			}
			g.cells[r][c] = saved.filter(it != '').join(' · ')
			g.spec.spans << GridSpan{r, c, cmd.down, cmd.across, saved}
		}
		'split' {
			i := g.spec.spans.index(g.spec.spans.filter(it.contains(r, c))[0] or { return error('未合并 / Not merged') })
			m := g.spec.spans[i]
			for j, raw in m.saved {
				y, x := m.r + j / m.across, m.c + j % m.across
				if j == 0 && g.cells[y][x] != m.saved.filter(it != '').join(' · ') { continue }
				if j > 0 && g.cells[y][x] != '' {
					return error('合并区已改变 / Covered cell changed')
				}
				if raw.contains_any('\n\r') || table_cell_spans('| ' + raw + ' |').len != 1 {
					return error('无效单元格 / Invalid cell')
				}
				g.cells[y][x] = raw
			}
			g.spec.spans.delete(i)
		}
		'height', 'design' {
			if cmd.op == 'design' {
				g.spec.border = cmd.border
				g.spec.shade = cmd.shade
				g.spec.repeat_head = cmd.repeat_head
			}
			for g.spec.heights.len <= r { g.spec.heights << 0 }
			g.spec.heights[r] = cmd.height
		}
		'formula', 'clear' {
			if g.spec.spans.any(it.contains(r, c)) {
				return error('请先拆分 / Split the cell first')
			}
			if cmd.op == 'clear' {
				g.spec.formulas.delete(key)
			} else {
				g.spec.formulas[key] = cmd.formula
			}
		}
		'asc', 'desc' {
			if g.spec.spans.len > 0 {
				return error('请先拆分合并单元格 / Split merged cells first')
			}
			mut keys := []GridKey{}
			for i in 1 .. g.cells.len {
				text := g.cells[i][c].to_lower()
				n := grid_number(text) or { 0.0 }
				keys << GridKey{i, text, grid_number(text) != none, n}
			}
			if cmd.op == 'asc' {
				keys.sort_with_compare(grid_ascending)
			} else {
				keys.sort_with_compare(grid_descending)
			}
			mut order := [0]
			for k in keys { order << k.i }
			mut destinations := []int{len: order.len}
			for i, old in order { destinations[old] = i }
			sorted := g.reordered(GridPermutation{GridMove{row: true}, order, destinations})!
			g.cells = sorted.cells
			g.spec = sorted.spec
		}
		'sum' {
			if g.cells.len < 2 { return error('没有数据行 / No data rows') }
			mut row := []string{len: g.spec.cols}
			if c != 0 { row[0] = '合计' }
			g.spec.formulas[grid_address(g.spec.rows, c)] = '=SUM(' + grid_address(1, c) + ':' + grid_address(g.spec.rows - 1, c) + ')'
			g.cells << row
			g.spec.rows++
		}
		'recalc' {}
		else { return error('未知操作 / Unknown command') }
	}
	if !g.spec.valid() { return error('表格参数超出范围 / Invalid settings') }
}

fn grid_order(a &GridKey, b &GridKey, order int) int {
	if (a.text == '') != (b.text == '') { return if a.text == '' { 1 } else { -1 } }
	if *a < *b { return -order }
	if *b < *a { return order }
	return a.i - b.i
}

fn grid_ascending(a &GridKey, b &GridKey) int { return grid_order(a, b, 1) }

fn grid_descending(a &GridKey, b &GridKey) int { return grid_order(a, b, -1) }

fn (g Grid) store(src string, r int, c int) !(string, int) {
	meta := grid_prefix + base64.encode_str(json2.encode(g.spec)) + ' -->'
	if meta.len > 16384 { return error('表格属性过大 / Grid metadata too large') }
	mut lines := [meta, '']
	mut caret := g.start
	for i, row in g.cells {
		if i == r {
			caret += lines.join(g.nl).len + g.nl.len + 2
			for j in 0 .. c { caret += row[j].len + 3 }
		}
		lines << '| ' + row.join(' | ') + ' |'
		if i == 0 { lines << g.delim }
	}
	text := src[..g.start] + lines.join(g.nl) + src[g.end..]
	if text.len > desktop_document_bytes { return error('文件过大 / Document too large') }
	return text, caret
}

// Recompute only cached result fields. Keep the original delimiters, spacing
// and caret when editing a dependency or pasting a rectangle.
fn grid_refresh(src string, pos int, cell VisualTableCell, caret int) !(string, int) {
	if !src.contains(grid_prefix) { return src, caret }
	lines := table_source_lines(src, pos, cell) or { return error('Invalid table') }
	_, spec := grid_metadata(src, lines[0].start)!
	if spec.formulas.len == 0 || grid_has_external_calls(spec.formulas) { return src, caret }
	mut g := read_grid(src, pos, cell)!
	g.calculate()!
	return structure_edits(src, caret, g.result_edits(lines)!)
}

fn (g &Grid) result_edits(lines []TableSourceLine) ![]VisualChange {
	mut edits := []VisualChange{}
	for key, _ in g.spec.formulas {
		r, c := grid_coords(key)!
		line := lines[table_line_index(r)]
		span := table_cell_spans(line.text)[c]
		raw := line.text[span.start..span.end]
		at := line.start + span.start + raw.len - raw.trim_left(' \t').len
		edits << VisualChange{at, at + raw.trim(' \t').len, g.cells[r][c]}
	}
	return edits
}

fn grid_writable(source string, pos int, cell VisualTableCell) bool {
	if !source.contains(grid_prefix) { return true }
	lines := table_source_lines(source, pos, cell) or { return false }
	_, s := grid_metadata(source, lines[0].start) or { return false }
	return grid_address(cell.row, cell.column) !in s.formulas && !s.spans.any(it.contains(cell.row, cell.column) && (it.r != cell.row || it.c != cell.column))
}

fn grid_structure(src string, start int, cell VisualTableCell, action TableEditAction) ?string {
	at, stored := grid_metadata(src, start) or { return none }
	if at == start { return src[..start] }
	if stored.rows != cell.rows.len || stored.cols != cell.columns {
		return none
	}
	if !action.inserts() && stored.spans.len > 0 { return none }
	mut spec := stored
	if action.inserts() {
		row := action in [.row_above, .row_below]
		index := if row {
			if action == .row_below { cell.row + 1 } else { cell.row }
		} else if action == .column_right { cell.column + 1 } else { cell.column }
		spec = stored.with_grid_insertion(row, index)?
	} else {
		row := action == .delete_row
		index := if row { cell.row } else { cell.column }
		size := if row { stored.rows } else { stored.cols }
		mut order := []int{}
		mut destinations := []int{len: size, init: -1}
		for i in 0 .. size {
			if i == index { continue }
			destinations[i] = order.len
			order << i
		}
		spec = stored.reordered(GridPermutation{GridMove{row: row}, order, destinations}) or { return none }
	}
	if !spec.valid() { return none }
	meta := grid_prefix + base64.encode_str(json2.encode(spec)) + ' -->'
	if meta.len > 16384 { return none }
	return src[..at] + meta + markdown_newline(src, start).repeat(2)
}

fn (spec GridSpec) with_grid_insertion(row bool, index int) ?GridSpec {
	mut next := GridSpec{
		...spec
		spans: []GridSpan{cap: spec.spans.len}
		formulas: map[string]string{}
		heights: spec.heights.clone()
	}
	if row {
		next.rows++
		if index < next.heights.len { next.heights.insert(index, 0) }
	} else {
		next.cols++
	}
	for span in spec.spans {
		begin := if row { span.r } else { span.c }
		length := if row { span.down } else { span.across }
		if index > begin && index < begin + length { return none }
		next.spans << GridSpan{
			...span
			r: span.r + if row && index <= span.r { 1 } else { 0 }
			c: span.c + if !row && index <= span.c { 1 } else { 0 }
		}
	}
	for address, formula in spec.formulas {
		next.formulas[grid_inserted_address(address, row, index)?] = grid_inserted_formula(formula, row, index)?
	}
	return next
}

fn grid_inserted_address(address string, row bool, index int) ?string {
	r, c := grid_coords(address) or { return none }
	next_row := r + if row && index <= r { 1 } else { 0 }
	next_col := c + if !row && index <= c { 1 } else { 0 }
	if next_row >= 10000 || next_col >= 256 { return none }
	return grid_address(next_row, next_col)
}

fn grid_inserted_formula(formula string, row bool, index int) ?string {
	expression := grid_formula_expression(formula)
	mut parser := GridParser{ text: expression }
	mut result := ''
	for parser.i < expression.len {
		start := parser.i
		token := parser.token()
		if token == '' {
			parser.i++
			result += expression[start..parser.i]
		} else if parser.i < expression.len && expression[parser.i] == `(` {
			result += token
		} else {
			if _, _ := grid_coords(token) {
				result += grid_inserted_address(token, row, index)?
			} else {
				result += token
			}
		}
	}
	// Preserve the spelling and spacing of untouched formulas.
	if result == expression { return formula }
	return if formula.trim_space().starts_with('=') { '=' + result } else { result }
}
