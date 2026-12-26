module main

import math
import ui

const table_insert_size = 18.0
const table_column_insert_size = 14.0
const table_insert_dot_size = 4.0
const table_insert_symbol_size = 14.0
const table_insert_symbol_min_size = 8.0

struct TableInsertionSymbol {
	target string
	frame  ui.Rect
}

struct TableInsertionPress {
	document string
	source string
	target string
	point TableMenuPointer
}

struct TableInsertionTarget {
	id       string
	position int
	index    int
	row      bool
	continuation bool
	frame    ui.Rect
	marker   ui.Rect
	guide    ui.Rect
}

fn (app &Desktop) table_insertion_targets(layout ui.TextViewLayout, inset f64, height f64) []TableInsertionTarget {
	mut targets := []TableInsertionTarget{}
	view_top := app.preview_y - height
	view_bottom := app.preview_y + 2 * height
	for region in app.table_regions {
		t := region.frame
		axes := table_axes_at(layout, t.x + 1, t.y + 1) or { continue }
		if axes.frame.x != t.x || axes.frame.y != t.y { continue }
		first := app.table_axis_fragments(axes, t.y, t.y)[0] or { continue }
		if first.bottom < view_top || first.top > view_bottom { continue }
		targets << table_fragment_insertions(layout, axes, region.position, inset, first, false)
	}
	if app.paged {
		if focus := app.table_axis_focus(layout) {
			for part in app.table_axis_fragments(focus.axes, view_top, view_bottom) {
				if part.top <= focus.axes.frame.y {
					continue
				}
				targets << table_fragment_insertions(layout, focus.axes, focus.position, inset, part, true)
			}
		}
	}
	return targets
}

fn table_fragment_insertions(layout ui.TextViewLayout, axes TableAxes, position int, inset f64,
	part TableAxisFragment, continuation bool) []TableInsertionTarget {
	mut targets := []TableInsertionTarget{}
	suffix := if continuation { ':${part.page}' } else { '' }
	// The dots sit on the rail outline. Expand the buttons towards the rail
	// so the hover target leaves the preceding text and label centres clear.
	rail := table_column_rail(layout, axes, part.top)
	radius := table_insert_dot_size / 2
	column_top := math.max(0.0, rail.y - radius)
	insert_height := math.min(table_column_insert_size, part.top - column_top - 4)
	if insert_height >= 8 {
		for i, mark in axes.columns {
			x := inset + mark.position
			width := table_insertion_extent(axes.columns, i)
			if width < 8 { continue }
			targets << TableInsertionTarget{
				id: 'table:insert:column:${position}:${mark.index}${suffix}'
				position: position
				index: mark.index
				continuation: continuation
				frame: ui.rect(x - width / 2, column_top, width, insert_height)
				marker: table_insert_marker(x, rail.y)
				guide: ui.rect(x - 1, part.top, 2, part.bottom - part.top)
			}
		}
	}
	left := inset + axes.frame.x
	row_edge := table_row_label_left(left)
	row_width := math.min(table_insert_size, row_edge + radius)
	if row_width >= 8 {
		start := if continuation { table_axis_repeated_header_bottom(layout, axes, part.top) } else { part.top }
		for i, mark in axes.rows {
			if mark.index == 0 || mark.position < start - 0.01 || mark.position > part.bottom { continue }
			height := table_insertion_extent(axes.rows, i)
			targets << TableInsertionTarget{
				id: 'table:insert:row:${position}:${mark.index}${suffix}'
				position: position
				index: mark.index
				row: true
				continuation: continuation
				frame: ui.rect(row_edge + radius - row_width, mark.position - height / 2, row_width, height)
				marker: table_insert_marker(row_edge, mark.position)
				guide: ui.rect(left, mark.position - 1, axes.frame.width, 2)
			}
		}
	}
	return targets
}

fn table_insert_marker(x f64, y f64) ui.Rect {
	radius := table_insert_dot_size / 2
	return ui.rect(x - radius, y - radius, table_insert_dot_size, table_insert_dot_size)
}

fn table_insertion_extent(marks []TableAxisMark, index int) f64 {
	mut extent := table_insert_size
	if index > 0 { extent = math.min(extent, marks[index].position - marks[index - 1].position) }
	if next := marks[index + 1] { extent = math.min(extent, next.position - marks[index].position) }
	return extent
}

fn (app &Desktop) table_insertion_allowed() bool {
	return app.editing_surface() && !app.review.tracking && app.object_drag == none && app.table_menu == none
		&& app.table_block_drag == none && app.table_axis_drag == none
		&& !app.visual.selection.pressed && app.visual.pending_lines == 0 && !visual_has_marked_text()
}

fn (app &Desktop) table_insertion_point(frame ui.Rect, point TableMenuPointer) TableMenuPointer {
	return TableMenuPointer{
		x: point.x - frame.x + app.horizontal_offset()
		y: point.y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	}
}

fn (app &Desktop) table_insertion_at(frame ui.Rect, pointer ?TableMenuPointer) string {
	point := pointer or { return '' }
	if !app.table_insertion_allowed() || !table_menu_contains(frame, point) { return '' }
	local := app.table_insertion_point(frame, point)
	for target in app.table_insertions {
		if table_menu_contains(target.frame, local) { return target.id }
	}
	return ''
}

fn (app &Desktop) table_insertion_viewport(frame ui.Rect) ui.Rect {
	offset := app.table_insertion_point(frame, TableMenuPointer{frame.x, frame.y})
	return ui.rect(offset.x, offset.y, frame.width, frame.height)
}

fn (app &Desktop) table_insertion_symbol_at(frame ui.Rect, point TableMenuPointer) string {
	symbol := app.table_insert_symbol or { return '' }
	if symbol.target != app.table_insert_hover || !app.table_insertion_allowed()
		|| !table_menu_contains(frame, point) { return '' }
	local := app.table_insertion_point(frame, point)
	radius := symbol.frame.width / 2
	dx := local.x - symbol.frame.x - radius
	dy := local.y - symbol.frame.y - radius
	if dx * dx + dy * dy <= radius * radius { return symbol.target }
	return ''
}

fn (mut app Desktop) table_insertion_elements(layout ui.TextViewLayout, inset f64,
	viewport ui.Rect, theme ui.ComponentTheme) []ui.Element {
	app.table_insert_symbol = none
	if app.object_drag != none || app.table_menu != none || app.table_axis_drag != none
		|| app.table_block_drag != none || app.visual.selection.pressed || app.visual.pending_lines > 0
		|| visual_has_marked_text() {
		return []
	}
	hovered := app.table_insertions.filter(it.id == app.table_insert_hover)[0] or {
		TableInsertionTarget{ position: -1 }
	}
	active_table := if hovered.id != '' { hovered.position } else { app.table_hover }
	enabled := hovered.id != '' && app.table_insertion_plan(hovered) != none
	symbol := if hovered.id != '' {
		table_insertion_symbol(layout, inset, hovered, enabled, theme, viewport)
	} else { ui.Element{} }
	if symbol.frame.width > 0 {
		app.table_insert_symbol = TableInsertionSymbol{target: hovered.id, frame: symbol.frame}
	}
	mut elements := []ui.Element{}
	for target in app.table_insertions {
		if (!target.continuation && target.position != active_table)
			|| (target.id == hovered.id && symbol.frame.width > 0) { continue }
		elements << ui.Element{
			...ui.view('', target.marker, ui.BoxStyle{ bg: theme.muted_foreground, radius: table_insert_dot_size / 2, opacity: 0.45 }, [])
			key: 'marker-' + target.id
		}
	}
	if hovered.id == '' { return elements }
	target := hovered
	label := tr(if target.row {
		UiText.table_insert_row_edge
	} else {
		UiText.table_insert_column_edge
	})
	button := ui.Element{
		...ui.button_view(target.id, target.frame, ui.BoxStyle{transparent: true}, [])
		enabled:             enabled
		accessibility_label: label
	}
	elements << [
		ui.view('table-insert-preview', target.guide, ui.BoxStyle{
			bg: if enabled {
				theme.primary
			} else {
				theme.border
			}
		}, []),
		ui.with_tooltip(button, if enabled { label } else { tr(.table_insert_unavailable) }),
	]
	if symbol.frame.width > 0 { elements << symbol }
	return elements
}

fn table_insertion_symbol(layout ui.TextViewLayout, inset f64, target TableInsertionTarget,
	enabled bool, theme ui.ComponentTheme, viewports ...ui.Rect) ui.Element {
	x := target.marker.x + target.marker.width / 2
	y := target.marker.y + target.marker.height / 2
	mut radius := table_insert_symbol_size / 2
	if viewport := viewports[0] {
		radius = math.min(radius, math.min(math.min(x - viewport.x, viewport.x + viewport.width - x),
			math.min(y - viewport.y, viewport.y + viewport.height - y)))
	}
	for item in layout.items {
		if item.container >= 0 || item.kind !in [.text, .image, .container] { continue }
		r := item.frame
		dy := math.max(r.y - y, y - r.y - r.height)
		if dy >= radius { continue }
		left := inset + if item.kind == .text { item.text_x } else { r.x }
		width := if item.kind == .text { item.advance } else { r.width }
		dx := math.max(left - x, x - left - width)
		radius = math.min(radius, math.max(dx, dy))
	}
	diameter := 2 * radius
	// A marker at the viewport rim keeps its dot instead of drawing a clipped or tiny plus.
	if diameter < table_insert_symbol_min_size { return ui.Element{} }
	arm := math.round(diameter * 0.45)
	stroke := math.min(2.0, diameter / 4)
	ink := if enabled { u32(0xffffff) } else { theme.muted_foreground }
	circle := ui.view('table-insert-symbol', ui.rect(x - radius, y - radius, diameter, diameter),
		ui.BoxStyle{bg: if enabled { u32(0x007aff) } else { theme.border }, radius: radius}, [
			ui.view('', ui.rect(radius - arm / 2, radius - stroke / 2, arm, stroke), ui.BoxStyle{bg: ink}, [])
			ui.view('', ui.rect(radius - stroke / 2, radius - arm / 2, stroke, arm), ui.BoxStyle{bg: ink}, [])
		])
	$if macos {
		return ui.Element{...circle, native_pointer_passthrough: true}
	}
	return circle
}

struct TableInsertionPlan {
	position int
	cell     VisualTableCell
	action   TableEditAction
}

fn (app &Desktop) table_insertion_plan(target TableInsertionTarget) ?TableInsertionPlan {
	seed := visual_table_cell(app.source, target.position) or {
		blank := app.current_blank()?
		if blank.offset != target.position { return none }
		app.blank_table_cell(blank)?
	}
	lines := table_source_lines(app.source, target.position, seed)?
	if lines[0].prefix != '' { return none }
	_, spec := grid_metadata(app.source, lines[0].start) or { return none }
	maximum := if target.row { seed.rows.len } else { seed.columns }
	if target.index < (if target.row { 1 } else { 0 }) || target.index > maximum { return none }
	if spec.rows > 0 && (spec.rows != seed.rows.len || spec.cols != seed.columns) { return none }
	for span in spec.spans {
		begin := if target.row { span.r } else { span.c }
		length := if target.row { span.down } else { span.across }
		if begin < target.index && target.index < begin + length { return none }
	}
	rows := seed.rows.len + if target.row { 1 } else { 0 }
	cols := seed.columns + if target.row { 0 } else { 1 }
	if rows > 10000 || cols > 256 || rows * cols > 100000 { return none }
	if target.row {
		previous := target.index - 1
		return TableInsertionPlan{
			position: lines[table_line_index(previous)].start
			cell:     VisualTableCell{ ...seed, row: previous }
			action:   .row_below
		}
	}
	append_column := target.index == seed.columns
	return TableInsertionPlan{
		position: target.position
		cell:     VisualTableCell{
			...seed
			column: if append_column {
				seed.columns - 1
			} else {
				target.index
			}
		}
		action:   if append_column { .column_right } else { .column_left }
	}
}

fn (mut app Desktop) handle_table_insertion(action string) bool {
	if !action.starts_with('table:insert:') { return false }
	if !app.table_insertion_allowed() || app.table_insert_hover != action { return true }
	target := app.table_insertions.filter(it.id == action)[0] or { return true }
	app.commit_table_insertion(target)
	return true
}

fn (mut app Desktop) commit_table_insertion(target TableInsertionTarget) {
	before := app.source
	app.capture_view()
	app.table_insert_hover = ''
	if app.source == before {
		if plan := app.table_insertion_plan(target) {
			if app.apply_table_edit(plan.position, plan.cell, plan.action) {
				app.visual.selection = VisualSelection{}
			} else {
				app.set_status(.table_insert_unavailable, '')
			}
		}
	}
	app.refresh_visual_at_scroll()
	app.restore_visual_selection()
	app.reveal_visual_caret()
}
