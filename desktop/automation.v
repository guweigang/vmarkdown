module main

import os
import rand
import ui
import vmarkdown

struct MacroNode {
	kind   string
	start  int
	end    int
	level  int @[omitempty]
	marker int = -1
	label  string                 @[omitempty]
	url    string                 @[omitempty]
	rows   [][]DesktopPluginRange @[omitempty]
}

struct MacroReview {
	kind  string @[required]
	start int    @[required]
	end   int    @[required]
	text  string @[required]
}

// md4c emits no text event for an empty alt. Reparse with one extra byte
// per candidate and accept only positions verified as real image nodes.
fn macro_empty_images(source string, doc vmarkdown.Document) map[string]int {
	mut offsets := map[string]int{}
	if !source.contains('![]') { return offsets }
	images := doc.find_all(.image)
	if !images.any(!it.span.is_valid()) { return offsets }
	mut positions := map[int]int{}
	mut cursor := 0
	for cursor < source.len {
		pos := source.index_after('![]', cursor) or { break }
		positions[pos + 2 + positions.len] = pos
		cursor = pos + 3
	}
	probe := MarkdownHost{}.parse(source.replace('![]', '![x]')) or { return offsets }
	verified := probe.find_all(.image)
	if verified.len != images.len { return offsets }
	for i, image in images {
		candidate := verified[i]
		if image.span.is_valid() || candidate.span.len() != 1 || image.path != candidate.path
			|| (image.node as vmarkdown.ImageNode).url != (candidate.node as vmarkdown.ImageNode).url {
			continue
		}
		if pos := positions[candidate.span.start] { offsets[image.path] = pos }
	}
	return offsets
}

fn macro_table(source string, node vmarkdown.TableNode) ?MacroNode {
	mut rows := node.head.clone()
	rows << node.body
	mut anchor := 0
	for anchor < rows.len && !rows[anchor].span.is_valid() { anchor++ }
	if anchor == rows.len { return none }
	cell := VisualTableCell{ row: anchor, rows: rows, columns: node.columns }
	lines := table_source_lines(source, rows[anchor].span.start, cell)?
	mut matrix := [][]DesktopPluginRange{}
	for i, row in rows {
		line := lines[if i == 0 { 0 } else { i + 1 }]
		if !line.matches_table_row(row, cell) { return none }
		fields := table_cell_spans(line.text)
		if fields.len != node.columns { return none }
		mut cells := []DesktopPluginRange{}
		for field in fields {
			raw := line.text[field.start..field.end]
			start := line.start + line.prefix.len + field.start + raw.len - raw.trim_left(' \t').len
			cells << DesktopPluginRange{ start: start, end: start + raw.trim(' \t').len }
		}
		matrix << cells
	}
	return MacroNode{ kind: 'table', start: lines.first().start, end: lines.last().end, rows: matrix }
}

fn macro_node(source string, visit vmarkdown.AstVisit, images map[string]int) ?MacroNode {
	node := visit.node
	if node is vmarkdown.TableNode { return macro_table(source, node) }
	if !visit.span.is_valid() {
		if node is vmarkdown.ImageNode {
			pos := images[visit.path] or { return none }
			return MacroNode{ kind: 'image', start: pos, end: pos + 3, url: node.url }
		}
		return none
	}
	start := visit.span.start
	end := visit.span.end
	item := MacroNode{ kind: visit.kind.str(), start: start, end: end }
	match node {
		vmarkdown.HeadingNode {
			line := markdown_line_start(source, start)
			prefix := source[line..start]
			at := markdown_line_prefix(prefix).body
			marker := if prefix[at..].starts_with('#'.repeat(node.level)) && at + node.level < prefix.len && prefix[at + node.level] in [
				` `,
				`\t`,
			] {
				line + at
			} else {
				-1
			}
			label := vmarkdown.Document{ children: [vmarkdown.BlockNode(node)] }.to_text()
			if marker >= 0 {
				// md4c's span may exclude the opening and closing emphasis marks.
				raw := source[marker + node.level..visual_table_line_end(source, end)]
				body := raw.trim_left(' \t')
				mut content := body.trim_right(' \t')
				no_hash := content.trim_right('#')
				if no_hash.ends_with(' ') || no_hash.ends_with('\t') {
					content = no_hash.trim_right(' \t')
				}
				first := marker + node.level + raw.len - body.len
				return MacroNode{ ...item, start: first, end: first + content.len, level: node.level, marker: marker, label: label }
			}
			return MacroNode{ ...item, level: node.level, marker: marker, label: label }
		}
		vmarkdown.ParagraphNode {
			// Include paired markup at the edges of a paragraph.
			line := markdown_line_start(source, start)
			body := line + markdown_line_prefix(source[line..start]).body
			stop := visual_table_line_end(source, end)
			return MacroNode{ ...item, start: body, end: stop }
		}
		vmarkdown.TextNode { return item }
		vmarkdown.LinkNode { return MacroNode{ ...item, url: node.url } }
		vmarkdown.ImageNode {
			label := vmarkdown.Document{ children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{ children: node.alt })] }.to_text()
			return MacroNode{ ...item, url: node.url, label: label }
		}
		vmarkdown.CodeBlockNode { return MacroNode{ ...item, label: node.lang } }
		else { return none }
	}
}

fn macro_model(source string) ![]MacroNode {
	host:=MarkdownHost{}
    return host.model(source,host.parse(source)!)
}

fn (_ MarkdownHost) model(source string,doc vmarkdown.Document) []MacroNode {
	images := macro_empty_images(source, doc)
	mut nodes := []MacroNode{}
	mut output := &nodes
	doc.walk(fn [source, images, mut output] (visit vmarkdown.AstVisit) bool {
		if item := macro_node(source, visit, images) { output << item }
		return true
	})
	return nodes
}

fn validate_macro_reviews(source string, reviews []MacroReview) ! {
	if reviews.len > 256 { return error('A macro may add at most 256 review entries.') }
	mut total := 0
	for r in reviews {
		if r.kind !in ['comment', 'replacement'] || r.start < 0 || r.start >= r.end || r.end > source.len
			|| !plugin_byte_boundary(source, r.start) || !plugin_byte_boundary(source, r.end)
			|| (r.kind == 'comment' && r.text.trim_space() == '') {
			return error(tr(.plugin_patch_invalid))
		}
		total += r.text.len + r.end - r.start
		if total > 2 * 1024 * 1024 { return error(tr(.plugin_patch_invalid)) }
	}
}

fn (window &DesktopWindow) save_macro_reviews(app &Desktop, reviews []MacroReview) ![]ReviewEntry {
	if app.read_only { return error(tr(.read_only_mode)) }
	if app.path == '' || app.dirty() || app.review.tracking || app.review.projection != none {
		return error(tr(.review_save_first))
	}
	validate_macro_reviews(app.source, reviews)!
	mut batch := window.review_store.load(app.path)!
	if batch.entries.any(it.state == .applying) { return error(tr(.review_conflict)) }
	author := window.author_name()
	for r in reviews {
		anchor := make_review_anchor(app.source, ui.TextViewRange{ start: r.start, end: r.end })!
		batch.entries << ReviewEntry{
			id:          rand.uuid_v4()
			author:      author
			anchor:      anchor
			kind:        if r.kind == 'comment' { .comment } else { .replacement }
			message:     if r.kind == 'comment' { r.text } else { '' }
			replacement: if r.kind == 'replacement' { r.text } else { '' }
		}
	}
	if read_desktop_document(app.path)!.text != app.source {
		return error(tr(.review_conflict))
	}
	window.review_store.save(app.path, batch)!
	return batch.entries
}

fn (window &DesktopWindow) apply_plugin_outcome(mut app Desktop, outcome DesktopPluginOutcome) ! {
	if app.read_only { return error(tr(.read_only_mode)) }
	if outcome.reviews.len == 0 {
		app.apply_desktop_plugin_patches(outcome.edits)!
		return
	}
	app.review.entries = window.save_macro_reviews(app, outcome.reviews)!
	app.review.loaded = true
	app.select_review_section(app.review.entries.last().kind.section())
}
