module main

struct PageDraft {
	text  string
	caret int
}

struct PaperSession {
	allow_orphans bool
	path string
	pad  string
mut:
	draft PageDraft
	paper PaperSnapshot
	undo  []PageDraft
	redo  []PageDraft
}

fn (app &Desktop) paper_session() !PaperSession {
	base := if app.review.tracking { app.original.text } else { app.source }
	pad := if !base.contains('\u200b') {
		'\u200b'
	} else if !base.contains('\u2060') {
		'\u2060'
	} else {
		''
	}
	return PaperSession{ allow_orphans:app.allow_orphans,path: app.path, pad: pad, draft: PageDraft{base, app.source_caret()}, paper: app.paper_snapshot()! }
}

fn (s &PaperSession) clean() PageDraft {
	if s.pad == '' { return s.draft }
	text := s.draft.text
	at := clamp_index(s.draft.caret, text.len)
	return PageDraft{text.replace(s.pad, ''), text[..at].replace(s.pad, '').len}
}

fn paper_offsets(text string) []int {
	mut offsets := []int{len: text.len + 1}
	mut units := 0
	for i, ch in text {
		offsets[i] = units
		if ch & 0xc0 != 0x80 { units += if ch >= 0xf0 { 2 } else { 1 } }
	}
	offsets[text.len] = units
	return offsets
}

fn paper_byte(text string, index int) ?int {
	mut remaining := index
	for i, ch in text {
		if ch & 0xc0 == 0x80 { continue }
		if remaining == 0 { return i }
		remaining -= if ch >= 0xf0 { 2 } else { 1 }
		if remaining < 0 { return none }
	}
	if remaining == 0 { return text.len }
	return none
}

fn (s &PaperSession) rendered_at(caret int) int {
	for block in s.paper.blocks {
		if caret <= block.spans.last().source_end { return block.rendered_position(caret) }
	}
	return s.paper.doc.text.len
}

fn (s &PaperSession) is_break(block VisualBlock) bool {
	return s.paper.doc.text[block.range.start..block.range.end] == s.paper.marker
}

fn (s &PaperSession) break_start(block VisualBlock) ?int {
	start := block.spans[0].source_start - 2
	if start < 0 || !s.draft.text[start..].starts_with(page_break_marker) { return none }
	return start
}

// Adjacent plain prose may be joined. Never swallow a list marker, image,
// link destination or other syntax that is invisible in the selection.
fn (s &PaperSession) replacement(a int, b int) ?VisualChange {
	blocks := s.paper.blocks
	text := s.draft.text
	if text == '' && a == 0 && b == 0 { return VisualChange{} }
	mut first := -1
	mut last := -1
	for i, block in blocks {
		if a >= block.range.start && a <= block.range.end { first = i }
		if b >= block.range.start && b <= block.range.end {
			last = i
			break
		}
	}
	if first < 0 || last < first { return none }
	left := blocks[first]
	right := blocks[last]
	if first == last {
		if s.is_break(left) {
			at := s.break_start(left)?
			end := at + page_break_marker.len
			if a == b { return none }
			return VisualChange{ start: at, end: end }
		}
		if left.html_text || left.kind !in [.paragraph, .heading, .table_cell] { return none }
		return left.source_change(VisualChange{ start: a - left.range.start, end: b - left.range.start })
	}
	for block in blocks[first..last + 1] {
		if block.kind != .paragraph || block.html_text || block.spans.len != 1 || !block.spans[0].verbatim {
			return none
		}
	}
	start := left.source_position(a)
	end := right.source_position(b)
	mut cursor := start
	for block in blocks[first..last + 1] {
		if s.is_break(block) {
			at := s.break_start(block)?
			if at < cursor || text[cursor..at].trim_space() != '' { return none }
			cursor = at + page_break_marker.len
		} else {
			span := block.spans[0]
			if span.source_start > cursor && text[cursor..span.source_start].trim_space() != '' {
				return none
			}
			cursor = span.source_end
		}
	}
	if s.is_break(left) || s.is_break(right) { return none }
	return VisualChange{ start: start, end: end }
}

fn (mut s PaperSession) load_draft(draft PageDraft) !int {
	app := Desktop{ source: draft.text, path: s.path, images: s.paper.images.clone() }
	next := app.paper_snapshot()!
	s.paper = next
	s.draft = draft
	return visual_utf16_length(next.doc.text, 0, s.rendered_at(draft.caret))
}

fn (mut s PaperSession) change(location int, length int, insert string, command int) !int {
	if command in [2, 3] {
		redo := command == 3
		if (redo && s.redo.len == 0) || (!redo && s.undo.len == 0) { return error('history') }
		old := s.draft
		index := s.load_draft(if redo { s.redo.last() } else { s.undo.last() })!
		if redo {
			s.redo.pop()
			s.undo << old
		} else {
			s.undo.pop()
			s.redo << old
		}
		return index
	}
	if insert.contains('\x00') || (s.pad != '' && insert.contains(s.pad)) { return error('input') }
	content := s.paper.doc.text
	a := paper_byte(content, location) or { return error('range') }
	b := paper_byte(content, location + length) or { return error('range') }
	mut patch := s.replacement(a, b) or { return error('structure') }
	before := s.draft.text
	nl := markdown_newline(before, patch.start)
	mut body := visual_prose_source(insert.replace('\r\n', '\n').replace('\r', '\n')).replace('\n', nl)
	if command == 1 {
		if a != b { return error('selection') }
		body = page_break_insertion(before, patch.start) or { return error('break') }
	}
	if body.contains('\n') {
		for block in s.paper.blocks {
			if a >= block.range.start && a <= block.range.end && block.kind == .table_cell {
				return error('table')
			}
		}
	}
	if before[patch.start..patch.end] == page_break_marker {
		// Keep the paragraph separator between the surrounding blocks.
		if before[patch.end..].starts_with(nl + nl) {
			patch = VisualChange{ start: patch.start, end: patch.end + 2 * nl.len }
		}
	}
	caret := patch.start + body.len
	mut tail := before[patch.end..]
	// A virtual caret anchor is only needed while its paragraph is empty
	// or ends in pending whitespace. Keep it out of later text and export.
	if s.pad != '' && tail.starts_with(s.pad) && body != '' && !body.ends_with(' ') && !body.ends_with(nl) {
		tail = tail[s.pad.len..]
	}
	if (tail == '' || tail.starts_with(nl)) && (body.ends_with(' ') || body.ends_with('\n') || (body == '' && patch.start == markdown_line_start(before, patch.start))) {
		body += s.pad
	}
	next := before[..patch.start] + body + tail
	if next == before { return location }
	result := s.load_draft(PageDraft{next, caret})!
	s.undo << PageDraft{before, patch.start}
	// Bound snapshot memory as well as the number of undo steps.
	mut retained := 0
	for i := s.undo.len - 1; i >= 0; i-- {
		retained += s.undo[i].text.len
		if retained > 32 * 1024 * 1024 || s.undo.len - i > 100 {
			s.undo = s.undo[i + 1..].clone()
			break
		}
	}
	s.redo.clear()
	return result
}
