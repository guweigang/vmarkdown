module main

import ui

// The rendered view stores bytes. The source control uses character offsets.
fn (mut app Desktop) remember_passage() {
	if app.visual.selection.range() == none { return }
	range := app.review_selection(.comment) or { return }
	if app.visual.selection.anchor > app.visual.selection.end {
		app.set_source_selection(range.end, range.start)
	} else {
		app.set_source_selection(range.start, range.end)
	}
}

fn (mut app Desktop) restore_passage() {
	if app.editor_selection.collapsed() || app.mode == .source { return }
	a, b := app.editor_selection.ordered()
	range := app.preview.review_rendered_range(ui.TextViewRange{ start: byte_offset(app.source, a), end: byte_offset(app.source, b) }) or { return }
	if app.editing_surface() && block_at_rendered(app.preview.visual_blocks, range.start, range.end) != none {
		return
	}
	reverse := app.editor_selection.anchor > app.editor_selection.caret
	app.visual.selection = VisualSelection{
		anchor: if reverse { range.end } else { range.start }
		end:    if reverse {
			range.start
		} else {
			range.end
		}
	}
}
