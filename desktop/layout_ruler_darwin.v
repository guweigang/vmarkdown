module main

import ui
import math

fn ruler_handle(id string, x f64, top bool, icon string, theme ui.ComponentTheme) ui.Element {
	zh := (unsafe { desktop }).preferences.chinese()
	hint := match id.split(':')[2] {
		'first' {
			if zh { '首行缩进' } else { 'First line indent' }
		}
		'left' {
			if zh { '左缩进' } else { 'Left indent' }
		}
		'right' {
			if zh { '右缩进' } else { 'Right indent' }
		}
		else {
			if zh {
				'左制表位 · 拖出标尺可删除'
			} else {
				'Left tab stop · Drag off the ruler to remove'
			}
		}
	}
	return ui.with_tooltip(ui.draggable_view_with_cursor(id, ui.rect(x - 7, if top { 0 } else { 16 }, 14, 16), ui.BoxStyle{ transparent: true }, 'resize_ew', [
		ui.label('', icon, ui.rect(0, 0, 14, 16), ui.TextStyle{ size: 12, align: .center, color: theme.primary }),
	]), hint)
}

fn (app &Desktop) layout_ruler(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	s := app.sheets
	z := s.scale
	d := if drag := app.ruler_drag { drag.design } else { app.effective_design() }
	zh := (unsafe { desktop }).preferences.chinese()
	mut items := []ui.Element{}
	for col in 0 .. s.columns {
		x := reader_inset(frame.width) + s.left + s.column(col) - app.ruler_offset
		w := s.print_width * z
		id := 'ruler:${col}:'
		items << ui.view('', ui.rect(x, 1, w, 30), ui.BoxStyle{ bg: theme.background }, [])
		step := 72.0 / 5.08 * z
		for i := 1; i * step < w; i++ {
			at := x + i * step
			if i % 2 == 0 && (step > 12 || i % 4 == 0) {
				items << ui.label('', (i / 2).str(), ui.rect(at - 10, 6, 20, 18), ui.TextStyle{ color: theme.muted_foreground, size: 10, align: .center })
			} else {
				items << ui.view('', ui.rect(at, 13, 1, 5), ui.BoxStyle{ bg: theme.border }, [])
			}
		}
		items << ui.with_tooltip(ui.draggable_view_with_cursor(id + 'add', ui.rect(x, 0, w, 32), ui.BoxStyle{ transparent: true }, 'crosshair', []), if zh {
			'标尺（厘米）· 单击添加左制表位'
		} else {
			'Ruler (cm) · Click to add a left tab stop'
		})
		for i, tab in d.tabs {
			items << ruler_handle(id + 'tab:${i}', x + (d.left + tab) * z, false, '└', theme)
		}
		items << ruler_handle(id + 'first', x + (d.left + d.first) * z, true, '▼', theme)
		items << ruler_handle(id + 'left', x + d.left * z, false, '▲', theme)
		items << ruler_handle(id + 'right', x + w - d.right * z, false, '▲', theme)
	}
	items << ui.with_tooltip(action_button('ruler-paragraph', '¶', ui.rect(2, 2, 26, 27), false, theme), if zh {
		'段落与制表位'
	} else {
		'Paragraph & Tabs'
	})
	return ui.Element{...ui.view('layout-ruler', ui.rect(frame.x, frame.y - ruler_height, frame.width, ruler_height), ui.BoxStyle{ bg: theme.muted, border_bottom: 1, border_color: theme.border }, items), key: 'layout-ruler'}
}

fn (mut app Desktop) handle_ruler(action string) bool {
	event := ui.parse_pointer_event(action) or { return false }
	if !event.action.starts_with('ruler:') { return false }
	if !app.ruler_visible() || app.review.tracking || visual_has_marked_text() {
		app.ruler_drag = none
		return true
	}
	parts := event.action.split(':')
	if parts.len < 3 { return true }
	s := app.sheets
	frame := app.content_frame(ui.bounds())
	x := (event.x - frame.x - reader_inset(frame.width) + app.horizontal_offset() - s.left - s.column(parts[1].int())) / s.scale
	if event.phase == 'down' {
		app.capture_view()
		if app.format_positions().len == 0 { return true }
		d := app.effective_design()
		app.ruler_drag = RulerDrag{ action: event.action, source: app.source, x: x, original: d, design: d }
		return true
	}
	drag := app.ruler_drag or { return true }
	app.ruler_drag = none
	if drag.action != event.action || drag.source != app.source { return true }
	mut d := drag.original
	d.tabs = drag.original.tabs.clone()
	delta := math.round(x - drag.x)
	w := s.print_width
	extra := math.max(24, math.max(d.first + 24, (d.tabs[d.tabs.len - 1] or { 0.0 }) + 1))
	match parts[2] {
		'first' {
			d.first = math.max(-d.left, math.min(w - d.left - d.right - 24, d.first + delta))
		}
		'left' {
			d.left = math.max(0, math.max(-d.first, math.min(w - d.right - extra, d.left + delta)))
		}
		'right' { d.right = math.max(0, math.min(w - d.left - extra, d.right - delta)) }
		'add', 'tab' {
			mut t := math.round(x - d.left)
			if parts[2] == 'tab' {
				i := parts.last().int()
				t = (d.tabs[i] or { return true }) + delta
				d.tabs.delete(i)
			}
			if event.y >= frame.y - ruler_height - 5 && event.y <= frame.y + 5 && t > 0 && t < w - d.left - d.right && t !in d.tabs && d.tabs.len < 32 {
				d.tabs << t
				d.tabs.sort()
			}
		}
		else { return true }
	}
	if event.phase == 'drag' {
		app.ruler_drag = RulerDrag{ ...drag, design: d }
	} else if event.phase == 'up' && d != drag.original {
		d.name = ''
		app.apply_design(StyleCommand{ operation: 'ruler:' + parts[2], design: d }, false) or {
			ui.refresh()
			return true
		}
	}
	ui.refresh()
	return true
}
