module main

import os
import ui
import json2

fn C.vmd_fill_xlsx(&char) &char

fn read_fill_source(path string) !FillSource {
	if !os.is_file(path) || os.file_size(path) > 8388608 {
		return error('请选择不超过 8 MiB 的数据文件 / Choose a file up to 8 MiB')
	}
	name := os.file_name(path)
	match os.file_ext(name).to_lower() {
		'.xlsx' {
			raw := C.vmd_fill_xlsx(path.str)
			if isnil(raw) {
				return error('请检查 Excel 首张表及公式缓存 / Check first sheet and cached formulas')
			}
			cells := json2.decode[map[string]string](unsafe { cstring_to_vstring(raw) })!
			return fill_source(name, sparse_grid(cells)!)!
		}
		'.csv', '.json' { return fill_text_source(name, os.read_file(path)!)! }
		else { return error('请选择 XLSX、CSV 或 JSON / Choose XLSX, CSV or JSON') }
	}
}

fn (m &FillMapping) options(detail bool, zh bool) []string {
	mut opts := [if detail {
		if zh { '— 请选择列' } else { '— Select column' }
	} else {
		if zh { '— 保留表单值' } else { '— Keep value' }
	}]
	for i, h in m.file.headers { opts << '${i + 1}. ' + h }
	return opts
}

fn (mut p ObjectPanel) mapping_control(id string, title string, m &FillMapping, col int, detail bool) {
	options := m.options(detail, p.zh)
	label := ui.label('', title, ui.rect(12, p.y, 82, 28), ui.TextStyle{ size: 12, bold: true, color: p.theme.foreground })
	p.items << ui.with_tooltip(label, title)
	p.items << ui.dropdown('inspector:form:map:' + id, options[col + 1], options, ui.rect(95, p.y, p.w - 83, 28), ui.BoxStyle{ bg: p.theme.background, radius: 6 }, ui.TextStyle{ size: 12, color: p.theme.foreground })
	p.y += 31
	if col >= 0 {
		sample := m.file.rows[0][col]
		p.items << ui.with_tooltip(ui.label('', if sample == '' { '—' } else { sample }, ui.rect(100, p.y, p.w - 90, 17), ui.TextStyle{ size: 11, color: p.theme.muted_foreground }), sample)
		p.y += 20
	}
}

fn (mut p ObjectPanel) source_panel(d &DocumentData, f &TemplateForm, m &FillMapping) {
	p.heading('数据源 · ' + m.file.rows.len.str() + ' 条记录', 'Source · ' + m.file.rows.len.str() + ' records')
	p.value('文件', 'File', m.file.name)
	p.choices('form:map:remember', ['仅本次', '保留连接'], ['Once', 'Keep link'], if m.remember {
		1
	} else {
		0
	})
	if m.remember {
		p.value('范围', 'Scope', p.name('仅此 Mac · 手动刷新', 'This Mac · Manual'))
	}
	p.heading('文稿字段 · 首条样本', 'Fields · First record')
	for i, key in f.fields {
		p.mapping_control('field:' + i.str(), d.design.fields[key].title(key), m, m.fields[i], false)
	}
	if f.input_cols.len > 0 {
		p.heading('重复明细', 'Repeating rows')
		p.choices('form:map:mode', ['保留手填', '导入明细'], ['Keep rows', 'Import rows'], if m.details {
			1
		} else {
			0
		})
		if m.details {
			p.value('替换草稿', 'Replace', p.name('仅替换新增行', 'Added rows only'))
			for i, c in f.input_cols {
				p.mapping_control('col:' + i.str(), d.design.repeat_row.headers[c], m, m.columns[i], true)
			}
		}
	}
	p.y += 6
	p.row(['inspector:form:map:apply'], ['填报并预览'], ['Fill and preview'], 0)
	p.action('inspector:form:map:cancel', '取消并返回表单', 'Cancel and return')
}

fn (mut f TemplateForm) capture_inputs(d &DocumentData) {
	for key in f.fields {
		if d.design.fields[key].mode != 2 { f.values[key] = ui.text(f.input_id(key)) }
	}
	for i, _ in f.rows {
		for c in f.input_cols { f.rows[i][c] = ui.text(f.row_id(i, c)) }
	}
}

fn (mut window DesktopWindow) source_action(action string) ! {
	mut app := window.current()
	mut state := app.data_inspector
	mut f := state.form or { return }
	d := state.snapshot or { return }
	if f.preview != none || !f.matches(app) || d.source != app.source {
		return error(tr(.review_changed))
	}
	if action == 'source' {
		f.capture_inputs(d)
		paths := ui.open_file_dialog(
			title:   if window.preferences.chinese() {
				'选择填报数据'
			} else {
				'Select data file'
			}
			filters: [ui.FileDialogFilter{
				name:       'Excel, CSV, JSON'
				extensions: [
					'xlsx',
					'csv',
					'json',
				]
			}]
		)
		path := paths[0] or { return }
		window.attach_source(f, path)!
		return
	}
	mut m := f.mapped or { return }
	if action == 'map:cancel' {
		f.mapped = none
		f.epoch++
		state.form = f
		ui.refresh()
		return
	}
	zh := window.preferences.chinese()
	for i, _ in m.fields {
		title := ui.text('inspector:form:map:field:' + i.str())
		col := m.options(false, zh).index(title)
		if col < 0 { return data_conflict() }
		m.fields[i] = col - 1
	}
	if m.details {
		for i, _ in m.columns {
			title := ui.text('inspector:form:map:col:' + i.str())
			col := m.options(true, zh).index(title)
			if col < 0 { return data_conflict() }
			m.columns[i] = col - 1
		}
	}
	if action.starts_with('map:remember:') { m.remember = action.ends_with(':1') }
	if action.starts_with('map:mode:') { m.details = action.ends_with(':1') }
	f.mapped = m
	state.form = f
	if action == 'map:apply' { state.form = f.autofill(d, m)! }
	ui.refresh()
}

fn (mut window DesktopWindow) attach_source(f TemplateForm, path string) ! {
	mut app := window.current()
	if !f.matches(app) || !app.editing_surface() || app.review.tracking || app.review.draft != none || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return error(tr(.review_changed))
	}
	d := app.data_inspector.snapshot or { return error(tr(.review_changed)) }
	current := app.data_inspector.form or { return error(tr(.review_changed)) }
	if d.source != app.source || current.epoch != f.epoch || current.preview != none {
		return error(tr(.review_changed))
	}
	file := read_fill_source(path)!
	app.data_inspector.form = TemplateForm{ ...f, mapped: FillMapping{ ...f.mapping(d, file), path: os.real_path(path) } }
	ui.refresh()
}
