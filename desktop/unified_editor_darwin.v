module main

import math
import time
import ui

fn C.vmd_main_paper(&char, &char, int, bool) &char

fn (app &Desktop) sheet_key() string {
	return if app.path == '' || native_path(app.path) { '' } else { 'VMDPaper.' + review_digest(app.path) }
}

fn (mut app Desktop) set_sheet_view(paged bool) {
	frame := app.content_frame(ui.bounds())
	old := if cached := app.reader_layout {
		cached.layout
	} else {
		app.reader_display_layout(frame)
	}
	anchor := reader_top_line(old, app.preview_y)
	if app.paged != paged {
		app.reader_layout = none
		app.blank_reader_layout = none
	}
	app.paged = paged
	app.reader_scroll = none
	app.table_menu = none
	app.table_insert_hover = ''
	app.object_drag = none
	app.table_axis_drag = none
	app.table_block_drag = none
	app.visual.vertical_goal = none
	app.margin_click = ''
	if previous := anchor {
		start := previous.rendered_start
		layout := app.reader_layout_for_range(frame, ui.TextViewRange{ start: start, end: start })
		if line := layout.range_rect(start, start) {
			app.preview_y = math.max(0, math.min(math.max(0, layout.height - frame.height), line.y + app.preview_y - previous.frame.y))
			if start == 0 { app.preview_y = 0 }
		}
	}
	if selected := app.visual.selection.range() {
		layout := app.reader_layout_for_range(frame, selected)
		if line := layout.range_rect(selected.end, selected.end) {
			if line.y < app.preview_y || line.y + line.height > app.preview_y + frame.height {
				app.preview_y = math.max(0, line.y - frame.height / 2)
			}
		}
	}
	offset := app.preview_y
	ui.refresh()
	ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), offset)
	ui.scroll_to_horizontal_offset(ui.text_view_scroll_id(preview_id), 0)
	if selected := app.visual.selection.range() {
		if app.paged {
			app.reveal_sheet_x(app.reader_display_layout(frame), selected.end, frame.width)
		}
	}
	if app.mode == .edit && app.visual.selection.range() == none && app.active_table_axis_selection() == none {
		app.restore_visual_selection()
		app.reveal_visual_caret()
	}
}

fn (mut window DesktopWindow) sheet_pointer(event ui.PointerEvent, x f64, y f64) bool {
	mut app := window.current()
	if !app.paged || event.phase != 'down' || app.visual.selection.pressed { return false }
	s := app.sheets
	column := if s.columns == 2 && x >= s.x + s.width + sheet_gap { 1 } else { 0 }
	index := int(y / (math.ceil(s.height) + sheet_gap)) * s.columns + column
	local := x - s.column(index)
	dy := y - s.origin(index)
	last := app.margin_click
	app.margin_click = ''
	if local < s.x || local > s.x + s.width || index < 0 || index >= s.count || dy < 0 || dy > s.height || (index == 0 && s.options.first != 0) {
		return false
	}
	field := if dy < s.top {
		1
	} else if dy > s.top + s.body_height {
		2
	} else {
		return false
	}
	key := '${index}:${field}'
	now := time.ticks()
	if last != key || now - app.margin_time > 500 {
		app.margin_click = key
		app.margin_time = now
		return true
	}
	if visual_has_marked_text() || app.visual.pending_lines > 0 { return true }
	app.capture_view()
	for page,n in s.sections {
		if page<=index && (page>0 || (index%2==1 && n.design.publication.facing)) {
			window.edit_section(index,field) or {ui.alert(tr(.page_layout),err.msg())}
			return true
		}
	}
	id := app.id
	result := C.vmd_main_paper(app.sheet_key().str, app.paper_options.str, field, window.preferences.chinese())
	if !isnil(result) && window.current().id == id {
		app.paper_options = unsafe { cstring_to_vstring(result) }
		app.store_native_layout() or { ui.alert('MarkDocX',err.msg()) }
		app.sheets = SheetLayout{ ...app.sheets, settings: app.paper_options, options: sheet_layout(app.paper_options, s.width).options }
		ui.refresh()
	}
	return true
}

const paper_zooms = [0, 50, 75, 90, 100, 110, 125, 150, 175, 200]

fn (window &DesktopWindow) paper_view_menu() []ui.MenuItem {
	app := window.current()
	zh := window.preferences.chinese()
	mut sizes := []ui.MenuItem{}
	for n in paper_zooms {
		title := if n > 0 {
			'${n}%'
		} else if zh {
			'适合窗口'
		} else {
			'Fit Window'
		}
		sizes << ui.MenuItem{ id: 'paper:zoom:${n}', title: title, checked: app.paper_zoom == n }
	}
	return [
		ui.MenuItem{ title: if zh { '页面缩放' } else { 'Page Zoom' }, items: sizes, enabled: app.id != '' },
		ui.MenuItem{ id: 'paper:spread', title: if zh { '双页浏览' } else { 'Two-Page Reading' }, enabled: app.id != '', checked: app.paged && app.spread() },
		ui.MenuItem{
			id:      'paper:widows'
			title:   if zh {
				'孤行控制'
			} else {
				'Widow/Orphan Control'
			}
			enabled: app.id != ''
			checked: !app.allow_orphans
		},
	]
}

fn (mut window DesktopWindow) change_sheet_view(action string) {
	mut app := window.current()
	from_source := app.mode == .source
	if action == 'paper:spread' {
		enable := !app.paged || !app.spread()
		if enable && app.mode == .edit && !app.read_only { window.toggle_read_only() }
		if !app.reading_surface() { return }
		app.two_pages = enable
		if enable { app.paper_zoom = 0 }
	} else if from_source {
		app.switch_mode(.edit)
	}
	if app.mode == .source { return }
	if action == 'paper:widows' {
		app.allow_orphans = !app.allow_orphans
	} else if action.starts_with('paper:zoom:') {
		value := action.all_after_last(':')
		if value in ['in', 'out'] {
			current := int(math.round(app.sheets.scale * 100))
			mut target := if value == 'in' { 200 } else { 50 }
			for zoom in paper_zooms {
				if value == 'in' && zoom > current {
					target = zoom
					break
				}
				if value == 'out' && zoom > 0 && zoom < current { target = zoom }
			}
			app.paper_zoom = target
		} else if value.int() in paper_zooms {
			app.paper_zoom = value.int()
		}
	}
	if app.paper_options == '' {
		raw := C.vmd_main_paper(app.sheet_key().str, app.paper_options.str, 0, false)
		if !isnil(raw) { app.paper_options = unsafe { cstring_to_vstring(raw) } }
	}
	app.set_sheet_view(action != 'paper:toggle' || from_source || !app.paged)
	window.install_menus()
}

fn (app &Desktop) sheet_buttons(x f64, theme ui.ComponentTheme) []ui.Element {
	zh := (unsafe { desktop }).preferences.chinese()
	percent := int(math.round(app.sheets.scale * 100))
	y := (footer_height - 26) / 2
	return [
		ui.with_tooltip(action_button('paper:spread', if zh { '双页' } else { 'Two' }, ui.rect(x, y, 44, 26), app.spread(), theme), if zh {
			'双页浏览'
		} else {
			'Two-Page Reading'
		}),
		action_button('paper:zoom:out', '−', ui.rect(x + 47, y, 25, 26), false, theme),
		ui.with_tooltip(action_button('paper:zoom:0', '${percent}%', ui.rect(x + 74, y, 49, 26), app.paper_zoom == 0, theme), if zh {
			'适合窗口'
		} else {
			'Fit Window'
		}),
		action_button('paper:zoom:in', '+', ui.rect(x + 125, y, 25, 26), false, theme),
	]
}
