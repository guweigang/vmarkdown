module main

import math
import os
import time
import ui
import vmarkdown

const about_changelog = $embed_file('../CHANGELOG.md').to_string()
const about_logo_name = 'markdocx.png'

fn about_release_date(chinese bool) string {
	heading := '## [${vmarkdown.version}] - '
	start := (about_changelog.index(heading) or { return '' }) + heading.len
	end := about_changelog.index_after('\n', start) or { return '' }
	date := time.parse_iso8601(about_changelog[start..end].trim_space() + 'T00:00:00Z') or {
		return ''
	}
	return if chinese {
		'发布于 ${date.year} 年 ${date.month} 月 ${date.day} 日'
	} else {
		'Released ' + date.custom_format('MMM D, YYYY')
	}
}

fn about_logo_path() string {
	executable_dir := os.dir(os.executable())
	packaged := if desktop_uses_appkit {
		os.join_path(os.dir(executable_dir), 'Resources', about_logo_name)
	} else {
		os.join_path(executable_dir, about_logo_name)
	}
	return if os.is_file(packaged) {
		packaged
	} else {
		os.join_path(@VMODROOT, 'assets', about_logo_name)
	}
}

fn (window &DesktopWindow) about_view(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	// The brand image includes transparent padding around the icon.
	scale := math.min(1.0, math.max(0.6, (frame.height - 76) / 300))
	top := math.max(54.0, (frame.height - 300 * scale) / 2)
	width := frame.width - 48
	logo := 156 * scale
	wordmark := ui.TextStyle{ size: 49 * scale, bold: true, color: theme.foreground }
	wordmark_width := ui.measure_text_width(app_name, wordmark) + 12
	brand_left := (frame.width - logo - wordmark_width) / 2
	date := about_release_date(window.preferences.chinese())
	mut back := ui.rect(20, 16, 88, 30)
	$if macos {
		back = ui.rect(document_navigation_x(), C.vmd_document_toolbar_inset(ui.native_window_handle()) +
			(header_height - 30) / 2, 88, 30)
	}
	mut content := [
		navigation_back_button('about-back', tr(.about_back), tr(.about_back), back, theme),
		ui.image('about-logo', about_logo_path(), ui.rect(brand_left, top, logo, logo)),
		ui.label('about-wordmark', app_name,
			ui.rect(brand_left + logo, top + 42 * scale, wordmark_width, 72 * scale), wordmark),
		ui.label('about-version', tr(.about_version) + ' ' + vmarkdown.version,
			ui.rect(24, top + 170 * scale, width, 30 * scale),
			ui.TextStyle{ size: 19, bold: true, align: .center, color: theme.foreground }),
	]
	if date != '' {
		content << ui.label('about-release', date, ui.rect(24, top + 206 * scale, width, 23 * scale),
			ui.TextStyle{ size: 14, align: .center, color: theme.muted_foreground })
	}
	content << ui.label('about-powered', 'Powered by vlang & ui',
		ui.rect(24, top + (if date == '' { 206.0 } else { 238.0 }) * scale, width, 22 * scale),
		ui.TextStyle{ size: 14, align: .center, color: theme.muted_foreground })
	content << ui.label('about-copyright', '© Bullsoft.org',
		ui.rect(24, top + 273 * scale, width, 25 * scale),
		ui.TextStyle{ size: 14, align: .center, color: theme.muted_foreground })
	return ui.view('about-page', frame, ui.BoxStyle{ bg: theme.background }, content)
}

fn (mut window DesktopWindow) handle_about_action(action string) bool {
	if action == 'about' {
		if !window.about_open {
			mut app := window.current()
			app.capture_view()
			window.about_open = true
			ui.refresh()
		}
		return true
	}
	if !window.about_open {
		return false
	}
	if action.starts_with('appearance:') || action.starts_with('language:') {
		return window.handle_preferences(action)
	}
	app := window.current()
	if action.starts_with('pointer:') || action == app.visual_id() || action == app.editor_text_id() {
		return true
	}
	window.about_open = false
	window.restore_active()
	return action == 'about-back'
}
