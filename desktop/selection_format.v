module main

import encoding.html
import ui
import vmarkdown

enum SelectionFormat {
	bold
	italic
	underline
	strike
	code
}

struct SelectionFormatTarget {
	block    VisualBlock
	rendered ui.TextViewRange
	source   VisualChange
}

fn (format SelectionFormat) node_kind() ?ui.TextViewNodeKind {
	return match format {
		.bold { .strong }
		.italic { .emphasis }
		.underline { none }
		.strike { .strikethrough }
		.code { .code_span }
	}
}

fn (format SelectionFormat) tag() string {
	return match format {
		.bold { 'strong' }
		.italic { 'em' }
		.underline { 'u' }
		.strike { 'del' }
		.code { 'code' }
	}
}

fn (format SelectionFormat) markdown_markers() []string {
	return match format {
		.bold { ['**', '__'] }
		.italic { ['*', '_'] }
		.strike { ['~~', '~'] }
		.code, .underline { []string{} }
	}
}

fn (app &Desktop) selection_format_target(selected ui.TextViewRange) ?SelectionFormatTarget {
	text := app.preview.doc.text
	if app.mode != .edit || !ui.text_view_valid_range(text, selected.start, selected.end) {
		return none
	}
	raw := text[selected.start..selected.end]
	start := selected.start + raw.len - raw.trim_left(' \t\r\n').len
	end := selected.start + raw.trim_right(' \t\r\n').len
	if start >= end || text[start..end].contains('\n') {
		return none
	}
	index := block_at_rendered(app.preview.visual_blocks, start, end)?
	block := app.preview.visual_blocks[index]
	if block.kind == .code_block {
		return none
	}
	source := block.source_change(VisualChange{
		start: start - block.range.start
		end:   end - block.range.start
	}) or {
		// Complete inline runs can put Markdown delimiters between visible
		// spans. Formatting validates the new parse before using this range.
		left := block.source_position_after_boundary(start)
		right := block.source_position(end)
		if left >= right { return none }
		VisualChange{start: left, end: right}
	}
	return SelectionFormatTarget{ block: block, rendered: ui.TextViewRange{ start: start, end: end }, source: source }
}

fn selection_format_node(node ui.TextViewNode, range ui.TextViewRange, kind ui.TextViewNodeKind) ?ui.TextViewNode {
	if node.kind == kind && node.rendered_start <= range.start && node.rendered_end >= range.end {
		return node
	}
	for child in node.children {
		if child.rendered_start <= range.start && child.rendered_end >= range.end {
			if found := selection_format_node(child, range, kind) {
				return found
			}
		}
	}
	return none
}

fn (preview DesktopPreview) selection_format_range(range ui.TextViewRange, format SelectionFormat) ?ui.TextViewRange {
	if kind := format.node_kind() {
		node := selection_format_node(preview.doc.root, range, kind)?
		return ui.TextViewRange{ start: node.rendered_start, end: node.rendered_end }
	}
	for underlined in preview.underlines {
		if underlined.start <= range.start && underlined.end >= range.end {
			return underlined
		}
	}
	return none
}

fn (format SelectionFormat) wrap(source string, text string, literal_html bool) string {
	if literal_html || format == .underline {
		tag := format.tag()
		content := if format == .code { html.escape(text, quote: false) } else { source }
		return '<${tag}>${content}</${tag}>'
	}
	if format == .code {
		return vmarkdown.Document{
			children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{
				children: [vmarkdown.InlineNode(vmarkdown.CodeSpanNode{ text: text })]
			})]
		}.to_markdown()
	}
	marker := format.markdown_markers()[0]
	return marker + source + marker
}

fn (format SelectionFormat) unwrap(source string, target SelectionFormatTarget, text string) ?VisualChange {
	start, end := target.source.start, target.source.end
	left, right := source[..start], source[end..]
	tag := format.tag()
	opening, closing := '<${tag}>', '</${tag}>'
	if left.ends_with(opening) && right.starts_with(closing) {
		return VisualChange{start - opening.len, end + closing.len, source[start..end]}
	}
	if target.block.html_text {
		return none
	}
	if format == .code {
		before := left.trim_right(' ')
		after := right.trim_left(' ')
		delimiter := before[before.trim_right('`').len..]
		if delimiter == '' || !after.starts_with(delimiter) {
			return none
		}
		return VisualChange{before.len - delimiter.len, end + right.len - after.len + delimiter.len, visual_literal(text)}
	}
	for marker in format.markdown_markers() {
		if left.ends_with(marker) && right.starts_with(marker) {
			return VisualChange{start - marker.len, end + marker.len, source[start..end]}
		}
	}
	return none
}

struct SelectionFormatEdit {
	source  string
	preview DesktopPreview
}

fn (app &Desktop) validated_format_edit(patch VisualChange, range ui.TextViewRange, format SelectionFormat, adding bool) ?SelectionFormatEdit {
	if !ui.text_view_valid_range(app.source, patch.start, patch.end)
		|| app.source[patch.start..patch.end].contains('<!-- vmd-') { return none }
	source := app.source[..patch.start] + patch.text + app.source[patch.end..]
	preview := build_preview(source) or { return none }
	if preview.doc.text != app.preview.doc.text { return none }
	if styled := preview.selection_format_range(range, format) {
		if !adding || styled != range { return none }
	} else if adding {
		return none
	}
	return SelectionFormatEdit{source: source, preview: preview}
}

fn (app &Desktop) selection_format_edit(target SelectionFormatTarget, format SelectionFormat) ?SelectionFormatEdit {
	range := target.rendered
	text := app.preview.doc.text[range.start..range.end]
	if formatted := app.preview.selection_format_range(range, format) {
		if formatted != range { return none }
		patch := format.unwrap(app.source, target, text)?
		return app.validated_format_edit(patch, range, format, false)
	}
	// Try the Markdown spelling first. Punctuation and neighbouring
	// delimiters can suppress it even when the source span is correct.
	for start in passage_boundaries(target.source.start, target.block.source_position(range.start)) {
		for end in passage_boundaries(target.source.end, target.block.source_position_after_boundary(range.end)) {
			if !ui.text_view_valid_range(app.source, start, end) { continue }
			raw := app.source[start..end]
			for literal in [false, true] {
				if literal && (target.block.html_text || format !in [.italic, .strike]) { continue }
				patch := VisualChange{start, end, format.wrap(raw, text, target.block.html_text || literal)}
				if edit := app.validated_format_edit(patch, range, format, true) { return edit }
			}
		}
	}
	return none
}

fn (mut app Desktop) apply_selection_format(selected ui.TextViewRange, format SelectionFormat) ! {
	target := app.selection_format_target(selected) or { return error(tr(.visual_edit_source)) }
	range := target.rendered
	edit := app.selection_format_edit(target, format) or { return error(tr(.visual_edit_source)) }
	source, preview := edit.source, edit.preview
	index := block_at_rendered(preview.visual_blocks, range.start, range.end) or {
		return error(tr(.visual_edit_source))
	}
	block := preview.visual_blocks[index]
	selected_start := block.source_position_after_boundary(range.start)
	selected_end := block.source_position(range.end)
	reversed := app.editor_selection.anchor > app.editor_selection.caret
		|| app.visual.selection.anchor > app.visual.selection.end
	before_position := app.editor_selection
	if reversed {
		app.set_source_selection(target.source.end, target.source.start)
	} else {
		app.set_source_selection(target.source.start, target.source.end)
	}
	app.accept_visual_source(source, preview, selected_end)
	if app.source != source {
		app.editor_selection = before_position
		return error(tr(.visual_edit_source))
	}
	app.visual.active = index
	if reversed {
		app.set_source_selection(selected_end, selected_start)
	} else {
		app.set_source_selection(selected_start, selected_end)
	}
	if !app.review.tracking {
		last := app.visual.history.undo.len - 1
		if step := app.visual.history.undo[last] {
			app.visual.history.undo[last] = VisualEditStep{...step,
				after: EditPosition{...step.after, selection: app.editor_selection}}
		}
	}
}

fn (mut window DesktopWindow) handle_selection_format(action string) bool {
	if !action.starts_with('format:') {
		return false
	}
	mut app := window.current()
	if !app.editing_surface() {
		return true
	}
	for item in edit_selection_actions {
		if item.id != action {
			continue
		}
		format := item.format or { return true }
		range := app.rendered_selection() or { return true }
		before := app.source
		adding := app.preview.selection_format_range(range, format) == none
		app.apply_selection_format(range, format) or {
			app.set_status(.visual_edit_source, err.msg())
			ui.refresh()
			return true
		}
		window.record_revision_or_restore(mut app)
		$if macos {
			if adding && format != .code && app.source != before {
				step := format.str()
				C.vmd_record_format(app.id.str, step.str)
			}
		}
		app.refresh_visual_at_scroll()
		app.restore_visual_selection()
		break
	}
	return true
}

fn handle_selection_format_shortcut(key int, shift bool) bool {
	if visual_has_marked_text() { return false }
	letter := if key in int(`A`) .. int(`Z`) + 1 { key + 32 } else { key }
	$if macos {
		if handle_passage_edit_shortcut(key, shift) { return true }
	} $else {
		window := unsafe { desktop }
		app := window.current()
		if letter == `c` && !shift && app.read_only && app.mode == .edit
			&& !window.about_open && !window.settings_open && !window.search.visible
			&& ui.focused_text_area_id() == '' && app.rendered_selection() != none {
			on_action('selection:copy')
			return true
		}
	}
	if key in [86, 118] {
		mut window := unsafe { desktop }
		mut current := window.current()
		if current.mode != .edit || ui.focused_text_area_id() != current.visual_id() {
			return false
		}
		if shift {
			$if macos {
				return C.vmd_plain_paste()
			}
			return false
		}
		if _, _ := current.table_menu_target() {
			text := ui.clipboard_text() or { return false }
			if text.contains('\t') { return window.table_input(false, text) }
			return false
		}
		$if macos {
			return current.paste_formatted()
		}
		return false
	}
	app := unsafe { desktop }.current()
	if !app.editing_surface() || app.slash_menu != none || app.snippet != none {
		return false
	}
	focused := ui.focused_text_area_id()
	passage_focused := $if macos { focused == app.passage_input_id() } $else { false }
	if focused != '' && focused != app.visual_id() && !passage_focused {
		return false
	}
	range := app.rendered_selection() or { return false }
	for action in edit_selection_actions {
		if action.key == 0 || action.key != letter || shift != (letter == `x`) {
			continue
		}
		if action.format != none && app.selection_format_target(range) == none {
			return false
		}
		on_action(action.id)
		return true
	}
	return false
}
