module main

import math
import ui

fn (app &Desktop) editing_surface() bool {
	return app.mode == .edit && !app.read_only
}

fn (app &Desktop) reading_surface() bool {
	return app.mode == .preview || (app.mode == .edit && app.read_only)
}

fn (mut window DesktopWindow) toggle_read_only() {
	mut app := window.current()
	if app.id == '' || visual_has_marked_text() {
		return
	}
	selection := app.rendered_selection()
	app.remember_passage()
	app.capture_view()
	was_paginated := app.uses_reader_pages()
	frame := app.content_frame(ui.bounds())
	// Preserve the visible line when changing between full and windowed layout.
	anchor := if app.mode == .edit && !app.paged && app.preview_y > 0 {
		reader_top_line(app.reader_display_layout(frame), app.preview_y)
	} else {
		none
	}
	previous_y := app.preview_y
	app.read_only = !app.read_only
	app.object_drag = none
	app.table_menu = none
	app.table_insert_hover = ''
	app.table_axis_selection = none
	app.table_axis_drag = none
	app.table_block_drag = none
	app.slash_menu = none
	app.snippet = none
	app.paint_design = none
	app.mode_focus_pending = none
	if app.mode != .source && app.read_only {
		if range := selection {
			if app.visual.selection.range() == none {
				app.visual.selection = VisualSelection{ anchor: range.start, end: range.end }
			}
		}
	} else if app.editing_surface() {
		if app.visual.selection.range() == none {
			app.prepare_visual_editor()
		} else {
			app.activate_selected_block()
		}
		app.mode_focus_pending = app.editor_selection
	}
	is_paginated := app.uses_reader_pages()
	if is_paginated != was_paginated {
		app.reader_scroll = none
		if is_paginated {
			app.reader_layout = none
			app.blank_reader_layout = none
			// Short reports already had an exact editing layout. Measure the bounded
			// prefix before anchoring so estimated UTF-8 line wraps cannot shift it.
			if app.preview.doc.root.children.len <= 8 * reader_page_blocks && app.source.len <= 65536 {
				app.prepare_reader_pages(frame.width)
				for i in 0 .. app.reader_pages.pages.len { app.measure_reader_page(i) }
			}
		}
		if previous := anchor {
			at := previous.rendered_start
			layout := app.reader_layout_for_range(frame, ui.TextViewRange{ start: at, end: at })
			if line := layout.range_rect(at, at) {
				app.preview_y = math.max(0, line.y + previous_y - previous.frame.y)
			}
		}
	}
	// Rebuilding the native views can synchronously report a temporary scroll position.
	offset := if app.mode == .source { app.editor_y } else { app.preview_y }
	window.install_menus()
	ui.refresh()
	if app.mode == .source {
		app.apply_editor_selection()
		ui.scroll_to_offset(ui.code_editor_scroll_id(app.editor_id()), offset)
	} else {
		if app.editing_surface() {
			app.restore_visual_selection()
		} else {
			focus_document_preview()
		}
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), offset)
	}
	window.checkpoint_drafts({}, true)
}

fn review_view_action(action string) bool {
	return action in ['review:show', 'review:next', 'review:previous', 'review:reset-filter',
		'review:display', 'review:filter', 'review:original', 'review:final', 'review:all',
		'review:simple', 'review:reload'] || action.starts_with('review:section:')
		|| action.starts_with('review:ai:locate:') || action.starts_with('review:expand:') || action.starts_with('review:locate:')
}

fn (app &Desktop) permits_document_action(action string) bool {
	if !app.read_only {
		return true
	}
	if action.starts_with('review:') {
		return review_view_action(action)
	}
	if action.starts_with('paper:') {
		return action in ['paper:toggle', 'paper:spread', 'paper:widows', 'paper:preview', 'paper:show', 'paper:print', 'paper:docx']
			|| action.starts_with('paper:zoom:')
	}
	if action.starts_with('inspector:') {
		return action in ['inspector:show','inspector:document','inspector:data','inspector:back'] || action.starts_with('inspector:tab:') || action.starts_with('inspector:link:')
	}
	return !action.starts_with('format:') && !action.starts_with('grid:')
		&& !action.starts_with('structure:') && !action.starts_with('object:')
		&& !action.starts_with('table:') && !action.starts_with(preview_task_action)
		&& (!action.starts_with('style:') || action == 'style:show')
		&& action != 'ruler-paragraph' && action != app.visual_id()
		&& action != app.editor_text_id()
}
