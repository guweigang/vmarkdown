module main

$if desktop_ui_test ? {
	import os
	import ui

	#include "@VMODROOT/desktop/tests/memory-footprint.h"

	fn C.vmd_test_footprint() uint
	fn C.vmd_test_malloc_live() uint

	struct NativeMemoryRun {
	mut:
		dir    string
		step   int
		round  int
		rounds int
		idle   bool
	}

	const native_memory = &NativeMemoryRun{}
	const memory_test_tabs = 18
	const memory_test_rounds = 4

	fn start_native_memory_test() {
		mut probe := unsafe { native_memory }
		probe.dir = os.getenv('VMD_MEMORY_FIXTURES')
		assert probe.dir != ''
		probe.idle = os.getenv('VMD_MEMORY_WAIT_IDLE') == '1'
		requested := os.getenv('VMD_MEMORY_ROUNDS').int()
		probe.rounds = if requested > 0 { requested } else { memory_test_rounds }
		sample_native_memory('start', !probe.idle)
		run_native_memory_step()
	}

	fn sample_native_memory(label string, collect bool) {
		if collect {
			gc_collect()
		}
		heap := gc_heap_usage()
		live := heap.heap_size - heap.free_bytes
		println('memory ${label} footprint=${C.vmd_test_footprint()} live_gc=${live} malloc_live=${C.vmd_test_malloc_live()} gc_reserved=${heap.heap_size}')
	}

	fn wait_native_memory_sample(idle bool) {
		if idle {
			C.vmd_test_after(5.0, run_native_memory_step)
		} else {
			after_native_test(run_native_memory_step)
		}
	}

	fn run_native_memory_step() {
		mut probe := unsafe { native_memory }
		mut window := unsafe { desktop }
		if probe.step < memory_test_tabs {
			path := os.join_path(probe.dir, 'folder-${probe.step}', 'Long.md')
			window.open_tab(path) or { panic(err) }
			window.restore_active()
			probe.step++
			after_native_test(run_native_memory_step)
			return
		}
		if probe.step == memory_test_tabs {
			assert window.documents.len == memory_test_tabs + 1
			assert window.documents.filter(!it.preview_suspended).len <= desktop_warm_previews + 1
			sample_native_memory('open-${probe.round}', !probe.idle)
			probe.step++
			wait_native_memory_sample(probe.idle)
			return
		}
		if probe.step == memory_test_tabs + 1 {
			if probe.idle {
				sample_native_memory('open-idle-${probe.round}', false)
			}
			window.activate_tab(1)
			app := window.current()
			assert app.preview.doc.text.contains('Measured paragraph')
			probe.step++
			after_native_test(run_native_memory_step)
			return
		}
		if probe.step == memory_test_tabs + 2 {
			window.close_tabs(window.tab_close_targets(0, .others), 0)
			window.restore_active()
			assert window.documents.len == 1
			probe.step++
			if probe.idle {
				sample_native_memory('before-idle-${probe.round}', false)
			}
			wait_native_memory_sample(probe.idle)
			return
		}
		sample_native_memory('closed-${probe.round}', !probe.idle)
		$if gcboehm ? {
			if probe.idle {
				assert gc_heap_usage().heap_size < desktop_idle_release_bytes
			}
		}
		probe.round++
		if probe.round == probe.rounds {
			println('PASS: ${probe.rounds} rounds of ${memory_test_tabs} tabs, preview eviction, restoration and close.')
			ui.quit()
			return
		}
		probe.step = 0
		after_native_test(run_native_memory_step)
	}
}
