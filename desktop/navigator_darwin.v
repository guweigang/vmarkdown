module main

import ui
import math

fn (mut window DesktopWindow) navigate(kind DocumentNavigation) {
	mut app := window.current()
	if app.id == '' || visual_has_marked_text() || app.visual.pending_lines > 0 { return }
	bounds := ui.bounds()
	before := app.content_frame(bounds).width
	app.capture_view()
	app.navigation = kind
	if kind != .none {
		window.directory.shown = false
		if bounds.width < 850 && app.sidebar_visible {
			app.sidebar_visible = false
			app.compact_override = false
			app.compact_inspector = app.sidebar_tab == .properties
		}
	}
	app.fit_format_sidebar(bounds.width)
	if kind == .pages && (!app.paged || app.mode == .source) {
		window.change_sheet_view('paper:toggle')
	} else {
		app.reflow_document(before, app.content_frame(bounds).width)
	}
	window.install_menus()
	if kind == .pages { app.reveal_thumbnail(app.current_sheet()) }
	app.restore_navigation()
}

fn (app &Desktop) restore_navigation() {
	if app.navigation == .outline { ui.scroll_to_offset(outline_scroll_id, app.sidebar_offsets[0]) }
	if app.navigation == .pages { ui.scroll_to_offset(thumbnail_id, app.thumbnail_offset) }
}

fn (mut app Desktop) go_to_sheet(i int) {
	s := app.sheets
	if !app.paged || app.navigation != .pages || i < 0 || i >= s.count { return }
	app.nav_page = i
	app.reveal_thumbnail(i)
	frame := app.content_frame(ui.bounds())
	app.preview_y = math.min(math.max(0, s.origin(s.count - 1) + s.height + sheet_gap - frame.height), s.origin(i) - 12)
	ui.refresh()
	ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
	ui.scroll_to_horizontal_offset(ui.text_view_scroll_id(preview_id), math.max(0, s.column(i) + s.x - 12))
}

fn (mut app Desktop) sync_thumbnails() {
	if !app.paged { return }
	active := app.current_sheet()
	if app.nav_page == active { return }
	app.nav_page = active
	if app.navigation == .pages { app.reveal_thumbnail(active) }
	ui.request_refresh()
}

fn (mut app Desktop) reveal_thumbnail(active int) {
	h := app.panel_height(ui.bounds().height) - nav_header
	top := active * thumbnail_step
	if top < app.thumbnail_offset || top + thumbnail_step > app.thumbnail_offset + h {
		app.thumbnail_offset = math.min(math.max(0, app.sheets.count * thumbnail_step - h), math.max(0, top - (h - thumbnail_step) / 2))
		ui.scroll_to_offset(thumbnail_id, app.thumbnail_offset)
	}
}

fn (app &Desktop) compact_status(x f64, y f64, width f64, theme ui.ComponentTheme) ui.Element {
	window := unsafe { desktop }
	back := app.returns.len > 0 && app.mode != .source
	right := width - if back { 46.0 } else { 16.0 }
	modes := app.footer_modes(8, right - 56, theme)
	mut controls := [modes]
	if back {
		controls << toolbar_icon_at('back', tr(.back_to_reference), 'arrow.uturn.backward', ui.rect(width - 38, 3, 32, 32), 16, false, theme)
	}
	start := modes.frame.x + modes.frame.width + 8
	frame := ui.rect(start, 4, math.max(1, right - start), 30)
	style := ui.TextStyle{ size: 12, color: theme.muted_foreground, align: .right }
	if issue := app.active_grid_failure() {
		name := [issue.issue.cell, issue.issue.function].filter(it != '').join(' · ')
		controls << ui.with_tooltip(ui.button('grid:diagnostics', if name == '' {
			tr(.formula_diagnostics)
		} else {
			name
		}, frame, ui.BoxStyle{ transparent: true }, ui.TextStyle{ ...style, color: theme.danger }), issue.issue.msg())
	} else if window.search.show_index_activity(window.directory.root) && frame.width >= 130 {
		controls << window.search.index_activity(window.directory.root, frame, theme)
	} else {
		mut status := app.footer_status()
		if app.paged && app.mode != .source && app.sheets.count > 0 && app.status in [
			.none,
			.saved,
		] {
			page := '${app.current_sheet() + 1} / ${app.sheets.count}'
			status = if frame.width >= 180 { page + '    ·    ' + status } else { page }
		}
		controls << ui.with_tooltip(ui.label('status', status, frame, style), status)
	}
	return ui.Element{ ...ui.view('document-footer', ui.rect(x, y, width, footer_height), ui.BoxStyle{ bg: theme.background, border_top: 1, border_color: theme.border }, controls), key: 'document-footer' }
}

fn sheet_resize_offset(y f64, old_height f64, new_height f64, total f64, viewport f64) f64 {
	stride := math.ceil(old_height) + sheet_gap
	row := math.floor(y / stride)
	within := y - row * stride
	offset := if within < sheet_gap {
		within
	} else {
		sheet_gap + (within - sheet_gap) * new_height / old_height
	}
	return math.min(math.max(0, total - viewport), row * (math.ceil(new_height) + sheet_gap) + offset)
}

fn restore_resized_page(ptr voidptr) {
	mut window := unsafe { desktop }
	for mut doc in window.documents {
		if voidptr(doc) == ptr { doc.resize_page_pending = false }
	}
	mut app := window.current()
	if voidptr(app) != ptr || !app.paged || app.mode == .source { return }
	ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
	app.sync_thumbnails()
}
