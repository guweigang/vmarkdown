module main

import ui

fn test_visual_geometry_keeps_unicode_clusters_and_native_indices() {
	$if macos && !ui_custom_rendering ? {
		prefix := 'A'
		accented := 'e\u0301'
		emoji := '🙂'
		text := prefix + accented + emoji
		item := ui.TextViewItem{
			text:           text
			text_x:         12
			rendered_start: 7
			rendered_end:   7 + text.len
		}
		glyphs := visual_run_glyphs(item, ui.TextStyle{ size: 16 })
		assert glyphs.len == 3
		assert glyphs[1].start == 7 + prefix.len
		assert glyphs[1].end == 7 + prefix.len + accented.len
		assert glyphs[2].end == 7 + text.len
		assert visual_run_position(glyphs, glyphs[2].right)? == 7 + text.len
		projected := visual_native_glyphs([item], ui.text_view_colors(desktop_theme()), text, 7, 0, 12)
		assert projected.len == 3
		assert projected[1].start == 1 && projected[1].end == 3
		assert projected[2].start == 3 && projected[2].end == 5
	}
}
