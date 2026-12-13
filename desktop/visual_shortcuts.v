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
		if !is_visual_block_prefix(after) || raw != literal {
			return false
		}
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
	if app.source[start..end] != visual_prose_source(text) {
		return false
	}
	newline := if app.source.contains('\r\n') { '\r\n' } else { '\n' }
	opening := app.source[..start] + text + newline
	return app.open_visual_blank(opening + newline + marker + app.source[end..], opening.len, -1)
}

fn closed_visual_fence_end(source string, first int, last int) ?int {
	opener := markdown_line_start(source, first)
	if opener == 0 {
		return none
	}
	mut before := opener - 1
	mut marker := ''
	for {
		start := markdown_line_start(source, before)
		line := source[start..before].trim_right('\r')
		if line.len > 0 {
			marker = visual_fence_marker(line)?
			break
		}
		if start == 0 {
			return none
		}
		before = start - 1
	}
	mut position := markdown_line_start(source, last)
	first_candidate := position
	for position < source.len {
		end := source.index_after('\n', position) or { source.len }
		line := source[position..end].trim(' \t\r')
		if line.starts_with(marker) && line.trim(marker[..1]) == '' {
			return position + source[position..end].trim_right('\r').len
		}
		if end == source.len || (position != first_candidate && line != '') {
			break
		}
		position = end + 1
	}
	return none
}

fn (mut app Desktop) leave_visual_fence(first int, last int) bool {
	end := closed_visual_fence_end(app.source, first, last) or { return false }
	closing := markdown_line_start(app.source, end)
	previous_end := closing - 1
	previous_start := markdown_line_start(app.source, previous_end)
	// The empty line used to exit is a continuation prompt. Keep any
	// earlier blank code lines and drop only this final empty line.
	body_end := if app.source[previous_start..previous_end].trim_space() == '' {
		previous_start
	} else {
		closing
	}
	return app.open_paragraph_after_code(app.source[..body_end] + app.source[closing..end],
		app.source[end..])
}

fn (mut app Desktop) open_paragraph_after_code(head string, following string) bool {
	newline := if app.source.contains('\r\n') { '\r\n' } else { '\n' }
	separator := if following.starts_with(newline) && !following.starts_with(newline.repeat(2)) {
		newline
	} else {
		''
	}
	body := head + newline.repeat(2)
	return app.open_visual_blank(body + separator + following, body.len, -1)
}
