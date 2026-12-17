module vmarkdown

import encoding.utf8

const editor_undo_limit = 200
const editor_undo_bytes = 8 * 1024 * 1024

enum EditorMode {
	normal
	insert
	command
}

struct EditorCursor {
	x int
	y int
}

struct EditorSnapshot {
	lines  []string
	cursor EditorCursor
}

struct EditorChange {
	start  int
	before []string
	after  []string
	bytes  int
mut:
	cursor EditorCursor
}

// MarkdownEditor adapts the buffer/cursor approach from V's
// examples/term.ui/text_editor.v into a source-preserving, testable model.
struct MarkdownEditor {
mut:
	lines                 []string
	saved_text            string
	saved_lines           []string
	cursor_x              int
	cursor_y              int
	mode                  EditorMode
	command               string
	dirty                 bool
	status                string
	pending_key           string
	undo_stack            []EditorChange
	redo_stack            []EditorChange
	undo_bytes            int
	insert_session_active bool
	insert_snapshot       ?EditorSnapshot
}

fn new_markdown_editor(text string) MarkdownEditor {
	mut lines := text.split('\n')
	if lines.len == 0 {
		lines = ['']
	}
	return MarkdownEditor{
		lines:       lines
		saved_text:  text
		saved_lines: lines.clone()
	}
}

fn (ed &MarkdownEditor) text() string {
	return ed.lines.join('\n')
}

fn (ed &MarkdownEditor) current_line() string {
	if ed.cursor_y < 0 || ed.cursor_y >= ed.lines.len {
		return ''
	}
	return ed.lines[ed.cursor_y]
}

fn (ed &MarkdownEditor) snapshot() EditorSnapshot {
	return EditorSnapshot{
		lines:  ed.lines.clone()
		cursor: EditorCursor{ x: ed.cursor_x, y: ed.cursor_y }
	}
}

// A snapshot shares immutable line strings during an edit. History is kept
// only for the range that actually changed, plus the cursor to restore.
fn (mut ed MarkdownEditor) begin_change() ?EditorSnapshot {
	ed.dirty = true
	ed.status = ''
	ed.redo_stack.clear()
	if !ed.insert_session_active {
		return ed.snapshot()
	}
	if ed.insert_snapshot == none {
		ed.insert_snapshot = ed.snapshot()
	}
	return none
}

fn (mut ed MarkdownEditor) record_change(previous ?EditorSnapshot) {
	snapshot := previous or { return }
	mut first := 0
	mut old_end := snapshot.lines.len
	mut new_end := ed.lines.len
	for first < old_end && first < new_end && snapshot.lines[first] == ed.lines[first] {
		first++
	}
	for old_end > first && new_end > first && snapshot.lines[old_end - 1] == ed.lines[new_end - 1] {
		old_end--
		new_end--
	}
	if first == old_end && first == new_end {
		return
	}
	mut bytes := int(sizeof(EditorChange))
	for line in snapshot.lines[first..old_end] {
		bytes += line.len + int(sizeof(string)) + 1
	}
	for line in ed.lines[first..new_end] {
		bytes += line.len + int(sizeof(string)) + 1
	}
	if bytes > editor_undo_bytes {
		ed.undo_stack.clear()
		ed.undo_bytes = 0
		ed.status = 'change exceeds undo history limit'
		return
	}
	for ed.undo_bytes + bytes > editor_undo_bytes || ed.undo_stack.len >= editor_undo_limit {
		ed.undo_bytes -= ed.undo_stack[0].bytes
		ed.undo_stack.delete(0)
	}
	ed.undo_stack << EditorChange{
		start:  first
		before: snapshot.lines[first..old_end].clone()
		after:  ed.lines[first..new_end].clone()
		bytes:  bytes
		cursor: snapshot.cursor
	}
	ed.undo_bytes += bytes
}

fn (mut ed MarkdownEditor) begin_insert_session() {
	ed.insert_session_active = true
}

fn (mut ed MarkdownEditor) end_insert_session() {
	ed.record_change(ed.insert_snapshot)
	ed.insert_snapshot = none
	ed.insert_session_active = false
}

fn (mut ed MarkdownEditor) apply_history(mut change EditorChange, redo bool) {
	replacement := if redo { change.after } else { change.before }
	count := if redo { change.before.len } else { change.after.len }
	if count == replacement.len {
		for offset, line in replacement {
			ed.lines[change.start + offset] = line
		}
	} else {
		ed.lines.delete_many(change.start, count)
		ed.lines.insert(change.start, replacement)
	}
	cursor := change.cursor
	change.cursor = EditorCursor{ x: ed.cursor_x, y: ed.cursor_y }
	ed.cursor_x = cursor.x
	ed.cursor_y = cursor.y
	ed.clamp_cursor()
	ed.dirty = ed.lines != ed.saved_lines
}

fn (mut ed MarkdownEditor) undo() {
	ed.end_insert_session()
	if ed.undo_stack.len == 0 {
		ed.status = 'already at oldest change'
		return
	}
	mut change := ed.undo_stack.last()
	ed.undo_stack.delete_last()
	ed.undo_bytes -= change.bytes
	ed.apply_history(mut change, false)
	ed.redo_stack << change
	ed.status = 'undo'
}

fn (mut ed MarkdownEditor) redo() {
	ed.end_insert_session()
	if ed.redo_stack.len == 0 {
		ed.status = 'already at newest change'
		return
	}
	mut change := ed.redo_stack.last()
	ed.redo_stack.delete_last()
	ed.apply_history(mut change, true)
	ed.undo_stack << change
	ed.undo_bytes += change.bytes
	ed.status = 'redo'
}

fn (mut ed MarkdownEditor) mark_saved() {
	ed.saved_text = ed.text()
	ed.saved_lines = ed.lines.clone()
	ed.dirty = false
	ed.status = 'written'
}

fn (mut ed MarkdownEditor) clamp_cursor() {
	if ed.lines.len == 0 {
		ed.lines = ['']
	}
	ed.cursor_y = min_int(max_int(ed.cursor_y, 0), ed.lines.len - 1)
	ed.cursor_x = min_int(max_int(ed.cursor_x, 0), ed.current_line().runes().len)
}

fn (mut ed MarkdownEditor) move_left() {
	if ed.cursor_x > 0 {
		ed.cursor_x--
	} else if ed.cursor_y > 0 {
		ed.cursor_y--
		ed.cursor_x = ed.current_line().runes().len
	}
}

fn (mut ed MarkdownEditor) move_right() {
	line_len := ed.current_line().runes().len
	if ed.cursor_x < line_len {
		ed.cursor_x++
	} else if ed.cursor_y + 1 < ed.lines.len {
		ed.cursor_y++
		ed.cursor_x = 0
	}
}

fn (mut ed MarkdownEditor) move_up() {
	if ed.cursor_y > 0 {
		ed.cursor_y--
		ed.cursor_x = min_int(ed.cursor_x, ed.current_line().runes().len)
	}
}

fn (mut ed MarkdownEditor) move_down() {
	if ed.cursor_y + 1 < ed.lines.len {
		ed.cursor_y++
		ed.cursor_x = min_int(ed.cursor_x, ed.current_line().runes().len)
	}
}

fn (mut ed MarkdownEditor) move_word_forward() {
	for y := ed.cursor_y; y < ed.lines.len; y++ {
		first_line := y == ed.cursor_y
		start := if first_line { ed.cursor_x } else { 0 }
		if x := next_word_column(ed.lines[y].runes(), start, first_line) {
			ed.cursor_x = x
			ed.cursor_y = y
			return
		}
	}
	ed.cursor_y = ed.lines.len - 1
	ed.cursor_x = ed.current_line().runes().len
}

fn (mut ed MarkdownEditor) move_word_backward() {
	for y := ed.cursor_y; y >= 0; y-- {
		line := ed.lines[y].runes()
		start := if y == ed.cursor_y { ed.cursor_x } else { line.len }
		if x := previous_word_column(line, start) {
			ed.cursor_x = x
			ed.cursor_y = y
			return
		}
	}
	ed.cursor_x = 0
	ed.cursor_y = 0
}

enum WordClass {
	space
	word
	punctuation
}

fn word_class(r rune) WordClass {
	if utf8.is_space(r) {
		return .space
	}
	if utf8.is_letter(r) || (r >= `0` && r <= `9`) || r == `_` {
		return .word
	}
	return .punctuation
}

fn next_word_column(line []rune, start int, skip_current bool) ?int {
	mut x := min_int(max_int(start, 0), line.len)
	if skip_current && x < line.len {
		kind := word_class(line[x])
		for x < line.len && word_class(line[x]) == kind {
			x++
		}
	}
	for x < line.len && word_class(line[x]) == .space {
		x++
	}
	if x < line.len {
		return x
	}
	return none
}

fn previous_word_column(line []rune, start int) ?int {
	mut x := min_int(max_int(start, 0), line.len)
	for x > 0 && word_class(line[x - 1]) == .space {
		x--
	}
	if x == 0 {
		return none
	}
	kind := word_class(line[x - 1])
	for x > 0 && word_class(line[x - 1]) == kind {
		x--
	}
	return x
}

fn (mut ed MarkdownEditor) insert_text(text string) {
	if text.len == 0 {
		return
	}
	change := ed.begin_change()
	defer {
		ed.record_change(change)
	}
	line := ed.current_line().runes()
	left := line[..ed.cursor_x].string()
	right := line[ed.cursor_x..].string()
	parts := text.split('\n')
	if parts.len == 1 {
		ed.lines[ed.cursor_y] = left + text + right
		ed.cursor_x += text.runes().len
		return
	}
	ed.lines[ed.cursor_y] = left + parts[0]
	mut inserted := []string{}
	if parts.len > 2 {
		inserted << parts[1..parts.len - 1]
	}
	inserted << parts[parts.len - 1] + right
	ed.lines.insert(ed.cursor_y + 1, inserted)
	ed.cursor_y += parts.len - 1
	ed.cursor_x = parts[parts.len - 1].runes().len
}

fn (mut ed MarkdownEditor) backspace() {
	if ed.cursor_x == 0 && ed.cursor_y == 0 {
		return
	}
	change := ed.begin_change()
	defer {
		ed.record_change(change)
	}
	if ed.cursor_x > 0 {
		line := ed.current_line().runes()
		ed.lines[ed.cursor_y] = line[..ed.cursor_x - 1].string() + line[ed.cursor_x..].string()
		ed.cursor_x--
		return
	}
	previous_len := ed.lines[ed.cursor_y - 1].runes().len
	ed.lines[ed.cursor_y - 1] += ed.lines[ed.cursor_y]
	ed.lines.delete(ed.cursor_y)
	ed.cursor_y--
	ed.cursor_x = previous_len
}

fn (mut ed MarkdownEditor) delete_forward() {
	line := ed.current_line().runes()
	if ed.cursor_x >= line.len && ed.cursor_y + 1 >= ed.lines.len {
		return
	}
	change := ed.begin_change()
	defer {
		ed.record_change(change)
	}
	if ed.cursor_x < line.len {
		ed.lines[ed.cursor_y] = line[..ed.cursor_x].string() + line[ed.cursor_x + 1..].string()
		return
	}
	ed.lines[ed.cursor_y] += ed.lines[ed.cursor_y + 1]
	ed.lines.delete(ed.cursor_y + 1)
}

fn (mut ed MarkdownEditor) delete_line() {
	change := ed.begin_change()
	defer {
		ed.record_change(change)
	}
	if ed.lines.len == 1 {
		ed.lines[0] = ''
		ed.cursor_x = 0
		return
	}
	ed.lines.delete(ed.cursor_y)
	if ed.cursor_y >= ed.lines.len {
		ed.cursor_y = ed.lines.len - 1
	}
	ed.cursor_x = min_int(ed.cursor_x, ed.current_line().runes().len)
}

fn (mut ed MarkdownEditor) open_line_below() {
	change := ed.begin_change()
	defer {
		ed.record_change(change)
	}
	ed.lines.insert(ed.cursor_y + 1, '')
	ed.cursor_y++
	ed.cursor_x = 0
	ed.mode = .insert
}

fn (mut ed MarkdownEditor) open_line_above() {
	change := ed.begin_change()
	defer {
		ed.record_change(change)
	}
	ed.lines.insert(ed.cursor_y, '')
	ed.cursor_x = 0
	ed.mode = .insert
}
