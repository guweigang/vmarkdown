module main

import ui

fn (mut app Desktop) update_windows_visual_edit(mut window DesktopWindow, before string) {
	app.visual.native_line_stable = false
	app.apply_visual_input(window, before)
	if app.windows_native_line_matches(window) {
		if !window.edit_chrome_pending {
			window.edit_chrome_pending = true
			// The native control already displays the edit and caret. Build
			// the outline, document state and count at a bounded cadence.
			ui.after(0.09, windows_flush_edit_chrome)
		}
		return
	}
	if app.review.tracking && app.visual.pending_lines == 0 {
		app.sync_visual_editor_text()
	}
	ui.refresh()
	if app.visual.pending_lines == 0 {
		app.restore_visual_selection()
		app.reveal_visual_caret()
	}
}

fn (app &Desktop) windows_native_line_matches(window &DesktopWindow) bool {
	if !app.visual.native_line_stable || app.visual.pending_lines > 0 || app.visual.blank != none
		|| app.review.tracking || app.review.entries.len > 0 || app.review.draft != none
		|| app.visual.native_selection_active || app.visual.selection.range() != none
		|| app.slash_menu != none || app.snippet != none || app.table_regions.len > 0
		|| app.search_highlight != none || window.search.visible
		|| ui.focused_text_area_id() != app.visual_id() {
		return false
	}
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	text := app.visual_text()
	if ui.text(app.visual_id()) != text {
		return false
	}
	selection := desktop_text_selection(app.visual_id(), text)
	position := block.rendered_position(app.source_caret()) - block.range.start
	return selection.anchor == selection.caret && byte_offset(text, selection.caret) == position
}

fn windows_flush_edit_chrome() {
	mut window := unsafe { desktop }
	window.edit_chrome_pending = false
}
