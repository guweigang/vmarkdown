module main

import math
import ui

const desktop_uses_appkit = $if macos { true } $else { false }

struct DesktopTextSelection {
	id       string
	location int
	length   int
}

struct SourceHighlight {
	text string
	dark bool
}

struct SourceEditorView {
	config  ui.CodeEditorConfig
	exact   bool
	element ui.Element
}

fn desktop_text_selection(id string, text string) ui.TextSelection {
	$if linux {
		return ui.get_embedded_text_editor(id, text).selection
	} $else {
		return ui.code_editor_selection_from_native(text, ui.text_area_caret(id),
			ui.text_area_selection_length(id))
	}
}

fn (app &Desktop) editor_id() string {
	return 'markdown-editor:${app.id}'
}

fn (app &Desktop) editor_text_id() string {
	return ui.code_editor_text_id(app.editor_id())
}

fn (app &Desktop) editor_config(frame ui.Rect) ui.CodeEditorConfig {
	return ui.CodeEditorConfig{
		id:           app.editor_id()
		frame:        frame
		text:         if app.review.tracking { app.original.text } else { app.source }
		selection:    app.editor_selection
		focused:      ui.focused_text_area_id() == app.editor_text_id()
		language:     .markdown
		highlight:    !desktop_uses_appkit
		soft_wrap:    true
		read_only:    app.review.tracking
		bordered:     false
		auto_close:   false
		smart_indent: false
		current_line: false
		font_size:    15
		theme:        ui.code_editor_theme(desktop_is_dark())
		label:        tr(.markdown_source)
	}
}

fn (mut app Desktop) read_editor() {
	id := app.editor_text_id()
	native := if app.review.tracking { app.original.text } else { ui.text(id) }
	mut source := native
	mut selection := desktop_text_selection(id, native)
	$if windows {
		if app.windows_source_viewport {
			declared := if app.review.tracking {
				windows_source_native_text(native)
			} else {
				native
			}
			source = windows_source_model_text(app.source, declared)
			selection = windows_source_convert_selection(declared, source, desktop_text_selection(id,
				declared))
		}
	}
	if source != app.source {
		app.visual.history = VisualEditHistory{}
		app.source_vertical = none
		app.search_highlight = none
		app.source = source
		app.review.target = none
		app.sync_source_outline()
	}
	app.editor_selection = selection
}

fn (mut app Desktop) sync_source_outline() {
	rows := source_headings(app.source) or { []OutlineHeading{} }
	app.source_outline = rows.filter(it.label.len > 0 && it.source_offset >= 0)
	app.selected = -1
}

fn (app &Desktop) headings() []OutlineHeading {
	return if app.mode == .source { app.source_outline } else { app.preview.headings }
}

fn (mut app Desktop) select_heading(index int) {
	rows := app.headings()
	heading := rows[index] or { return }
	app.selected = index
	app.search_highlight = none
	if heading.source_offset >= 0 && heading.source_offset <= app.source.len {
		app.set_source_caret(heading.source_offset)
		if app.mode == .source {
			app.apply_editor_selection()
			app.reveal_editor_caret()
		} else if app.mode == .edit {
			app.visual.active = app.block_for_source() or { -1 }
			ui.refresh()
			app.restore_visual_selection()
		}
	}
	if app.mode != .source {
		app.jump(heading.range)
	}
}

fn (mut app Desktop) capture_view() {
	if (unsafe { desktop }).about_open {
		return
	}
	app.capture_sidebar_scroll()
	$if windows && desktop_native_document ? {
		if windows_native_sync(mut app, false) {
			return
		}
	}
	if app.mode == .source {
		app.read_editor()
		app.visual.initialized = true
		app.editor_y = ui.scroll_offset(ui.code_editor_scroll_id(app.editor_id()))
		$if windows {
			if app.windows_source_viewport {
				app.windows_source_line = windows_source_scroll_line(app.editor_text_id())
			}
		}
	} else if app.id.len > 0 {
		if app.mode == .edit && !app.review.tracking && !app.visual.selection.pressed && app.visual.selection.range() == none
			&& (app.visual.active >= 0 || app.preview.doc.text == '' || app.current_blank() != none) {
			app.use_visual_selection(true)
		}
		app.preview_y = ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	}
}

fn (app &Desktop) apply_editor_selection() {
	$if windows && desktop_native_document ? {
		if windows_native_reveal(app, true) {
			return
		}
	}
	$if windows {
		if app.windows_source_viewport {
			id := app.editor_text_id()
			C.vmd_windows_source_remove_edge(ui.windows_native_view_handle(id))
			text := windows_source_native_text(app.source)
			selection := windows_source_convert_selection(app.source, text, app.editor_selection)
			location, length := ui.code_editor_selection_to_native(text, selection)
			ui.focus(id)
			ui.text_area_set_selection(id, location, length)
			return
		}
	}
	location, length := ui.code_editor_selection_to_native(app.source, app.editor_selection)
	$if linux {
		apply_linux_text_selection(app.editor_text_id(), location, length)
	} $else {
		ui.focus(app.editor_text_id())
		ui.text_area_set_selection(app.editor_text_id(), location, length)
	}
}

fn (mut app Desktop) restore_editor() {
	offset := app.editor_y
	app.apply_editor_selection()
	$if windows {
		if app.windows_source_viewport && !app.reveal_source {
			windows_scroll_source_to_line(app.editor_text_id(), app.windows_source_line)
			return
		}
	}
	if app.reveal_source {
		app.reveal_editor_caret()
	} else {
		ui.scroll_to_offset(ui.code_editor_scroll_id(app.editor_id()), offset)
	}
	app.reveal_source = false
}

// The text view and its scrolling container are separate AppKit views.
// A native selection can succeed even when its row stays outside the viewport.
fn (app &Desktop) reveal_editor_caret() {
	$if windows {
		if app.windows_source_viewport {
			windows_reveal_source_field(app.editor_text_id())
			return
		}
	}
	frame := app.content_frame(ui.bounds())
	y := app.source_caret_y(frame) or { return }
	id := ui.code_editor_scroll_id(app.editor_id())
	offset := ui.scroll_offset(id)
	if y < offset || y + 24 > offset + frame.height {
		ui.scroll_to_offset(id, if y > frame.height / 3 { y - frame.height / 3 } else { 0.0 })
	}
}

fn (app &Desktop) source_caret_y(frame ui.Rect) ?f64 {
	$if macos {
		caret := app.editor_selection.caret
		index, _ := ui.code_editor_selection_to_native(app.source, ui.TextSelection{ anchor: caret, caret: caret })
		return source_native_caret_row(app.editor_text_id(), index, app.source.ends_with('\n'))
	} $else {
		return ui.code_editor_caret_rect(app.editor_config(frame)).y
	}
}

fn (mut app Desktop) switch_mode(mode DesktopMode) {
	if app.id == '' || app.mode == mode {
		return
	}
	app.capture_view()
	app.table_menu = none
	app.slash_menu = none
	app.snippet = none
	app.restore_document_mode(mode)
}

fn (mut app Desktop) restore_document_mode(mode DesktopMode) {
	if app.mode == .source && (app.preview_suspended || app.source != app.preview_source) {
		app.update_preview() or {
			app.set_status(.preview_failed, err.msg())
			ui.refresh()
			return
		}
	}
	frame := app.content_frame(ui.bounds())
	// Translate between paged and complete layouts using a rendered line.
	anchor := if app.mode != .source && mode != .source && !app.visual.initialized
		&& app.preview_y > 0 {
		layout := app.reader_display_layout(frame)
		reader_top_line(layout, app.preview_y)
	} else {
		none
	}
	app.reader_scroll = none
	app.visual.selection = VisualSelection{}
	app.search_highlight = none
	app.visual.vertical_goal = none
	app.source_vertical = none
	app.source_highlight = none
	app.mode = mode
	$if macos {
		app.mode_focus_pending = if mode == .preview { none } else { app.editor_selection }
	}
	app.refresh_revision_projection()
	if mode == .source {
		app.reveal_source = true
		ui.refresh()
		app.restore_editor()
		return
	}
	if mode == .edit {
		if previous := anchor {
			if block := block_at_rendered(app.preview.visual_blocks, previous.rendered_start,
				previous.rendered_start) {
				app.set_source_caret(app.preview.visual_blocks[block].source_position_after_boundary(previous.rendered_start))
			}
		}
		app.prepare_visual_editor()
	}
	if previous := anchor {
		range := ui.TextViewRange{ start: previous.rendered_start, end: previous.rendered_start }
		layout := app.reader_layout_for_range(frame, range)
		if line := layout.range_rect(range.start, range.end) {
			app.preview_y = math.max(0, line.y + app.preview_y - previous.frame.y)
		}
	}
	ui.refresh()
	ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
	if app.visual.initialized {
		app.reveal_visual_caret()
	}
	if mode == .edit {
		app.restore_visual_selection()
	}
}

fn (mut app Desktop) source_view(frame ui.Rect) !ui.Element {
	app.editor_mount_y = app.editor_y
	config := app.editor_config(frame)
	$if windows {
		// An EDIT as tall as a long, wrapped buffer can exceed Win32's
		// paintable child extent. Keep that buffer in a viewport-sized EDIT.
		if app.windows_source_viewport || config.text.len >= 64 * 1024 {
			app.windows_source_viewport = true
			return app.windows_bounded_source(frame, config)
		}
	}
	exact := ui.text_measurement_exact()
	editor := if cached := app.source_editor_view {
		if cached.exact == exact && cached.config == config {
			cached.element
		} else {
			app.build_source_editor(config, exact)!
		}
	} else {
		app.build_source_editor(config, exact)!
	}
	$if macos {
		app.schedule_source_highlight(config.theme.dark)
		app.queue_native_mode_focus()
	}
	$if windows {
		if windows_source_field_needs_viewport(editor) {
			app.windows_source_viewport = true
			return app.windows_bounded_source(frame, config)
		}
	}
	return window_source_gutter(editor, app.editor_mount_y, frame.height)
}

fn (mut app Desktop) build_source_editor(config ui.CodeEditorConfig, exact bool) !ui.Element {
	editor := ui.code_editor(config)!
	app.source_editor_view = SourceEditorView{ config: config, exact: exact, element: editor }
	return editor
}

// The native text area keeps its complete buffer. Only the line number buttons
// need to be mounted near the viewport.
fn window_source_gutter(element ui.Element, offset f64, height f64) ui.Element {
	if element.key == 'gutter' {
		return ui.Element{
			...element
			children: element.children.filter(it.frame.y < offset + 2 * height
				&& it.frame.y + it.frame.height > offset - height)
		}
	}
	if element.key == 'body' || element.children.len == 0 {
		return element
	}
	return ui.Element{
		...element
		children: element.children.map(window_source_gutter(it, offset, height))
	}
}

fn source_utf16_offsets(source string) []u64 {
	mut offsets := [u64(0)]
	mut offset := u64(0)
	for r in source.runes() {
		offset += if r > 0xffff { u64(2) } else { u64(1) }
		offsets << offset
	}
	return offsets
}
