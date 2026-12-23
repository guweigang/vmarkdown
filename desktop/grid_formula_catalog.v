module main

struct GridFormulaOption {
	name      string
	signature string
	example   string
	provider  string
}

struct GridFormulaCatalog {
	options     []GridFormulaOption
	unavailable []string
}

// A name shared by two installed files must never silently select a provider.
fn grid_formula_providers(plugins []InstalledDesktopPlugin) map[string]InstalledDesktopPlugin {
	mut providers := map[string]InstalledDesktopPlugin{}
	mut duplicates := map[string]bool{}
	for plugin in plugins {
		decl := plugin.manifest.functions[0] or { continue }
		if decl.name in providers || duplicates[decl.name] {
			providers.delete(decl.name)
			duplicates[decl.name] = true
		} else {
			providers[decl.name] = plugin
		}
	}
	return providers
}

fn grid_formula_catalog(grid &Grid, row int, col int, formula string, plugins []InstalledDesktopPlugin, chinese bool) GridFormulaCatalog {
	providers := grid_formula_providers(plugins)
	refs := grid_formula_example_cells(grid, row, col)
	mut options := []GridFormulaOption{cap: grid_builtin_functions.len + providers.len}
	mut names := grid_builtin_functions.keys()
	names.sort()
	for name in names {
		options << grid_formula_option(name, '', grid_builtin_functions[name].parameters, grid, refs, row, col, chinese)
	}
	names = providers.keys()
	names.sort()
	for name in names {
		plugin := providers[name]
		parameters := plugin.manifest.functions[0].signature() or { continue }
		options << grid_formula_option(name, plugin.manifest.name, parameters, grid, refs, row, col, chinese)
	}
	mut unavailable := grid_external_call_names({
		'draft': formula
	}).keys().filter(it !in providers)
	unavailable.sort()
	return GridFormulaCatalog{ options: options, unavailable: unavailable }
}

struct GridExampleCell {
	row int
	col int
}

fn grid_formula_example_cells(grid &Grid, row int, col int) []GridExampleCell {
	mut refs := []GridExampleCell{cap: 8}
	example_row := if row == 0 && grid.spec.rows > 1 { 1 } else { row }
	for c := col - 1; c >= 0 && refs.len < 8; c-- {
		if grid_formula_example_cell(grid, example_row, c, row, col) {
			refs << GridExampleCell{example_row, c}
		}
	}
	for c := col + 1; c < grid.spec.cols && refs.len < 8; c++ {
		if grid_formula_example_cell(grid, example_row, c, row, col) {
			refs << GridExampleCell{example_row, c}
		}
	}
	for r in (if grid.spec.rows > 1 { 1 } else { 0 }) .. grid.spec.rows {
		if refs.len >= 8 { break }
		if grid_formula_example_cell(grid, r, col, row, col) {
			refs << GridExampleCell{r, col}
		}
	}
	return refs
}

fn grid_formula_example_cell(grid &Grid, row int, col int, target_row int, target_col int) bool {
	return (row != target_row || col != target_col) && grid_address(row, col) !in grid.spec.formulas
		&& !grid.spec.spans.any(it.contains(row, col))
}

fn grid_formula_option(name string, provider string, parameters []GridFormulaParameter, grid &Grid, refs []GridExampleCell, row int, col int, chinese bool) GridFormulaOption {
	mut labels := []string{cap: parameters.len}
	mut args := []string{cap: parameters.len}
	mut scalar := 0
	for parameter in parameters {
		if parameter == .number {
			labels << if chinese { '数值' } else { 'number' }
			args << if ref := refs[scalar] { grid_address(ref.row, ref.col) } else { '0' }
			scalar++
		} else {
			labels << if chinese { '范围' } else { 'range' }
			if ref := refs[0] {
				mut last := ref.row
				for last + 1 < grid.spec.rows && last - ref.row < 7
					&& grid_formula_example_cell(grid, last + 1, ref.col, row, col) {
					last++
				}
				args << grid_address(ref.row, ref.col) + ':' + grid_address(last, ref.col)
			}
		}
	}
	return GridFormulaOption{
		name:      name
		signature: '${name}(${labels.join(', ')})'
		example:   if args.len == parameters.len { '=${name}(${args.join(', ')})' } else { '' }
		provider:  provider
	}
}
