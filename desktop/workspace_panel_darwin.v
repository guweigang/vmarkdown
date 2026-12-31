module main

import ui
import time

fn (app &Desktop) workspace_header(w f64, h f64, theme ui.ComponentTheme, zh bool) ui.Element {
	labels := if zh { ['审阅', 'AI 助手', '版本'] } else { ['Review', 'AI', 'Versions'] }
	ids := ['review:show', 'agent:show', 'chrome:versions']
	tabs := [SidebarTab.review, .agent, .versions]
	mut items := panel_segments('workspace-selection', ids, labels, tabs.index(app.sidebar_tab),
		ui.rect(9, (h - 30) / 2, w - 46, 30), theme)
	items << toolbar_icon_at('chrome:close', tr(.hide_sidebar), 'xmark', ui.rect(w - 33, (h - 28) / 2, 28, 28), 13, false, theme)
	return ui.view('sidebar-tab-header', ui.rect(1, 0, w, h), ui.BoxStyle{ bg: theme.muted, border_bottom: 1, border_color: theme.border }, items)
}

fn (mut app Desktop) refresh_versions() {
	app.version_error = ''
	app.version_rows.clear()
	if !native_path(app.path) || app.history_key == '' { return }
	app.version_rows = version_events(version_home(app.path, app.history_key)) or {
		app.version_error = err.msg()
		return
	}
}

fn (mut window DesktopWindow) inspect_version(action string) ! {
	mut app := window.current()
	if !app.sidebar_visible || app.sidebar_tab != .versions || !native_path(app.path) || visual_has_marked_text() {
		return
	}
	app.capture_view()
	if app.dirty() || app.visual.pending_lines > 0 || app.review.draft != none || app.review.tracking {
		return error(tr(.review_save_first))
	}
	e := app.version_rows.filter('version-diff:' + app.id + ':' + it.stamp.str() + ':' + it.kind + ':' + it.digest == action)[0] or { return error(tr(.review_changed)) }
	_, book := native_read(app.path)!
	if book.history_id != app.history_key || book.text != app.source || book.layout != app.package_layout() {
		return error(tr(.review_changed))
	}
	target := version_read(version_home(app.path, app.history_key), e)!
	diff := version_diff(book, target)!
	C.mdx_version_diff(('当前稿 → ' + version_title(e)).str, diff.str, false)
}

fn (app &Desktop) version_sidebar(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	zh := (unsafe { desktop }).preferences.chinese()
	mut p := ObjectPanel{ w: width - 24, theme: theme, zh: zh, y: 12 }
	native := native_path(app.path)
	blocked := app.review.tracking || app.review.draft != none || app.visual.pending_lines > 0
	p.heading('版本历史', 'Version History')
	mut note := p.name('选择记录，与当前已保存的文稿比较。', 'Select a version to compare with the saved document.')
	if !native {
		note = p.name('存储为 .mdocx 文稿后，分享和回传记录会显示在这里。', 'Save as .mdocx to track shared and returned copies.')
	} else if app.version_error != '' {
		note = app.version_error
	} else if app.dirty() || blocked {
		note = tr(.review_save_first)
	} else if app.version_rows.len == 0 {
		note = p.name('还没有版本记录。分享审阅副本后，这里会显示每轮分享与回传。', 'Share a review copy to start tracking versions.')
	}
	p.items << ui.with_tooltip(ui.label('', note, ui.rect(13, p.y, p.w - 2, 42), ui.TextStyle{ size: 12, lines: 2, color: theme.muted_foreground }), note)
	p.y += 50
	p = ObjectPanel{ ...p, locked: blocked || (native && app.dirty()) }
	if !native {
		p.row(['native-save'], [app.delivery_item('native-save', true).title], [app.delivery_item('native-save', false).title], -1)
	} else {
		if !app.read_only {
			p.row(['native-share', 'native-compare'], ['存储审阅副本…', '比较回传稿…'], [
				'Save Copy…',
				'Compare…',
			], -1)
		}
		p.row(['native-history'], [if app.read_only {
			'比较历史版本…'
		} else {
			'比较与恢复版本…'
		}], ['Version Manager…'], -1)
		p = ObjectPanel{ ...p, locked: false }
		p.items << toolbar_icon_at('chrome:refresh-versions', p.name('刷新记录', 'Refresh'), 'arrow.clockwise', ui.rect(width - 40, 8, 28, 28), 14, false, theme)
		if app.version_rows.len > 0 {
			p.heading('最近记录', 'Recent Activity')
			for i, e in app.version_rows {
				if i >= 30 { break }
				id := 'version-diff:' + app.id + ':' + e.stamp.str() + ':' + e.kind + ':' + e.digest
				label := e.kind + ' · ' + e.who
				btn := ui.button(id, label, ui.rect(12, p.y, p.w, 30), ui.BoxStyle{ bg: theme.background, radius: 7 }, ui.TextStyle{ size: 12, bold: true, color: theme.foreground, align: .center })
				p.items << ui.with_tooltip(ui.Element{ ...btn, enabled: !blocked && !app.dirty() }, version_title(e) + '\n' + e.summary)
				p.items << ui.label('', time.unix_milli(e.stamp).local().format_ss(), ui.rect(15, p.y + 31, p.w - 6, 22), ui.TextStyle{ size: 11, color: theme.muted_foreground })
				p.y += 61
			}
		}
	}
	return ui.scroll('versions-scroll', ui.rect(0, 0, width, height), theme.muted, p.items)
}
