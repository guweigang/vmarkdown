module main

import macos
import math
import ui

#include "@VMODROOT/desktop/text_geometry_darwin.h"
#include "@VMODROOT/desktop/visual_caret_darwin.m"

fn C.vmd_set_visual_caret_rows(macos.Id, voidptr, int)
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
	if app.editor_selection != selection {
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
	window := macos.Id(ui.native_window_handle())
	responder := macos.msg_id(window, 'firstResponder')
	return macos.responds_to(responder, 'hasMarkedText') && macos.msg_bool(responder, 'hasMarkedText')
}

fn observe_native_selection() {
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

fn native_selection_changed(_ voidptr, _ voidptr, notification voidptr) {
	mut desktop_window := unsafe { desktop }
	if desktop_window.plugin_studio.open {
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
	if view != macos.msg_id(window, 'firstResponder') {
		return
	}
	// AppKit already draws a collapsed caret. Only a selection that can
	// open, move or dismiss the formatting menu needs a window refresh.
	selected := macos.msg_range(view, 'selectedRange').length > 0
	needs_refresh := selected || app.visual.native_selection_active
	app.visual.native_selection_active = selected
	if needs_refresh {
		ui.request_refresh()
	}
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
	window := macos.Id(ui.native_window_handle())
	return find_native_text_view(macos.msg_id(window, 'contentView'), id)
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
