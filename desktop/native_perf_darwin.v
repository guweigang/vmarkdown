module main

$if desktop_perf ? {
	import macos
	import os
	import ui

	#flag -framework ScreenCaptureKit
	#flag -framework CoreMedia
	#flag -framework CoreVideo
	#include "@VMODROOT/desktop/tests/native_perf.m"

	fn C.vmd_perf_begin_preview(int) u64
	fn C.vmd_perf_end_preview(u64)
	fn C.vmd_perf_use_native_line()
	fn C.vmd_perf_observe_editor(macos.Id)
	fn C.vmd_perf_start(voidptr, &char, int, int, int, fn (int) bool)

	struct DesktopPerfRun {
	mut:
		mode       string
		path       string
		initial    string
		inserted   string
		source_pos int
	}

	const desktop_perf_run = &DesktopPerfRun{}

	fn start_desktop_perf() {
		mut run := unsafe { desktop_perf_run }
		run.mode = os.getenv('VMD_PERF_MODE')
		run.path = os.getenv('VMD_PERF_DOCUMENT')
		bytes := os.file_size(run.path)
		if run.mode == 'open' {
			C.vmd_perf_start(ui.native_window_handle(), &char(run.mode.str), 1, 0, int(bytes),
				desktop_perf_step)
			return
		}
		mut window := unsafe { desktop }
		window.open_tab(run.path) or { panic(err) }
		window.restore_active()
		mut doc := window.current()
		run.initial = match run.mode {
			'complex' { 'Complex reference with suffix.' }
			'reference-label' { 'Complex reference. with suffix.' }
			else { 'Plain typing sample.' }
		}
		left := match run.mode {
			'complex' { ' with suffix.' }
			'reference-label' { 'reference.' }
			else { run.initial }
		}
		index := doc.source.index(left) or { panic('Missing typing fixture') }
		pos := index + left.len
		run.source_pos = pos
		doc.set_source_caret(pos)
		doc.switch_mode(.edit)
		ui.after(0.2, fn () {
			run := unsafe { desktop_perf_run }
			assert ui.focused_text_area_id() == (unsafe { desktop }).current().visual_id()
			C.vmd_perf_start(ui.native_window_handle(), &char(run.mode.str),
				os.getenv('VMD_PERF_COUNT').int(), os.getenv('VMD_PERF_INTERVAL_MS').int(),
				int(os.file_size(run.path)), desktop_perf_step)
		})
	}

	fn desktop_perf_step(index int) bool {
		mut run := unsafe { desktop_perf_run }
		mut window := unsafe { desktop }
		if index < 0 {
			if run.mode == 'open' {
				return true
			}
			// Wait until AppKit has made the captured window key before
			// restoring the benchmark's insertion point.
			mut doc := window.current()
			doc.set_source_caret(run.source_pos)
			doc.restore_visual_selection()
			block := doc.preview.visual_blocks[doc.visual.active] or { return false }
			offset := block.rendered_position(run.source_pos) - block.range.start
			expected := doc.visual_text()[..offset].runes().len
			selection := desktop_text_selection(doc.visual_id(), doc.visual_text())
			editor := native_text_view(doc.visual_id()) or { return false }
			C.vmd_perf_observe_editor(editor)
			return doc.visual_text() == run.initial && selection.anchor == expected
				&& selection.caret == expected
		}
		if run.mode == 'open' {
			window.open_tab(run.path) or { panic(err) }
			window.restore_active()
			doc := window.current()
			return doc.path == os.real_path(run.path) && doc.mode == .preview
				&& doc.preview.doc.text.len > 0 && (doc.reader_pages.cache.len > 0 || doc.reader_layout != none)
		}
		run.inserted += u8(`a` + index % 26).ascii_str()
		doc := window.current()
		expected := if run.mode == 'reference-label' {
			run.initial.replace('reference.', 'reference.' + run.inserted)
		} else {
			run.initial + run.inserted
		}
		native := ui.text(doc.visual_id())
		reference_target := doc.preview.doc.links[0] or { '' }
		ok := doc.visual_text() == expected && native == expected
			&& doc.source[run.source_pos..].starts_with(run.inserted)
			&& doc.source_caret() == run.source_pos + run.inserted.len
			&& (run.mode != 'reference-label' || reference_target == 'https://example.com/vmd-benchmark')
		if !ok {
			eprintln('Expected ${expected}, model ${doc.visual_text()}, field ${native}, caret ${doc.source_caret()}/${run.source_pos + run.inserted.len}, focus ${ui.focused_text_area_id()}')
		}
		return ok
	}
}
