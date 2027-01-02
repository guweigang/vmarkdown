module main

import ui

struct TextDrop {
	id     string
	source string
	range  ui.TextViewRange
	x      f64
	y      f64
	scroll f64
mut:
	active_id     string
	active_source string
	hover_id      string
	hover_ticket   u64
	moving        bool
	target        int = -1
	copying       bool
}

// Include complete inline delimiters when an endpoint sits exactly on the
// first/last character. Partial runs are balanced separately at each seam.
fn text_drop_bounds(node ui.TextViewNode, source string, mut bounds DropBounds) {
	if node.source_end < bounds.start || node.source_start > bounds.end { return }
	for child in node.children { text_drop_bounds(child, source, mut bounds) }
	if node.kind !in [.strong, .emphasis, .strikethrough, .code_span, .link] { return }
	mut a := node.source_start
	mut b := node.source_end
	if node.kind == .code_span {
		for a < b && source[a] == u8(96) { a++ }
		for b > a && source[b - 1] == u8(96) { b-- }
	} else if node.children.len > 0 {
		a = node.children.first().source_start
		b = node.children.last().source_end
	}
	if bounds.start <= a && bounds.end >= b {
		if bounds.start == a { bounds.start = node.source_start }
		if bounds.end == b { bounds.end = node.source_end }
	}
}

fn (app &Desktop) plan_text_drop(range ui.TextViewRange, at int, copying bool) ?PassageEdit {
	text := app.preview.doc.text
	if app.read_only || app.review.tracking || app.mode != .edit || app.visual.pending_lines != 0
		|| !ui.text_view_valid_range(text, range.start, range.end) || range.start >= range.end
		|| !ui.text_view_valid_range(text, at, at) || (at >= range.start && at <= range.end) {
		return none
	}
	part := app.drop_fragment(range)?
	left, right, payload, seam := part.left, part.right, part.payload, part.seam
	blocks := app.preview.visual_blocks
	index := block_at_rendered(blocks, at, at) or {
		if at == 0 { return none }
		block_at_rendered(blocks, at - 1, at)?
	}
	dst := blocks[index]
	if dst.kind != .paragraph || dst.html_text { return none }
	tree := part.tree
	visible := text[range.start..range.end]
	rest := if copying { text } else { text[..range.start] + text[range.end..] }
	to := if !copying && at > range.end { at - visible.len } else { at }
	expected := rest[..to] + visible + rest[to..]
	base := if copying { app.source } else { app.source[..left] + seam + app.source[right..] }
	for pos in passage_boundaries(dst.source_position(at), dst.source_position_after_boundary(at)) {
		if pos >= left && pos <= right { continue }
		// Do not silently change the selected text's markup by nesting it
		// inside an unrelated inline run.
		if passage_wrappers(tree, app.source, pos, true).len != 0 && passage_wrappers(tree, app.source, pos, false).len != 0 {
			continue
		}
		insert := if !copying && pos > right { pos - (right - left) + seam.len } else { pos }
		source := base[..insert] + payload + base[insert..]
		if source == app.source || source.len > desktop_document_bytes { continue }
		preview := app.edit_preview(source) or { continue }
		// The renderer can collapse the two adjacent spaces left when a
		// whole inline run is removed. Keep both bytes in the source.
		join := if at < range.start { range.start + visible.len } else { range.start }
		collapsed := !copying && join > 0 && join < expected.len && expected[join - 1] == 32
			&& expected[join] == 32 && preview.doc.text == expected[..join] + expected[join + 1..]
		if preview.doc.text == expected || collapsed {
			return PassageEdit{source, preview, left, right, insert + payload.len}
		}
	}
	return none
}

struct DropBounds {
mut:
	start int
	end   int
}

struct DropFragment {
	left    int
	right   int
	payload string
	seam    string
	tree    ui.TextViewNode
}

fn (app &Desktop) drop_fragment(range ui.TextViewRange) ?DropFragment {
	if !ui.text_view_valid_range(app.preview.doc.text, range.start, range.end) || range.start >= range.end {
		return none
	}
	blocks := app.preview.visual_blocks
	a := block_at_rendered(blocks, range.start, range.start + 1)?
	b := block_at_rendered(blocks, range.end - 1, range.end)?
	if b < a || blocks[a..b + 1].any(it.kind != .paragraph || it.html_text) { return none }
	tree := ui.text_view_parse_markdown(app.source, html: false).root
	mut bounds := DropBounds{blocks[a].source_position_after_boundary(range.start), blocks[b].source_position(range.end)}
	text_drop_bounds(tree, app.source, mut bounds)
	left, right := bounds.start, bounds.end
	if left >= right || !ui.text_view_valid_range(app.source, left, right) { return none }
	raw := app.source[left..right]
	if raw.contains('<!--') || raw.contains('![') { return none }
	open := passage_wrappers(tree, app.source, left, false)
	close := passage_wrappers(tree, app.source, right, true)
	payload := open.map(it.open).join('') + raw + close.reverse().map(it.close).join('')
	seam := if open == close && a == b {
		''
	} else {
		passage_wrappers(tree, app.source, left, true).reverse().map(it.close).join('') +
			passage_wrappers(tree, app.source, right, false).map(it.open).join('')
	}
	return DropFragment{left, right, payload, seam, tree}
}

// Validate both rendered projections before changing either undo stack.
fn (app &Desktop) receive_drop(part DropFragment, visible string, at int) ?PassageEdit {
	text := app.preview.doc.text
	if app.read_only || app.review.tracking || app.mode != .edit || app.visual.pending_lines != 0
		|| !ui.text_view_valid_range(text, at, at) {
		return none
	}
	mut positions := [0]
	if app.source != '' {
		blocks := app.preview.visual_blocks
		index := block_at_rendered(blocks, at, at) or {
			if at == 0 { return none }
			block_at_rendered(blocks, at - 1, at)?
		}
		dst := blocks[index]
		if dst.kind != .paragraph || dst.html_text { return none }
		positions = passage_boundaries(dst.source_position(at), dst.source_position_after_boundary(at))
	}
	tree := ui.text_view_parse_markdown(app.source, html: false).root
	expected := text[..at] + visible + text[at..]
	for pos in positions {
		if passage_wrappers(tree, app.source, pos, true).len > 0 || passage_wrappers(tree, app.source, pos, false).len > 0 {
			continue
		}
		payload := part.payload.replace('\r\n', '\n').replace('\n', markdown_newline(app.source, pos))
		source := app.source[..pos] + payload + app.source[pos..]
		if source.len > desktop_document_bytes { return none }
		preview := app.edit_preview(source) or { continue }
		if preview.doc.text == expected {
			return PassageEdit{source, preview, pos, pos, pos + payload.len}
		}
	}
	return none
}

fn (app &Desktop) remove_drop(part DropFragment, r ui.TextViewRange) ?PassageEdit {
	if app.read_only || app.review.tracking || app.mode != .edit || app.visual.pending_lines != 0 {
		return none
	}
	text := app.preview.doc.text
	source := app.source[..part.left] + part.seam + app.source[part.right..]
	preview := app.edit_preview(source) or { return none }
	expected := text[..r.start] + text[r.end..]
	// Removing an entire paragraph can also remove its rendered line
	// separator. The Markdown slice still preserves all surrounding bytes.
	whole := (r.start == 0 || text[r.start - 1] == 10) && (r.end == text.len || text[r.end] == 10)
	joined := whole && ((r.end < text.len && preview.doc.text == text[..r.start] + text[r.end + 1..])
		|| (r.start > 0 && preview.doc.text == text[..r.start - 1] + text[r.end..]))
	if !joined && preview.doc.text != expected && !(r.start > 0 && r.start < expected.len && expected[r.start - 1] == 32
		&& expected[r.start] == 32 && preview.doc.text == expected[..r.start] + expected[r.start + 1..]) {
		return none
	}
	return PassageEdit{source, preview, part.left, part.right, part.left}
}
