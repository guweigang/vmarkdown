module main

import macos
import math
import os
import ui

fn C.dispatch_time(u64, i64) u64
fn C.dispatch_after_f(u64, voidptr, voidptr, fn (voidptr))

struct VisualEditChrome {
	split    bool
	active   int
	dirty    bool
	status   string
	selected int
	headings []OutlineHeading
}

fn (window &DesktopWindow) can_split_visual_edit(app &Desktop) bool {
	$if desktop_perf ? {
		if os.getenv('VMD_PERF_FULL_EDIT_REFRESH') == '1' {
			return false
		}
	}
	if app.visual.active >= 0 && app.has_paragraph_controls() {
		block := app.preview.visual_blocks[app.visual.active] or { return false }
		if block.kind != .paragraph || block.spans.len != 1 || !block.spans[0].verbatim {
			return false
		}
	}
	return app.visual.active >= 0 && app.reader_layout != none && app.visual.blank == none
		&& app.slash_menu == none && app.snippet == none && app.table_menu == none
		&& app.table_hover < 0 && !window.search.visible && app.search_highlight == none
		&& app.visual.selection.range() == none && !app.visual.native_selection_active
		&& !app.review.tracking && app.review.target == none && app.review.draft == none
		&& (!app.sidebar_visible || app.sidebar_tab in [.outline, .properties])
}

fn (app &Desktop) has_paragraph_controls() bool {
	return app.ruler_visible() || (app.sidebar_visible && app.sidebar_tab == .properties)
}

fn (window &DesktopWindow) visual_edit_chrome(app &Desktop) VisualEditChrome {
	if !window.can_split_visual_edit(app) {
		return VisualEditChrome{}
	}
	return VisualEditChrome{
		split:    true
		active:   app.visual.active
		dirty:    app.dirty()
		status:   app.footer_status()
		selected: app.selected
		headings: if app.navigation == .outline { app.headings() } else { []OutlineHeading{} }
	}
}

fn (mut app Desktop) update_native_visual_edit(window &DesktopWindow, before string, chrome VisualEditChrome) {
	editor_id := app.visual_id()
	app.visual.native_line_stable = false
	app.apply_visual_input(window, before)
	if app.source != before {
		clear_native_visual_undo(editor_id)
	}
	if app.review.tracking {
		// NSTextView can still be finishing its deletion command when it
		// notifies the delegate. Restore retained glyphs after it returns.
		C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, refresh_native_review_edit)
		return
	}
	same_editor := chrome.split && window.can_split_visual_edit(app) && app.visual.active == chrome.active
		&& ui.focused_text_area_id() == app.visual_id()
	native_caret := same_editor && app.has_current_native_line()
	if same_editor {
		if !native_caret {
			frame := app.content_frame(ui.bounds())
			ui.refresh_element(ui.text_view_scroll_id(preview_id), app.document_view(frame, desktop_theme()))
		}
		queue_edit_chrome(EditChromeChanges{
			paragraph_layout: !native_caret && app.has_paragraph_controls()
			header:  chrome.dirty != app.dirty()
			footer:  chrome.status != app.footer_status() || chrome.dirty != app.dirty()
			outline: app.navigation == .outline && (chrome.selected != app.selected
				|| !same_outline_rows(chrome.headings, app.headings()))
		})
	} else {
		ui.refresh()
	}
	if app.visual.pending_lines == 0 {
		if !native_caret {
			app.restore_visual_selection()
		}
		app.reveal_visual_caret()
	}
}

fn clear_native_visual_undo(id string) {
	if editor := native_text_view(id) {
		manager := macos.msg_id(editor, 'undoManager')
		if !macos.msg_bool(manager, 'isUndoing') && !macos.msg_bool(manager, 'isRedoing') {
			// Committed edits are in Markdown history. AppKit should only undo text
			// that has not reached the document yet, such as a trailing space.
			macos.msg_void(editor, 'breakUndoCoalescing')
			macos.msg_void(manager, 'removeAllActions')
		}
	}
}

fn refresh_native_review_edit(_ voidptr) {
	app := (unsafe { desktop }).current()
	if app.mode != .edit || !app.review.tracking || visual_has_marked_text() {
		return
	}
	focused := ui.focused_text_area_id() == app.visual_id()
	if app.visual.pending_lines == 0 {
		app.sync_visual_editor_text()
	}
	ui.refresh()
	if focused && app.visual.pending_lines == 0 {
		app.restore_visual_selection()
		app.reveal_visual_caret()
	}
}

fn (app &Desktop) has_current_native_line() bool {
	$if desktop_perf ? {
		if os.getenv('VMD_PERF_BODY_EDIT_REFRESH') == '1' {
			return false
		}
	}
	if !app.visual.native_line_stable || app.visual.pending_lines > 0
		|| app.table_regions.len > 0 || app.review.entries.len > 0 {
		return false
	}
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	text := app.visual_text()
	id := app.visual_id()
	if ui.text(id) != text || app.editor_selection.anchor != app.editor_selection.caret {
		return false
	}
	selection := desktop_text_selection(id, text)
	position := block.rendered_position(app.source_caret()) - block.range.start
	if selection.anchor != selection.caret || byte_offset(text, selection.caret) != position {
		return false
	}
	// NSTextView already owns the text, style, caret and undo history.
	// A later structural or viewport refresh will use the updated model.
	$if desktop_perf ? {
		C.vmd_perf_use_native_line()
	}
	return true
}

// The UI rows only show labels and levels. Their jump coordinates always
// come from the current model when the row is activated.
fn same_outline_rows(before []OutlineHeading, after []OutlineHeading) bool {
	if before.len != after.len {
		return false
	}
	for i, row in before {
		if row.label != after[i].label || row.level != after[i].level {
			return false
		}
	}
	return true
}

fn queue_edit_chrome(changes EditChromeChanges) {
	if !changes.header && !changes.footer && !changes.outline && !changes.paragraph_layout {
		return
	}
	mut window := unsafe { desktop }
	pending := window.edit_chrome
	window.edit_chrome = EditChromeChanges{
		header:  pending.header || changes.header
		footer:  pending.footer || changes.footer
		outline: pending.outline || changes.outline
		paragraph_layout: pending.paragraph_layout || changes.paragraph_layout
	}
	if !window.edit_chrome_pending {
		window.edit_chrome_pending = true
		C.dispatch_after_f(C.dispatch_time(0, 100_000_000), C.dispatch_get_main_queue(),
			unsafe { nil }, flush_edit_chrome)
	}
}

fn flush_edit_chrome(_ voidptr) {
	mut window := unsafe { desktop }
	changes := window.edit_chrome
	window.edit_chrome_pending = false
	window.edit_chrome = EditChromeChanges{}
	if !changes.header && !changes.footer && !changes.outline && !changes.paragraph_layout {
		return
	}
	mut app := window.current()
	if app.mode != .edit || app.id == '' {
		return
	}
	bounds := ui.bounds()
	theme := desktop_theme()
	frame := app.content_frame(bounds)
	if changes.header {
		ui.refresh_element('document-header', window.tab_header(bounds.width, theme))
		update_window_edited(app.dirty())
	}
	if changes.footer {
		y := math.max(document_top() + 72.0, bounds.height - footer_height)
		ui.refresh_element('document-footer', app.footer(0, y, bounds.width, theme))
	}
	if changes.paragraph_layout && app.ruler_visible() {
		app.ruler_offset = app.horizontal_offset()
		ui.refresh_element('layout-ruler', app.layout_ruler(frame, theme))
	}
	if frame.x>0 && (app.navigation==.pages || (changes.outline && app.navigation==.outline)) {
		ui.refresh_element('document-navigation',app.navigation_panel(frame.x,app.panel_height(bounds.height),theme))
	}
	if app.sidebar_visible && changes.paragraph_layout && app.sidebar_tab==.properties {
		divider := frame.x + frame.width
		ui.refresh_element('right-sidebar', app.sidebar(divider, bounds.width - divider,
			app.panel_height(bounds.height), theme))
	}
	update_toolbar_glass(unsafe { nil })
}
