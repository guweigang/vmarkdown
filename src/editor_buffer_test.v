module vmarkdown

fn test_markdown_editor_preserves_source_and_trailing_newline() {
	ed := new_markdown_editor('# Title\n\nBody\n')
	assert ed.text() == '# Title\n\nBody\n'
}

fn test_markdown_editor_inserts_unicode_and_splits_lines() {
	mut ed := new_markdown_editor('ab')
	ed.cursor_x = 1
	ed.insert_text('中文\nxy')
	assert ed.text() == 'a中文\nxyb'
	assert ed.cursor_y == 1
	assert ed.cursor_x == 2
}

fn test_markdown_editor_backspace_and_delete_join_lines() {
	mut ed := new_markdown_editor('one\ntwo')
	ed.cursor_y = 1
	ed.backspace()
	assert ed.text() == 'onetwo'
	assert ed.cursor_x == 3
	ed.cursor_x = 3
	ed.delete_forward()
	assert ed.text() == 'onewo'
}

fn test_markdown_editor_delete_line_undo_and_redo() {
	mut ed := new_markdown_editor('one\ntwo\nthree')
	ed.cursor_y = 1
	ed.delete_line()
	assert ed.text() == 'one\nthree'
	ed.undo()
	assert ed.text() == 'one\ntwo\nthree'
	ed.redo()
	assert ed.text() == 'one\nthree'
}

fn test_markdown_editor_word_movements() {
	mut ed := new_markdown_editor('one  two\nthree')
	ed.move_word_forward()
	assert ed.cursor_x == 5
	ed.move_word_forward()
	assert ed.cursor_y == 1
	assert ed.cursor_x == 0
	ed.move_word_backward()
	assert ed.cursor_y == 0
	assert ed.cursor_x == 5
}

fn test_editor_word_motion_crosses_punctuation_and_punctuation_only_lines() {
	mut ed := new_markdown_editor('a[] b\n!!!\n末尾')
	ed.move_word_forward()
	assert ed.cursor_x == 1
	ed.move_word_forward()
	assert ed.cursor_x == 4
	ed.move_word_forward()
	assert ed.cursor_y == 1
	assert ed.cursor_x == 0
	ed.move_word_forward()
	assert ed.cursor_y == 2
	assert ed.cursor_x == 0
	ed.move_word_backward()
	assert ed.cursor_y == 1
	assert ed.cursor_x == 0
	ed.move_word_backward()
	assert ed.cursor_y == 0
	assert ed.cursor_x == 4
	ed.move_word_backward()
	assert ed.cursor_x == 1
}

fn test_markdown_editor_groups_one_insert_session_into_one_undo() {
	mut ed := new_markdown_editor('before')
	ed.cursor_x = ed.current_line().runes().len
	ed.begin_insert_session()
	for text in [' ', 'a', 'f', 't', 'e', 'r'] {
		ed.insert_text(text)
	}
	ed.end_insert_session()
	assert ed.text() == 'before after'
	assert ed.undo_stack.len == 1
	ed.undo()
	assert ed.text() == 'before'
	ed.redo()
	assert ed.text() == 'before after'
}

fn test_markdown_editor_empty_insert_session_adds_no_undo_entry() {
	mut ed := new_markdown_editor('unchanged')
	ed.begin_insert_session()
	ed.end_insert_session()
	assert ed.undo_stack.len == 0
	assert !ed.dirty
}

fn test_editor_history_keeps_changed_lines_for_large_documents() {
	original := 'first\n' + 'unchanged line of a large document\n'.repeat(20_000) + 'last\n'
	mut ed := new_markdown_editor(original)
	for _ in 0 .. editor_undo_limit {
		ed.insert_text('x')
	}
	assert ed.undo_stack.len == editor_undo_limit
	assert ed.undo_bytes < 128 * 1024
	for _ in 0 .. editor_undo_limit {
		ed.undo()
	}
	assert ed.text() == original
	ed.redo()
	assert ed.text() == 'x' + original
}

fn test_editor_history_limits_large_pastes_and_preserves_latest_undo() {
	mut ed := new_markdown_editor('start\n')
	paste := 'x'.repeat(1024 * 1024) + '\n'
	for _ in 0 .. 12 {
		ed.insert_text(paste)
	}
	assert ed.undo_bytes <= editor_undo_bytes
	assert ed.undo_stack.len < 12
	previous := ed.text()
	ed.insert_text('latest')
	ed.undo()
	assert ed.text() == previous
	ed.redo()
	assert ed.current_line().starts_with('latest')
}

fn test_editor_insert_history_restores_edits_across_lines_and_cursor_moves() {
	mut ed := new_markdown_editor('one\ntwo\nthree\n')
	ed.cursor_y = 1
	ed.cursor_x = 3
	ed.begin_insert_session()
	ed.insert_text('字\nfour')
	ed.move_left()
	ed.move_up()
	ed.backspace()
	ed.end_insert_session()
	changed := ed.text()
	ed.cursor_y = 0
	ed.cursor_x = 1
	ed.undo()
	assert ed.text() == 'one\ntwo\nthree\n'
	assert ed.cursor_y == 1 && ed.cursor_x == 3
	ed.redo()
	assert ed.text() == changed
	assert ed.cursor_y == 0 && ed.cursor_x == 1
}
