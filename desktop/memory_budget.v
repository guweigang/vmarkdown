module main

import os
import ui
import vmarkdown

$if windows && msvc && gcboehm ? {
	// Packaged Windows builds compile Boehm from source. Enable its native
	// VirtualFree decommit path so the idle collection can return spare pages.
	#flag windows -DUSE_MUNMAP=1
}

const desktop_tab_limit = 32
const desktop_document_bytes = 8 * 1024 * 1024
const desktop_preview_limits = vmarkdown.ParseLimits{
	max_input_bytes:   desktop_document_bytes
	max_nodes:         120_000
	max_nesting_depth: 96
}
const desktop_warm_previews = 2
const desktop_warm_preview_bytes = 384 * 1024
const desktop_open_text_bytes = 32 * 1024 * 1024
const desktop_undo_bytes = 4 * 1024 * 1024

fn (window &DesktopWindow) open_text_bytes() int {
	mut bytes := 0
	for app in window.documents {
		bytes += app.original.text.len
		if app.source != app.original.text {
			bytes += app.source.len
		}
	}
	return bytes
}

// Return the start of the newest contiguous history that fits the budget.
fn retained_history_start(weights []int) int {
	mut bytes := 0
	for i := weights.len - 1; i >= 0; i-- {
		bytes += weights[i]
		if bytes > desktop_undo_bytes || weights.len - i > 100 {
			return i + 1
		}
	}
	return 0
}

fn read_desktop_document(path string) !vmarkdown.MarkdownFile {
	if native_path(path) {
		_,book := native_read(path)!
		return vmarkdown.decode_markdown_bytes(book.text.bytes(),'utf-8')
	}
	size := os.file_size(path)
	if size > desktop_document_bytes {
		return error(tr(.document_size_limit))
	}
	mut file := os.open(path)!
	defer { file.close() }
	mut bytes := []u8{len: int(size) + 1}
	count := file.read_bytes_into(0, mut bytes) or {
		if err is os.Eof {
			0
		} else {
			return err
		}
	}
	if count > desktop_document_bytes {
		return error(tr(.document_size_limit))
	}
	if u64(count) != size {
		return error(tr(.document_changed_open))
	}
	return vmarkdown.decode_markdown_bytes(bytes[..count], 'auto')
}

// A suspended tab retains its editable text, undo history and semantic caret.
fn (mut app Desktop) trim_document_views(drop_preview bool) {
	app.source_editor_view = none
	if drop_preview || app.mode != .source { app.source_geometry = none }
	app.source_highlight = none
	app.reader_layout = none
	app.blank_reader_layout = none
	app.reader_scroll = none
	app.image_layout_doc = ui.TextViewDocument{}
	app.mermaid_doc = ui.TextViewDocument{}
	app.mermaid_images = map[int]ui.TextViewImage{}
	app.images = map[string]ui.TextViewImage{}
	app.table_regions = []
	app.table_insertions = []
	app.table_insert_hover = ''
	app.table_menu = none
	app.slash_menu = none
	if app.reader_pages.pages.len > 0 && app.preview_y > 0 {
		app.suspended_read_position = app.reader_pages.anchor(app.preview_y)
	}
	app.reader_pages = ReaderPages{}
	// Geometry and pending gestures belong to the detached native view.
	app.sheets = SheetLayout{}
	app.visual.metrics = VisualFieldMetrics{}
	app.visual.native_selection_active = false
	app.visual.native_line_stable = false
	app.mode_focus_pending = none
	app.ruler_drag = none
	app.chapter_drag = none
	app.object_drag = none
	app.table_hover = -1
	if !drop_preview || app.preview_suspended || app.id == '' {
		return
	}
	if blank := app.visual.blank {
		app.suspended_blank = edit_blank_position(blank)
		app.visual.blank = none
	}
	app.preview = DesktopPreview{}
	app.preview_source = ''
	app.preview_suspended = true
}

fn (mut app Desktop) resume_document_preview() ! {
	if !app.preview_suspended {
		return
	}
	// Source edits can be ahead of the last rendered snapshot.
	app.preview = build_preview(app.source)!
	app.preview_source = app.source
	app.source_outline = app.preview.source_outline
	app.preview_suspended = false
	if blank := app.suspended_blank {
		if blank.offset <= app.source.len {
			app.visual.blank = new_visual_blank_with_padding(app.source, app.preview.doc,
				blank.offset, blank.exit_at, blank.padding, app.preview)
		}
		app.suspended_blank = none
	}
}

fn (mut window DesktopWindow) trim_background_documents() {
	window.tab_clock++
	if window.active >= 0 {
		mut active := window.documents[window.active]
		active.last_active = window.tab_clock
	}
	mut recent := window.documents.filter(it.id != window.current().id && !it.preview_suspended)
	recent.sort(a.last_active > b.last_active)
	mut warm := 0
	for mut app in recent {
		keep := warm < desktop_warm_previews && app.preview_source.len <= desktop_warm_preview_bytes
		app.trim_document_views(!keep)
		if keep {
			warm++
		}
	}
}

fn schedule_idle_memory_release() {
	$if (macos || windows) && gcboehm ? {
		if gc_heap_usage().heap_size >= desktop_idle_release_bytes
			&& ui.native_window_handle() != unsafe { nil } {
			defer_desktop_memory_release(release_idle_memory)
		}
	}
}

$if (macos || windows) && gcboehm ? {
	fn C.GC_gcollect_and_unmap()

	const desktop_idle_release_bytes = 160 * 1024 * 1024
	const desktop_idle_second_pass_bytes = 64 * 1024 * 1024

	fn release_idle_memory() {
		collect_idle_memory(false)
	}

	fn release_remaining_idle_memory() {
		collect_idle_memory(true)
	}

	fn desktop_idle_heap_needs_retry(heap GCHeapUsage) bool {
		return heap.free_bytes >= desktop_idle_second_pass_bytes
			|| (unsafe { desktop }.documents.len == 0 && heap.heap_size >= desktop_idle_release_bytes)
	}

	fn collect_idle_memory(second_pass bool) {
		heap := gc_heap_usage()
		if ui.native_window_handle() == unsafe { nil }
			|| (!second_pass && heap.heap_size < desktop_idle_release_bytes)
			|| (second_pass && !desktop_idle_heap_needs_retry(heap)) {
			return
		}
		if !desktop_input_is_idle() || unsafe { desktop }.current().visual.pending_lines > 0 {
			defer_desktop_memory_release(if second_pass {
				release_remaining_idle_memory
			} else {
				release_idle_memory
			})
			return
		}
		// A full collection can stop the UI thread. Return spare heap pages only
		// after the user pauses, outside the native drawing and input callbacks.
		C.GC_gcollect_and_unmap()
		if !second_pass && desktop_idle_heap_needs_retry(gc_heap_usage()) {
			defer_desktop_memory_release(release_remaining_idle_memory)
		}
	}
}
