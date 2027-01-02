module main

import os
import rand
import ui

fn (f &TemplateForm) matches(app &Desktop) bool {
	return f.id == app.id && f.path == app.path && f.source == app.source && f.layout == app.package_layout()
}

fn (f &TemplateForm) input_id(key string) string {
	return 'inspector:form:field:' + f.id + ':' + f.epoch.str() + ':' + key
}

fn (mut p ObjectPanel) template_panel(d &DocumentData, f &TemplateForm) {
	if mapping := f.mapped {
		p.source_panel(d, f, mapping)
		return
	}
	if result := f.preview {
		p.heading('生成预览', 'Preview')
		if link := f.connection { p.value('本机连接', 'Linked', os.file_name(link.file_path)) }
		for key in f.fields {
			old := d.index.variables[key].text
			title := d.design.fields[key].title(key)
			p.value(title, title, if old == f.values[key] {
				old
			} else {
				old + ' → ' + f.values[key]
			})
		}
		if result.decisions.len > 0 {
			p.heading('段落与明细', 'Paragraphs and rows')
			for pair in result.decisions {
				title := match pair[0] {
					'+' { p.name('保留', 'Keep') }
					'−' { p.name('隐藏', 'Omit') }
					else { pair[0] }
				}
				p.value(title, title, pair[1])
			}
		}
		if result.results.len > 0 {
			p.heading('公式重算', 'Recalculated formulas')
			for row in result.results { p.value(row[0], row[0], row[1]) }
		}
		p.heading('新文稿 · 保留原件', 'New copy · Original unchanged')
		p.value('不复制', 'Excluded', p.name('审阅、历史、宏', 'Reviews, history, macros'))
		p.row(['inspector:form:save'], ['生成新文稿…'], ['Save new MDocX…'], 0)
		if f.connection != none {
			p.action('inspector:form:edit', '返回修改并取消连接', 'Edit without link')
		} else {
			p.action('inspector:form:edit', '返回修改', 'Back to fields')
		}
	} else {
		p.row(['inspector:form:source'], ['从文件填报…'], ['Fill from file…'], -1)
		p.heading('填写模板', 'Fill template')
		for key in f.fields {
			kind := data_kinds.index(d.schema.types[key] or { 'text' })
			labels := if p.zh {
				['文本', '数字', '金额']
			} else {
				['Text', 'Number', 'Money']
			}
			field := d.design.fields[key]
			title := field.title(key)
			type_name := if field.optional {
				p.name('选填', 'Optional')
			} else {
				if field.mode == 1 {
					p.name('日期 *', 'Date *')
				} else if field.mode == 2 {
					p.name('单选 *', 'Choice *')
				} else {
					labels[kind] + ' *'
				}
			}
			p.value(type_name, type_name, title)
			if field.hint != '' { p.value('说明', 'Hint', field.hint) }
			if field.low != '' || field.high != '' {
				p.value('范围', 'Range', field.low + ' – ' + field.high)
			}
			if field.mode == 2 {
				for j, opt in field.options {
					p.row(['inspector:form:choice:' + key + ':' + j.str()], [opt], [opt], if f.values[key] == opt {
						0
					} else {
						-1
					})
				}
			} else {
				p.data_input(f.input_id(key), if field.mode == 1 { 'YYYY-MM-DD' } else { title }, f.values[key])
			}
		}
		if d.design.repeat_row.table != '' {
			p.heading('新增明细', 'Additional rows')
			for i, row in f.rows {
				if f.rows.len > 1 { p.value('明细', 'Row', (i + 1).str()) }
				for col in f.input_cols {
					p.design_box_row(f.row_id(i, col), d.design.repeat_row.headers[col], row[col])
				}
				p.action('inspector:form:delete:' + i.str(), '删除明细 ' + (i + 1).str(), 'Remove row ' + (i + 1).str())
			}
			p.row(['inspector:form:add'], ['＋ 添加明细'], ['＋ Add row'], -1)
		}
		p.y += 6
		p.row(['inspector:form:preview'], ['预览结果'], ['Preview results'], 0)
		p.action('inspector:form:reset', '恢复模板默认值', 'Reset to defaults')
	}
	p.action('inspector:form:cancel', '取消', 'Cancel')
}

fn (mut window DesktopWindow) form_action(action string) ! {
	mut app := window.current()
	if !app.editing_surface() || app.review.tracking || app.review.draft != none || app.preview_source != app.source || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return error(tr(.review_save_first))
	}
	mut state := app.data_inspector
	if action == 'open' {
		if !app.sidebar_visible || app.sidebar_tab != .properties || !app.inspect_document || app.inspect_paper_page != 2 {
			window.inspect_action('data')!
		}
		d := MarkdownHost{}.document_data(app.source)!
		state.snapshot = d
		state.link_key = ''
		state.designer = none
		state.form = d.template_form(app.id, app.path, app.package_layout())!
		ui.refresh()
		return
	}
	if !app.sidebar_visible || app.sidebar_tab != .properties || !app.inspect_document || app.inspect_paper_page != 2 {
		return
	}
	mut f := state.form or { return }
	if !f.matches(app) { return error(tr(.review_changed)) }
	d := state.snapshot or { return }
	if action == 'source' || action.starts_with('map:') {
		window.source_action(action)!
		return
	}
	if f.mapped != none { return }
	if action.starts_with('field:') {
		key := action.all_after_last(':')
		if key in f.values && f.input_id(key) == 'inspector:form:' + action && f.preview == none {
			f.values[key] = ui.text(f.input_id(key))
			state.form = f
		}
		return
	}
	if action.starts_with('row:') {
		parts := action.split(':')
		if parts.len == 5 {
			i, c := parts[3].int(), parts[4].int()
			if i >= 0 && i < f.rows.len && c >= 0 && c < f.rows[i].len && 'inspector:form:' + action == f.row_id(i, c) {
				f.rows[i][c] = ui.text(f.row_id(i, c))
				state.form = f
			}
		}
		return
	}
	if action in ['preview', 'add'] || action.starts_with('delete:') || action.starts_with('choice:') {
		if f.preview != none { return }
		f.capture_inputs(d)
		if action == 'add' {
			if f.rows.len >= 50 { return error('最多 50 条 / Maximum 50 rows') }
			if f.input_cols.len == 0 { return data_conflict() }
			f.rows << []string{len: d.design.repeat_row.headers.len}
		} else if action.starts_with('delete:') {
			i := action.all_after_last(':').int()
			if i < 0 || i >= f.rows.len { return }
			f.rows.delete(i)
			f.epoch++
		} else if action.starts_with('choice:') {
			key := action.split(':')[1] or { return }
			f.values[key] = d.design.fields[key].options[action.all_after_last(':').int()] or { return }
		}
		state.form = f
		if action != 'preview' {
			ui.refresh()
			return
		}
	}
	match action {
		'cancel' { state.form = none }
		'reset' {
			epoch := f.epoch
			for key in f.fields { ui.set_text(f.input_id(key), d.initial_value(key)) }
			f = d.template_form(app.id, app.path, app.package_layout())!
			f.epoch = epoch + 1
			state.form = f
		}
		'preview' {
			f.values = d.normalized(f.values)!
			f.preview = d.filled_preview(f.values, f.rows)!
			state.form = f
		}
		'edit' {
			f.connection = none
			f.preview = none
			f.epoch++
			state.form = f
		}
		'save' {
			if f.preview == none { return }
			zh := window.preferences.chinese()
			name := app.title().all_before_last('.') + if zh {
				'-新文稿.mdocx'
			} else {
				'-Generated.mdocx'
			}
			paths := ui.save_file_dialog(
				title:    if zh { '生成新文稿' } else { 'Generate Document' }
				filename: name
				filters:  [ui.FileDialogFilter{ name: 'MarkDocX', extensions: ['mdocx'] }]
			)
			dest := paths[0] or { return }
			window.save_template_result(f, dest)!
		}
		else { return }
	}
	ui.refresh()
}

fn (mut window DesktopWindow) save_template_result(f TemplateForm, path string) ! {
	if path == '' { return }
	mut app := window.current()
	if !f.matches(app) || !app.editing_surface() || app.review.tracking || app.review.draft != none || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return error(tr(.review_changed))
	}
	current := app.data_inspector.form or { return error(tr(.review_changed)) }
	confirmed := current.preview or { return error(tr(.review_changed)) }
	result := f.preview or { return error(tr(.review_changed)) }
	if confirmed.text != result.text { return error(tr(.review_changed)) }
	dest := if native_path(path) { path } else { path + '.mdocx' }
	if os.exists(dest) || os.is_link(dest) || window.documents.any(it.path == dest) {
		return error('请使用新文件名 / Choose a new filename')
	}
	if window.documents.len >= desktop_tab_limit { return error(tr(.document_tab_limit)) }
	mut book := package_native(result.text, f.path, f.layout, [], [])!
	if window.open_text_bytes() + book.text.len > desktop_open_text_bytes {
		return error(tr(.document_buffer_limit))
	}
	book.history_id = rand.uuid_v4()
	data := book.encode()!
	copy := native_decode(data)!
	model := MarkdownHost{}.document_data(copy.text)!
	model.validate_targets(f.fields)!
	mut linked := ''
	if link := current.connection {
		canonical := package_native(f.source, f.path, f.layout, [], [])!
		saved := DataConnection{ ...link, template_text: canonical.text, bases: [copy.text] }
		initial := saved.generate(read_fill_source(saved.file_path)!)!
		if initial != copy.text { return error(tr(.review_changed)) }
		linked = connection_key(os.join_path(os.real_path(os.dir(dest)), os.file_name(dest)), book.history_id)
		os.mkdir_all(os.dir(linked), mode: 0o700)!
		create_new_desktop_document(linked, saved.updated(saved.file_path, copy.text)!)!
	}
	create_new_desktop_document(dest, data.bytestr()) or {
		if linked != '' { os.rm(linked) or {} }
		return err
	}
	window.open_tab(dest)!
	app.data_inspector.form = none
	window.restore_active()
	ui.refresh()
}

fn (f &TemplateForm) row_id(row int, col int) string {
	return 'inspector:form:row:' + f.id + ':' + f.epoch.str() + ':' + row.str() + ':' + col.str()
}

fn (mut p ObjectPanel) design_box_row(id string, title string, value string) {
	p.items << ui.label('', title, ui.rect(13, p.y, p.w - 2, 21), ui.TextStyle{ size: 12, color: p.theme.muted_foreground })
	p.y += 23
	p.data_input(id, title, value)
}
