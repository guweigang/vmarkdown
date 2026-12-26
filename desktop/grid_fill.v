module main

import math
import time

struct GridFill {
	source TableCellRange
	target TableCellRange
	rows   bool
}

enum GridFillMode {
	automatic
	values
	series
	formulas
}

fn grid_fill_down(grid &Grid, source TableCellRange) !GridFill {
	if source.top() <= 0 || !source.fits_grid(grid.spec) { return error(tr(.table_fill_boundary)) }
	for span in grid.spec.spans {
		if grid_fill_span(span).overlaps(source) { return error(tr(.table_fill_merge)) }
	}
	first := source.bottom() + 1
	if first >= grid.spec.rows { return error(tr(.table_fill_no_neighbor)) }

	// Check the left neighbor first. Skip covered cells, even if merged data
	// is stored in the underlying grid.
	mut merged := map[int]bool{}
	for span in grid.spec.spans {
		for row in span.r .. span.r + span.down {
			for col in span.c .. span.c + span.across {
				merged[row * grid.spec.cols + col] = true
			}
		}
	}
	mut neighbor := -1
	for col in [source.left() - 1, source.right() + 1] {
		if col < 0 || col >= grid.spec.cols { continue }
		if grid.fill_neighbor_data(merged, source.bottom(), col) && grid.fill_neighbor_data(merged, first, col) {
			neighbor = col
			break
		}
	}
	if neighbor < 0 { return error(tr(.table_fill_no_neighbor)) }

	mut end := first
	for end < grid.spec.rows && grid.fill_neighbor_data(merged, end, neighbor) {
		mut blocked := false
		for col in source.left() .. source.right() + 1 {
			if end * grid.spec.cols + col in merged || grid.fill_has_data(end, col) {
				blocked = true
				break
			}
		}
		if blocked { break }
		end++
	}
	if end == first { return error(tr(.table_fill_no_space)) }
	return GridFill{
		source: source
		target: TableCellRange{TableCoordinate{first, source.left()}, TableCoordinate{end - 1, source.right()}}
		rows: true
	}
}

fn (g &Grid) fill_has_data(row int, col int) bool {
	return g.cells[row][col] != '' || grid_address(row, col) in g.spec.formulas
}

fn (g &Grid) fill_neighbor_data(merged map[int]bool, row int, col int) bool {
	return row * g.spec.cols + col !in merged && g.fill_has_data(row, col)
}

fn grid_fill_toward(source TableCellRange, at TableCoordinate) ?GridFill {
	rows := math.max(source.top() - at.row, at.row - source.bottom())
	cols := math.max(source.left() - at.col, at.col - source.right())
	if rows <= 0 && cols <= 0 { return none }
	if rows >= cols {
		start := if at.row < source.top() { at.row } else { source.bottom() + 1 }
		end := if at.row < source.top() { source.top() - 1 } else { at.row }
		return GridFill{source: source, rows: true,
			target: TableCellRange{TableCoordinate{start, source.left()}, TableCoordinate{end, source.right()}}}
	}
	start := if at.col < source.left() { at.col } else { source.right() + 1 }
	end := if at.col < source.left() { source.left() - 1 } else { at.col }
	return GridFill{source: source, target: TableCellRange{TableCoordinate{source.top(), start},
		TableCoordinate{source.bottom(), end}}}
}

fn (fill GridFill) selection() TableCellRange {
	return TableCellRange{
		TableCoordinate{math.min(fill.source.top(), fill.target.top()), math.min(fill.source.left(), fill.target.left())}
		TableCoordinate{math.max(fill.source.bottom(), fill.target.bottom()), math.max(fill.source.right(), fill.target.right())}
	}
}

struct GridFillValue {
	at      TableCoordinate
	text    string
	formula string
}

fn grid_fill_span(span GridSpan) TableCellRange {
	return TableCellRange{TableCoordinate{span.r, span.c},
		TableCoordinate{span.r + span.down - 1, span.c + span.across - 1}}
}

fn (fill GridFill) values(grid &Grid, modes ...GridFillMode) ![]GridFillValue {
	mode := modes[0] or { GridFillMode.automatic }
	src, dest := fill.source, fill.target
	aligned := if fill.rows {
		src.left() == dest.left() && src.right() == dest.right()
			&& (src.top() == dest.bottom() + 1 || dest.top() == src.bottom() + 1)
	} else {
		src.top() == dest.top() && src.bottom() == dest.bottom()
			&& (src.left() == dest.right() + 1 || dest.left() == src.right() + 1)
	}
	if !aligned || src.top() <= 0 || dest.top() <= 0 || !src.fits_grid(grid.spec) || !dest.fits_grid(grid.spec) {
		return error(tr(.table_fill_boundary))
	}
	for span in grid.spec.spans {
		merge := grid_fill_span(span)
		if merge.overlaps(src) || merge.overlaps(dest) { return error(tr(.table_fill_merge)) }
	}
	lanes := if fill.rows { src.right() - src.left() + 1 } else { src.bottom() - src.top() + 1 }
	start := if fill.rows { src.top() } else { src.left() }
	size := if fill.rows { src.bottom() - start + 1 } else { src.right() - start + 1 }
	first := if fill.rows { dest.top() } else { dest.left() }
	last := if fill.rows { dest.bottom() } else { dest.right() }
	mut changes := []GridFillValue{cap: lanes * (last - first + 1)}
	for lane in 0 .. lanes {
		mut seeds := []GridFillValue{cap: size}
		for step in start .. start + size {
			at := fill.coordinate(lane, step)
			seeds << GridFillValue{at: at, text: grid.cells[at.row][at.col],
				formula: grid.spec.formulas[grid_address(at.row, at.col)]}
		}
		series := if mode == .series || (mode == .automatic && !seeds.any(it.formula != '')) {
			grid_fill_series(seeds.map(it.text), mode == .series)
		} else { GridFillSeries{} }
		for step in first .. last + 1 {
			at := fill.coordinate(lane, step)
			if grid.fill_has_data(at.row, at.col) {
				return error(tr(.table_transfer_occupied))
			}
			index := step - start
			seed := seeds[(index % size + size) % size]
			mut formula := ''
			mut value := seed.text
			if seed.formula != '' && mode in [.automatic, .formulas] {
				shift := GridTransfer{source: TableCellRange{seed.at, seed.at}, target: at, copy: true}
				formula = shift.formula(seed.formula, grid.spec) or { return error(tr(.table_fill_reference)) }
			} else if series.kind != .repeat {
				value = series.value(index)!
			}
			changes << GridFillValue{at: at, text: value, formula: formula}
		}
	}
	return changes
}

fn (fill GridFill) coordinate(lane int, step int) TableCoordinate {
	return if fill.rows { TableCoordinate{step, fill.source.left() + lane} }
		else { TableCoordinate{fill.source.top() + lane, step} }
}

fn (g Grid) filled(changes []GridFillValue) !Grid {
	mut next := Grid{ ...g, cells: g.cells.map(it.clone()), spec: GridSpec{...g.spec, formulas: g.spec.formulas.clone()} }
	for change in changes {
		at := change.at
		next.cells[at.row][at.col] = change.text
		if change.formula != '' { next.spec.formulas[grid_address(at.row, at.col)] = change.formula }
	}
	if !next.spec.valid() { return error(tr(.table_fill_boundary)) }
	return next
}

enum GridFillKind {
	repeat
	number
	date
	numbered_id
}

struct GridFillSeries {
	kind GridFillKind
	start f64
	step f64
	prefix string
	width int
}

fn (s GridFillSeries) value(index int) !string {
	value := s.start + s.step * index
	if math.is_nan(value) || math.is_inf(value, 0) { return error(tr(.table_fill_sequence_limit)) }
	match s.kind {
		.number { return '${value:.14g}' }
		.date {
			if value < time.days_from_unix_epoch(1, 1, 1) || value > time.days_from_unix_epoch(9999, 12, 31) { return error(tr(.table_fill_sequence_limit)) }
			return grid_fill_date_text(time.date_from_days_after_unix_epoch(int(value)))
		}
		.numbered_id {
			if value < 0 { return error(tr(.table_fill_sequence_limit)) }
			digits := i64(value).str()
			return s.prefix + '0'.repeat(math.max(0, s.width - digits.len)) + digits
		}
		else { return '' }
	}
}

fn grid_fill_series(values []string, single ...bool) GridFillSeries {
	if values.len == 0 || (values.len == 1 && !(single[0] or { false })) { return GridFillSeries{} }
	for kind in [GridFillKind.date, .numbered_id, .number] {
		if series := grid_fill_series_for(values, kind) { return series }
	}
	return GridFillSeries{}
}

fn grid_fill_series_for(values []string, kind GridFillKind) ?GridFillSeries {
	mut numbers := []f64{cap: values.len}
	mut prefix := ''
	mut width := 0
	for i, raw in values {
		match kind {
			.number { numbers << grid_number(raw)? }
			.date { numbers << f64(grid_fill_date(raw)?) }
			.numbered_id {
				head, digits := grid_fill_numbered_id(raw)?
				if i == 0 {
					prefix = head
					width = digits.len
				}
				if head != prefix { return none }
				numbers << f64(digits.int())
			}
			else { return none }
		}
	}
	step := if numbers.len == 1 { 1.0 } else { numbers[1] - numbers[0] }
	if step == 0 || math.is_inf(step, 0) { return none }
	for i in 2 .. numbers.len {
		if math.abs(numbers[i] - numbers[i - 1] - step) > math.abs(step) * 1e-9 { return none }
	}
	return GridFillSeries{kind: kind, start: numbers[0], step: step, prefix: prefix, width: width}
}

fn grid_fill_date(raw string) ?int {
	value := raw.replace('\\-', '-')
	if value.len != 10 || value[4] != `-` || value[7] != `-`
		|| !value.replace('-', '').bytes().all(it.is_digit()) { return none }
	date := time.parse_iso8601(value + 'T00:00:00Z') or { return none }
	days := date.days_from_unix_epoch()
	if date.year <= 0 || grid_fill_date_text(time.date_from_days_after_unix_epoch(days)) != value { return none }
	return days
}

fn grid_fill_date_text(date time.Time) string {
	return '${date.year:04}-${date.month:02}-${date.day:02}'
}

fn grid_fill_numbered_id(raw string) ?(string, string) {
	mut at := raw.len
	for at > 0 && raw[at - 1].is_digit() { at-- }
	if at == raw.len || raw.len - at > 9 { return none }
	if at == 0 {
		if raw.len < 2 || raw[0] != `0` { return none }
	} else if grid_number(raw) != none {
		return none
	}
	return raw[..at], raw[at..]
}
