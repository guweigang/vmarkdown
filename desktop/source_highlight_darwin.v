module main

import macos
import ui

#include <dispatch/dispatch.h>
#include "@VMODROOT/desktop/source_layout_darwin.h"

fn C.dispatch_get_main_queue() voidptr
fn C.dispatch_async_f(voidptr, voidptr, fn (voidptr))
fn C.vmd_measure_source_text(macos.Id, &f64, int) f64

fn fit_current_source(_ voidptr) {
	mut window := unsafe { desktop }
	mut app := window.current()
	if app.mode != .source || window.about_open || window.settings_open { return }
	cached := app.source_editor_view or { return }
	if cached.measured { return }
	editor := native_text_view(app.editor_text_id()) or { return }
	if ui.text(app.editor_text_id()) != cached.config.text { return }
	mut rows := []f64{len: cached.config.text.count('\n') + 1}
	height := C.vmd_measure_source_text(editor, rows.data, rows.len)
	if height <= 0 { return }
	app.source_geometry = SourceGeometry{
		text: cached.config.text
		width: cached.config.frame.width
		font_size: cached.config.font_size
		height: height
		rows: rows
	}
	app.source_editor_view = SourceEditorView{
		...cached
		measured: true
		element: source_measured_element(cached.element, height, rows)
	}
	// Apply the measured tree before restoring a reopened document. The
	// initial estimated bounds can be too short to hold its saved offset.
	offset := app.source_restore_offset or { 0.0 }
	app.source_restore_offset = none
	ui.refresh()
	if offset > 0 && window.current().id == app.id && app.mode == .source {
		app.restore_source_save_scroll(offset, true)
	}
}

// Persist TextKit geometry before virtualizing the gutter. Scrolling through
// the last lines must never remount a shorter, estimated document.
fn source_measured_element(el ui.Element, height f64, rows []f64) ui.Element {
	if el.key == 'gutter' {
		mut children := el.children.clone()
		for i, child in children {
			if !child.id.contains(':component:line:') { continue }
			index := child.id.all_after_last(':').int()
			if index < 0 || index >= rows.len { continue }
			children[i] = ui.Element{ ...child, frame: ui.Rect{ ...child.frame, y: rows[index] } }
		}
		return ui.Element{ ...el, frame: ui.Rect{ ...el.frame, height: height }, children: children }
	}
	if el.key == 'text' {
		return ui.Element{ ...el, frame: ui.Rect{ ...el.frame, height: height - el.frame.y } }
	}
	if el.children.len == 0 { return el }
	frame := if el.key == 'body' { ui.Rect{ ...el.frame, height: height } } else { el.frame }
	return ui.Element{ ...el, frame: frame, children: el.children.map(source_measured_element(it, height, rows)) }
}

fn (mut app Desktop) schedule_source_highlight(dark bool) {
	next := SourceHighlight{ text: app.source, dark: dark }
	if previous := app.source_highlight {
		if previous == next {
			return
		}
	}
	app.source_highlight = next
	C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, highlight_current_source)
}

fn highlight_current_source(_ voidptr) {
	window := unsafe { desktop }
	app := window.current()
	if app.mode == .source {
		if pending := app.source_highlight {
			apply_source_highlight(app.editor_text_id(), pending)
		}
	}
}

// The native editor remains a single NSTextView. Apply token styles in a
// batch so AppKit invalidates layout once for the document instead of for each
// run. The caret, undo history, and source buffer remain owned by NSTextView.
fn apply_source_highlight(id string, highlight SourceHighlight) {
	view := native_text_view(id) or { return }
	storage := macos.msg_id(view, 'textStorage')
	font := macos.msg_id(view, 'font')
	if storage == unsafe { nil } || font == unsafe { nil }
		|| macos.utf8_string(macos.msg_id(view, 'string')) != highlight.text {
		return
	}
	theme := ui.code_editor_theme(highlight.dark)
	base := ui.TextStyle{ color: theme.foreground }
	font_manager := macos.msg_id(macos.get_class('NSFontManager'), 'sharedFontManager')
	bold := macos.msg_id_id_u64(font_manager, 'convertFont:toHaveTrait:', font, 2)
	italic := macos.msg_id_id_u64(font_manager, 'convertFont:toHaveTrait:', font, 1)
	bold_italic := macos.msg_id_id_u64(font_manager, 'convertFont:toHaveTrait:', font, 3)
	offsets := source_utf16_offsets(highlight.text)
	color_attr := macos.nsstring('NSColor')
	font_attr := macos.nsstring('NSFont')
	full_range := macos.range(0, offsets.last())
	mut colors := map[u32]macos.Id{}
	base_color := source_native_color(base.color)
	macos.msg_void(storage, 'beginEditing')
	macos.msg_void_id_id_range(storage, 'addAttribute:value:range:', color_attr,
		base_color, full_range)
	macos.msg_void_id_id_range(storage, 'addAttribute:value:range:', font_attr, font, full_range)
	for token in ui.code_tokens(highlight.text, .markdown) {
		style := theme.token_style(token.kind, base)
		start := offsets[token.start]
		range := macos.range(start, offsets[token.end] - start)
		if style.color != base.color {
			color := colors[style.color] or {
				created := source_native_color(style.color)
				colors[style.color] = created
				created
			}
			macos.msg_void_id_id_range(storage, 'addAttribute:value:range:', color_attr, color, range)
		}
		if style.bold || style.italic {
			styled_font := if style.bold && style.italic {
				bold_italic
			} else if style.bold {
				bold
			} else {
				italic
			}
			if styled_font != unsafe { nil } {
				macos.msg_void_id_id_range(storage, 'addAttribute:value:range:', font_attr,
					styled_font, range)
			}
		}
	}
	macos.msg_void(storage, 'endEditing')
}

fn source_native_color(rgb u32) macos.Id {
	return macos.msg_id_four_f64(macos.get_class('NSColor'), 'colorWithSRGBRed:green:blue:alpha:',
		f64((rgb >> 16) & 255) / 255, f64((rgb >> 8) & 255) / 255, f64(rgb & 255) / 255, 1)
}
