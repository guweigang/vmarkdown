module main

import ui
import json2

$if desktop_ui_test ? {
	import os
	#flag -DMDX_TEST_BINDING_FORM
}

#include "@VMODROOT/desktop/component_form_darwin.h"

fn C.mdx_binding_form(&char, bool, &char) &char

fn (mut window DesktopWindow) binding_action(action string) ! {
	mut app := window.current()
	if app.blocks_loading || app.mode != .edit || app.source != app.block_source || app.preview_source != app.source || app.review.tracking || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return
	}
	parts := action.split(':')
	if parts.len < 3 { return }
	index := parts[2].int()
	block := app.binding_index.blocks[index] or { return }
	match parts[1] {
		'jump' {
			target := parts.last()
			if target !in block.targets { return }
			table := app.binding_index.tables[target.all_before('.')] or { return }
			app.table_axis_selection = none
			app.inspect_document = false
			if ui.bounds().width > 840 { app.select_sidebar_tab(.properties) }
			window.follow_grid_report(app.id, app.source, table.anchor, GridReportChoice{ address: target.all_after('.') }, none)!
		}
		'back' {
			active := app.component_links().active
			if active !in block.targets { return }
			frame := app.content_frame(ui.bounds())
			lay := app.preview_layout(frame.width)
			for item in lay.items {
				if item.kind == .plugin && item.block == index {
					ui.scroll_to_rect(ui.text_view_scroll_id(preview_id), reader_inset(frame.width) + item.frame.x, item.frame.y, item.frame.width, item.frame.height)
					return
				}
			}
		}
		'edit' {
			if app.read_only { return }
			source := app.source
			id := app.id
			form := app.binding_index.form(index)!
			mut capture := ''
			$if desktop_ui_test ? {
				if os.getenv('VMD_TEST_CASE') == 'interactive-render' {
					capture = os.getenv('VMD_COMPONENT_CAPTURE') + '.form.png'
				}
			}
			raw := C.mdx_binding_form(json2.encode(form).str, window.preferences.chinese(), capture.str)
			if isnil(raw) { return }
			updates := json2.decode[BindingUpdates](unsafe { cstring_to_vstring(raw) })!
			if window.current().id != id || app.source != source || app.read_only || app.review.tracking || app.mode != .edit || visual_has_marked_text() {
				return error(tr(.review_changed))
			}
			edits := app.binding_index.changes(source, index, updates)!
			if edits.len == 0 { return }
			next, caret := structure_edits(source, byte_offset(source, app.editor_selection.caret), edits)!
			preview := app.edit_preview(next)!
			app.visual.selection = VisualSelection{}
			app.table_axis_selection = none
			app.accept_visual_source(next, preview, caret)
			app.sync_visual_editor_text()
			app.refresh_visual_at_scroll()
		}
		else {}
	}
}
