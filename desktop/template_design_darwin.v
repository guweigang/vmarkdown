module main

import ui
import os
import rand

const clause_ops = ['=', '≠', '>', '≥', '<', '≤']

fn template_directory() string {
	return os.join_path(os.dir(desktop_plugin_directory()), 'Templates')
}

fn personal_templates() ![]string {
	dir := template_directory()
	if !os.exists(dir) { return []string{} }
	mut files := os.ls(dir)!.filter(native_path(it) && !it.starts_with('.') && !os.is_link(os.join_path(dir, it)))
	files.sort()
	return files
}

fn (mut p ObjectPanel) design_box(key string, cn string, en string, value string) {
	title := p.name(cn, en)
	p.items << ui.label('', title, ui.rect(13, p.y, p.w - 2, 21), ui.TextStyle{ size: 12, color: p.theme.muted_foreground })
	p.y += 23
	p.data_input('inspector:design:input:' + key, title, value)
}

fn (mut p ObjectPanel) designer_panel(d &DocumentData, s TemplateDesigner) {
	p.choices('design:page', ['字段', '条件', '明细', '模板库'], ['Field', 'Rules', 'Rows',
		'Library'], s.page)
	key := s.key
	f := d.design.fields[key]
	kind := d.schema.types[key] or { 'text' }
	match s.page {
		0 {
			p.heading('字段属性 · ' + key, 'Field · ' + key)
			p.design_box('label', '显示名称', 'Label', f.label)
			p.design_box('hint', '填写说明', 'Instructions', f.hint)
			p.design_box('initial', '默认值', 'Default', d.initial_value(key))
			p.choices('design:required', ['必填', '选填'], [
				'Required',
				'Optional',
			], if s.optional { 1 } else { 0 })
			if s.optional {
				p.value('留空时', 'If blank', p.name('使用默认值', 'Use default'))
			}
			if kind == 'text' {
				p.choices('design:mode', ['文本', '日期', '单选'], ['Text', 'Date', 'Choice'], s.mode)
				if s.mode == 2 {
					p.design_box('options', '选项 · 逗号分隔', 'Comma-separated options', f.options.join(', '))
				}
				if s.mode == 1 { p.value('格式', 'Format', 'YYYY-MM-DD') }
			} else {
				p.design_box('low', '最小值 · 可空', 'Minimum (optional)', f.low)
				p.design_box('high', '最大值 · 可空', 'Maximum (optional)', f.high)
			}
			p.row(['inspector:design:save'], ['保存字段属性'], ['Save field'], 0)
		}
		1 {
			p.heading('满足条件时保留当前段落', 'Keep current paragraph if')
			p.value('字段', 'Field', f.title(key))
			ops := clause_ops[..if kind == 'text' { 2 } else { 6 }]
			p.choices('design:op', ops, ops, s.op)
			p.data_input('inspector:design:input:test', p.name('比较值', 'Compare with'), '')
			p.row(['inspector:design:clause'], ['为光标所在段落添加条件'], ['Add to current paragraph'], 0)
			for i, c in d.design.clauses {
				p.value('保留条件', 'Keep if', c.key + ' ' + (clause_ops[c.op] or { '?' }) + ' ' + c.test)
				p.value('段落', 'Text', c.body)
				p.action('inspector:design:remove:' + i.str(), '移除条件', 'Remove condition')
			}
		}
		2 {
			p.heading('重复明细', 'Repeating rows')
			p.value('操作', 'Select', p.name('点选表格中的样例行', 'Click a sample row'))
			p.row(['inspector:design:repeat'], ['使用光标所在行'], ['Use current row'], 0)
			r := d.design.repeat_row
			if r.table != '' {
				p.value('表格', 'Table', r.table)
				p.value('样例行', 'Sample', r.key)
				p.value('列', 'Columns', r.headers.join(' · '))
				p.action('inspector:design:clear', '移除重复规则', 'Remove rule')
			}
		}
		else {
			p.heading('存储当前文稿为模板', 'Save current document')
			p.data_input('inspector:design:input:file', p.name('模板名称', 'Template name'), '')
			p.row(['inspector:design:store'], ['存入个人模板库'], ['Save to library'], 0)
			p.heading('个人模板库', 'Personal templates')
			for i, file in s.files {
				title := file.all_before_last('.')
				p.row(['inspector:design:use:' + i.str()], [title], [title], -1)
			}
			p.action('inspector:design:finder', '在访达中显示', 'Show in Finder')
		}
	}
	p.action('inspector:design:back', '返回文稿数据', 'Back to document data')
}

fn design_text(key string) string {
	return ui.text('inspector:design:input:' + key).trim_space()
}

fn (mut window DesktopWindow) open_personal_template(path string) ! {
	_, book := native_read(path)!
	d := MarkdownHost{}.document_data(book.text)!
	d.template_form('', path, book.layout)!
	mut previous := window.current()
	previous.capture_view()
	window.open_tab(path)!
	window.restore_active()
	mut active := window.current()
	active.switch_mode(.edit)
	window.form_action('open')!
}

fn (mut window DesktopWindow) design_action(action string) ! {
	mut app := window.current()
	if action == 'library' {
		os.mkdir_all(template_directory())!
		paths := ui.open_file_dialog(
			title:     if window.preferences.chinese() {
				'个人模板库'
			} else {
				'Personal Templates'
			}
			directory: template_directory()
			filters:   [ui.FileDialogFilter{ name: 'MarkDocX', extensions: ['mdocx'] }]
		)
		if paths.len > 0 { window.open_personal_template(paths[0])! }
		return
	}
	if action.starts_with('input:') { return }
	if !app.editing_surface() || app.review.tracking || app.review.draft != none || app.preview_source != app.source || app.visual.pending_lines > 0 || visual_has_marked_text() || !app.sidebar_visible || app.sidebar_tab != .properties || !app.inspect_document || app.inspect_paper_page != 2 {
		return
	}
	mut state := app.data_inspector
	d := state.snapshot or { return }
	if d.source != app.source { return error(tr(.review_changed)) }
	key := state.selected
	if key !in d.index.variables { return data_conflict() }
	if action == 'open' {
		field := d.design.fields[key]
		state.designer = TemplateDesigner{ key: key, mode: field.mode, optional: field.optional }
		ui.refresh()
		return
	}
	mut s := state.designer or { return }
	if action == 'back' {
		state.designer = none
		ui.refresh()
		return
	}
	n := action.all_after_last(':').int()
	mut spec := TemplateDesign{ fields: d.design.fields.clone(), clauses: d.design.clauses.clone(), repeat_row: d.design.repeat_row }
	mut edits := []VisualChange{}
	match action.all_before(':') {
		'page', 'mode', 'op', 'required', 'store', 'use', 'finder' {
			match action.all_before(':') {
				'page' { s.page = n }
				'mode' { s.mode = n }
				'op' { s.op = n }
				'required' { s.optional = n == 1 }
				'finder' {
					os.mkdir_all(template_directory())!
					reveal_workspace_index_in_finder(template_directory())
				}
				'use' {
					file := s.files[n] or { return }
					window.open_personal_template(os.join_path(template_directory(), file))!
					return
				}
				'store' {
					title := design_text('file')
					if title == '' || title.starts_with('.') || title.contains_any('/\\:\r\n') || title.len > 150 {
						return error('请检查模板名称 / Invalid template name')
					}
					f := d.template_form(app.id, app.path, app.package_layout())!
					d.template_preview(f.values)!
					mut book := package_native(app.source, app.path, app.package_layout(), [], [])!
					book.history_id = rand.uuid_v4()
					raw := book.encode()!
					copy := native_decode(raw)!
					check := MarkdownHost{}.document_data(copy.text)!
					check.template_preview(f.values)!
					os.mkdir_all(template_directory())!
					dest := os.join_path(template_directory(), title + '.mdocx')
					if os.exists(dest) || os.is_link(dest) {
						return error('模板已存在 / Template already exists')
					}
					create_new_desktop_document(dest, raw.bytestr())!
					ui.set_text('inspector:design:input:file', '')
				}
				else {}
			}
			if s.page == 3 { s.files = personal_templates()! }
			state.designer = s
			ui.refresh()
			return
		}
		'save' {
			mut opts := []string{}
			if s.mode == 2 {
				for o in design_text('options').replace('，', ',').split(',') {
					opts << o.trim_space()
				}
			}
			field := TemplateField{design_text('label'), design_text('hint'), design_text('initial'), s.optional, s.mode, opts, design_text('low'), design_text('high')}
			v := if field.initial == '' { d.index.variables[key].text } else { field.initial }
			field.validate(d.schema.types[key] or { 'text' }, v)!
			spec.fields[key] = field
		}
		'clause' {
			at := app.source_caret()
			for para in d.paragraphs {
				if at < para.start || at > para.end { continue }
				d.condition_target(para.text)!
				if spec.clauses.any(it.body == para.text) { return data_conflict() }
				c := TemplateClause{key, s.op, design_text('test'), para.text}
				d.applies(c, {
					key: d.index.variables[key].text
				})!
				spec.clauses << c
				break
			}
			if spec.clauses.len == d.design.clauses.len {
				return error('请将光标放在普通段落中 / Click a paragraph')
			}
		}
		'remove' {
			if n < 0 || n >= spec.clauses.len { return }
			spec.clauses.delete(n)
		}
		'clear' { spec.repeat_row = TemplateRepeat{} }
		'repeat' {
			at := app.source_caret()
			cell := visual_table_cell(app.source, at) or { return error('请点选表格数据行 / Click a data row') }
			g := read_grid(app.source, at, cell)!
			if cell.row <= 0 || g.spec.spans.len > 0 || cell.row >= g.cells.len {
				return data_conflict()
			}
			mut name := ''
			for k, t in d.index.tables {
				if at >= t.start && at < t.end {
					name = k
					break
				}
			}
			if name == '' {
				if app.source[..g.start].trim_space().all_after_last('\n').starts_with('<!-- vmd-table:') {
					return data_conflict()
				}
				mut i := 1
				for app.source.contains('dataTable' + i.str()) { i++ }
				name = 'dataTable' + i.str()
				edits << VisualChange{g.start, g.start, '<!-- vmd-table:' + name + ' -->' + g.nl + g.nl}
			}
			spec.repeat_row = TemplateRepeat{name, cell.row, g.cells[0], g.cells[cell.row][0]}
		}
		else { return }
	}
	edits << d.design_edit(spec)!
	next, caret := structure_edits(app.source, app.source_caret(), edits)!
	if next.len > desktop_document_bytes { return data_conflict() }
	check := MarkdownHost{}.document_data(next)!
	if check.design != spec { return data_conflict() }
	if action == 'repeat' { check.repeat_grid()! }
	app.commit_data_source(next, caret, key)!
}
