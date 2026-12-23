module main

import math
import strconv

fn grid_address(r int, c int) string {
	mut name := ''
	mut n := c + 1
	for n > 0 {
		n--
		name = (u8(65 + n % 26)).ascii_str() + name
		n /= 26
	}
	return name + (r + 1).str()
}

fn grid_coords(address string) !(int, int) {
	mut i := 0
	mut col := 0
	for i < address.len && address[i] >= 65 && address[i] <= 90 {
		col = col * 26 + int(address[i]) - 64
		if col > 256 { return error('列地址越界 / Invalid column') }
		i++
	}
	if col == 0 || i == address.len || address.len - i > 5 || address[i] == `0` || !address[i..].bytes().all(it.is_digit()) {
		return error('无效地址 / Invalid address: ' + address)
	}
	return address[i..].int() - 1, col - 1
}

fn grid_number(raw string) ?f64 {
	s := raw.trim_space().replace('\\-', '-').replace('\\+', '+')
	if s == '' || !s.bytes().all(it.is_digit() || it in [`+`, `-`, `.`, `E`, `e`]) { return none }
	v := strconv.atof64(s) or { return none }
	if math.is_nan(v) || math.is_inf(v, 0) { return none }
	return v
}

struct GridCalc {
	rows     [][]string
	formulas map[string]string
	functions map[string]GridFormulaFunction = grid_builtin_functions
mut:
	busy  map[string]bool
	done  map[string]f64
	steps int
	external_calls int
}

fn grid_formula_expression(formula string) string {
	return formula.trim_space().trim_string_left('=').to_upper().replace(' ', '')
}

fn (mut g GridCalc) value(key string, depth int) !f64 {
	return g.evaluate_value(key, depth) or {
		if key in g.formulas && key !in g.busy {
			return grid_issue_context(err, key, '', '')
		}
		return grid_issue_context(err, '', '', key)
	}
}

fn (mut g GridCalc) evaluate_value(key string, depth int) !f64 {
	if depth > 64 || g.steps > 500000 { return error('公式过于复杂 / Expression limit') }
	g.steps++
	if v := g.done[key] { return v }
	if key in g.busy { return error('循环引用 / Circular reference: ' + key) }
	r, c := grid_coords(key)!
	if r >= g.rows.len || c >= g.rows[r].len {
		return error('越界引用 / Invalid reference: ' + key)
	}
	if key !in g.formulas {
		if g.rows[r][c] == '' { return 0 }
		return grid_number(g.rows[r][c]) or { return error('需要数字 / Expected number: ' + key) }
	}
	g.busy[key] = true
	defer { g.busy.delete(key) }
	expr := grid_formula_expression(g.formulas[key])
	if expr.len == 0 || expr.len > 256 { return error('公式长度无效 / Invalid formula') }
	mut p := GridParser{ text: expr }
	v := p.expr(mut g, 0, depth + 1)!
	if p.i != expr.len || math.is_nan(v) || math.is_inf(v, 0) {
		return error('无效公式 / Invalid formula: ' + key)
	}
	g.done[key] = v
	return v
}

struct GridParser {
	text string
mut:
	i int
}

fn (mut p GridParser) take(ch u8) bool {
	if p.i >= p.text.len || p.text[p.i] != ch { return false }
	p.i++
	return true
}

fn (mut p GridParser) token() string {
	start := p.i
	for p.i < p.text.len && (p.text[p.i].is_alnum() || p.text[p.i] == `_`) { p.i++ }
	return p.text[start..p.i]
}

fn (mut p GridParser) expr(mut g GridCalc, min_prec int, depth int) !f64 {
	if depth > 64 || p.i >= p.text.len { return error('请检查表达式 / Invalid expression') }
	mut v := 0.0
	if p.take(`-`) {
		v = -p.expr(mut g, 3, depth + 1)!
	} else if p.take(`(`) {
		v = p.expr(mut g, 0, depth + 1)!
		if !p.take(`)`) { return error('缺少右括号 / Missing )') }
	} else if p.text[p.i].is_digit() || p.text[p.i] == `.` {
		start := p.i
		for p.i < p.text.len && (p.text[p.i].is_digit() || p.text[p.i] == `.`) { p.i++ }
		v = grid_number(p.text[start..p.i]) or { return error('无效数字 / Invalid number') }
	} else {
		key := p.token()
		if p.take(`(`) {
			v = p.call(mut g, key, depth) or { return grid_issue_context(err, '', key, '') }
		} else {
			v = g.value(key, depth + 1)!
		}
	}
	for p.i < p.text.len {
		op := p.text[p.i]
		prec := if op in [`+`, `-`] {
			1
		} else if op in [`*`, `/`] {
			2
		} else {
			break
		}
		if prec < min_prec { break }
		p.i++
		rhs := p.expr(mut g, prec + 1, depth + 1)!
		if op == `+` {
			v += rhs
		} else if op == `-` {
			v -= rhs
		} else if op == `*` {
			v *= rhs
		} else {
			if rhs == 0 { return error('除数不能为零 / Division by zero') }
			v /= rhs
		}
	}
	return v
}


fn (mut p GridParser) call(mut g GridCalc, name string, depth int) !f64 {
	function := g.functions[name] or {
		return error('未安装或不支持的函数 / Unsupported function (not installed): ' + name)
	}
	mut args := []GridFormulaArgument{cap: function.parameters.len}
	for i, parameter in function.parameters {
		if i > 0 && !p.take(`,`) {
			return error('参数数量不符 / Wrong number of arguments: ' + name)
		}
		match parameter {
			.number { args << GridFormulaArgument(p.expr(mut g, 0, depth + 1)!) }
			.range { args << GridFormulaArgument(p.range_argument(mut g, depth)!) }
		}
	}
	if !p.take(`)`) {
		return error('参数数量不符或缺少右括号 / Wrong number of arguments or missing ): ' + name)
	}
	if function.external {
		g.external_calls++
		if g.external_calls > 128 { return error('自定义函数调用次数超过上限 / Custom formula call limit') }
	}
	return function.evaluate(args)
}

fn (mut p GridParser) range_argument(mut g GridCalc, depth int) !GridFormulaRange {
	first := p.token()
	first_row, first_col := grid_coords(first) or { return grid_issue_context(err, '', '', first) }
	if !p.take(`:`) { return error('请填写范围 / Expected range A2:A5') }
	last := p.token()
	last_row, last_col := grid_coords(last) or { return grid_issue_context(err, '', '', last) }
	if last_row < first_row || last_col < first_col || last_row >= g.rows.len
		|| last_col >= g.rows[0].len {
		return grid_issue_context(error('范围无效 / Invalid range'), '', '', first + ':' + last)
	}
	rows := last_row - first_row + 1
	cols := last_col - first_col + 1
	mut cells := []?f64{cap: rows * cols}
	for row in first_row .. last_row + 1 {
		if last_col >= g.rows[row].len { return error('范围无效 / Invalid range') }
		for col in first_col .. last_col + 1 {
			g.steps++
			if g.steps > 500000 { return error('公式过于复杂 / Expression limit') }
			address := grid_address(row, col)
			if address !in g.formulas && grid_number(g.rows[row][col]) == none {
				cells << none
			} else {
				cells << g.value(address, depth + 1)!
			}
		}
	}
	return GridFormulaRange{ rows: rows, cols: cols, cells: cells }
}
