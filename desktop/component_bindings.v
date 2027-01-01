module main

import vmarkdown
import json2

struct BoundTable {
	rows     [][]string
	formulas map[string]string
}

struct BoundCell {
	value   string
	formula string
}

fn binding_marker(body string) bool {
	if !body.ends_with('-->') || body.contains('\n') { return false }
	if body.starts_with('<!-- vmd-table:') {
		return binding_name(body[15..body.len - 3].trim_space())
	}
	if body.starts_with('<!-- vmd-var:') && body.contains('=') {
		return binding_name(body[13..body.len - 3].all_before('=').trim_space())
	}
	return false
}

struct ComponentBindings {
mut:
	cells  map[string]BoundCell
	tables map[string]BoundTable
	vars   map[string]string
}

struct BoundInput {
	name     string
	content  string
	bindings ComponentBindings
}

fn binding_name(s string) bool {
	return s.len > 0 && s.len <= 48 && s[0].is_letter() && s.bytes().all(it.is_alnum() || it in [
		`_`,
		`-`,
	])
}

fn binding_refs(content string) ![]string {
	mut refs := []string{}
	for line in content.trim_space().split_into_lines() {
		if !line.starts_with('@table ') && !line.starts_with('@var ') && !line.starts_with('@cell ') {
			break
		}
		ref := line.trim_space()
		name := ref.all_after(' ')
		if ref.starts_with('@cell ') {
			_, _ = grid_coords(name.all_after('.'))!
			if !name.contains('.') || !binding_name(name.all_before('.')) {
				return error('Invalid cell')
			}
		} else if !binding_name(name) {
			return error('Invalid binding')
		}
		if refs.len >= 16 || ref in refs { return error('Duplicate or excessive bindings') }
		refs << ref
	}
	return refs
}

// Resolve top-level declarations only. Fenced examples cannot shadow a real table.
fn component_sources(source string, wanted map[string]bool) !ComponentBindings {
	doc := MarkdownHost{}.structure(source)!
	mut result := ComponentBindings{}
	mut seen := map[string]int{}
	mut pending := ''
	mut budget := 8192
	for node in doc.children {
		if node is vmarkdown.RawHtmlBlockNode {
			raw := node.html.trim_space()
			if raw.starts_with(grid_prefix) { continue }
			pending = ''
			if !binding_marker(raw) { continue }
			if raw.starts_with('<!-- vmd-var:') && raw.contains('=') {
				pair := raw[13..raw.len - 3].trim_space()
				name := pair.all_before('=').trim_space()
				key := '@var ' + name
				if key !in wanted { continue }
				seen[key]++
				value := pair.all_after('=').trim_space()
				if value.len <= 1024 { result.vars[name] = value }
			} else if raw.starts_with('<!-- vmd-table:') {
				pending = raw[15..raw.len - 3].trim_space()
				seen['@table ' + pending]++
			}
			continue
		}
		name := pending
		pending = ''
		if name == '' || '@table ' + name !in wanted { continue }
		if node is vmarkdown.TableNode {
			mut rows := node.head.clone()
			rows << node.body
			if rows.len * node.columns > budget || rows.len == 0 || rows[0].cells.len == 0 {
				continue
			}
			pos := rows[0].cells[0].span.start
			if pos < 0 || pos >= source.len { continue }
			mut g := read_grid(source, pos, VisualTableCell{ rows: rows, columns: node.columns }) or { continue }
			if grid_has_external_calls(g.spec.formulas) || g.end - g.start > 65536 { continue }
			budget -= rows.len * node.columns
			g.calculate() or { continue }
			result.tables[name] = BoundTable{g.cells, g.spec.formulas}
		}
	}
	for key, count in seen {
		if count < 2 { continue }
		name := key.all_after(' ')
		if key.starts_with('@var ') { result.vars.delete(name) } else { result.tables.delete(name) }
	}
	return result
}

fn bound_payload(inputs []vmarkdown.BlockInput, sources ComponentBindings) string {
	mut parts := []string{}
	mut size := 0
	for input in inputs {
		refs := binding_refs(input.content) or {
			parts << 'null'
			continue
		}
		mut bindings := ComponentBindings{}
		for ref in refs {
			name := ref.all_after(' ').trim_space()
			if ref.starts_with('@cell ') {
				addr := name.all_after('.')
				r, c := grid_coords(addr) or { continue }
				table := sources.tables[name.all_before('.')] or { continue }
				row := table.rows[r] or { continue }
				value := row[c] or { continue }
				bindings.cells[name] = BoundCell{value, table.formulas[addr] or { '' }}
			} else if ref.starts_with('@table ') {
				if table := sources.tables[name] { bindings.tables[name] = table }
			} else if value := sources.vars[name] {
				bindings.vars[name] = value
			}
		}
		if bindings.cells.len + bindings.tables.len + bindings.vars.len != refs.len {
			parts << 'null'
			continue
		}
		part := json2.encode(BoundInput{input.name, input.content, bindings})
		size += part.len
		if size > 192 * 1024 { return '' }
		parts << part
	}
	return '[' + parts.join(',') + ']'
}
