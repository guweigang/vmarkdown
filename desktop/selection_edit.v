module main

import ui

struct PassageEdit {
	source string
	preview DesktopPreview
	start int
	end int
	caret int
}

struct PassageMarkup {
	open string
	close string
}

fn (app &Desktop) plan_passage_edit(replacement string) !PassageEdit {
	if replacement.len > desktop_document_bytes || replacement.contains('\x00') {
		return error(tr(.visual_edit_source))
	}
	return app.plan_passage_source(replacement, visual_prose_lines(replacement))
}

fn (app &Desktop) plan_passage_source(replacement string, markdown string) !PassageEdit {
	range := app.visual.selection.range() or { return error(tr(.review_select)) }
	before := app.preview.doc.text
	if !ui.text_view_valid_range(before, range.start, range.end) {
		return error(tr(.visual_edit_source))
	}
	blocks := app.preview.visual_blocks
	first := blocks[block_at_rendered(blocks, range.start, range.start + 1) or { return error(tr(.visual_edit_source)) }]
	last := blocks[block_at_rendered(blocks, range.end - 1, range.end) or { return error(tr(.visual_edit_source)) }]
	line_start := markdown_line_start(before, range.start)
	line_end := before.index_after('\n', range.end) or { before.len }
	expected := before[..line_start] +
		visual_prose_projection(before[line_start..range.start] + replacement + before[range.end..line_end]) +
		before[line_end..]
	// Inline syntax can put two source positions at one visible boundary.
	// Prefer the exact text span and try the other side of a delimiter if needed.
	left := first.source_position_after_boundary(range.start)
	right := last.source_position(range.end)
	starts := passage_boundaries(left, first.source_position(range.start))
	ends := passage_boundaries(right, last.source_position_after_boundary(range.end))
	newline := markdown_newline(app.source, left)
	insert := markdown.replace('\n', newline)
	for start in starts {
		for end in ends {
			if edit := app.try_passage_edit(start, end, insert, '', expected) {
				return edit
			}
		}
	}
	// When the selection chops through two inline runs, keep the formatting
	// around the surviving fragments by closing and reopening at the seam.
	tree := ui.text_view_parse_markdown(app.source, html: false).root
	for start in starts {
		for end in ends {
			closers := passage_wrappers(tree, app.source, start, true).reverse().map(it.close).join('')
			openers := passage_wrappers(tree, app.source, end, false).map(it.open).join('')
			if closers != '' || openers != '' {
				if edit := app.try_passage_edit(start, end, closers + insert, openers, expected) {
					return edit
				}
			}
		}
	}
	return error(tr(.visual_edit_source))
}

fn passage_boundaries(primary int, alternate int) []int {
	return if primary == alternate { [primary] } else { [primary, alternate] }
}

fn (app &Desktop) try_passage_edit(start int, end int, insert string, reopen string, expected string) ?PassageEdit {
	if !ui.text_view_valid_range(app.source, start, end) || app.source[start..end].contains('<!-- vmd-') {
		return none
	}
	mut source := app.source[..start] + insert + reopen + app.source[end..]
	mut caret := start + insert.len
	mut preview := app.edit_preview(source) or { return none }
	if preview.doc.text.trim('\r\n') != expected.trim('\r\n') {
		next, position := escape_visual_ordered_periods(source, start, caret, caret)
		if next == source { return none }
		source = next
		caret = position
		preview = app.edit_preview(source) or { return none }
		if preview.doc.text.trim('\r\n') != expected.trim('\r\n') { return none }
	}
	return PassageEdit{ source, preview, start, end, caret }
}

fn passage_wrappers(node ui.TextViewNode, source string, offset int, left bool) []PassageMarkup {
	if node.kind != .document && (offset <= node.source_start || offset >= node.source_end) {
		return []
	}
	mut marks := []PassageMarkup{}
	if node.kind in [.strong, .emphasis, .strikethrough, .code_span, .link] {
		mut content_start := if node.children.len > 0 { node.children[0].source_start } else { node.source_start }
		mut content_end := if node.children.len > 0 { node.children.last().source_end } else { node.source_end }
		if node.kind == .code_span {
			content_start = node.source_start
			content_end = node.source_end
			for content_start < content_end && source[content_start] == u8(96) { content_start++ }
			for content_end > content_start && source[content_end - 1] == u8(96) { content_end-- }
		}
		keeps_content := if left { offset > content_start && offset <= content_end } else { offset >= content_start && offset < content_end }
		if keeps_content && node.source_start < content_start && content_end < node.source_end {
			marks << PassageMarkup{
				open: source[node.source_start..content_start]
				close: source[content_end..node.source_end]
			}
		}
	}
	for child in node.children {
		marks << passage_wrappers(child, source, offset, left)
	}
	return marks
}

fn (mut app Desktop) apply_passage_edit(edit PassageEdit) {
	if app.read_only { return }
	if app.visual.selection.anchor > app.visual.selection.end {
		app.set_source_selection(edit.end, edit.start)
	} else {
		app.set_source_selection(edit.start, edit.end)
	}
	app.accept_visual_source(edit.source, edit.preview, edit.caret)
	app.visual.blank = none
	app.visual.selection = VisualSelection{}
	app.visual.vertical_goal = none
	app.table_menu = none
	app.slash_menu = none
	app.snippet = none
	app.prepare_visual_editor()
	app.set_source_caret(edit.caret)
	app.restore_passage_edit_view()
}

fn (mut app Desktop) restore_passage_edit_view() {
	app.refresh_visual_at_scroll()
	app.reveal_visual_caret()
	app.preview_y = ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	// The edit may move the caret to a page above the visible end of the
	// selection. Mount that page's editor before restoring native focus.
	if app.visual.selection.range() == none {
		app.mode_focus_pending = app.editor_selection
		app.refresh_visual_at_scroll()
	}
	app.sync_visual_editor_text()
	app.restore_visual_selection()
}
