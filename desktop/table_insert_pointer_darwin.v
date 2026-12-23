module main

import math
import ui

// The preview button can disappear when scrolling or a pointer update changes
// hover. Keep ownership at the window from mouse-down through mouse-up.
fn (mut window DesktopWindow) handle_table_insert_press(phase NativeDocumentDragPhase, point TableMenuPointer) bool {
	mut app := window.current()
	frame := app.content_frame(ui.bounds())
	if phase == .start {
		window.table_insert_press = none
		if window.about_open || window.settings_open || window.search.visible { return false }
		action := app.table_insertion_at(frame, point)
		// The painted rim can extend over an axis. It keeps hover and absorbs
		// a click, while insertion still requires the original hit rectangle.
		if action == '' { return app.table_insertion_symbol_at(frame, point) != '' }
		target := app.table_insertions.filter(it.id == action)[0] or { return false }
		local := app.table_insertion_point(frame, point)
		if app.table_insert_hover != action
			&& ((!target.continuation && target.position != app.table_hover) || !table_menu_contains(target.marker, local)) {
			return false
		}
		window.table_insert_press = TableInsertionPress{
			document: app.id
			source:   app.source
			target:   action
			point:    point
		}
		return true
	}
	press := window.table_insert_press or { return true }
	distance := math.max(math.abs(point.x - press.point.x), math.abs(point.y - press.point.y))
	if phase == .move && distance < table_axis_drag_threshold { return true }
	window.table_insert_press = none
	// Resolve mouse-up in the live viewport. Momentum may move the same hot
	// zone under the pointer, but a neighboring insert point cannot take over.
	if phase == .end && distance < table_axis_drag_threshold && app.id == press.document && app.source == press.source
		&& app.table_insertion_at(frame, point) == press.target {
		if target := app.table_insertions.filter(it.id == press.target)[0] {
			app.commit_table_insertion(target)
		}
	}
	return true
}
