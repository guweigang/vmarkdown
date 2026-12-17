module main

import crypto.sha256
import math
import ui

// Intersect source spans rather than relying on both ends being visible.
// A search can include a Markdown delimiter or an entity around rendered text.
fn (preview &DesktopPreview) workspace_rendered_hit(start int, end int) ?ui.TextViewRange {
	mut first := -1
	mut last := -1
	for block in preview.visual_blocks {
		for span in block.spans {
			lo := math.max(start, span.source_start)
			hi := math.min(end, span.source_end)
			if lo >= hi {
				continue
			}
			from := if span.verbatim {
				span.rendered_start + lo - span.source_start
			} else {
				span.rendered_start
			}
			to := if span.verbatim {
				span.rendered_start + hi - span.source_start
			} else {
				span.rendered_end
			}
			if from < to {
				first = if first < 0 { from } else { math.min(first, from) }
				last = math.max(last, to)
			}
		}
	}
	if first >= 0 {
		return ui.TextViewRange{ start: first, end: last }
	}
	return none
}

fn (mut app Desktop) prepare_workspace_hit(hit WorkspaceHit, query string, mode DesktopMode) bool {
	mut offset := 0
	mut end_offset := 0
	if passage := hit.semantic {
		if passage.start < 0 || passage.end > app.source.len || passage.start >= passage.end
			|| sha256.hexhash(app.source) != passage.digest {
			return false
		}
		offset = passage.start
		end_offset = passage.end
	} else {
		offset = workspace_hit_offset(app.source, hit, query) or { return false }
		end_offset = offset + query.len
	}
	if mode != .source && app.preview_suspended {
		app.resume_document_preview() or { return false }
	}
	app.suspended_read_position = none
	if mode != .source && app.preview_source != app.source {
		app.update_preview() or { return false }
	}
	app.mode = mode
	app.visual.selection = VisualSelection{}
	app.visual.vertical_goal = none
	app.source_vertical = none
	app.table_menu = none
	app.slash_menu = none
	app.snippet = none
	app.search_highlight = none
	app.set_source_selection(offset, end_offset)
	app.refresh_revision_projection()
	start := byte_offset(app.source, app.editor_selection.anchor)
	end := byte_offset(app.source, app.editor_selection.caret)
	if app.status == .workspace_search_hidden_match {
		app.set_status(.none, '')
	}
	$if macos {
		app.mode_focus_pending = if mode == .preview { none } else { app.editor_selection }
	}
	if mode == .source {
		app.sync_source_outline()
		app.reveal_source = true
		return true
	}

	app.visual.active = -1
	rendered := app.preview.workspace_rendered_hit(start, end) or {
		// Source-only matches such as link URLs have no visible glyphs.
		// Reveal their nearest visible text and keep the requested mode.
		app.set_status(.workspace_search_hidden_match, '')
		position := app.rendered_caret() or { 0 }
		ui.TextViewRange{ start: position, end: position }
	}
	app.search_highlight = rendered
	frame := app.content_frame(ui.bounds())
	lay := app.reader_layout_for_range(frame, rendered)
	if mode == .edit && rendered.start < rendered.end {
		if index := app.block_for_source() {
			block := app.preview.visual_blocks[index]
			if rendered.start >= block.range.start && rendered.end <= block.range.end
				&& block_has_field(block, lay) {
				app.visual.active = index
			}
		}
	}
	if line := lay.range_rect(rendered.start, rendered.end) {
		app.preview_y = math.max(0, math.min(line.y - reader_padding,
			lay.height - frame.height))
	}
	return true
}

fn (mut app Desktop) reveal_workspace_hit_horizontally() {
	range := app.search_highlight or { return }
	frame := app.content_frame(ui.bounds())
	lay := app.reader_display_layout(frame)
	for item in lay.items {
		if item.kind != .text || item.container < 0
			|| range.start < item.rendered_start || range.start >= item.rendered_end {
			continue
		}
		container := lay.items[item.container] or { continue }
		kind := if container.role == .code_background { 'code' } else { 'table' }
		id := '${preview_id}:component:${kind}:${container.block}:scroll'
		style := visual_text_style(item, ui.text_view_colors(desktop_theme()))
		x := visual_run_x_at(item, range.start, style) - container.frame.x
		end := visual_run_x_at(item, math.min(range.end, item.rendered_end), style) - container.frame.x
		ui.scroll_to_rect(id, x, 0, math.max(1, end - x), 1)
		break
	}
}
