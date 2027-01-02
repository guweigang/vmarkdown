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
	SelectionAction{ id: 'review:comment', label: .selection_comment, review: .comment },
	SelectionAction{ id: 'review:suggest', label: .selection_suggest, review: .replacement },
	SelectionAction{ key: `c`, id: 'selection:copy', label: .selection_copy },
]

enum VisualGranularity {
	character
	word
	logical_line
}

struct VisualSelection {
mut:
	unit VisualGranularity
	initial ui.TextViewRange
	anchor  int = -1
	end     int = -1
	pressed bool
	dragged bool
	x       f64
	y       f64
}

struct VisualDragScroll {
mut:
	document_id string
	timer       ui.TimerId
	x           f64
	y           f64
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
	style := visual_text_style(item, colors)
	if offset := visual_run_position(visual_run_glyphs(item, style), x) {
		return offset
	}
	if x <= item.text_x {
		return item.rendered_start
	}
	if x >= item.text_x + item.advance {
		return item.rendered_end
	}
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
	$if macos {
		if event.action.starts_with('plot:') {
			if event.phase=='up' {window.click_chart(event)}
			return true
		}
	}
	return window.handle_visual_pointer_event(event)
}

fn (mut window DesktopWindow) handle_visual_pointer_event(event ui.PointerEvent) bool {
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
	$if macos {
		if event.phase != 'down' && app.visual.selection.pressed && app.visual.selection.unit != .character {
			window.continue_visual_click(event)
			return true
		}
	}
	cleared_axis := event.phase == 'down' && app.active_table_axis_selection() != none
	if cleared_axis { app.table_axis_selection = none }
	if event.phase == 'down' && app.mode == .edit && app.visual.pending_lines > 0 && !app.review.tracking {
		app.use_visual_selection(true)
	}
	frame := app.content_frame(ui.bounds())
	lay := app.reader_display_layout(frame)
	x := event.x - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	mut viewport_y := event.y - frame.y
	$if macos {
		if app.mode == .edit && event.phase != 'down' {
			viewport_y = math.clamp(viewport_y, 0.0, frame.height - 1)
		}
	}
	y := viewport_y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	$if macos {
		if event.phase == 'down' {
			app.table_range_drag = app.table_pointer_seed(lay, x, y)
		} else if window.extend_table_drag(lay, frame, event.x, event.y, event.phase == 'up') {
			return true
		}
	}
	$if macos {
		if window.sheet_pointer(event, x, y) {
			if cleared_axis { app.refresh_visual_at_scroll() }
			return true
		}
	}
	table_hit := if app.mode == .edit {
		table_focus_pointer_item(lay, app.preview.visual_blocks, x, y)
	} else {
		none
	}
	if event.phase == 'down' && app.mode == .edit {
		empty_hit := if hit := table_hit {
			hit.alt
		} else {
			event.action.all_after(selection_hit_id + ':')
		}
		if empty_hit == visual_blank_id && app.current_blank() != none {
			if cleared_axis { app.refresh_visual_at_scroll() }
			ui.focus(app.visual_id())
			return true
		}
		if empty_hit.starts_with(empty_table_hit_prefix) {
			offset := empty_hit.all_after(empty_table_hit_prefix).int()
			if app.focus_empty_table_cell(offset) {
				app.search_highlight = none
				app.slash_menu = none
				app.snippet = none
				app.refresh_visual_at_scroll()
				ui.focus(app.visual_id())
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
	item := if hit := table_hit {
		if is_visual_navigation_text(hit) { hit } else { app.sheet_pointer_item(lay, x, y) or { return true } }
	} else {
		app.sheet_pointer_item(lay, x, y) or {
			if cleared_axis { app.refresh_visual_at_scroll() }
			return true
		}
	}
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
			$if macos {
				if app.mode == .edit { window.track_drag_scroll(app.id, frame, event.x, event.y) }
			}
			app.refresh_visual_at_scroll()
		}
		return true
	}
	$if macos { window.stop_drag_scroll() }
	app.visual.selection.pressed = false
	if app.visual.selection.dragged {
		app.finish_visual_drag()
		return true
	}

	app.visual.selection = VisualSelection{}
	if app.mode != .source {
		if url := link_at_item(lay, item, x, y) {
			window.navigate_url(url)
			ui.refresh()
			return true
		}
	}
	if app.reading_surface() && app.review.entries.len > 0 {
		theme := desktop_theme()
		if mark := review_card_at(app.review_decorations(), lay, x, y, ui.text_view_colors(theme), app.review.selected_id) {
			app.reveal_review_card(mark, ui.bounds(), theme)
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
		$if macos {if app.apply_painter() {return true}}
	}
	app.refresh_visual_at_scroll()
	if app.mode == .edit {
		if block.kind == .table_cell { ui.focus(app.visual_id()) }
		app.restore_visual_selection()
	}
	return true
}

fn (mut app Desktop) finish_visual_drag() {
	$if macos {if app.apply_painter() {return}}
	activated := app.editing_surface() && app.activate_selected_block()
	app.refresh_visual_at_scroll()
	if activated { app.restore_visual_selection() }
}

fn (mut app Desktop) activate_selected_block() bool {
	range := app.visual.selection.range() or { return false }
	index := block_at_rendered(app.preview.visual_blocks, range.start, range.end) or { return false }
	block := app.preview.visual_blocks[index]
	$if macos {
		// A native range that crosses inline Markdown delimiters cannot be
		// replaced in a single source span. Keep it as a document selection.
		change := VisualChange{ start: range.start - block.range.start, end: range.end - block.range.start }
		if block.source_change(change) == none {
			return false
		}
	}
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
	$if macos { if C.mdx_inline_open() { return none } }
	if app.read_only || visual_has_marked_text() || app.snippet != none || app.slash_menu != none || app.visual.selection.pressed
		|| (app.review.draft != none && app.sidebar_visible && app.sidebar_tab == .review) {
		return none
	}
	range := app.rendered_selection()?
	if target := app.review.target {
		if highlight := app.preview.review_rendered_range(target) {
			if app.review.selected_id != '' && highlight == range { return none }
		}
	}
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
	available := frame.width - 16
	if available < 135 {
		return none
	}
	actions := if app.mode == .edit { edit_selection_actions } else { selection_action_keys }
	width := math.min(available, 12 + f64(actions.len) * 35)
	compact := desktop_uses_appkit && actions.len == 8 && width < 236
	toolbar_height := if compact { 68.0 } else { 36.0 }
	if frame.height < toolbar_height + 6 { return none }
	button_width := (width - 12) / if compact { 4 } else { actions.len }
	first := lay.range_rect(range.start, range.end) or { line }
	above := frame.y + first.y - scroll - toolbar_height - 8
	mut picked_x := line.x + (line.width - width) / 2
	// Collect the preceding line's ink in the existing layout scan. In a
	// page margin there is often room to clear a heading without covering it.
	mut ink_right := 0.0
	mut ink_top := first.y
	mut prior_bottom := 0.0
	colors := ui.text_view_colors(theme)
	for item in lay.items {
		if desktop_uses_appkit && item.frame.y < first.y && item.kind in [.text, .image] {
			edge := item.frame.y + item.frame.height
			if edge > first.y - toolbar_height - 12 {
				ink_right = math.max(ink_right, if item.kind == .text { item.text_x + item.advance } else { item.frame.x + item.frame.width })
				ink_top = math.min(ink_top, item.frame.y)
			} else {
				prior_bottom = math.max(prior_bottom, edge)
			}
		}
		if item.kind == .text && item.container == -1 && last >= item.rendered_start
			&& last < item.rendered_end {
			start := if range.start > item.rendered_start {
				range.start
			} else {
				item.rendered_start
			}
			style := visual_text_style(item, colors)
			end := if range.end < item.rendered_end { range.end } else { item.rendered_end }
			left := visual_run_x_at(item, start, style)
			right := visual_run_x_at(item, end, style)
			picked_x = (left + right - width) / 2
			break
		}
	}
	left_bound := frame.x + 8
	right_bound := frame.x + frame.width - 8
	origin := frame.x + reader_inset(frame.width) - app.horizontal_offset()
	mut x := math.max(left_bound, math.min(origin + picked_x, right_bound - width))
	y := if desktop_uses_appkit && above >= frame.y + 3 {
		clear_y := frame.y + ink_top - scroll - toolbar_height - 5
		clear_x := origin + ink_right + 8
		if ink_right > 0 && clear_y >= frame.y + 3 && ink_top - prior_bottom >= toolbar_height + 10
			&& above - clear_y <= 42 {
			clear_y
		} else {
			if ink_right > 0 && clear_x > x && clear_x + width <= right_bound && clear_x - x <= width {
				x = clear_x
			}
			above
		}
	} else if bottom + toolbar_height + 6 < frame.y + frame.height {
		math.max(frame.y + 3, bottom + 6)
	} else {
		math.max(frame.y + 3, top - toolbar_height - 6)
	}
	background := ui.BoxStyle{ transparent: true }
	mut buttons := [
		ui.Element{ ...ui.view('selection-actions-glass', ui.rect(0, 0, width, toolbar_height), background, []), key: 'selection-material' },
	]
	format_target := app.selection_format_target(range)
	mut button_x := 6.0
	if compact {
		buttons << ui.view('', ui.rect(10, 33.5, width - 20, 1), ui.BoxStyle{bg: theme.border}, [])
	} else if desktop_uses_appkit && button_width >= 28 {
		for boundary in if app.mode == .edit { [5,7] } else { [1,3] } {
			buttons << ui.view('',ui.rect(6+boundary*button_width,9,1,18),ui.BoxStyle{bg:theme.border},[])
		}
	}
	symbols := if app.mode == .edit {
		['B', 'I', 'U', 'S', '‹›', '✎', '⇄', '⧉']
	} else {
		['⧉', '✎', '⇄', 'U', '▌']
	}
	names := if app.mode == .edit {
		['bold', 'italic', 'underline', 'strikethrough', 'chevron.left.forwardslash.chevron.right',
			'text.bubble', 'square.and.pencil', 'doc.on.doc']
	} else {
		['doc.on.doc', 'text.bubble', 'square.and.pencil', 'underline', 'bookmark']
	}
	for index, action in actions {
		if compact && index == 4 { button_x = 6 }
		button_y := if compact && index >= 4 { 36.0 } else { 4.0 }
		key := if action.review != none && app.mode == .edit {
			if action.id == 'review:comment' { '⌥⌘M' } else { '⌥⌘R' }
		} else if app.mode == .edit {
			(if action.key == 120 { '⇧' } else { '' }) + (if desktop_uses_appkit {
				'⌘'
			} else {
				'Ctrl+'
			}) + action.key.ascii_str().to_upper()
		} else {
			action.key.ascii_str()
		}
		label := tr(action.label)
		button := ui.Element{
			...selection_action_button(action.id, if desktop_uses_appkit {
				''
			} else {
				symbols[index]
			}, ui.rect(button_x + 1, button_y, button_width - 2, 28), 13, theme)
			image_path:          if desktop_uses_appkit { 'symbol:' + names[index] } else { '' }
			button_image_size:   14
			tooltip:             label + '    ' + key
			accessibility_label: label
		}
		button_x += button_width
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
						box: ui.BoxStyle{ bg: theme.primary, radius: 14, opacity: 0.18 }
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
	// Keep a solid base beneath the native material, including reduced transparency.
	surface := if desktop_uses_appkit {
		ui.BoxStyle{
			bg: theme.background
			radius: 18
			border_color: theme.border
			border_top: 1
			border_bottom: 1
			border_left: 1
			border_right: 1
		}
	} else { background }
	return ui.view('selection-actions', ui.rect(x, y, width, toolbar_height), surface, buttons)
}

fn selection_action_button(id string, label string, frame ui.Rect, size f64, theme ui.ComponentTheme) ui.Element {
	return ui.button(id, label, frame, ui.BoxStyle{ transparent: true },
		ui.TextStyle{ size: size, color: theme.foreground, align: .center })
}

fn (mut app Desktop) dismiss_rendered_selection() bool {
	focused := ui.focused_text_area_id()
	passage_focused := $if macos { focused == app.passage_input_id() } $else { false }
	if focused != '' && focused != app.visual_id() && !passage_focused {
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
	$if macos {
		// Escape must cancel a drag before the passage responder dismisses its selection.
		if key == 27 && window.text_drop != none {
			return window.text_drop_event(int(NativeDocumentDragPhase.cancel), 0, 0, false)
		}
	}
	if window.about_open {
		return key == 27 && window.handle_about_action('about-back')
	}
	if window.search.visible {
		return key == 27 && window.handle_workspace_search('workspace-search-close')
	}
	mut app := unsafe { desktop }.current()
	if key == 27 {
		$if macos {
			if app.image_move != none {
				window.cancel_image_move()
				return true
			}
			if app.table_block_drag != none {
				window.cancel_table_block_drag()
				return true
			}
			if app.table_axis_drag != none {
				window.cancel_table_axis_drag()
				return true
			}
		}
		if app.active_table_axis_selection() != none {
			$if macos { window.stop_drag_scroll() }
			app.table_range_drag = none
			app.table_axis_selection = none
			app.refresh_visual_at_scroll()
			ui.focus(app.visual_id())
			app.restore_visual_selection()
			return true
		}
		if app.object_drag != none {
			app.object_drag = none
			ui.refresh()
			return true
		}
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
