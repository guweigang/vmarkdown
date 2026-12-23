module main

enum GridFormulaParameter {
	number
	range
}

// Missing cells retain their position so adapters can reconstruct the rectangle.
struct GridFormulaRange {
	rows  int
	cols  int
	cells []?f64
}

type GridFormulaArgument = GridFormulaRange | f64

struct GridFormulaFunction {
	parameters []GridFormulaParameter
	external   bool
	evaluate   fn ([]GridFormulaArgument) !f64 @[required]
}

const grid_range_parameters = [GridFormulaParameter.range]
const grid_builtin_functions = {
	'SUM':     GridFormulaFunction{ parameters: grid_range_parameters, evaluate: grid_sum }
	'AVERAGE': GridFormulaFunction{ parameters: grid_range_parameters, evaluate: grid_average }
	'MIN':     GridFormulaFunction{ parameters: grid_range_parameters, evaluate: grid_min }
	'MAX':     GridFormulaFunction{ parameters: grid_range_parameters, evaluate: grid_max }
	'COUNT':   GridFormulaFunction{ parameters: grid_range_parameters, evaluate: grid_count }
}

fn grid_sum(args []GridFormulaArgument) !f64 {
	range := args[0] as GridFormulaRange
	mut total := 0.0
	for cell in range.cells {
		if n := cell { total += n }
	}
	return total
}

fn grid_average(args []GridFormulaArgument) !f64 {
	count := grid_count(args)!
	if count == 0 { return error('没有数值 / No numbers') }
	return grid_sum(args)! / count
}

fn grid_min(args []GridFormulaArgument) !f64 {
	range := args[0] as GridFormulaRange
	mut result := ?f64(none)
	for cell in range.cells {
		if n := cell {
			if previous := result {
				if n < previous { result = n }
			} else {
				result = n
			}
		}
	}
	return result or { 0.0 }
}

fn grid_max(args []GridFormulaArgument) !f64 {
	range := args[0] as GridFormulaRange
	mut result := ?f64(none)
	for cell in range.cells {
		if n := cell {
			if previous := result {
				if n > previous { result = n }
			} else {
				result = n
			}
		}
	}
	return result or { 0.0 }
}

fn grid_count(args []GridFormulaArgument) !f64 {
	range := args[0] as GridFormulaRange
	mut count := 0
	for cell in range.cells {
		if cell != none { count++ }
	}
	return f64(count)
}
