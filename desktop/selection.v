module main

import math
import ui

const selection_hit_id = 'visual-position'

struct SelectionAction {
	key    u8
	id     string
	label  UiText
	review ?ReviewKind
	format ?SelectionFormat
}

const selection_action_keys = [
	SelectionAction{ key: `c`, id: 'selection:copy', label: .selection_copy },
	SelectionAction{ key: `m`, id: 'review:comment', label: .selection_comment, review: .comment },
	SelectionAction{ key: `r`, id: 'review:suggest', label: .selection_suggest, review: .replacement },
	SelectionAction{ key: `u`, id: 'review:underline', label: .selection_underline, review: .underline },
	SelectionAction{ key: `b`, id: 'review:block-mark', label: .selection_block, review: .block_mark },
]

const edit_selection_actions = [
	SelectionAction{ key: `b`, id: 'format:bold', label: .selection_bold, format: .bold },
	SelectionAction{ key: `i`, id: 'format:italic', label: .selection_italic, format: .italic },
	SelectionAction{ key: `u`, id: 'format:underline', label: .selection_text_underline, format: .underline },
	SelectionAction{ key: `x`, id: 'format:strike', label: .selection_strike, format: .strike },
	SelectionAction{ key: `e`, id: 'format:code', label: .selection_code, format: .code },
	SelectionAction{ key: `c`, id: 'selection:copy', label: .selection_copy },
]

struct VisualSelection {
mut:
	anchor  int = -1
	end     int = -1
	pressed bool
	dragged bool
	x       f64
	y       f64
}

fn (selection VisualSelection) range() ?ui.TextViewRange {
	if selection.anchor < 0 || selection.end < 0 || selection.anchor == selection.end {
		return none
	}
	return ui.TextViewRange{
		start: if selection.anchor < selection.end { selection.anchor } else { selection.end }
		end:   if selection.anchor > selection.end { selection.anchor } else { selection.end }
	}
}

fn (app &Desktop) rendered_selection() ?ui.TextViewRange {
	if app.mode == .source {
		return none
	}
	if range := app.visual.selection.range() {
		if ui.text_view_valid_range(app.preview.doc.text, range.start, range.end) {
			return range
		}
	}
	if app.mode != .edit || ui.focused_text_area_id() != app.visual_id() {
		return none
	}
	block := app.preview.visual_blocks[app.visual.active] or { return none }
	id := app.visual_id()
	text := app.visual_text()
	if ui.text(id) != text {
		return none
	}
	selection := desktop_text_selection(id, text)
	start, end := selection.ordered()
	if start == end {
		return none
	}
	return ui.TextViewRange{
		start: block.range.start + byte_offset(text, start)
		end:   block.range.start + byte_offset(text, end)
	}
}

fn selection_targets(lay ui.TextViewLayout, inset f64, editing bool) []ui.Element {
	mut children := []ui.Element{}
	mut edit_rows := map[int]bool{}
	for i, item in lay.items {
		if editing && item.alt.starts_with(empty_list_hit_prefix) && item.container == -1 {
			left := math.max(0, item.text_x - 32)
			children << ui.with_hover(ui.draggable_view('${selection_hit_id}:empty:${i}',
				ui.rect(inset + left, item.frame.y, lay.width - left, item.frame.height),
				ui.BoxStyle{ transparent: true }, []))
			continue
		}
		if editing && item.alt.starts_with(empty_table_hit_prefix) && item.container == -1 {
			line := lay.lines[item.line] or { continue }
			if cell := table_cell_frame_at(lay, line.frame.x + line.frame.width / 2, line.frame.y + 1) {
				children << ui.with_hover(ui.draggable_view(selection_hit_id + ':' + item.alt,
					ui.rect(inset + cell.x, cell.y, cell.width, cell.height),
					ui.BoxStyle{ transparent: true }, []))
			}
			continue
		}
		$if windows {
			continue
		}
		if !is_visual_navigation_text(item) {
			continue
		}
		if editing {
			if item.line in edit_rows {
				continue
			}
			line := lay.lines[item.line] or { continue }
			edit_rows[item.line] = true
			children << ui.with_hover(ui.draggable_view('${selection_hit_id}:row:${item.line}',
				ui.rect(0, line.frame.y, lay.width + 2 * inset, line.frame.height),
				ui.BoxStyle{ transparent: true }, []))
		} else {
			children << ui.draggable_view('${selection_hit_id}:${i}',
				ui.rect(inset + item.text_x, item.frame.y, math.max(3, item.advance), item.frame.height),
				ui.BoxStyle{ transparent: true }, [])
		}
	}
	return children
}

fn visual_pointer_item(lay ui.TextViewLayout, x f64, y f64, edit_row ...bool) ?ui.TextViewItem {
	use_row := edit_row.len > 0 && edit_row[0]
	mut chosen := -1
	mut dy := math.inf(1)
	mut dx := math.inf(1)
	for i, item in lay.items {
		if !is_visual_navigation_text(item) {
			continue
		}
		frame := if use_row {
			line := lay.lines[item.line] or { continue }
			line.frame
		} else {
			item.frame
		}
		vertical := math.max(0, math.max(frame.y - y, y - frame.y - frame.height))
		horizontal := math.max(0, math.max(item.text_x - x, x - item.text_x - item.advance))
		if vertical < dy || (vertical == dy && horizontal < dx) {
			chosen = i
			dy = vertical
			dx = horizontal
		}
	}
	return lay.items[chosen] or { none }
}

fn visual_pointer_offset(lay ui.TextViewLayout, item ui.TextViewItem, x f64, colors ui.TextViewColors) int {
	if x <= item.text_x {
		return item.rendered_start
	}
	if x >= item.text_x + item.advance {
		return item.rendered_end
	}
	style := visual_text_style(item, colors)
	start := item.rendered_start
	text := lay.document.text[start..item.rendered_end]
	mut offset := start
	mut last := 0.0
	for r in text.runes() {
		next := offset + r.length_in_bytes()
		current := ui.measure_text_width(lay.document.text[start..next], style)
		if x - item.text_x < (last + current) / 2 {
			break
		}
		offset = next
		last = current
	}
	return offset
}

fn link_at_item(lay ui.TextViewLayout, item ui.TextViewItem, x f64, y f64) ?string {
	if item.link >= 0 && x >= item.text_x && x <= item.text_x + item.advance
		&& y >= item.frame.y && y <= item.frame.y + item.frame.height {
		return lay.document.links[item.link] or { none }
	}
	return none
}

fn (mut window DesktopWindow) handle_visual_pointer(action string) bool {
	event := ui.parse_pointer_event(action) or { return false }
	mut app := window.current()
	if !event.action.starts_with(selection_hit_id) || app.mode == .source {
		return false
	}
	if event.phase in ['enter', 'leave'] {
		set_visual_cursor(app.mode == .edit && event.phase == 'enter')
		return true
	}
	if event.phase !in ['down', 'drag', 'up'] {
		return true
	}
	if event.phase == 'down' && app.mode == .edit && app.visual.pending_lines > 0 && !app.review.tracking {
		app.use_visual_selection(true)
	}
	frame := app.content_frame(ui.bounds())
	lay := app.reader_display_layout(frame)
	x := event.x - frame.x - reader_inset(frame.width)
	y := event.y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	if event.phase == 'down' && app.mode == .edit {
		if event.action.starts_with(selection_hit_id + ':' + empty_table_hit_prefix) {
			offset := event.action.all_after(empty_table_hit_prefix).int()
			if app.focus_empty_table_cell(offset) {
				app.slash_menu = none
				app.snippet = none
				app.refresh_visual_at_scroll()
				app.restore_visual_selection()
				return true
			}
		}
		for item in lay.items {
			target := empty_edit_target(item) or { continue }
			if target.kind == .list_item && y >= item.frame.y && y < item.frame.y + item.frame.height
				&& x >= item.text_x - 32 && app.focus_empty_list_item(target.offset) {
				app.slash_menu = none
				app.snippet = none
				app.refresh_visual_at_scroll()
				app.restore_visual_selection()
				return true
			}
		}
	}
	item := visual_pointer_item(lay, x, y, app.mode == .edit) or { return true }
	position := visual_pointer_offset(lay, item, x, ui.text_view_colors(desktop_theme()))
	if event.phase == 'down' {
		app.search_highlight = none
		app.slash_menu = none
		app.snippet = none
		app.visual.selection = VisualSelection{ anchor: position, end: position, pressed: true, x: event.x, y: event.y }
		app.review.target = none
		return true
	}
	if !app.visual.selection.pressed {
		return true
	}
	distance := math.abs(event.x - app.visual.selection.x) + math.abs(event.y - app.visual.selection.y)
	if app.visual.selection.dragged || distance >= 3 {
		app.visual.selection.dragged = true
		app.visual.selection.end = position
	}
	if event.phase == 'drag' {
		if app.visual.selection.dragged {
			app.refresh_visual_at_scroll()
		}
		return true
	}
	app.visual.selection.pressed = false
	if app.visual.selection.dragged {
		if app.mode == .edit && app.activate_selected_block() {
			app.refresh_visual_at_scroll()
			app.restore_visual_selection()
		} else {
			app.refresh_visual_at_scroll()
		}
		return true
	}
	app.visual.selection = VisualSelection{}
	if app.mode == .preview {
		if url := link_at_item(lay, item, x, y) {
			window.navigate_url(url)
			ui.refresh()
			return true
		}
	}
	i := visual_navigation_block(app.preview.visual_blocks, item) or {
		ui.refresh()
		return true
	}
	block := app.preview.visual_blocks[i]
	app.set_source_caret(if position == item.rendered_start {
		block.source_position_after_boundary(position)
	} else {
		block.source_position(position)
	})
	if app.mode == .edit {
		app.visual.active = i
	}
	app.refresh_visual_at_scroll()
	if app.mode == .edit {
		app.restore_visual_selection()
	}
	return true
}

fn (mut app Desktop) activate_selected_block() bool {
	range := app.visual.selection.range() or { return false }
	index := block_at_rendered(app.preview.visual_blocks, range.start, range.end) or { return false }
	block := app.preview.visual_blocks[index]
	start := block.source_position_after_boundary(range.start)
	end := block.source_position(range.end)
	if app.visual.selection.anchor > app.visual.selection.end {
		app.set_source_selection(end, start)
	} else {
		app.set_source_selection(start, end)
	}
	app.visual.active = index
	app.visual.selection = VisualSelection{}
	return true
}

fn (mut app Desktop) selection_actions(frame ui.Rect, theme ui.ComponentTheme) ?ui.Element {
	if app.snippet != none || app.slash_menu != none || app.visual.selection.pressed
		|| (app.review.draft != none && app.sidebar_visible && app.sidebar_tab == .review) {
		return none
	}
	range := app.rendered_selection()?
	lay := app.reader_display_layout(frame)
	mut last := range.end - 1
	for last > range.start && lay.document.text[last] & 0xc0 == 0x80 {
		last--
	}
	line := lay.range_rect(last, range.end)?
	scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	top := frame.y + line.y - scroll
	bottom := top + line.height
	if bottom < frame.y || top > frame.y + frame.height {
		return none
	}
	window_width := math.max(ui.bounds().width, frame.x + frame.width)
	available := window_width - 16
	if available < 135 {
		return none
	}
	actions := if app.mode == .edit { edit_selection_actions } else { selection_action_keys }
	mut preferred := 0.0
	mut widths := []f64{cap: actions.len}
	mut labels := []string{cap: actions.len}
	for action in actions {
		shortcut := if app.mode == .edit {
			modifier := if desktop_uses_appkit { '⌘' } else { 'Ctrl+' }
			shift := if action.key == `x` {
				if desktop_uses_appkit { '⇧' } else { 'Shift+' }
			} else {
				''
			}
			modifier + shift + action.key.ascii_str().to_upper()
		} else {
			action.key.ascii_str()
		}
		label := '${tr(action.label)} (${shortcut})'
		labels << label
		button_width := ui.measure_text_width(label, ui.TextStyle{ size: 12 }) + 16
		widths << button_width
		preferred += button_width
	}
	width := math.min(math.max(math.min(390.0, frame.width - 16), preferred + 12), available)
	toolbar_height := 36.0
	scale := math.min(1.0, (width - 12) / preferred)
	extra := math.max(0, (width - 12 - preferred) / f64(actions.len))
	mut picked_x := line.x
	colors := ui.text_view_colors(theme)
	for item in lay.items {
		if item.kind == .text && item.container == -1 && last >= item.rendered_start
			&& last < item.rendered_end {
			start := if range.start > item.rendered_start {
				range.start
			} else {
				item.rendered_start
			}
			style := visual_text_style(item, colors)
			left := ui.measure_text_width(lay.document.text[item.rendered_start..start], style)
			end := if range.end < item.rendered_end { range.end } else { item.rendered_end }
			right := ui.measure_text_width(lay.document.text[item.rendered_start..end], style)
			picked_x = item.text_x + (left + right) / 2 - width / 2
			break
		}
	}
	left_bound := if width + 16 <= frame.width { frame.x + 8 } else { 8.0 }
	right_bound := if width + 16 <= frame.width {
		frame.x + frame.width - 8
	} else {
		window_width - 8
	}
	x := math.max(left_bound, math.min(frame.x + reader_inset(frame.width) + picked_x,
		right_bound - width))
	y := if bottom + toolbar_height + 6 < frame.y + frame.height {
		math.max(frame.y + 3, bottom + 6)
	} else {
		math.max(frame.y + 3, top - toolbar_height - 6)
	}
	mut background := ui.BoxStyle{ transparent: true }
	mut buttons := []ui.Element{}
	$if windows {
		background = ui.BoxStyle{
			bg:            if desktop_is_dark() { u32(0x373737) } else { u32(0xf5f5f5) }
			border_color:  if desktop_is_dark() { u32(0x737373) } else { u32(0x979797) }
			border_left:   1
			border_top:    1
			border_right:  1
			border_bottom: 1
			radius:        6
		}
	} $else {
		buttons << ui.view('selection-actions-glass', ui.rect(0, 0, width, toolbar_height), background, [])
	}
	format_target := app.selection_format_target(range)
	mut button_x := 6.0
	for index, action in actions {
		w := widths[index] * scale + extra
		button := selection_action_button(action.id, labels[index], ui.rect(button_x, 4, w, 28),
			12 * scale, theme)
		button_x += w
		if kind := action.review {
			app.review_selection(kind) or {
				buttons << ui.with_tooltip(ui.Element{ ...button, enabled: false }, err.msg())
				continue
			}
		}
		if format := action.format {
			if target := format_target {
				if app.preview.selection_format_range(target.rendered, format) != none {
					buttons << ui.Element{
						...button
						box: ui.BoxStyle{ bg: theme.foreground, radius: 14, opacity: 0.12 }
					}
					continue
				}
			} else {
				buttons << ui.with_tooltip(ui.Element{ ...button, enabled: false },
					tr(.visual_edit_source))
				continue
			}
		}
		buttons << button
	}
	return ui.view('selection-actions', ui.rect(x, y, width, toolbar_height), background, buttons)
}

fn selection_action_button(id string, label string, frame ui.Rect, size f64, theme ui.ComponentTheme) ui.Element {
	return ui.button(id, label, frame, ui.BoxStyle{ transparent: true },
		ui.TextStyle{ size: size, color: theme.foreground, align: .center })
}

fn (mut app Desktop) dismiss_rendered_selection() bool {
	focused := ui.focused_text_area_id()
	if focused != '' && focused != app.visual_id() {
		return false
	}
	range := app.rendered_selection() or { return false }
	blocks := app.preview.visual_blocks
	if app.visual.selection.range() != none {
		end := app.visual.selection.end
		probe := if end == range.end { end - 1 } else { end }
		if index := block_at_rendered(blocks, probe, probe + 1) {
			app.set_source_caret(blocks[index].source_position(end))
			if app.mode == .edit {
				app.visual.active = index
			}
		}
	} else if block := blocks[app.visual.active] {
		text := app.visual_text()
		caret := desktop_text_selection(app.visual_id(), text).caret
		app.set_source_caret(block.source_position(block.range.start + byte_offset(text, caret)))
	}
	app.visual.selection = VisualSelection{}
	app.refresh_visual_at_scroll()
	if app.mode == .edit {
		app.restore_visual_selection()
	}
	return true
}

fn handle_review_shortcut(key int) bool {
	mut window := unsafe { desktop }
	if window.about_open {
		return key == 27 && window.handle_about_action('about-back')
	}
	if window.search.visible {
		return key == 27 && window.handle_workspace_search('workspace-search-close')
	}
	mut app := unsafe { desktop }.current()
	if key == 27 {
		if draft := app.review.draft {
			if app.sidebar_visible && app.sidebar_tab == .review && app.review.section == draft.section {
				app.cancel_review_draft()
				return true
			}
		}
		return app.dismiss_rendered_selection()
	}
	if app.mode != .preview {
		return false
	}
	focused := ui.focused_text_area_id()
	if focused != '' && focused != app.visual_id() {
		return false
	}
	letter := if key in int(`A`) .. int(`Z`) + 1 { key + 32 } else { key }
	for action in selection_action_keys {
		if action.key != letter {
			continue
		}
		menu := app.selection_actions(app.content_frame(ui.bounds()), desktop_theme()) or { return false }
		if menu.children.any(it.id == action.id && it.enabled) {
			on_action(action.id)
		}
		return true
	}
	return false
}
