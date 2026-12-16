module main

$if desktop_native_document ? {
	import os
	import ui

	#include "@VMODROOT/desktop/native_document_windows.h"

	fn C.vmd_native_document_initialize(&u16, fn (int), fn (int, bool, bool, bool) bool, fn (voidptr)) bool
	fn C.vmd_native_document_available(bool) bool
	fn C.vmd_native_document_schedule(voidptr, fn ())
	fn C.vmd_native_document_bind(voidptr, int, bool, int, int) bool
	fn C.vmd_native_document_suspend()
	fn C.vmd_native_document_release_views()
	fn C.vmd_native_document_focus()
	fn C.vmd_native_document_is_composing() bool
	fn C.vmd_native_source_set(&char, bool)
	fn C.vmd_native_source_length() int
	fn C.vmd_native_source_text(int, &char)
	fn C.vmd_native_source_color(int, int, int, bool, bool)
	fn C.vmd_native_source_styles(int, &u8)
	fn C.vmd_native_rich_set(&char, bool) bool
	fn C.vmd_native_rich_length() int
	fn C.vmd_native_rich_text(int, &u16)
	fn C.vmd_native_document_selection(bool, &int, &int)
	fn C.vmd_native_document_select(bool, int, int)

	const windows_document_id = 'native-markdown-document'
	const windows_document = &WindowsNativeDocument{}

	struct WindowsDocumentBlock {
		native_start int
		native_end   int
		index        int
	}

	@[heap]
	struct WindowsNativeDocument {
	mut:
		enabled       bool
		highlight     bool
		host          voidptr
		id            string
		mode          DesktopMode
		model         string
		text          string
		blocks        []WindowsDocumentBlock
		theme         ui.ComponentTheme
		rejected_id   string
		rejected_mode DesktopMode
		rejected_text string
	}

	fn enable_windows_native_document() {
		mut native := unsafe { windows_document }
		path := os.join_path(os.dir(os.executable()), 'Scintilla.dll')
		native.enabled = C.vmd_native_document_initialize(path.to_wide(), windows_native_document_event,
			windows_native_document_key, ui.windows_paint_native_scrollbars)
		if native.enabled {
			ui.windows_on_rendered(schedule_windows_native_document)
		} else {
			eprintln('VMarkdown: the configured Windows document controls could not be loaded.')
		}
	}

	fn windows_native_eligible(window &DesktopWindow, app &Desktop) bool {
		native := unsafe { windows_document }
		if !native.enabled || app.id == '' || window.about_open || window.search.visible
			|| window.review_author_open || !C.vmd_native_document_available(app.mode == .source) {
			return false
		}
		if native.rejected_id == app.id && native.rejected_mode == app.mode
			&& native.rejected_text == app.source {
			return false
		}
		if app.mode == .source {
			return true
		}
		// Keep the established view for features that still need a native
		// command or source mapping. Both renderers use the accepted model.
		return (app.mode != .edit || app.source != '') && !app.review.tracking && app.review.entries.len == 0 && app.review.draft == none
			&& app.search_highlight == none && app.preview.image_urls.len == 0
			&& app.preview.anchors.len == 0 && app.preview.doc.links.len == 0
			&& app.preview.task_marks.len == 0 && app.preview.mermaid.len == 0
			&& app.preview.empty_targets.len == 0 && app.preview.doc.code_blocks.len == 0
			&& native_rtf_supported(app.preview.doc.root)
	}

	fn windows_native_document_view(window &DesktopWindow, app &Desktop, frame ui.Rect, theme ui.ComponentTheme) ?ui.Element {
		if !windows_native_eligible(window, app) {
			return none
		}
		return ui.view(windows_document_id, frame, ui.BoxStyle{ bg: theme.background }, [])
	}

	fn windows_native_owns(app &Desktop) bool {
		native := unsafe { windows_document }
		return native.enabled && native.host != unsafe { nil }
			&& ui.windows_native_view_handle(windows_document_id) == native.host
			&& native.id == app.id && native.mode == app.mode
	}

	fn windows_native_rgb(color u32) int {
		return int((color & 0xff00) | ((color & 255) << 16) | ((color >> 16) & 255))
	}

	fn windows_native_byte_offset(text string, units int) int {
		mut count := 0
		mut offset := 0
		for character in text.runes() {
			count += if character > 0xffff { 2 } else { 1 }
			if count > units {
				break
			}
			offset += character.str().len
		}
		return offset
	}

	fn windows_native_text(source bool) string {
		if source {
			$if desktop_scintilla_source ? {
				mut buffer := []u8{len: C.vmd_native_source_length() + 1}
				C.vmd_native_source_text(buffer.len, &char(buffer.data))
				return unsafe { cstring_to_vstring(&char(buffer.data)) }
			} $else {
				return ''
			}
		}
		$if desktop_richedit ? {
			mut buffer := []u16{len: C.vmd_native_rich_length() + 16}
			C.vmd_native_rich_text(buffer.len, buffer.data)
			// RichEdit counts CR as one character. The Markdown projection uses LF.
			return unsafe { string_from_wide(buffer.data) }.replace('\r', '\n')
		} $else {
			return ''
		}
	}

	fn windows_native_block_map(preview DesktopPreview, native_text string) ?[]WindowsDocumentBlock {
		mut result := []WindowsDocumentBlock{cap: preview.visual_blocks.len}
		mut start := 0
		for index, block in preview.visual_blocks {
			text := preview.doc.text[block.range.start..block.range.end]
			native_start := native_text.index_after(text, start) or { return none }
			start = native_start + text.len
			result << WindowsDocumentBlock{ native_start: native_start, native_end: start, index: index }
		}
		return result
	}

	fn windows_native_source_position(app &Desktop, offset int, after bool) int {
		native := unsafe { windows_document }
		for item in native.blocks {
			block := app.preview.visual_blocks[item.index] or { continue }
			if offset < item.native_start {
				return block.spans[0].source_start
			}
			if offset <= item.native_end {
				rendered := block.range.start + offset - item.native_start
				return if after {
					block.source_position_after_boundary(rendered)
				} else {
					block.source_position(rendered)
				}
			}
		}
		return app.source.len
	}

	fn windows_native_rendered_position(app &Desktop, position int) int {
		native := unsafe { windows_document }
		for item in native.blocks {
			block := app.preview.visual_blocks[item.index] or { continue }
			if position <= block.spans.last().source_end {
				return item.native_start + clamp_index(block.rendered_position(position) - block.range.start,
					item.native_end - item.native_start)
			}
		}
		return native.text.len
	}

	fn windows_native_reveal(app &Desktop, focus bool) bool {
		if !windows_native_owns(app) {
			return false
		}
		native := unsafe { windows_document }
		source := app.mode == .source
		start := byte_offset(app.source, app.editor_selection.anchor)
		end := app.source_caret()
		if source {
			C.vmd_native_document_select(true, start, end)
		} else {
			left := windows_native_rendered_position(app, start)
			right := windows_native_rendered_position(app, end)
			C.vmd_native_document_select(false, native_rtf_units(native.text[..left]),
				native_rtf_units(native.text[..right]))
		}
		if focus {
			C.vmd_native_document_focus()
		}
		return true
	}

	// Style identity includes font traits. Markdown emphasis and strong text
	// share the base foreground, so a color-only palette loses their styling.
	struct WindowsSourceStyle {
		color  u32
		bold   bool
		italic bool
	}

	fn color_windows_native_source() {
		$if desktop_scintilla_source ? {
			native := unsafe { windows_document }
			if native.mode != .source || C.vmd_native_document_is_composing()
				|| native.text.len == 0 || native.text.len != C.vmd_native_source_length() {
				return
			}
			runs := ui.code_highlight_runs(ui.CodeHighlightConfig{
				text:      native.text
				language:  .markdown
				highlight: true
				base:      ui.TextStyle{ color: native.theme.foreground, size: 15 }
				theme:     ui.code_editor_theme(desktop_is_dark())
			})
			mut palette := []WindowsSourceStyle{}
			mut styles := []u8{len: native.text.len}
			mut start := 0
			for run in runs {
				appearance := WindowsSourceStyle{run.style.color, run.style.bold, run.style.italic}
				mut position := palette.index(appearance)
				if position < 0 {
					position = palette.len
					palette << appearance
					// Scintilla reserves styles 32 through 39 for UI elements.
					C.vmd_native_source_color(position + 40, windows_native_rgb(appearance.color),
						windows_native_rgb(native.theme.background), appearance.bold, appearance.italic)
				}
				style := u8(position + 40)
				end := start + run.text.len
				for offset in start .. end {
					styles[offset] = style
				}
				start = end
			}
			C.vmd_native_source_styles(styles.len, styles.data)
		}
	}

	fn schedule_windows_native_document() {
		native := unsafe { windows_document }
		if ui.windows_native_view_handle(windows_document_id) != unsafe { nil }
			|| native.id != '' || native.rejected_id != '' {
			C.vmd_native_document_schedule(ui.native_window_handle(), mount_windows_native_document)
		}
	}

	// The integration runner waits for the mounted control and its document.
	fn windows_native_signal_ready(app &Desktop) {
		if path := os.getenv_opt('VMD_NATIVE_DOCUMENT_READY') {
			native := unsafe { windows_document }
			os.write_file(path, app.mode.str() + ':' + native.text.len.str()) or {}
		}
	}

	fn release_closed_native_documents() {
		mut native := unsafe { windows_document }
		window := unsafe { desktop }
		if native.id != '' && !window.documents.any(it.id == native.id) {
			C.vmd_native_document_release_views()
			native.host = unsafe { nil }
			native.id = ''
			native.model = ''
			native.text = ''
			native.blocks = []
		}
		if native.rejected_id != '' && !window.documents.any(it.id == native.rejected_id) {
			native.rejected_id = ''
			native.rejected_text = ''
		}
	}

	fn mount_windows_native_document() {
		mut native := unsafe { windows_document }
		window := unsafe { desktop }
		app := window.current()
		release_closed_native_documents()
		host := ui.windows_native_view_handle(windows_document_id)
		if host == unsafe { nil } {
			C.vmd_native_document_suspend()
			native.host = unsafe { nil }
			return
		}
		if !windows_native_eligible(window, app) || C.vmd_native_document_is_composing() {
			return
		}
		theme := desktop_theme()
		mode := if app.mode == .source {
			0
		} else if app.mode == .edit {
			1
		} else {
			2
		}
		read_only := app.mode == .source && app.review.tracking
		contents := if read_only { app.original.text } else { app.source }
		new_document := native.host != host || native.id != app.id
		switched := new_document || native.mode != app.mode
		changed := new_document || (switched && (native.mode == .source || app.mode == .source))
			|| native.theme != theme || native.model != contents
		if !C.vmd_native_document_bind(host, mode, read_only, windows_native_rgb(theme.foreground),
			windows_native_rgb(theme.background)) {
			reject_windows_native_document(app)
			return
		}
		native.host = host
		native.id = app.id
		native.mode = app.mode
		native.theme = theme
		if !changed {
			if switched {
				windows_native_reveal(app, true)
				windows_native_signal_ready(app)
			}
			return
		}
		if app.mode == .source {
			$if desktop_scintilla_source ? {
				if switched || native.model != contents {
					C.vmd_native_source_set(contents.str, read_only)
				}
				native.text = contents
				color_windows_native_source()
			}
		} else {
			$if desktop_richedit ? {
				rtf := native_document_rtf(app.preview, theme.foreground)
				if !C.vmd_native_rich_set(rtf.str, app.mode == .preview) {
					reject_windows_native_document(app)
					return
				}
				native.text = windows_native_text(false)
				native.blocks = windows_native_block_map(app.preview, native.text) or {
					reject_windows_native_document(app)
					return
				}
			}
		}
		native.model = contents
		windows_native_reveal(app, switched)
		windows_native_signal_ready(app)
	}

	fn reject_windows_native_document(app &Desktop) {
		mut native := unsafe { windows_document }
		native.rejected_id = app.id
		native.rejected_mode = app.mode
		native.rejected_text = app.source
		ui.request_refresh()
	}

	fn windows_native_selection(mut app Desktop) {
		native := unsafe { windows_document }
		mut anchor := 0
		mut caret := 0
		source := app.mode == .source
		C.vmd_native_document_selection(source, &anchor, &caret)
		if source {
			app.set_source_selection(anchor, caret)
		} else {
			app.set_source_selection(windows_native_source_position(app,
				windows_native_byte_offset(native.text, anchor), anchor < caret),
				windows_native_source_position(app, windows_native_byte_offset(native.text, caret), caret < anchor))
		}
	}

	fn windows_native_sync(mut app Desktop, typed bool) bool {
		if !windows_native_owns(app) {
			return false
		}
		if C.vmd_native_document_is_composing() {
			return true
		}
		mut native := unsafe { windows_document }
		is_source := app.mode == .source
		text := windows_native_text(is_source)
		if text == native.text || app.mode == .preview || (is_source && app.review.tracking) {
			windows_native_selection(mut app)
			return true
		}
		mut anchor := 0
		mut caret := 0
		C.vmd_native_document_selection(is_source, &anchor, &caret)
		if is_source {
			app.record_document_edit(text, caret, none)
			app.source = text
			app.search_highlight = none
			app.set_source_selection(anchor, caret)
			native.text = text
			native.model = text
			if !native.highlight {
				native.highlight = true
				ui.after(0.08, windows_native_source_refresh)
			}
			return true
		}
		change := visual_change(native.text, text, text[..windows_native_byte_offset(text, caret)].runes().len)
		for item in native.blocks {
			if change.start < item.native_start || change.end > item.native_end {
				continue
			}
			block := app.preview.visual_blocks[item.index] or { break }
			local := VisualChange{ start: change.start - item.native_start, end: change.end - item.native_start, text: change.text }
			patch := block.source_change(local, app.source_caret()) or { break }
			app.visual.active = item.index
			position := clamp_index(windows_native_byte_offset(text, caret) - item.native_start,
				text.len - item.native_start)
			app.apply_visual_change(patch, local, block.range, block.kind,
				text[item.native_start..item.native_start + position].runes().len, !typed)
			if app.source != native.model {
				if blocks := windows_native_block_map(app.preview, text) {
					native.blocks = blocks
					native.model = app.source
					native.text = text
					return true
				}
			} else if app.visual.pending_lines > 0 && typed {
				return true
			}
			break
		}
		// Reload canonical text after a structural edit or a rejected native change.
		native.model = ''
		if app.source == '' {
			native.id = ''
		}
		return true
	}

	fn windows_native_source_refresh() {
		mut native := unsafe { windows_document }
		native.highlight = false
		mut app := (unsafe { desktop }).current()
		if app.mode == .source && windows_native_owns(app) {
			app.sync_source_outline()
			color_windows_native_source()
			ui.request_refresh()
		}
	}

	fn windows_native_document_event(event int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		if !windows_native_owns(app) {
			return
		}
		if event == 2 {
			windows_native_sync(mut app, true)
			if app.mode != .source {
				ui.request_refresh()
			}
		} else {
			windows_native_selection(mut app)
		}
	}

	fn windows_native_document_key(key int, control bool, shift bool, alt bool) bool {
		if !control || alt {
			return false
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		if !windows_native_owns(app) {
			return false
		}
		if key == int(`Z`) || key == int(`Y`) {
			windows_native_sync(mut app, false)
			app.undo_visual_edit(shift || key == int(`Y`)) or { app.set_status(.preview_failed, err.msg()) }
			ui.request_refresh()
			return true
		}
		action := match key {
			int(`1`) { 'edit' }
			int(`2`) { 'preview' }
			int(`3`) { 'source' }
			int(`S`) { 'save' }
			int(`T`) { 'new-tab' }
			int(`W`) { 'close' }
			int(`O`) {
				if shift { 'open-directory' } else { 'open' }
			}
			int(`F`) {
				if shift { 'workspace-search' } else { '' }
			}
			9 {
				if shift { 'tab-previous' } else { 'tab-next' }
			}
			else { '' }
		}
		if action == '' {
			return false
		}
		windows_native_sync(mut app, false)
		on_action(action)
		return true
	}
}
