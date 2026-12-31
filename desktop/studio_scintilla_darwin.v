module main

import macos
import ui

// Only the Studio preview links the Cocoa backend. The release build keeps
// its pinned UI module and never needs the C++ archive.
$if studio_sci ? {
	#flag -DMDX_SCI
	#include "@VMODROOT/desktop/scintilla/Bridge.h"
	fn C.mdx_mount(voidptr, &char, bool, bool, bool, voidptr) voidptr
	fn C.mdx_input() voidptr
	fn C.mdx_expand()
	fn C.mdx_reveal(int, int)
	fn C.mdx_marks(&int, int)
	fn C.mdx_scroll(int, bool) int
	fn C.mdx_reset()
	fn C.vmd_studio_watch(voidptr, voidptr, voidptr)

	fn studio_sci_change(edited bool) {
		mut window := unsafe { desktop }
		if !window.plugin_studio.open || visual_has_marked_text() { return }
		if edited && window.capture_plugin_draft() { ui.request_refresh() }
		if studio_is_key() { native_selection_changed(unsafe { nil }, unsafe { nil }, unsafe { nil }) }
	}

	fn (window &DesktopWindow) mount_scintilla() {
		root := macos.msg_id(macos.Id(C.vmd_studio_window()), 'contentView')
		host := find_native_view(root, 'studio-scintilla', false) or { return }
		studio := window.plugin_studio
		input := C.mdx_mount(voidptr(host), studio.text.str, desktop_is_dark(), window.studio_wrap,
			window.script_busy, voidptr(studio_sci_change))
		C.vmd_studio_watch(input, voidptr(studio_hover), voidptr(studio_navigate))
		mut marks := []int{}
		for item in window.plugin_language.diagnostics {
			marks << [item.start, item.length, 0]
		}
		if studio.search.open {
			for i, found in ui.code_search_matches(studio.text, studio.search) {
				start, length := ui.code_editor_selection_to_native(studio.text, ui.TextSelection{found.start, found.end})
				marks << [start, length, if i == studio.search.current { 2 } else { 1 }]
			}
		}
		C.mdx_marks(marks.data, marks.len)
	}
}

fn studio_surface(config ui.CodeEditorConfig, folds map[int]int, wrap bool, theme ui.ComponentTheme) ui.Element {
	$if studio_sci ? {
		return ui.view('studio-scintilla', config.frame, ui.BoxStyle{bg: theme.background}, [])
	} $else {
		editor := ui.code_editor(config) or {
			return ui.label('studio-editor-error', err.msg(), config.frame, ui.TextStyle{color: theme.danger})
		}
		return studio_editor_surface(editor, folds, wrap, ui.code_position(config.text, config.selection.caret).line)
	}
}

fn studio_input_view() ?macos.Id {
	$if studio_sci ? {
		ptr := C.mdx_input()
		if ptr == unsafe { nil } { return none }
		return macos.Id(ptr)
	} $else {
		return native_text_view(ui.code_editor_text_id(plugin_studio_editor))
	}
}

fn studio_first_offset(horizontal bool) f64 {
	$if studio_sci ? {
		return f64(C.mdx_scroll(-1, horizontal))
	} $else {
		if horizontal { return ui.scroll_horizontal_offset(ui.code_editor_hscroll_id(plugin_studio_editor)) }
		return ui.scroll_offset(ui.code_editor_scroll_id(plugin_studio_editor))
	}
}
