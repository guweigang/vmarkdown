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
	})?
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

fn (mut app Desktop) apply_selection_format(selected ui.TextViewRange, format SelectionFormat) ! {
	target := app.selection_format_target(selected) or { return error(tr(.visual_edit_source)) }
	range := target.rendered
	text := app.preview.doc.text[range.start..range.end]
	active := app.preview.selection_format_range(range, format)
	start, end := target.source.start, target.source.end
	patch := if formatted := active {
		if formatted != range {
			return error(tr(.visual_edit_source))
		}
		format.unwrap(app.source, target, text) or { return error(tr(.visual_edit_source)) }
	} else {
		VisualChange{start, end, format.wrap(app.source[start..end], text, target.block.html_text)}
	}
	source := app.source[..patch.start] + patch.text + app.source[patch.end..]
	preview := build_preview(source)!
	if preview.doc.text != app.preview.doc.text
		|| (preview.selection_format_range(range, format) != none) != (active == none) {
		return error(tr(.visual_edit_source))
	}
	index := block_at_rendered(preview.visual_blocks, range.start, range.end) or {
		return error(tr(.visual_edit_source))
	}
	block := preview.visual_blocks[index]
	selected_start := block.source_position_after_boundary(range.start)
	selected_end := block.source_position(range.end)
	reversed := app.editor_selection.anchor > app.editor_selection.caret
		|| app.visual.selection.anchor > app.visual.selection.end
	app.accept_visual_source(source, preview, selected_end)
	app.visual.active = index
	if reversed {
		app.set_source_selection(selected_end, selected_start)
	} else {
		app.set_source_selection(selected_start, selected_end)
	}
}

fn (mut window DesktopWindow) handle_selection_format(action string) bool {
	if !action.starts_with('format:') {
		return false
	}
	mut app := window.current()
	if app.mode != .edit {
		return true
	}
	for item in edit_selection_actions {
		if item.id != action {
			continue
		}
		format := item.format or { return true }
		range := app.rendered_selection() or { return true }
		app.apply_selection_format(range, format) or {
			app.set_status(.visual_edit_source, err.msg())
			ui.refresh()
			return true
		}
		window.record_revision_or_restore(mut app)
		app.refresh_visual_at_scroll()
		app.restore_visual_selection()
		break
	}
	return true
}

fn handle_selection_format_shortcut(key int, shift bool) bool {
	app := unsafe { desktop }.current()
	if app.mode != .edit || app.slash_menu != none || app.snippet != none {
		return false
	}
	focused := ui.focused_text_area_id()
	if focused != '' && focused != app.visual_id() {
		return false
	}
	range := app.rendered_selection() or { return false }
	letter := if key in int(`A`) .. int(`Z`) + 1 { key + 32 } else { key }
	for action in edit_selection_actions {
		if action.key != letter || shift != (letter == `x`) {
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
