module main

struct GridFormulaIssue {
	cell      string
	function  string
	reference string
	detail    string
}

fn (issue GridFormulaIssue) msg() string {
	mut parts := []string{}
	for text in [issue.cell, issue.function, issue.detail] {
		if text != '' { parts << text }
	}
	return parts.join(' · ')
}

fn (issue GridFormulaIssue) code() int {
	return 1
}

fn grid_issue_context(err IError, cell string, function string, reference string) GridFormulaIssue {
	issue := if err is GridFormulaIssue { err } else { GridFormulaIssue{ detail: err.msg() } }
	return GridFormulaIssue{
		...issue
		cell:      if issue.cell == '' { cell } else { issue.cell }
		function:  if issue.function == '' && issue.cell == '' { function } else { issue.function }
		reference: if issue.reference == '' { reference } else { issue.reference }
	}
}

struct GridFormulaFailure {
	source        string
	position      int
	issue         GridFormulaIssue
	draft_cell    string
	draft_formula string
}

struct GridFormulaReference {
	first string
	last  string
}

fn (ref GridFormulaReference) label() string {
	return if ref.last == '' { ref.first } else { ref.first + ':' + ref.last }
}

fn (ref GridFormulaReference) contains(row int, col int) bool {
	r, c := grid_coords(ref.first) or { return false }
	if ref.last == '' { return r == row && c == col }
	last_row, last_col := grid_coords(ref.last) or { return false }
	return row >= r && row <= last_row && col >= c && col <= last_col
}

// The diagnostic view is read-only. Read A1 tokens and ranges with the same
// token rules as evaluation, without resolving cells or invoking functions.
fn grid_formula_references(formula string) []GridFormulaReference {
	mut p := GridParser{ text: grid_formula_expression(formula) }
	mut seen := map[string]bool{}
	mut refs := []GridFormulaReference{}
	for p.i < p.text.len {
		first := p.token()
		if first == '' {
			p.i++
			continue
		}
		if p.i < p.text.len && p.text[p.i] == `(` { continue }
		grid_coords(first) or { continue }
		last := if p.take(`:`) { p.token() } else { '' }
		if last != '' { grid_coords(last) or { continue } }
		ref := GridFormulaReference{first, last}
		label := ref.label()
		if label !in seen {
			seen[label] = true
			refs << ref
		}
	}
	return refs
}

fn (g &Grid) formula_dependents(address string) []string {
	row, col := grid_coords(address) or { return [] }
	mut dependents := []string{}
	for cell, formula in g.spec.formulas {
		if grid_formula_references(formula).any(it.contains(row, col)) {
			dependents << cell
		}
	}
	dependents.sort()
	return dependents
}

fn (app &Desktop) active_grid_failure() ?GridFormulaFailure {
	failure := app.grid_failure?
	if app.mode != .edit || app.review.tracking || app.source != failure.source { return none }
	return failure
}

fn (mut app Desktop) remember_grid_failure(position int, issue GridFormulaIssue, draft_cell string, draft_formula string) {
	app.grid_failure = GridFormulaFailure{
		source:        app.source
		position:      position
		issue:         issue
		draft_cell:    draft_cell
		draft_formula: draft_formula
	}
	app.set_status(.formula_failed, issue.msg().all_before('\n').limit(200))
}

fn (mut app Desktop) record_grid_refresh_failure(position int, err IError) {
	if err is GridFormulaIssue {
		app.remember_grid_failure(position, err, '', '')
		$if macos {
			(unsafe { desktop }).install_menus()
		}
	}
}
