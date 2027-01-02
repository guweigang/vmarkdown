module main

import os
import json2
import ui

// Never deserialize grants from a script or an Agent response.
struct DataGrant {
	id        string
	path      string
	version   string
	operation string
	key       string
	raw       string
}

fn (app &Desktop) data_grant(version string, operation string) !DataGrant {
	s := app.data_inspector
	if operation !in data_operations || review_digest(app.source) != version || !app.editing_surface() || app.review.tracking || app.review.draft != none || app.preview_source != app.source || app.visual.pending_lines > 0 || visual_has_marked_text() || s.pending_refresh != none || s.form != none || s.designer != none {
		return error(agent_text('请结束当前预览或编辑后重试', 'Finish the current preview or edit first'))
	}
	if operation == 'generate' {
		d := MarkdownHost{}.document_data(app.source)!
		_ := d.template_form(app.id, app.path, app.package_layout())!
		return DataGrant{ id: app.id, path: app.path, version: version, operation: operation }
	}
	key := app.connection_path()
	raw := connection_raw(key) or { return error(agent_text('当前文稿没有可用的本机连接，请先从模板生成并保留连接。', 'Generate a document with a local connection first.')) }
	return DataGrant{ id: app.id, path: app.path, version: version, operation: operation, key: key, raw: raw }
}

fn (mut window DesktopWindow) request_data(version string, operation string, caller string) !string {
	app := window.current()
	grant := app.data_grant(version, operation)!
	cancelled := agent_text('已取消，未修改文稿。', 'Cancelled. Document unchanged.')
	mut file := ''
	if operation in ['check', 'refresh'] {
		link := json2.decode[DataConnection](grant.raw)!
		if !ui.confirm(caller + agent_text(' · 允许读取已连接文件？', ' · Read linked file?'), link.file_path + '\n' + agent_text('仅在本机预览，不向调用方提供文件内容。', 'Local preview only. No file contents returned to caller.')) {
			return cancelled
		}
	} else {
		paths := ui.open_file_dialog(
			title:   caller + ' · ' + data_operation_label(operation)
			filters: [ui.FileDialogFilter{ name: 'Excel, CSV, JSON', extensions: [
				'xlsx',
				'csv',
				'json',
			] }]
		)
		chosen := paths[0] or { return cancelled }
		file = os.real_path(chosen)
	}
	return window.preview_granted_data(grant, file)
}

fn data_operation_label(op string) string {
	return match op {
		'generate' { agent_text('选择模板填报数据', 'Choose data for template') }
		'compare' { agent_text('选择文件进行比较', 'Choose file to compare') }
		else { agent_text('选择新的数据来源', 'Choose new data source') }
	}
}

fn (mut window DesktopWindow) preview_granted_data(grant DataGrant, file string) !string {
	mut app := window.current()
	op := grant.operation
	if app.id != grant.id || app.path != grant.path || (file == '') != (op in ['check', 'refresh']) || app.data_grant(grant.version, op)! != grant {
		return error(tr(.review_changed))
	}
	app.sidebar_offsets[int(SidebarTab.properties)] = 0
	if op == 'generate' {
		window.form_action('open')!
		f := app.data_inspector.form or { return error(tr(.review_changed)) }
		window.attach_source(f, file) or {
			app.data_inspector.form = none
			return err
		}
		return agent_text('请核对字段映射并预览，再另存新文稿。', 'Review the mapping and preview before saving a new document.')
	}
	plan := refresh_from_raw(grant.key, app.source, file, grant.raw)!
	d := MarkdownHost{}.document_data(app.source)!
	if !app.sidebar_visible || app.sidebar_tab != .properties || !app.inspect_document || app.inspect_paper_page != 2 {
		window.inspect_action('data')!
	}
	mut state := app.data_inspector
	state.snapshot = d
	state.link_key = ''
	state.new_field = false
	state.pending_refresh = DataRefresh{ ...plan, inspect_only: op in ['check', 'compare'] }
	ui.refresh()
	if plan.before == plan.after {
		return agent_text('映射后的文稿内容没有变化。', 'No mapped content changes.')
	}
	removed := plan.diff.filter(it[0] == '−').len
	added := plan.diff.filter(it[0] == '+').len
	return agent_text('比较完成，移除 ${removed} 行、新增 ${added} 行。请在数据检查器核对，尚未修改文稿。', 'Compared: −${removed} / +${added} lines. Review in Data. Nothing applied.')
}
