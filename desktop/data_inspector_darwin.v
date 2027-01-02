module main

import ui

const data_kinds = ['text', 'number', 'money']

fn (mut p ObjectPanel) data_input(id string, title string, value string) {
	style := ui.TextStyle{ size: 13, color: p.theme.foreground }
	input := ui.text_field(id, title, value, ui.rect(12, p.y, p.w, 32), ui.BoxStyle{ bg: p.theme.background, radius: 7 }, style, 0)
	p.items << ui.Element{ ...input, enabled: !p.locked, accessibility_label: title, tooltip: title }
	p.y += 39
}

fn (mut p ObjectPanel) data_panel(app &Desktop) {
	mut state := unsafe { app.data_inspector }
	mut refresh := true
	if snap := state.snapshot { refresh = snap.source != app.source }
	if refresh {
		data := MarkdownHost{}.document_data(app.source) or {
			p.value('状态', 'Status', p.name('数据定义冲突', 'Check data definitions'))
			return
		}
		state.pending_refresh=none
 state.designer = none
		state.form = none
		state.snapshot = data
		state.link_key = ''
		state.value = ''
		state.name = ''
		state.new_field = false
	}
	d := state.snapshot or { return }
	mut names := d.index.variables.keys()
	names.sort()
	if state.selected !in names { state.selected = names[0] or { '' } }
	if form := state.form {
		if !p.locked && form.matches(app) {
			p.template_panel(d, form)
			return
		}
		state.form = none
	}
	if designer := state.designer {
		if !p.locked {
			p.designer_panel(d, designer)
			return
		}
	}
	if !p.locked && p.connection_panel(app) {return}
 if !p.locked && names.len > 0 {
		p.row(['inspector:form:open', 'inspector:design:open'], ['填写模板…', '设计模板'], [
			'Fill template…',
			'Design template',
		], -1)
	}
	p.heading('文稿变量', 'Document variables')
	for name in names {
		selected := state.selected == name && !state.new_field
		title := d.index.variables[name].text
		color := if selected { p.theme.primary } else { p.theme.foreground }
		bg := if selected { p.theme.background } else { p.theme.muted }
		id := 'inspector:data:pick:' + name
		btn := ui.button(id, name, ui.rect(12, p.y, p.w * 0.55, 31), ui.BoxStyle{ bg: bg, radius: 7 }, ui.TextStyle{ size: 13, color: color, bold: selected, align: .left })
		p.items << ui.Element{ ...btn, tooltip: name, accessibility_label: name }
		p.items << ui.with_tooltip(ui.label('', title, ui.rect(16 + p.w * 0.55, p.y, p.w * 0.45 - 8, 31), ui.TextStyle{ size: 13, bold: selected, color: color, align: .right }), title)
		p.y += 34
	}
	if state.new_field || names.len == 0 {
		if p.locked { return }
		p.data_input('inspector:data:name', p.name('变量名，如 price', 'Name, e.g. price'), state.name)
		p.choices('data:kind', ['文本', '数字', '金额'], ['Text', 'Number', 'Money'], state.kind)
		p.data_input('inspector:data:value', p.name('初始值', 'Initial value'), state.value)
		p.row(['inspector:data:create'], ['创建变量'], ['Create variable'], 0)
		return
	}
	if !p.locked { p.action('inspector:data:new', '＋  新建变量', '＋  New variable') }
	name := state.selected
	kind := data_kinds.index(d.schema.types[name] or { 'text' })
	labels := if p.zh { ['文本', '数字', '金额'] } else { ['Text', 'Number', 'Money'] }
	p.heading('当前变量', 'Selected variable')
	p.value(labels[kind], labels[kind], name)
	if !p.locked {
		p.data_input('inspector:data:value', p.name('变量值', 'Value'), if state.value == '' {
			d.index.variables[name].text
		} else {
			state.value
		})
		p.row(['inspector:data:apply'], ['应用更改'], ['Apply changes'], 0)
	}
	p.heading('联动内容', 'Linked content')
	key := name + ':' + p.zh.str()
	if state.link_key != key {
		state.links = d.inspect_links(name, p.zh) or {
			p.value('冲突', 'Conflict', p.name('请核对绑定内容', 'Check linked content'))
			if !p.locked {
				p.action('inspector:data:unlink', '解除绑定并保留内容', 'Unlink and keep values')
			}
			return
		}
		state.link_key = key
	}
	rows := state.links
	for row in rows { p.value(row[0], row[0], row[1]) }
	if rows.len == 0 { p.value('状态', 'Status', p.name('尚未绑定', 'Not linked')) }
	if !p.locked {
		p.y += 6
		p.row(['inspector:data:bind'], ['绑定所选文字或单元格'], ['Link selection or cell'], -1)
		if d.schema.targets.any(it.name == name) {
			p.action('inspector:data:unlink', '解除绑定并保留内容', 'Unlink and keep values')
		}
	}
}

fn (app &Desktop) selected_data_target(d &DocumentData, name string, mut edits []VisualChange) !DataTarget {
	value := d.index.variables[name].text
	mut a := byte_offset(app.source, app.editor_selection.anchor)
	mut b := app.source_caret()
	if a > b { a, b = b, a }
	if sel := app.rendered_selection() {
		blocks := app.preview.visual_blocks
		first := block_at_rendered(blocks, sel.start, sel.start + 1) or { return data_conflict() }
		a = blocks[first].source_position_after_boundary(sel.start)
		if sel.end > blocks[first].range.end { return data_conflict() }
		b = blocks[first].source_position(sel.end)
	}
	if cell := visual_table_cell(app.source, a) {
		g := read_grid(app.source, a, cell)!
		if cell.row <= 0 || cell.column <= 0 || g.cells[cell.row][cell.column] != value {
			return data_conflict()
		}
		mut table := ''
		for key, t in d.index.tables {
			if a >= t.start && a < t.end {
				table = key
				break
			}
		}
		if table == '' {
			if app.source[..g.start].trim_space().all_after_last('\n').starts_with('<!-- vmd-table:') {
				return data_conflict()
			}
			mut i := 1
			for app.source.contains('dataTable' + i.str()) { i++ }
			table = 'dataTable' + i.str()
			edits << VisualChange{g.start, g.start, '<!-- vmd-table:' + table + ' -->' + g.nl + g.nl}
		}
		return DataTarget{ name: name, table: table, row: g.cells[cell.row][0], column: g.cells[0][cell.column] }
	}
	for para in d.paragraphs {
		if a >= para.start && b <= para.end && b > a && app.source[a..b] == value {
			return DataTarget{ name: name, before: app.source[para.start..a], after: app.source[b..para.end] }
		}
	}
	return error('请选择与变量值相同的正文或表格数据格 / Select matching text or a data cell')
}

fn (mut app Desktop) update_data(action string) ! {
	mut state := app.data_inspector
	if !app.inspect_document || app.inspect_paper_page != 2 || app.sidebar_tab != .properties || !app.sidebar_visible {
		return
	}
	mut d := state.snapshot or { return }
	d.schema.types = d.schema.types.clone()
	d.schema.targets = d.schema.targets.clone()
	if d.source != app.source { return error(tr(.review_changed)) }
	if action.starts_with('pick:') {
		state.selected = action.all_after('pick:')
		state.new_field = false
		state.value = ''
		ui.refresh()
		return
	}
	if !app.editing_surface() || app.review.tracking || app.review.draft != none || app.preview_source != app.source || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return
	}
	if action == 'new' {
		state.new_field = true
		state.name = ''
		state.value = ''
		ui.refresh()
		return
	}
	if action.starts_with('kind:') {
		state.kind = action.all_after(':').int()
		ui.refresh()
		return
	}
	if action == 'value' {
		state.value = ui.text('inspector:data:value')
		return
	}
	if action == 'name' {
		state.name = ui.text('inspector:data:name')
		return
	}
	mut name := state.selected
	mut edits := []VisualChange{}
	match action {
		'create' {
			name = ui.text('inspector:data:name').trim_space()
			if !binding_name(name) || name in d.index.variables {
				return error('请使用唯一的英文变量名 / Use a unique identifier')
			}
			kind := data_kinds[state.kind] or { return data_conflict() }
			value := ui.text('inspector:data:value')
			check_data_value(kind, value)!
			d.schema.types[name] = kind
			nl := markdown_newline(app.source, 0)
			edits << d.schema_change(nl + nl + '<!-- vmd-var:' + name + '=' + value + ' -->')!
		}
		'apply' {
			edits = d.changes({
				name: ui.text('inspector:data:value')
			})!
		}
		'bind' {
			target := app.selected_data_target(d, name, mut edits)!
			if target in d.schema.targets { return }
			d.schema.targets << target
			edits << d.schema_change('')!
		}
		'unlink' {
			d.schema.targets = d.schema.targets.filter(it.name != name)
			edits << d.schema_change('')!
		}
		else { return }
	}
	if edits.len == 0 { return }
	next, caret := structure_edits(app.source, app.source_caret(), edits)!
	if next.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	check := MarkdownHost{}.document_data(next)!
	if name !in check.index.variables || (action != 'apply' && check.schema != d.schema) {
		return data_conflict()
	}
	check.validate_targets(if action == 'bind' { check.index.variables.keys() } else { [name] })!
	app.commit_data_source(next, caret, name)!
}

fn (mut app Desktop) commit_data_source(next string, caret int, name string) ! {
	mut state := app.data_inspector
	preview := app.edit_preview(next)!
	state.selected = name
	app.visual.selection = VisualSelection{}
	app.table_axis_selection = none
	// No second asynchronous recalculation, even if the caret is in an unrelated table.
	previous := app.grid_applying
	app.grid_applying = true
	app.accept_visual_source(next, preview, caret)
	app.grid_applying = previous
	app.sync_visual_editor_text()
	app.refresh_visual_at_scroll()
	ui.refresh()
}
