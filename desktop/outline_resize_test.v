module main

import math
import ui

fn test_outline_splitter_drags_the_right_panel_and_resets() {
	mut resize := SidebarResize{}
	initial := resize.outline_width(1080)
	minimum, maximum := outline_width_limits(1080)
	resize.pointer(ui.PointerEvent{ phase: 'down', x: 826, y: 150 }, initial, minimum, maximum, .leading, 1000)
	resize.pointer(ui.PointerEvent{ phase: 'drag', x: 726, y: 150 }, initial, minimum, maximum, .leading, 1050)
	assert math.abs(resize.outline_width(1080) - initial - 100) < 0.01
	resize.pointer(ui.PointerEvent{ phase: 'up', x: 825, y: 150 }, initial, minimum, maximum, .leading, 1100)
	assert math.abs(resize.outline_width(1080) - initial - 1) < 0.01
	assert resize.phase == .idle
	resize.pointer(ui.PointerEvent{ phase: 'down', x: 825, y: 150 }, initial, minimum, maximum, .leading, 1300)
	resize.pointer(ui.PointerEvent{ phase: 'up', x: 825, y: 150 }, initial, minimum, maximum, .leading, 1400)
	resize.pointer(ui.PointerEvent{ phase: 'down', x: 825, y: 150 }, initial, minimum, maximum, .leading, 1500)
	assert resize.preferred == 0
	assert resize.outline_width(1080) == initial
}

fn test_outline_width_is_clamped_without_losing_the_preference() {
	mut app := Desktop{ outline_resize: SidebarResize{ preferred: 410 } }
	assert app.document_width(1080) == 670
	assert app.document_width(700) == 380
	assert app.document_width(1080) == 670
	app.sidebar_visible = false
	assert app.document_width(1080) == 1080
	app.sidebar_visible = true
	assert app.document_width(1080) == 670
}
