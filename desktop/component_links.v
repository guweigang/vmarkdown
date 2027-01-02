module main

import ui
import vmarkdown

struct ComponentLinks {
	blocks   map[int]BindingBlock
	active   string
	editable bool
	zh       bool
}

struct BindingBlock {
 builtin bool
	start   int
	refs    []string
	targets map[string]bool
}

struct BindingTable {
	anchor int
	start  int
	end    int
	rows   int
	cols   int
}

struct BindingIndex {
mut:
	tables    map[string]BindingTable
	variables map[string]VisualChange
	blocks    map[int]BindingBlock
}

fn (idx BindingIndex) valid_address(target string) bool {
	t := idx.tables[target.all_before('.')] or { return false }
	r, c := grid_coords(target.all_after('.')) or { return false }
	return target.contains('.') && r < t.rows && c < t.cols
}

// Match by fence key and occurrence, including repeated, identical dashboards.
fn binding_index(source string, inputs []ui.TextViewCodeBlock, views map[string]vmarkdown.BlockView) !BindingIndex {
	doc := MarkdownHost{}.structure(source)!
	return binding_index_from(source,doc,inputs,views)
}

fn binding_index_from(source string,doc vmarkdown.Document,inputs []ui.TextViewCodeBlock,views map[string]vmarkdown.BlockView) !BindingIndex {
	mut result := BindingIndex{}
	mut seen := map[string]int{}
	mut pending := ''
	mut offsets := map[string][]int{}
	for node in doc.children {
		if node is vmarkdown.RawHtmlBlockNode {
			raw := node.html.trim_space()
			if raw.starts_with(grid_prefix) { continue }
			pending = ''
			if !binding_marker(raw) { continue }
			if raw.starts_with('<!-- vmd-table:') {
				pending = raw[15..raw.len - 3].trim_space()
				seen['t' + pending]++
			} else {
				name := raw[13..].all_before('=').trim_space()
				seen['v' + name]++
				if !node.span.is_valid() { continue }
				value := raw.all_after('=')[..raw.all_after('=').len - 3].trim_space()
				at := node.span.start + raw.all_before('=').len + 1
				end := node.span.start + raw.len - 3
				if end + 3 > source.len || source[node.span.start..node.span.start + raw.len] != raw {
					continue
				}
				first := end - source[at..end].trim_left(' \t').len
				result.variables[name] = VisualChange{first, first + value.len, value}
			}
			continue
		}
		name := pending
		pending = ''
		if node is vmarkdown.CodeBlockNode {
			input := vmarkdown.block_input(node.lang, node.content)
			if input.key() in views && node.span.is_valid() {
				first := input.content.trim_space().all_before('\n').trim_space()
				if first == '' || node.span.end > source.len { continue }
				relative := source[node.span.start..node.span.end].index(first) or { continue }
				offsets[input.key()] << node.span.start + relative
			}
		}
		if name == '' { continue }
		if node is vmarkdown.TableNode {
			if node.head.len == 0 || node.head[0].cells.len == 0 { continue }
			anchor := node.head[0].cells[0].span.start
			if anchor < 0 || !node.span.is_valid() { continue }
			result.tables[name] = BindingTable{anchor, node.span.start, node.span.end, node.head.len + node.body.len, node.columns}
		}
	}
	for k, count in seen {
		if count > 1 {
			if k[0] == `t` { result.tables.delete(k[1..]) } else { result.variables.delete(k[1..]) }
		}
	}
	mut ordinal := map[string]int{}
	for block in inputs {
		input := vmarkdown.block_input(block.lang, block.code)
		key := input.key()
		view := views[key] or { continue }
		refs := binding_refs(input.content) or { continue }
		if refs.len == 0 || view.typ != 'composition' { continue }
		n := ordinal[key]
		ordinal[key]++
		start := offsets[key][n] or { continue }
		mut targets := map[string]bool{}
		for node in view.nodes {
			for target in node.sources {
				if ('@table ' + target.all_before('.') in refs || '@cell ' + target in refs) && result.valid_address(target) {
					targets[target] = true
				}
			}
		}
		result.blocks[block.index] = BindingBlock{block.lang=='mdx-chart',start, refs, targets}
	}
	return result
}

fn (app &Desktop) component_links() ComponentLinks {
	$if macos {
		if app.binding_index.blocks.len == 0 || app.source != app.block_source || app.mode != .edit || app.review.tracking {
			return ComponentLinks{}
		}
		mut active := ''
		if _, r, c := app.inspected_grid() {
			pos := byte_offset(app.source, app.editor_selection.caret)
			for name, t in app.binding_index.tables {
				if pos >= t.start && pos < t.end {
					active = name + '.' + grid_address(r, c)
					break
				}
			}
		}
		return ComponentLinks{app.binding_index.blocks, active, !app.read_only, (unsafe { desktop }).preferences.chinese()}
	}
	return ComponentLinks{}
}

struct BindingForm {
	refs   []string
	tables []string
	vars   map[string]string
}

struct BindingUpdates {
	refs []string
	vars map[string]string
}

fn (idx BindingIndex) form(index int) !BindingForm {
	block := idx.blocks[index] or { return error('Missing dashboard') }
	mut tables := idx.tables.keys()
	tables.sort()
	mut vars := map[string]string{}
	for name, change in idx.variables { vars[name] = change.text }
	return BindingForm{block.refs, tables, vars}
}

fn (idx BindingIndex) changes(source string, index int, updates BindingUpdates) ![]VisualChange {
	block := idx.blocks[index] or { return error('Missing dashboard') }
	if updates.refs.len != block.refs.len { return error('Invalid bindings') }
	mut edits := []VisualChange{}
	mut pos := block.start
	mut unique := map[string]bool{}
	for i, ref in block.refs {
		if pos >= source.len { return error('Missing declaration') }
		end := visual_table_line_end(source, pos)
		if source[pos..end].trim_space() != ref { return error('Binding changed') }
		next := updates.refs[i]
		kind := ref.all_before(' ')
		name := next.all_after(' ')
		if next.all_before(' ') != kind || next in unique || (kind == '@table' && name !in idx.tables) || (kind == '@var' && name !in idx.variables) || (kind == '@cell' && !idx.valid_address(name)) {
			return error('请检查数据源或单元格地址 / Check binding or cell address')
		}
		unique[next] = true
		if ref != next { edits << VisualChange{pos, end, next} }
		pos = end + 1
		if end < source.len && source[end] == 13 { pos++ }
	}
	mut changed:=map[string]string{}
	for key, value in updates.vars {
		before := idx.variables[key] or { return error('Missing variable') }
		if value == before.text { continue }
		if '@var ' + key !in unique || value.len > 1024 || value.contains('--') || value.bytes().any(it < 32) || value != value.trim_space() {
			return error('无效变量 / Invalid variable')
		}
		changed[key]=value
	}
	if changed.len>0 {
		if source.contains(data_prefix) {
			d:=MarkdownHost{}.document_data(source)!
			edits<<d.changes(changed)!
			next,_:=structure_edits(source,0,edits)!
			check:=MarkdownHost{}.document_data(next)!
			check.validate_targets(changed.keys())!
		} else {
			for key,value in changed {
				before:=idx.variables[key]
				edits<<VisualChange{before.start,before.end,value}
			}
		}
	}
	return edits
}
