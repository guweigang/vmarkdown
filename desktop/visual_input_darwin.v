module main

import macos
import math
import ui

#include "@VMODROOT/desktop/text_geometry_darwin.h"
#include "@VMODROOT/desktop/visual_caret_darwin.m"

fn C.vmd_set_visual_caret_rows(macos.Id, voidptr, int)
fn C.vmd_observe_visual_selection(voidptr, f64, fn (&char, int, u64, f64, f64) bool, fn (&char, int, f64, f64, bool, bool) bool)
fn C.vmd_set_visual_reader_ink(macos.Id, macos.Id, &char, &char, int, voidptr, int)

fn C.vmd_font_line_height(macos.Id, macos.Id) f64
fn C.vmd_first_glyph_baseline(macos.Id) f64
fn C.vmd_character_line_y(macos.Id, u64) f64

fn (app &Desktop) queue_native_mode_focus() {
	if app.mode_focus_pending != none {
		C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, restore_native_mode_focus)
	}
}

// The editor might first mount in a deferred render after the toolbar action.
fn restore_native_mode_focus(_ voidptr) {
	mut app := unsafe { desktop }.current()
	selection := app.mode_focus_pending or { return }
	id := if app.mode == .edit { app.visual_id() } else { app.editor_text_id() }
	if native_text_view(id) == none {
		return
	}
	app.mode_focus_pending = none
	// A synchronous mount may already have focused the field. Replaying
	// the old caret now would discard the user's next selection or marked text.
	if app.editor_selection != selection || ui.focused_text_area_id() == id
		|| visual_has_marked_text() || app.visual.selection.range() != none {
		return
	}
	if app.mode == .edit {
		app.restore_visual_selection()
	} else {
		app.apply_editor_selection()
		app.reveal_editor_caret()
	}
}

fn visual_has_marked_text() bool {
	window := macos.Id(active_native_window())
	responder := macos.msg_id(window, 'firstResponder')
	return macos.responds_to(responder, 'hasMarkedText') && macos.msg_bool(responder, 'hasMarkedText')
}

fn C.vmd_set_select_body(fn (&char) bool)

// NSTextView sees just the active block. Extend Select All to the rendered
// document without dispatching drag completion (which can apply a style).
fn select_document_body(identifier &char) bool {
	mut window := unsafe { desktop }
	mut app := window.current()
	id := unsafe { cstring_to_vstring(identifier) }
	if app.mode != .edit || id !in [app.visual_id(), app.passage_input_id()]
		|| app.preview_source != app.source || app.visual.pending_lines > 0
		|| app.editing_table_cell() || app.preview.visual_blocks.len < 2
		|| window.settings_open || window.about_open || window.search.visible {
		return false
	}
	if block := app.preview.visual_blocks[app.visual.active] {
		if block.kind == .code_block && id == app.visual_id() { return false }
	}
	app.visual.selection = VisualSelection{ anchor: 0, end: app.preview.doc.text.len, dragged: true }
	app.refresh_visual_at_scroll()
	return true
}

fn observe_native_selection() {
	C.vmd_set_select_body(select_document_body)
	C.vmd_observe_visual_selection(ui.native_window_handle(), drag_scroll_edge, native_document_drag,
		native_visual_pointer)
	class := macos.allocate_class_pair(macos.get_class('NSObject'), 'VMDSelectionObserver')
	if class == unsafe { nil } {
		return
	}
	macos.add_method(class, 'selectionChanged:', voidptr(native_selection_changed), 'v@:@')
	macos.register_class_pair(class)
	// Retain the observer for the lifetime of the application.
	observer := macos.msg_id(macos.alloc('VMDSelectionObserver'), 'init')
	center := macos.msg_id(macos.get_class('NSNotificationCenter'), 'defaultCenter')
	macos.msg_void_id_sel_id_id(center, 'addObserver:selector:name:object:', observer,
		macos.sel('selectionChanged:'), macos.nsstring('NSTextViewDidChangeSelectionNotification'),
		macos.Id(unsafe { nil }))
}

enum NativeDocumentDragPhase {
	start
	move
	end
	cancel
	double_click
	triple_click
}

fn native_visual_pointer(identifier &char, phase int, x f64, y f64, shift bool, option bool) bool {
	mut window := unsafe { desktop }
	mut app := window.current()
	action := unsafe { cstring_to_vstring(identifier) }
	if action == 'text-export' { return window.start_external_drag() }
	if action == 'text-drop' { return window.text_drop_event(phase,x,y,option) }
	fill := action.starts_with('table:fill-handle:')
	if action == 'table-insert-press' || table_draggable_axis(action) || action.starts_with('table:block-edge:') || fill
		|| action.starts_with(image_move_prefix) {
		stage := match phase {
			int(NativeDocumentDragPhase.start) { NativeDocumentDragPhase.start }
			int(NativeDocumentDragPhase.move) { NativeDocumentDragPhase.move }
			int(NativeDocumentDragPhase.end) { NativeDocumentDragPhase.end }
			int(NativeDocumentDragPhase.double_click) { NativeDocumentDragPhase.double_click }
			else { NativeDocumentDragPhase.cancel }
		}
		if action == 'table-insert-press' {
			return window.handle_table_insert_press(stage, TableMenuPointer{x, y})
		}
		if action.starts_with(image_move_prefix) {
			return window.image_move_pointer(action, stage, TableMenuPointer{x, y})
		}
		if action.starts_with('table:block-edge:') || fill {
			return window.table_block_pointer(stage, TableMenuPointer{x, y}, option, fill)
		}
		return window.handle_table_axis_drag(action, stage, x, y)
	}
	if app.mode != .edit {
		return false
	}
	if phase == int(NativeDocumentDragPhase.cancel) {
		window.stop_drag_scroll()
		app.table_range_drag = none
		app.visual.selection.pressed = false
		ui.request_refresh()
		return true
	}
	if shift {
		frame := app.content_frame(ui.bounds())
		if !table_menu_contains(frame, TableMenuPointer{x, y}) { return false }
		layout := app.reader_display_layout(frame)
		return app.extend_table_range(layout, x - frame.x - reader_inset(frame.width) + app.horizontal_offset(),
			y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id)))
	}
	if phase in [int(NativeDocumentDragPhase.double_click), int(NativeDocumentDragPhase.triple_click)] {
		return window.select_visual_click(x, y, phase == int(NativeDocumentDragPhase.triple_click))
	}
	event_phase := match phase {
		int(NativeDocumentDragPhase.start) { 'down' }
		int(NativeDocumentDragPhase.move) { 'drag' }
		else { 'up' }
	}
	return window.handle_visual_pointer_event(ui.PointerEvent{ action: action, phase: event_phase, x: x, y: y })
}

fn native_document_drag(identifier &char, phase int, anchor u64, window_x f64, window_y f64) bool {
	mut window := unsafe { desktop }
	mut app := window.current()
	if app.mode != .edit || app.visual_id() != unsafe { cstring_to_vstring(identifier) } {
		return false
	}
	if phase == int(NativeDocumentDragPhase.cancel) {
		window.stop_drag_scroll()
		app.table_range_drag = none
		app.visual.selection.pressed = false
		ui.request_refresh()
		return true
	}
	frame := app.content_frame(ui.bounds())
	ending := phase == int(NativeDocumentDragPhase.end)
	if phase == int(NativeDocumentDragPhase.start) && app.table_range_allowed() && app.editing_table_cell() {
		layout := app.reader_display_layout(frame)
		if focus := app.table_axis_focus(layout) {
			app.table_range_drag = TableRangeDrag{source: app.source, position: focus.position,
				axes: focus.axes, anchor: TableCoordinate{focus.row, focus.column}}
		}
	}
	if app.table_range_drag != none {
		layout := app.reader_display_layout(frame)
		if window.extend_table_drag(layout, frame, window_x, window_y, ending) { return true }
	}
	if phase != int(NativeDocumentDragPhase.start) && !app.visual.selection.pressed {
		return false
	}
	if ending { window.stop_drag_scroll() }
	position := app.document_drag_position(frame, window_x, window_y) or {
		if ending {
			app.visual.selection.pressed = false
			app.finish_visual_drag()
		}
		return false
	}
	if phase == int(NativeDocumentDragPhase.start) {
		block := app.preview.visual_blocks[app.visual.active] or { return false }
		if position >= block.range.start && position <= block.range.end
			&& drag_scroll_delta(frame, window_x, window_y) == 0 {
			return false
		}
		text := app.visual_text()
		caret := ui.code_editor_selection_from_native(text, int(anchor), 0).caret
		start := block.range.start + byte_offset(text, caret)
		app.visual.selection = VisualSelection{ anchor: start, pressed: true, dragged: true }
		app.search_highlight = none
		app.review.target = none
	}
	app.visual.selection.end = position
	if ending {
		app.visual.selection.pressed = false
		app.finish_visual_drag()
	} else {
		window.track_drag_scroll(app.id, frame, window_x, window_y)
		app.refresh_visual_at_scroll()
	}
	return true
}

fn native_selection_changed(_ voidptr, _ voidptr, notification voidptr) {
	mut desktop_window := unsafe { desktop }
	if studio_is_key() {
		if !desktop_window.plugin_studio.selection_pending {
			desktop_window.plugin_studio.selection_pending = true
			C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, update_plugin_position)
		}
		if desktop_window.plugin_language.completions.len > 0 {
			// TextKit can emit selection notifications during a view refresh.
			// Check the settled selection after the current AppKit event.
			C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, validate_plugin_completion)
		}
		return
	}
	mut app := desktop_window.current()
	if app.mode != .edit || ui.focused_text_area_id() != app.visual_id() {
		return
	}
	view := macos.msg_id(macos.Id(notification), 'object')
	window := macos.Id(ui.native_window_handle())
	if view != macos.msg_id(window, 'firstResponder') || macos.msg_bool(view,'hasMarkedText') {
		return
	}
	// AppKit already draws a collapsed caret. Only a selection that can
	// open, move or dismiss the formatting menu needs a window refresh.
	range := macos.msg_range(view, 'selectedRange')
	selected := range.length > 0
	// TextKit can repeat the same notification while updating attributes.
	if selected == app.visual.native_selection_active && (!selected ||
		(app.visual.native_selection_start == range.location &&
		app.visual.native_selection_length == range.length &&
		app.visual.native_selection_block == app.visual.active)) { return }
	if !app.visual.replaying_history && app.visual.selection.range() == none {
		if block := app.preview.visual_blocks[app.visual.active] {
			text := app.visual_text()
			if ui.text(app.visual_id()) == text {
				// The next edit may replace the selection with marked text.
				// Record the source range while the native field still matches it.
				selection := ui.code_editor_selection_from_native(text, int(range.location),
					int(range.length))
				app.sync_visual_selection(block, text, selection)
			}
		}
	}
	app.visual.native_selection_active = selected
	app.visual.native_selection_start = range.location
	app.visual.native_selection_length = range.length
	app.visual.native_selection_block = app.visual.active
	ui.request_refresh()
}

fn set_visual_cursor(editing bool) {
	cursor := macos.msg_id(macos.get_class('NSCursor'), if editing {
		'IBeamCursor'
	} else {
		'arrowCursor'
	})
	macos.msg_void(cursor, 'set')
}

fn native_text_view(id string) ?macos.Id {
	window := macos.Id(if id == ui.code_editor_text_id(plugin_studio_editor) { C.vmd_studio_window() } else { ui.native_window_handle() })
	return find_native_text_view(macos.msg_id(window, 'contentView'), id)
}

fn C.vmd_restore_source_scroll_after_layout(macos.Id, macos.Id, f64)

fn (app &Desktop) restore_source_save_scroll(offset f64, after_layout bool) {
	id := ui.code_editor_scroll_id(app.editor_id())
	ui.scroll_to_offset(id, offset)
	if !after_layout { return }
	editor := native_text_view(app.editor_text_id()) or { return }
	content := macos.msg_id(macos.Id(ui.native_window_handle()), 'contentView')
	scroll := find_native_view(content, id, false) or { return }
	C.vmd_restore_source_scroll_after_layout(editor, scroll, offset)
}

fn focus_review_draft(id string) {
	ui.focus(id)
	reveal_review_view('review-draft-composer')
}

fn reveal_review_view(id string) {
	window := macos.Id(ui.native_window_handle())
	content := macos.msg_id(window, 'contentView')
	sidebar := find_native_view(content, 'right-sidebar', false) or { return }
	if view := find_native_view(sidebar, id, false) {
		macos.msg_void_rect(view, 'scrollRectToVisible:', macos.msg_rect(view, 'bounds'))
	}
}

fn find_native_text_view(view macos.Id, id string) ?macos.Id {
	return find_native_view(view, id, true)
}

fn find_native_view(view macos.Id, id string, text_only bool) ?macos.Id {
	if (!text_only || macos.responds_to(view, 'textStorage'))
		&& macos.utf8_string(macos.msg_id(view, 'identifier')) == id {
		return view
	}
	subviews := macos.msg_id(view, 'subviews')
	for i in 0 .. macos.msg_u64(subviews, 'count') {
		child := macos.msg_id_u64(subviews, 'objectAtIndex:', i)
		if found := find_native_view(child, id, text_only) {
			return found
		}
	}
	return none
}

// Run after vlang/ui applies its view diff, including reflows and remounts.
fn update_visual_caret_rows(_ voidptr) {
	app := unsafe { desktop }.current()
	if app.mode == .edit {
		if view := native_text_view(app.visual_id()) {
			rows := app.visual.metrics.caret_rows
			C.vmd_set_visual_caret_rows(view, rows.data, rows.len)
			app.sync_visual_reader_ink(view)
		}
	}
}

fn (app &Desktop) sync_visual_reader_ink(view macos.Id) {
	window := macos.Id(ui.native_window_handle())
	root := macos.msg_id(window, 'contentView')
	reader := find_native_view(root, preview_id, false) or { return }
	glyphs := app.visual.metrics.glyphs
	text := app.visual_text()
	C.vmd_set_visual_reader_ink(view, reader, visual_reader_ink_prefix.str, text.str, text.len,
		glyphs.data, glyphs.len)
}

fn set_visual_native_selection(id string, position int, length int, metrics VisualFieldMetrics) {
	view := native_text_view(id) or { return }
	C.vmd_set_visual_caret_rows(view, metrics.caret_rows.data, metrics.caret_rows.len)
	if metrics.line_height > 0 {
		apply_visual_line_metrics(view, metrics)
	}
	window := macos.Id(ui.native_window_handle())
	if macos.msg_id(window, 'firstResponder') != view {
		ui.focus(id)
	}
	// NSTextView's scrollRangeToVisible is deliberately skipped here. The
	// reader owns the scroll position and reveals the caret on explicit jumps.
	selection := macos.msg_range(view, 'selectedRange')
	if selection.location != u64(position) || selection.length != u64(length) {
		macos.msg_void_range(view, 'setSelectedRange:', macos.range(u64(position), u64(length)))
	}
	(unsafe { desktop }).current().sync_visual_reader_ink(view)
}

fn apply_visual_line_metrics(view macos.Id, metrics VisualFieldMetrics) {
	font := macos.msg_id(view, 'font')
	if font == unsafe { nil } {
		return
	}
	manager := macos.msg_id(view, 'layoutManager')
	container := macos.msg_id(view, 'textContainer')
	macos.msg_void_f64(container, 'setLineFragmentPadding:', 0)
	inset := macos.msg_point(view, 'textContainerInset')
	if inset.x != 5 {
		macos.msg_void_point(view, 'setTextContainerInset:', macos.point(5, inset.y))
	}
	line_height := C.vmd_font_line_height(manager, font)

	style := macos.msg_id(macos.msg_id(view, 'defaultParagraphStyle'), 'mutableCopy')
	if style == unsafe { nil } {
		return
	}
	macos.msg_void_f64(style, 'setLineSpacing:', math.max(0, metrics.line_height - line_height))
	macos.msg_void_f64(style, 'setFirstLineHeadIndent:', 0)
	macos.msg_void_f64(style, 'setTailIndent:', 0)
	if metrics.tab_interval > 0 {
		macos.msg_void_f64(style, 'setDefaultTabInterval:', metrics.tab_interval)
		macos.msg_void1(style, 'setTabStops:', macos.msg_id(macos.get_class('NSArray'), 'array'))
	}
	macos.msg_void1(view, 'setDefaultParagraphStyle:', style)
	storage := macos.msg_id(view, 'textStorage')
	length := macos.msg_u64(storage, 'length')
	macos.msg_void(storage, 'beginEditing')
	full_range := macos.range(0, length)
	text := macos.utf8_string(macos.msg_id(view, 'string'))
	set_visual_paragraph_style(storage, style, full_range, text, metrics.indent)
	kern := macos.nsstring('NSKern')
	macos.msg_void_id_range(storage, 'removeAttribute:range:', kern, full_range)
	for gap in metrics.gaps {
		if gap.offset > text.len {
			continue
		}
		prefix := text[..gap.offset]
		end := macos.msg_u64(macos.nsstring(prefix), 'length')
		count := if prefix.runes().last() > 0xffff { u64(2) } else { u64(1) }
		amount := macos.msg_id_f64(macos.get_class('NSNumber'), 'numberWithDouble:', gap.points)
		macos.msg_void_id_id_range(storage, 'addAttribute:value:range:', kern, amount,
			macos.range(end - count, count))
	}
	macos.msg_void(storage, 'endEditing')
	if length > 0 {
		if tail := visual_wrap_inset(view, manager, container, text, metrics) {
			wrapped_style := macos.msg_id(style, 'mutableCopy')
			macos.msg_void_f64(wrapped_style, 'setTailIndent:', -tail)
			macos.msg_void(storage, 'beginEditing')
			set_visual_paragraph_style(storage, wrapped_style, full_range, text, metrics.indent)
			macos.msg_void(storage, 'endEditing')
			macos.release(wrapped_style)
		}
		// AppKit floors the text container origin to a whole point. Align in
		// document coordinates so the field's rounded frame and inset don't
		// independently shift the glyph above the reader baseline.
		frame_top := macos.msg_rect(view, 'frame').y
		top := math.max(0, math.round(metrics.baseline) - math.round(frame_top) -
			math.round(C.vmd_first_glyph_baseline(manager)))
		if inset.y != top {
			macos.msg_void_point(view, 'setTextContainerInset:', macos.point(5, top))
		}
	}
	macos.release(style)
}

fn set_visual_paragraph_style(storage macos.Id, style macos.Id, range macos.Range, text string, indent f64) {
	key := macos.nsstring('NSParagraphStyle')
	macos.msg_void_id_id_range(storage, 'addAttribute:value:range:', key, style, range)
	if indent > 0 {
		first := macos.msg_id(style, 'mutableCopy')
		macos.msg_void_f64(first, 'setFirstLineHeadIndent:', indent)
		end := text.index_u8(`\n`)
		prefix := if end >= 0 { text[..end + 1] } else { text }
		length := macos.msg_u64(macos.nsstring(prefix), 'length')
		macos.msg_void_id_id_range(storage, 'addAttribute:value:range:', key, first,
			macos.range(0, length))
		macos.release(first)
	}
}

// AppKit may fit a word the reader wrapped, such as next to inline code.
// Test the reader's occupied width and keep the adjustment only if it
// reproduces the first wrap without moving the previous word to a new line.
fn visual_wrap_inset(view macos.Id, manager macos.Id, container macos.Id, text string, metrics VisualFieldMetrics) ?f64 {
	macos.msg_void1(manager, 'ensureLayoutForTextContainer:', container)
	width := macos.msg_rect(view, 'frame').width - 10
	fit := metrics.wrap_width + 1
	if metrics.wrap_start <= 0 || metrics.wrap_start >= text.len || fit >= width {
		return none
	}
	prefix := text[..metrics.wrap_start]
	offset := macos.msg_u64(macos.nsstring(prefix), 'length')
	if C.vmd_character_line_y(manager, offset) != 0 {
		return none
	}
	before := macos.msg_u64(macos.nsstring(prefix.trim_right(' \t\r\n')), 'length')
	if before == 0 {
		return none
	}
	size := macos.msg_point(container, 'containerSize')
	macos.msg_void_bool(container, 'setWidthTracksTextView:', false)
	macos.msg_void_point(container, 'setContainerSize:', macos.point(fit, size.y))
	matches := C.vmd_character_line_y(manager, offset) > 0
		&& C.vmd_character_line_y(manager, before - 1) == 0
	macos.msg_void_point(container, 'setContainerSize:', size)
	macos.msg_void_bool(container, 'setWidthTracksTextView:', true)
	return if matches { width - fit } else { none }
}

fn source_native_caret_row(id string, index int, eof_newline bool) ?f64 {
	view := native_text_view(id)?
	storage := macos.msg_id(view, 'textStorage')
	length := macos.msg_u64(storage, 'length')
	if length == 0 {
		return 0.0
	}
	manager := macos.msg_id(view, 'layoutManager')
	container := macos.msg_id(view, 'textContainer')
	mut character := u64(index)
	origin := macos.msg_rect(view, 'frame').y + macos.msg_point(view, 'textContainerOrigin').y
	if character >= length {
		if eof_newline {
			macos.msg_void1(manager, 'ensureLayoutForTextContainer:', container)
			extra := macos.msg_rect(manager, 'extraLineFragmentRect')
			if extra.height > 0 {
				return origin + extra.y
			}
		}
		character = length - 1
	}
	return origin + C.vmd_character_line_y(manager, character)
}
