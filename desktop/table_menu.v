module main

import math
import ui

const table_menu_id = 'visual-table-menu'
const table_menu_radius = 14.0

struct VisualTableMenu {
	table_position int
	position       int
	cell           VisualTableCell
	state          ui.DropdownMenuState
}

fn (cell VisualTableCell) menu_items() []ui.DropdownMenuItem {
	mut items := []ui.DropdownMenuItem{}
	for operation in [TableEditAction.row_above, .row_below, .column_left, .column_right, .delete_row,
		.delete_column] {
		label := match operation {
			.row_above { UiText.table_row_above }
			.row_below { UiText.table_row_below }
			.column_left { UiText.table_column_left }
			.column_right { UiText.table_column_right }
			.delete_row { UiText.table_delete_row }
			.delete_column { UiText.table_delete_column }
		}
		items << ui.DropdownMenuItem{
			id:      operation.str()
			label:   tr(label)
			enabled: cell.permits(operation)
		}
	}
	$if macos {
		items << ui.DropdownMenuItem{ id: 'grid-formula', label: tr(.table_set_formula), enabled: true }
		items << ui.DropdownMenuItem{ id: 'grid-dependencies', label: tr(.formula_dependencies), enabled: true }
		if (unsafe { desktop }).current().active_grid_failure() != none {
			items << ui.DropdownMenuItem{ id: 'grid-diagnostics', label: tr(.formula_diagnostics), enabled: true }
		}
		items<<ui.DropdownMenuItem{id:'grid',label:if (unsafe{desktop}).preferences.chinese(){'表格属性与数据…'}else{'Table & Data…'},enabled:true}
	}
	return items
}

fn (app &Desktop) table_menu_target() ?(int, VisualTableCell) {
	if app.mode != .edit {
		return none
	}
	if blank := app.current_blank() {
		if blank.kind == .table_cell {
			return blank.offset, app.blank_table_cell(blank)?
		}
	}
	block := app.preview.visual_blocks[app.visual.active] or { return none }
	if block.kind != .table_cell {
		return none
	}
	position := block.spans[0].source_start
	return position, visual_table_cell(app.source, position)?
}

struct TableMenuRegion {
	frame    ui.Rect
	position int
}

struct TableMenuPointer {
	x f64
	y f64
}

// TextView draws a header fill followed by the horizontal and vertical grid
// lines. The grid's left edge gives the full height, including empty rows.
fn table_menu_regions(layout ui.TextViewLayout, blocks []VisualBlock, blank ?VisualBlank) []TableMenuRegion {
	mut regions := []TableMenuRegion{}
	for i, header in layout.items {
		if header.kind != .fill || header.role != .table_header {
			continue
		}
		x := header.frame.x - 1
		y := header.frame.y - 1
		width := header.frame.width + 2
		mut edge_index := i + 1
		for edge_index < layout.items.len {
			edge := layout.items[edge_index]
			if edge.kind == .fill && edge.role == .border && edge.frame.x == x
				&& edge.frame.y == y && edge.frame.width == 1 && edge.frame.height > 1 {
				break
			}
			if edge.kind != .fill || edge.frame.y < y {
				break
			}
			edge_index++
		}
		edge := layout.items[edge_index] or { continue }
		if edge.kind != .fill || edge.role != .border || edge.frame.x != x || edge.frame.y != y
			|| edge.frame.width != 1 || edge.frame.height <= 1 {
			continue
		}
		visible_width := if header.container >= 0 {
			layout.items[header.container].frame.width
		} else {
			width
		}
		for j in edge_index + 1 .. layout.items.len {
			item := layout.items[j]
			if item.frame.y >= y + edge.frame.height {
				break
			}
			if item.alt == visual_blank_id {
				if b := blank {
					if b.kind == .table_cell {
						regions << TableMenuRegion{ frame: ui.rect(x, y, visible_width, edge.frame.height), position: b.offset }
						break
					}
				}
			}
			if item.kind != .text || item.rendered_start < 0 {
				continue
			}
			index := block_at_rendered(blocks, item.rendered_start, item.rendered_end) or { continue }
			block := blocks[index]
			if block.kind == .table_cell {
				regions << TableMenuRegion{
					frame:    ui.rect(x, y, visible_width, edge.frame.height)
					position: block.spans[0].source_start
				}
				break
			}
		}
	}
	return regions
}

fn table_menu_contains(frame ui.Rect, point TableMenuPointer) bool {
	return point.x >= frame.x && point.x < frame.x + frame.width && point.y >= frame.y
		&& point.y < frame.y + frame.height
}

fn table_menu_anchor(table ui.Rect, viewport ui.Rect, width f64, axis_labels ...bool) ui.Rect {
	clearance := if axis_labels[0] or { false } { table_column_label_height + 2 } else { 0.0 }
	return ui.rect(math.max(viewport.x + 4, table.x + table.width - width),
		math.max(viewport.y, table.y - 26 - clearance), width, 28)
}

fn (app &Desktop) visible_table_menu(frame ui.Rect, pointer ?TableMenuPointer, width f64) ?TableMenuRegion {
	if app.mode != .edit {
		return none
	}
	scroll := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	inset := reader_inset(frame.width) - app.horizontal_offset()
	for table in app.table_regions {
		native := ui.rect(frame.x + inset + table.frame.x, frame.y + table.frame.y - scroll,
			math.min(table.frame.width, frame.width - inset - table.frame.x), table.frame.height)
		if native.y + native.height <= frame.y || native.y >= frame.y + frame.height {
			continue
		}
		if menu := app.table_menu {
			if menu.table_position == table.position {
				return TableMenuRegion{ ...table, frame: native }
			}
			continue
		}
		if point := pointer {
			$if macos {
				// Keep dots visible while crossing either rail. This is visual
				// proximity only; insertion still uses the smaller individual targets.
				hover := ui.rect(native.x - table_row_label_width - 4,
					native.y - table_column_label_height - 4, native.width + table_row_label_width + 8,
					native.height + table_column_label_height + 8)
				if table_menu_contains(frame, point) && table_menu_contains(hover, point) {
					return TableMenuRegion{ ...table, frame: native }
				}
				continue
			}
			anchor := table_menu_anchor(native, frame, width, app.editing_table_cell())
			// Keep the menu reachable across the column labels.
			corridor := ui.rect(anchor.x, anchor.y, anchor.width,
				math.max(anchor.height, native.y - anchor.y + 1))
			if table_menu_contains(frame, point) && (table_menu_contains(native, point)
				|| (app.table_hover == table.position && table_menu_contains(corridor, point))) {
				return TableMenuRegion{ ...table, frame: native }
			}
		}
	}
	return none
}

fn table_menu_width(label string) f64 {
	return math.max(68.0, ui.measure_text_width(label, ui.TextStyle{ size: 12 }) + 20)
}

fn update_table_pointer(x f64, y f64) {
	mut window := unsafe { desktop }
	window.table_pointer = TableMenuPointer{ x: x, y: y }
	mut app := window.current()
	$if macos {
		if app.mode == .edit && app.image_hover_frames.len > 0 && app.image_move == none {
			hover := app.hovered_picture(app.content_frame(ui.bounds()), window.table_pointer)
			if hover != app.image_hover {
				app.image_hover = hover
				ui.request_refresh()
			}
		}
	}
	if app.mode != .edit || (app.table_regions.len == 0 && app.table_insertions.len == 0) || app.table_menu != none {
		return
	}
	app.update_table_hover(app.content_frame(ui.bounds()), window.table_pointer)
}

fn (mut app Desktop) update_table_hover(frame ui.Rect, pointer ?TableMenuPointer) {
	width := table_menu_width(tr(.table_actions) + ' ▾')
	region := app.visible_table_menu(frame, pointer, width) or { TableMenuRegion{ position: -1 } }
	mut insertion := app.table_insertion_at(frame, pointer)
	if insertion == '' {
		if point := pointer { insertion = app.table_insertion_symbol_at(frame, point) }
	}
	if region.position != app.table_hover || insertion != app.table_insert_hover {
		app.table_hover = region.position
		app.table_insert_hover = insertion
		ui.request_refresh()
	}
}

fn (mut app Desktop) table_menu_elements(frame ui.Rect, bounds ui.Rect, theme ui.ComponentTheme, pointer ?TableMenuPointer) []ui.Element {
	if !app.editing_surface() || app.table_block_drag != none || app.table_insert_hover != '' || app.visual.selection.pressed || app.rendered_selection() != none {
		return []
	}
	label := tr(.table_actions) + ' ▾'
	width := table_menu_width(label)
	table := app.visible_table_menu(frame, pointer, width) or {
		app.table_hover = -1
		return []
	}
	app.table_hover = table.position
	// Keep the edge insertion targets live without painting a floating menu over prose.
	$if macos { return [] }
	anchor := table_menu_anchor(table.frame, frame, width, app.editing_table_cell())
	size := ui.TextStyle{ color: theme.foreground, size: 12, align: .center }
	local := ui.rect(0, 0, anchor.width, anchor.height)
	mut elements := [ui.Element{
		...ui.view('table-menu-trigger', anchor, ui.BoxStyle{ transparent: true }, [
			control_glass('table-menu', local, theme),
			ui.button(ui.dropdown_menu_toggle_action(table_menu_id), label, local,
				ui.BoxStyle{ transparent: true, radius: anchor.height / 2 }, size),
		])
		key: 'table-menu-trigger'
	}]
	if menu := app.table_menu {
		if popup := table_menu_popup(menu, anchor, bounds, theme) {
			elements << popup
		}
	}
	return elements
}

fn table_menu_popup(menu VisualTableMenu, anchor ui.Rect, bounds ui.Rect, theme ui.ComponentTheme) !ui.Element {
	// A single-color panel lets the glass replace its background without
	// leaving the dropdown's inset fill over the material.
	popup := ui.dropdown_menu(
		id:     table_menu_id
		state:  menu.state
		items:  menu.cell.menu_items()
		anchor: anchor
		window: bounds
		align:  .end
		theme:  ui.ComponentTheme{ ...theme, border: theme.background }
		label:  tr(.table_actions)
	)!
	mut layers := []ui.Element{cap: popup.children.len}
	for layer in popup.children {
		if layer.accessibility_role != 'menu' {
			layers << layer
			continue
		}
		// Keep the glass in the element tree so hover reconciliation preserves
		// its order below the menu rows.
		mut children := [ui.view('table-menu-glass', ui.rect(0, 0, layer.frame.width,
			layer.frame.height), glass_material(theme, table_menu_radius), [])]
		children << layer.children
		layers << ui.Element{
			...layer
			box:      ui.BoxStyle{ transparent: true, radius: table_menu_radius, shadow: layer.box.shadow }
			children: children
		}
	}
	return ui.Element{ ...popup, key: table_menu_id, children: layers }
}

fn (mut window DesktopWindow) handle_table_menu(action string) bool {
	mut app := window.current()
	if app.handle_table_axis_selection(action) { return true }
	if app.handle_table_insertion(action) { return true }
	if app.mode != .edit {
		return false
	}
	if action == ui.dropdown_menu_toggle_action(table_menu_id) && app.table_menu == none {
		region := app.table_regions.filter(it.position == app.table_hover)[0] or { return true }
		mut position := region.position
		mut cell := if blank := app.current_blank() {
			if blank.offset == position {
				app.blank_table_cell(blank) or { return true }
			} else {
				visual_table_cell(app.source, position) or { return true }
			}
		} else {
			visual_table_cell(app.source, position) or { return true }
		}
		// Keep the cell selected by the user if it belongs to this table.
		if caret, active := app.table_menu_target() {
			lines := table_source_lines(app.source, caret, active) or { []TableSourceLine{} }
			if lines.len > 0 && position >= lines[0].start && position <= lines.last().end {
				position = caret
				cell = active
			}
		}
		app.table_menu = VisualTableMenu{
			table_position: region.position
			position:       position
			cell:           cell
			state:          ui.DropdownMenuState{ open: true }
		}
		ui.refresh()
		return true
	}
	menu := app.table_menu or { return false }
	step := ui.dropdown_menu_update(table_menu_id, menu.cell.menu_items(), menu.state, action) or {
		return false
	}
	window.update_table_menu(menu, step)
	return true
}

fn (mut window DesktopWindow) update_table_menu(menu VisualTableMenu, step ui.DropdownMenuStep) {
	mut app := window.current()
	app.table_menu = if step.state.open {
		?VisualTableMenu(VisualTableMenu{ ...menu, state: step.state })
	} else {
		none
	}
	if step.chosen {
		$if macos {
			if step.item.id in ['grid-dependencies', 'grid-diagnostics'] {
				ui.refresh()
				if step.item.id == 'grid-dependencies' {
					window.show_grid_dependencies(menu.position, menu.cell) or { ui.alert(tr(.formula_dependencies), err.msg()) }
				} else {
					window.show_grid_diagnostics() or { ui.alert(tr(.formula_diagnostics), err.msg()) }
				}
				return
			}
			if step.item.id in ['grid', 'grid-formula'] {
				ui.refresh()
				window.edit_grid(menu.position, menu.cell, step.item.id == 'grid-formula') or {ui.alert(if window.preferences.chinese(){'表格'}else{'Table'},err.msg())}
				return
			}
		}
		operation := TableEditAction.from_string(step.item.id) or { return }
		if app.apply_table_edit(menu.position, menu.cell, operation) {
			window.record_revision_or_restore(mut app)
		} else {
			app.set_status(.visual_edit_source, '')
		}
	}
	app.refresh_visual_at_scroll()
	if !step.state.open {
		app.restore_visual_selection()
		app.reveal_visual_caret()
	}
}
