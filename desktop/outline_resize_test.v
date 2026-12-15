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

fn test_large_outline_mounts_nearby_headings_without_shortening_scroll_extent() {
	mut app := Desktop{
		source_outline: []OutlineHeading{len: 4000, init: OutlineHeading{ level: 1, label: 'Section' }}
		mode:           .source
	}
	app.sidebar_offsets[int(SidebarTab.outline)] = 3600 * outline_row_height
	outline := app.outline_content(260, 600, desktop_theme())
	first, end := outline_visible_rows(4000, 600, app.sidebar_offsets[int(SidebarTab.outline)])
	assert first <= 3600 && end >= 3621
	assert outline.children.len <= 36
	assert outline.children.last().id == 'outline-extent'
	assert outline.children.last().frame.y + 1 == 4000 * outline_row_height
}
