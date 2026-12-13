module main

import ui

struct MarkdownLinePrefix {
	body          int
	marker_start  int
	content_start int
	quote         string
	indent        string
	marker        string
	next_marker   string
	task          string
}

fn markdown_line_prefix(line string) MarkdownLinePrefix {
	mut cursor := 0
	mut quote := ''
	mut indent_start := 0
	for {
		indent_start = cursor
		for cursor < line.len && line[cursor] in [` `, `\t`] {
			cursor++
		}
		if cursor >= line.len {
			break
		}
		escaped := line[cursor..].starts_with('\\>')
		mark := cursor + if escaped { 1 } else { 0 }
		if line[mark] != `>` || (escaped && mark + 1 < line.len && line[mark + 1] != ` `) {
			break
		}
		quote += line[indent_start..cursor] + '> '
		cursor = mark + 1
		if cursor < line.len && line[cursor] == ` ` {
			cursor++
		}
	}
	indent := line[indent_start..cursor]
	fallback := MarkdownLinePrefix{ body: cursor, quote: quote, indent: indent }
	mut marker := ''
	mut next_marker := ''
	mut mark := cursor
	if mark < line.len && line[mark] == `\\` {
		mark++
	}
	if mark < line.len && line[mark] in [`-`, `+`, `*`] {
		marker = line[mark..mark + 1]
		next_marker = marker
		cursor = mark + 1
	} else {
		mut stop := cursor
		for stop < line.len && line[stop].is_digit() {
			stop++
		}
		if stop == cursor || stop - cursor > 9 {
			return fallback
		}
		mark = stop
		if mark < line.len && line[mark] == `\\` {
			mark++
		}
		if mark == line.len || line[mark] !in [`.`, `)`] {
			return fallback
		}
		number := line[cursor..stop].int()
		suffix := line[mark..mark + 1]
		marker = line[cursor..stop] + suffix
		next := if number < 999999999 { number + 1 } else { number }
		next_marker = next.str() + suffix
		cursor = mark + 1
	}
	if cursor < line.len && line[cursor] !in [` `, `\t`] {
		return fallback
	}
	for cursor < line.len && line[cursor] in [` `, `\t`] {
		cursor++
	}
	content_start := cursor
	mut task := ''
	mut rest := line[cursor..]
	escaped_task := rest.starts_with('\\[')
	if escaped_task {
		rest = rest[1..]
	}
	if rest.len >= 3 && rest[0] == `[` && rest[1] in [` `, `x`, `X`] {
		closing := 2 + if escaped_task { 1 } else { 0 }
		if closing < rest.len && rest[closing] == `]` && (closing + 1 == rest.len
			|| rest[closing + 1] in [` `, `\t`]) {
			task = '[${rest[1].ascii_str()}] '
			cursor += closing + 1 + if escaped_task { 1 } else { 0 }
			for cursor < line.len && line[cursor] in [` `, `\t`] {
				cursor++
			}
		}
	}
	return MarkdownLinePrefix{
		body:          cursor
		marker_start:  indent_start + indent.len
		content_start: content_start
		quote:         quote
		indent:        indent
		marker:        marker
		next_marker:   next_marker
		task:          task
	}
}

fn (prefix MarkdownLinePrefix) current() string {
	list := if prefix.marker == '' { '' } else { prefix.marker + ' ' + prefix.task }
	return prefix.quote + prefix.indent + list
}

fn (prefix MarkdownLinePrefix) continuation() string {
	task := if prefix.task == '' { '' } else { '[ ] ' }
	list := if prefix.marker == '' { '' } else { prefix.next_marker + ' ' + task }
	return prefix.quote + prefix.indent + list
}

fn markdown_line_start(source string, position int) int {
	return (source[..position].last_index('\n') or { -1 }) + 1
}

fn (mut app Desktop) erase_visual_block(block VisualBlock) bool {
	before := app.preview.doc.text[block.range.start..block.range.end]
	change := VisualChange{ end: before.len }
	// For a single prose paragraph, remove the full body, including any
	// formatting marks that would otherwise form empty Markdown constructs.
	first := block.spans[0].source_start
	last := block.spans.last().source_end
	start := markdown_line_start(app.source, first)
	end := visual_paragraph_end(app.source, last, block.kind)
	if block.kind == .paragraph && !app.source[start..end].contains('\n') {
		prefix := markdown_line_prefix(app.source[start..end])
		body := start + prefix.body
		exit_at := if prefix.marker != '' || prefix.quote != '' { start } else { -1 }
		return app.open_visual_blank(app.source[..body] + app.source[end..], body, exit_at)
	}
	patch := block.source_change(change) or { return false }
	return app.open_visual_blank(app.source[..patch.start] + app.source[patch.end..], patch.start, -1)
}

fn handle_visual_key(key string) {
	app := unsafe { desktop }.current()
	editor := 'text:${app.visual_id()}'
	enter := key == '${editor}:enter'
	if !enter && key != '${editor}:backspace' {
		return
	}
	$if windows {
		control := C.vmd_windows_focused_control()
		if apply_visual_key(enter) {
			discard_windows_text_char(control, enter)
			ui.consume_text_key()
		}
	} $else {
		if apply_visual_key(enter) {
			ui.consume_text_key()
		}
	}
}

fn apply_visual_key(enter bool) bool {
	mut window := unsafe { desktop }
	mut app := window.current()
	if app.mode != .edit || visual_has_marked_text() {
		return false
	}
	handled := if enter { app.enter_visual_block() } else { app.backspace_visual_blank() }
	if handled {
		window.record_revision_or_restore(mut app)
		if app.visual.pending_lines == 0 {
			ui.refresh()
			app.reveal_visual_caret()
			app.restore_visual_selection()
		}
	}
	return handled
}

fn (mut app Desktop) enter_visual_block() bool {
	id := app.visual_id()
	native := ui.text(id)
	if ui.text_area_selection_length(id) > 0 {
		return false
	}
	if blank := app.current_blank() {
		if native != '' && (blank.kind != .paragraph || native.trim(' \t') != '') {
			return false
		}
		if !app.enter_visual_blank(blank) {
			return false
		}
		// Both blank rows declare empty text, so the view diff can retain
		// uncommitted spaces in the reused field.
		if native != '' {
			ui.set_text(id, '')
		}
		return true
	}
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	if block.html_text {
		return false
	}
	native_caret := ui.code_editor_selection_from_native(native, ui.text_area_caret(id), 0).caret
	if block.kind == .code_block {
		return app.enter_visual_code(block, native, native_caret)
	}
	return app.enter_visual_text(block, native, native_caret)
}

fn (mut app Desktop) enter_visual_code(block VisualBlock, text string, caret int) bool {
	committed := app.visual_text()
	index := byte_offset(text, caret)
	if text != committed {
		// Markdown discards trailing empty lines in indented code. The text
		// field holds the first Return until the user types or exits with Return.
		if !block.fenced_code && index == text.len && text.starts_with(committed + '\n')
			&& text[committed.len + 1..].trim(' \t') == '' {
			end := block.spans.last().source_end
			return app.open_paragraph_after_code(app.source[..end], app.source[end..])
		}
		return false
	}
	if !block.fenced_code && index == text.len {
		// Let the native field insert the draft newline and report the edit.
		return false
	}
	line := text[markdown_line_start(text, index)..index]
	indent := line[..line.len - line.trim_left(' \t').len]
	if block.fenced_code && index == text.len && line == indent
		&& app.leave_visual_fence(block.spans[0].source_start, block.spans.last().source_end) {
		return true
	}
	newline := '\n' + indent
	change := VisualChange{ start: index, end: index, text: newline }
	patch := block.source_change(change) or { return false }
	app.apply_visual_change(patch, change, block.range, block.kind, caret +
		newline.runes().len, false)
	return true
}

fn (mut app Desktop) enter_visual_text(block VisualBlock, native string, caret int) bool {
	text := app.visual_text()
	at_end := caret == native.runes().len
	// A trailing space can still be in the native field even though the
	// rendered block has no such space. Let Return continue the block.
	if native != text && !(at_end && native.trim_right(' \t') == text) {
		return false
	}
	if block.kind == .table_cell {
		return app.enter_visual_table(block)
	}
	// A normal Return inside an unselected text run can still use the editor's
	// existing mapped paragraph split. At its end use the block's structure.
	if !at_end {
		return app.split_structured_visual_block(block, byte_offset(native, caret))
	}
	return app.enter_visual_fence(block, text) || app.continue_visual_block(block)
}

fn (mut app Desktop) enter_visual_blank(blank VisualBlank) bool {
	if blank.kind == .table_cell {
		return app.enter_blank_table_cell(blank)
	}
	if blank.kind == .code_block && app.leave_visual_fence(blank.offset, blank.offset) {
		return true
	}
	if blank.exit_at >= 0 {
		if moved := app.outdent_blank_list_item(blank) {
			return moved
		}
		return app.leave_visual_container(blank)
	}
	head := app.source[..blank.offset]
	if blank.kind == .paragraph && head.ends_with('\n\n') {
		return app.open_visual_blank(head + '\n' + app.source[blank.offset..],
			blank.offset + 1, -1)
	}
	return false
}

fn (mut app Desktop) leave_visual_container(blank VisualBlank) bool {
	prefix := markdown_line_prefix(app.source[blank.exit_at..blank.offset])
	quote := if prefix.marker != '' { prefix.quote } else { '' }
	// A blank line closes the preceding item before an unprefixed paragraph.
	replacement := if quote == '' { '\n' } else { quote.trim_right(' ') + '\n' + quote }
	offset := blank.exit_at + replacement.len
	following := app.source[blank.offset..]
	separator := if following == '' || following.starts_with('\n\n') {
		''
	} else if following.starts_with('\n') {
		'\n'
	} else {
		'\n\n'
	}
	return app.open_visual_blank(app.source[..blank.exit_at] + replacement + separator + following,
		offset, -1)
}

fn (mut app Desktop) continue_visual_block(block VisualBlock) bool {
	first := block.spans[0].source_start
	last := block.spans.last().source_end
	start := markdown_line_start(app.source, first)
	end := visual_paragraph_end(app.source, last, block.kind)
	prefix := markdown_line_prefix(app.source[start..end])
	structured := prefix.marker != '' || prefix.quote != ''
	raw := app.source[start..start + prefix.body]
	left := if structured && raw.contains('\\') {
		app.source[..start] + prefix.current() + app.source[start + prefix.body..end]
	} else {
		app.source[..end]
	}
	next := if !structured {
		'\n\n'
	} else if prefix.marker != '' {
		'\n' + prefix.continuation()
	} else {
		'\n' + prefix.quote.trim_right(' ') + '\n' + prefix.continuation()
	}
	position := left.len + next.len
	suffix := app.source[end..]
	// An empty paragraph before another block needs its own separator.
	separator := if !structured && suffix.starts_with('\n') && !suffix.starts_with('\n\n') {
		'\n'
	} else {
		''
	}
	exit_at := if structured { position - prefix.continuation().len } else { -1 }
	return app.open_visual_blank(left + next + separator + suffix, position, exit_at)
}

fn (mut app Desktop) split_structured_visual_block(block VisualBlock, index int) bool {
	first := block.spans[0].source_start
	last := block.spans.last().source_end
	start := markdown_line_start(app.source, first)
	end := visual_paragraph_end(app.source, last, block.kind)
	prefix := markdown_line_prefix(app.source[start..end])
	if prefix.marker == '' && prefix.quote == '' {
		return false
	}
	if index == 0 && prefix.marker != '' {
		// An empty item contributes no rendered bytes. Open an insertion
		// field for it instead of treating it as a normal split of the text.
		task := if prefix.task == '' { '' } else { '[ ] ' }
		empty := prefix.quote + prefix.indent + prefix.marker + ' ' + task
		original := prefix.quote + prefix.indent + prefix.next_marker + ' ' + prefix.task
		body := start + prefix.body
		head := app.source[..start] + empty
		return app.open_visual_blank(head + '\n' + original + app.source[body..], head.len, start)
	}
	rendered := app.preview.doc.text
	text := rendered[block.range.start..block.range.end]
	position := block.source_position_after_boundary(block.range.start + index)
	body := start + prefix.body
	if position < body {
		return false
	}
	next := if prefix.marker != '' {
		'\n' + prefix.continuation()
	} else {
		'\n' + prefix.quote.trim_right(' ') + '\n' + prefix.continuation()
	}
	raw := app.source[start..body]
	marker := if raw.contains('\\') { prefix.current() } else { raw }
	left := app.source[..start] + marker + app.source[body..position].trim_right(' \t')
	offset := left.len + next.len
	source := left + next + app.source[position..].trim_left(' \t')
	preview := build_preview(source) or { return false }
	head := rendered[..block.range.start]
	tail := rendered[block.range.end..]
	before := text[..index].trim_right(' \t')
	after := text[index..].trim_left(' \t')
	actual := preview.doc.text
	// An escaped marker typed in Edit is rendered as text until promoted.
	// Verify only that literal marker, and no part of the item body, disappears.
	promoted := markdown_line_prefix(before)
	if actual != head + before + '\n' + after + tail
		&& actual != head + before[promoted.body..] + '\n' + after + tail {
		return false
	}
	app.accept_visual_source(source, preview, offset)
	return true
}
