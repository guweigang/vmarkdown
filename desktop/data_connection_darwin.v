module main

import json2
import os
import ui
import vmarkdown

fn connection_key(path string, id string) string {
	if !native_path(path) || id == '' { return '' }
	return os.join_path(os.dir(desktop_plugin_directory()), 'DataLinks', review_digest(path + '\x00' + id) + '.json')
}

fn (app &Desktop) connection_path() string {
	if app.history_key == '' { return '' }
	return connection_key(os.real_path(app.path), app.history_key)
}

fn (mut p ObjectPanel) connection_panel(app &Desktop) bool {
	key := app.connection_path()
	if key == '' || !os.is_file(key) { return false }
	p.heading('本机数据连接', 'Local data source')
	if plan := app.data_inspector.pending_refresh {
		if plan.key == key && plan.before == app.source {
			if plan.disconnect {
				p.value('断开后', 'Disconnect', p.name('保留文稿内容', 'Keep document'))
				p.action('inspector:refresh:remove', '确认断开连接', 'Confirm disconnect')
			} else {
				p.value('来源', 'Source', os.file_name(plan.path))
				if plan.before == plan.after {
					p.value('状态', 'Status', p.name('数据已是最新', 'Up to date'))
				} else {
					p.heading('刷新预览 · 图表随表格更新', 'Preview · Charts follow tables')
					if plan.diff.len == 0 {
						p.value('变化', 'Change', p.name('顺序或元数据', 'Order or metadata'))
					}
					for row in plan.diff {
						if row[0] !in ['−', '+'] {
							p.value(row[0], row[0], row[1])
							continue
						}
						dark := p.theme.foreground > p.theme.background
						color := if row[0] == '−' {
							if dark { u32(0xf0a19f) } else { u32(0x9b4c49) }
						} else {
							if dark { u32(0x9cd3ae) } else { u32(0x2d7051) }
						}
						p.items << ui.label('', row[0], ui.rect(13, p.y, 16, 17), ui.TextStyle{ size: 13, bold: true, color: color })
						text := review_card_text(row[1], 32, p.y, p.w - 22, ui.TextStyle{ size: 12, color: p.theme.foreground })
						p.items << text
						p.y += text.frame.height + 9
					}
				}
				if !plan.inspect_only && (plan.before != plan.after || plan.updated != plan.raw) {
					p.row(['inspector:refresh:apply'], ['确认刷新'], ['Apply refresh'], 0)
				}
			}
			p.action('inspector:refresh:cancel', '返回', 'Back')
			return true
		}
	}
	p.row(['inspector:refresh:preview', 'inspector:refresh:choose'], ['刷新数据', '更换来源…'], [
		'Refresh',
		'Change file…',
	], -1)
	p.action('inspector:refresh:disconnect', '断开连接…', 'Disconnect…')
	return false
}

fn refresh_plan(key string, source string, path string) !DataRefresh {
	return refresh_from_raw(key, source, path, connection_raw(key)!)
}

fn connection_raw(key string) !string {
	if key == '' || !os.is_file(key) || os.is_link(key) || os.file_size(key) > 16777216 { return data_conflict() }
	return os.read_file(key)
}

fn refresh_from_raw(key string, source string, path string, raw string) !DataRefresh {
	link := json2.decode[DataConnection](raw)!
	file := if path == '' { link.file_path } else { path }
	if !os.is_file(file) || os.real_path(file) != file {
		return error('来源不可用，请更换来源 / Select the source file again')
	}
	generated := link.generate(read_fill_source(file)!)!
	after := link.merged(source, generated)!
	if after.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	return DataRefresh{ key: key, raw: raw, path: file, before: source, after: after, updated: link.updated(file, generated)!, diff: refresh_diff(source, after)! }
}

fn (mut window DesktopWindow) refresh_action(action string) ! {
	mut app := window.current()
	mut state := app.data_inspector
	key := app.connection_path()
	if key == '' || !app.editing_surface() || app.review.tracking || app.review.draft != none || app.preview_source != app.source || app.visual.pending_lines > 0 || visual_has_marked_text() || !app.sidebar_visible || app.sidebar_tab != .properties || !app.inspect_document || app.inspect_paper_page != 2 || state.form != none || state.designer != none {
		return error(tr(.review_changed))
	}
	match action {
		'preview', 'choose' {
			mut path := ''
			if action == 'choose' {
				paths := ui.open_file_dialog(
					title:   if window.preferences.chinese() {
						'更换数据来源'
					} else {
						'Change source'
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
				chosen := paths[0] or { return }
				if window.current().id != app.id { return error(tr(.review_changed)) }
				path = os.real_path(chosen)
			}
			state.pending_refresh = refresh_plan(key, app.source, path)!
		}
		'cancel' { state.pending_refresh = none }
		'disconnect' {
			state.pending_refresh = DataRefresh{ key: key, before: app.source, disconnect: true }
		}
		'remove', 'apply' {
			plan := state.pending_refresh or { return error(tr(.review_changed)) }
			state.pending_refresh = none
			if plan.inspect_only || plan.key != key || plan.before != app.source || plan.disconnect != (action == 'remove') {
				return error(tr(.review_changed))
			}
			if plan.disconnect {
				os.rm(key)!
			} else {
				fresh := refresh_plan(key, app.source, plan.path)!
				if fresh.raw != plan.raw || fresh.updated != plan.updated || fresh.after != plan.after {
					return error('数据已变化，请重新预览 / Preview the changed data again')
				}
				if plan.updated != plan.raw {
					vmarkdown.replace_file_bytes_if_unchanged(key, plan.raw.bytes(), plan.updated.bytes())!
				}
				if plan.after != plan.before {
					app.commit_data_source(plan.after, 0, state.selected)!
				}
			}
		}
		else { return }
	}
	ui.refresh()
}
