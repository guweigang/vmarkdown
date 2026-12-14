module main

import ui

// A trailing space is intentional. Until it arrives, a leading Markdown
// marker remains literal text so it can still be edited as an ordinary word.
fn is_visual_block_prefix(text string) bool {
	if !text.ends_with(' ') {
		return false
	}
	marker := text[..text.len - 1]
	if marker.len in 1 .. 7 && marker.trim('#') == '' {
		return true
	}
	prefix := markdown_line_prefix(text)
	return prefix.body == text.len && prefix.indent == ''
		&& (prefix.marker != '' || prefix.quote != '')
}

fn (mut app Desktop) promote_visual_prefix(before string, after string, selection ui.TextSelection) bool {
	if after != before + ' ' || !selection.collapsed() || selection.caret != after.runes().len {
		return false
	}
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	if block.kind != .paragraph {
		return false
	}
	first := block.spans[0].source_start
	last := block.spans.last().source_end
	start := markdown_line_start(app.source, first)
	end := visual_paragraph_end(app.source, last, block.kind)
	raw := app.source[start..end]
	literal := visual_prose_source(before)
	mut replacement := after
	if before in ['[ ]', '[x]', '[X]'] {
		prefix := markdown_line_prefix(raw)
		if prefix.marker == '' || raw[..prefix.body].starts_with('\\') || !raw.ends_with(literal) {
			return false
		}
		marker := raw[..raw.len - literal.len]
		// A literal [ ] in a paragraph is allowed. Only promote it at the
		// beginning of the body of an actual list item.
		if marker.trim_right(' \t') != (prefix.quote + prefix.indent + prefix.marker).trim_right(' \t') {
			return false
		}
		replacement = marker + after
	} else {
		prefix := markdown_line_prefix(raw)
		if !is_visual_block_prefix(after) || !raw.ends_with(literal) {
			return false
		}
		parent := raw[..raw.len - literal.len]
		if parent != '' && (prefix.quote == '' || markdown_line_prefix(parent).quote_end != parent.len) {
			return false
		}
		replacement = parent + after
	}
	source := app.source[..start] + replacement + app.source[end..]
	return app.open_visual_blank(source, start + replacement.len, start)
}

fn visual_fence_marker(line string) ?string {
	if line.len < 3 || line[0] !in [u8(96), `~`] {
		return none
	}
	mut count := 1
	for count < line.len && line[count] == line[0] {
		count++
	}
	if count < 3 || line[count..].contains_u8(line[0]) {
		return none
	}
	return line[..count]
}

fn (mut app Desktop) enter_visual_fence(block VisualBlock, text string) bool {
	if block.kind != .paragraph {
		return false
	}
	marker := visual_fence_marker(text) or { return false }
	start := markdown_line_start(app.source, block.spans[0].source_start)
	end := visual_paragraph_end(app.source, block.spans.last().source_end, block.kind)
	prefix := markdown_line_prefix(app.source[start..end])
	if app.source[start + prefix.body..end] != visual_prose_source(text) {
		return false
	}
	newline := markdown_newline(app.source, end)
	continuation := prefix.quote + ' '.repeat(prefix.indent.len + if prefix.marker == '' {
		0
	} else {
		prefix.body - prefix.marker_start
	})
	opening := app.source[..start + prefix.body] + text + newline + continuation
	return app.open_visual_blank(opening + newline + continuation + marker + app.source[end..],
		opening.len, -1)
}

fn visual_closed_fence(source string, node ui.TextViewNode) int {
	if !node.fenced || node.source_end <= node.source_start || node.source_end > source.len {
		return -1
	}
	start := node.source_start
	end := node.source_end
	open_end := source.index_after('\n', start) or { return -1 }
	if open_end >= end {
		return -1
	}
	marker := visual_fence_marker(source[start..open_end].trim_space()) or { return -1 }
	last := source[markdown_line_start(source, end)..end].trim(' \t\r')
	last_prefix := markdown_line_prefix(last)
	close := last[last_prefix.body..]
	return if close.starts_with(marker) && close.trim(marker[..1]) == '' { end } else { -1 }
}

fn (mut app Desktop) leave_visual_fence(end int) bool {
	if end < 0 {
		return false
	}
	closing := markdown_line_start(app.source, end)
	if closing == 0 {
		return false
	}
	previous_end := closing - 1
	previous_start := markdown_line_start(app.source, previous_end)
	previous := app.source[previous_start..previous_end].trim_right('\r')
	prefix := markdown_line_prefix(app.source[closing..end])
	// Discard only the last empty code row used to exit.
	body_end := if previous[markdown_line_prefix(previous).quote_end..].trim_space() == '' {
		previous_start
	} else {
		closing
	}
	head := app.source[..body_end] + app.source[closing..end]
	return app.open_paragraph_after_code(head, end, prefix.quote)
}

fn (mut app Desktop) open_paragraph_after_code(head string, end int, quote string) bool {
	following := app.source[end..]
	newline := markdown_newline(app.source, end)
	separator := if following.starts_with(newline) && !following.starts_with(newline.repeat(2)) {
		newline
	} else {
		''
	}
	body := head + newline + quote.trim_right(' ') + newline + quote
	exit_at := if quote == '' { -1 } else { body.len - quote.len }
	return app.open_visual_blank(body + separator + following, body.len, exit_at)
}
