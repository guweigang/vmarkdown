module main

import json2
import math

struct DesktopFormulaDeclaration {
	name       string   @[required]
	parameters []string @[required]
}

fn (decl DesktopFormulaDeclaration) signature() ![]GridFormulaParameter {
	name := decl.name
	if name.len == 0 || name.len > 48 || name[0] < `A` || name[0] > `Z`
		|| !name.bytes().all((it >= `A` && it <= `Z`) || it.is_digit() || it == `_`)
		|| name in grid_builtin_functions {
		return error('无效或保留的函数名 / Invalid or reserved function name: ' + name)
	}
	if decl.parameters.len > 8 { return error('最多 8 个参数 / At most 8 formula parameters') }
	return decl.parameters.map(match it {
		'number' { GridFormulaParameter.number }
		'range' { GridFormulaParameter.range }
		else { return error('未知参数类型 / Unknown formula parameter type: ' + it) }
	})
}

fn grid_has_external_calls(formulas map[string]string) bool {
	return grid_external_call_names(formulas).len > 0
}

fn grid_external_call_names(formulas map[string]string) map[string]bool {
	mut names := map[string]bool{}
	for _, formula in formulas {
		mut p := GridParser{ text: formula.to_upper().replace(' ', '') }
		for p.i < p.text.len {
			token := p.token()
			if token == '' {
				p.i++
			} else if p.i < p.text.len && p.text[p.i] == `(` && token !in grid_builtin_functions {
				names[token] = true
			}
		}
	}
	return names
}

fn grid_formula_json(args []GridFormulaArgument) !string {
	mut input := []json2.Any{cap: args.len}
	for arg in args {
		match arg {
			f64 {
				if math.is_nan(arg) || math.is_inf(arg, 0) {
					return error('Expected a finite number')
				}
				input << json2.Any(arg)
			}
			GridFormulaRange {
				if arg.cells.len > 10000 {
					return error('范围超过 10000 格 / Formula range exceeds 10000 cells')
				}
				cells := arg.cells.map(if n := it { json2.Any(n) } else { json2.Any(json2.null) })
				input << json2.Any({
					'rows':  json2.Any(arg.rows)
					'cols':  json2.Any(arg.cols)
					'cells': json2.Any(cells)
				})
			}
		}
	}
	return json2.encode(input)
}

fn check_formula_conflict(manifest DesktopPluginManifest, installed []InstalledDesktopPlugin) ! {
	decl := manifest.functions[0] or { return }
	for plugin in installed {
		if plugin.manifest.id != manifest.id && plugin.manifest.functions.any(it.name == decl.name) {
			return error('函数名已安装 / Function already installed: ' + decl.name)
		}
	}
}

struct GridCalculationJob {
	grid       Grid
	position   int
	batch      ?TableBatchPaste
	draft_cell string
	draft_formula string
	lines      []TableSourceLine
	automatic  bool
	row        int
	col        int
	tab        string
	source     string
	saved      string
	path       string
	generation u64
}
