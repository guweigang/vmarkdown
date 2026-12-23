module main

import ui

fn C.vmd_plain_paste() bool
fn C.vmd_paste_content(bool) &char

struct ClipboardMarkdown {
	text  string
	block bool
	visible string
}

fn paste_grid(rows [][]string) ?ClipboardMarkdown {
	if rows.len == 0 || rows[0].len == 0 || rows[0].len > 256 || rows.len > 10000 { return none }
	mut lines := []string{}
	for i, row in rows {
		if row.len != rows[0].len || row.any(it.contains_any('\r\n')) { return none }
		lines << '| ' + row.join(' | ') + ' |'
		if i == 0 { lines << '| ' + '--- | '.repeat(row.len).trim_right(' ') }
	}
	return ClipboardMarkdown{ text: lines.join('\n'), block: true }
}

fn paste_tsv(text string) ?ClipboardMarkdown {
	if text.len > 1024 * 1024 || !text.contains('\t') { return none }
	mut rows:=spreadsheet_rows(text,9) or {return none}
	if rows.len<2 {return none}
	for i,row in rows {rows[i]=row.map(escape_visual_literal(it,false))}
	return paste_grid(rows)
}

fn paste_node(node ui.TextViewNode, depth int, inline_tags bool) ?string {
	if depth > 48 { return none }
	match node.kind {
		.text { return escape_visual_literal(node.text, false) }
		.image { return escape_visual_literal(node.text, false) }
		.hard_break, .soft_break { return '  \n' }
		.code_span {
			if node.text.contains_u8(96) || node.text.contains('|') {
				return escape_visual_literal(node.text, false)
			}
			return u8(96).ascii_str() + node.text + u8(96).ascii_str()
		}
		.code_block {
			if node.text.contains('~~~') { return none }
			return '~~~\n' + node.text.trim_right('\n') + '\n~~~'
		}
		.table {
			mut rows := [][]string{}
			for row in node.children {
				mut cells := []string{}
				for cell in row.children {
					cells << paste_node(cell, depth + 1, inline_tags)?.trim_space()
				}
				rows << cells
			}
			grid := paste_grid(rows)?
			return grid.text
		}
		else {}
	}
	mut parts := []string{}
	for child in node.children {
		parts << paste_node(child, depth + 1, inline_tags)?
	}
	content := parts.join('')
	match node.kind {
		.document, .list_item { return parts.join('\n\n') }
		.list {
			mut lines := []string{}
			for i, part in parts {
				prefix := if node.ordered { (node.start + i).str() + '. ' } else { '- ' }
				lines << prefix + part.replace('\n', '\n' + ' '.repeat(prefix.len))
			}
			return lines.join('\n')
		}
		.blockquote { return '> ' + parts.join('\n\n').replace('\n', '\n> ') }
		.heading { return '#'.repeat(node.level) + ' ' + content }
		.strong, .emphasis, .strikethrough {
			core := content.trim_space()
			if core == '' { return content }
			if inline_tags {
				// Markdown emphasis delimiters can become literal when
				// inserted between text that has no separating spaces.
				tag := match node.kind {
					.strong { 'strong' }
					.emphasis { 'em' }
					else { 'del' }
				}
				return content.replace_once(core, '<${tag}>' + core + '</${tag}>')
			}
			mark := if node.kind == .strong {
				'**'
			} else if node.kind == .emphasis {
				'*'
			} else {
				'~~'
			}
			return content.replace_once(core, mark + core + mark)
		}
		.link {
			if !remote_image_url(node.url) || !allow_preview_html_url(node.url) { return content }
			url := node.url.replace_each([' ', '%20', '(', '%28', ')', '%29', '<', '%3C', '>',
				'%3E', '\\', '%5C', '|', '%7C'])
			return '[' + content + '](' + url + ')'
		}
		.thematic_break { return '---' }
		else { return content }
	}
}

fn paste_html(html string, inline_tags ...bool) ?ClipboardMarkdown {
	if html == '' || html.len > 1024 * 1024 || html.contains('\x00') { return none }
	document := ui.text_view_html(html)
	root := document.root
	if root.children.len == 0 { return none }
	block := root.children.len > 1 || root.children[0].kind != .paragraph
	if !block && !root.children[0].children.any(it.kind in [.strong, .emphasis, .link, .strikethrough,
		.code_span]) {
		return none
	}
	keep_visible := inline_tags[0] or { false }
	text := paste_node(root, 0, keep_visible)?.trim_space()
	if text == '' { return none }
	return ClipboardMarkdown{
		text: text
		block: block || text.contains('\n')
		visible: if keep_visible { document.text.trim_space() } else { '' }
	}
}

fn (mut app Desktop) insert_clipboard(markdown ClipboardMarkdown) bool {
	if app.mode != .edit || app.review.tracking || app.visual.pending_lines > 0 || app.visual.selection.range() != none {
		return false
	}
	mut start := 0
	mut end := 0
	mut prefix := ''
	if blank := app.current_blank() {
		if blank.kind != .paragraph { return false }
		start = blank.offset
		end = start
		prefix = blank.padding
	} else if app.source != '' {
		block := app.preview.visual_blocks[app.visual.active] or { return false }
		if block.kind != .paragraph || block.html_text || block.spans.len == 0 { return false }
		text := app.visual_text()
		if ui.text(app.visual_id()) != text { return false }
		selection := desktop_text_selection(app.visual_id(), text)
		a, b := selection.ordered()
		change := block.source_change(VisualChange{ start: byte_offset(text, a), end: byte_offset(text, b) }, app.source_caret()) or { return false }
		start = change.start
		end = change.end
		if markdown.block && (block.spans.len != 1 || !block.spans[0].verbatim || markdown_line_start(app.source, block.spans[0].source_start) != block.spans[0].source_start) {
			return false
		}
	}
	nl := if app.source.contains('\r\n') { '\r\n' } else { '\n' }
	mut body := prefix + markdown.text.replace('\n', nl)
	if markdown.block {
		if start > markdown_line_start(app.source, start) { body = nl + nl + body }
		if end < visual_table_line_end(app.source, end) { body += nl + nl }
	}
	app.capture_view()
	app.install_object_source(app.source[..start] + body + app.source[end..], start + body.len) or { return false }
	app.reveal_visual_caret()
	return true
}

fn formatted_clipboard(inline_tags bool) ?ClipboardMarkdown {
	for rtf in [false, true] {
		raw := C.vmd_paste_content(rtf)
		if isnil(raw) { continue }
		if markdown := paste_html(unsafe { cstring_to_vstring(raw) }, inline_tags) {
			return markdown
		}
	}
	return none
}

fn (mut app Desktop) paste_formatted() bool {
	if app.review.tracking || app.slash_menu != none || app.snippet != none { return false }
	if markdown := formatted_clipboard(false) {
		return app.insert_clipboard(markdown)
	}
	plain := ui.clipboard_text() or { return false }
	grid := paste_tsv(plain) or { return false }
	return app.insert_clipboard(grid)
}
