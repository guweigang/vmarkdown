module vmarkdown

import os
import term
import term.ui as tui

fn test_windows_preview_console_mode_enables_virtual_terminal_processing() {
	$if windows {
		assert windows_preview_output_mode(0) == u32(0x0004)
		assert windows_preview_output_mode(0x0003) == u32(0x0007)
		assert windows_preview_output_mode(0x0007) == u32(0x0007)
	}
}

fn test_preview_lines_for_modes() {
	markdown := '# Title\n\nParagraph\n'
	terminal := preview_lines(markdown, .terminal, 40) or { panic(err) }
	md := preview_lines(markdown, .markdown, 40) or { panic(err) }
	html := preview_lines(markdown, .html, 40) or { panic(err) }
	ast := preview_lines(markdown, .ast, 40) or { panic(err) }
	assert terminal.len > 0
	assert md.len > 0
	assert html.len > 0
	assert ast.len > 0
	assert terminal.join('\n').contains('Title')
	assert md.join('\n').contains('# Title')
	assert html.join('\n').contains('<h1>Title</h1>')
	assert ast.join('\n').contains('Heading(level=1)')
}

fn test_build_mermaid_preview_markdown() {
	wrapped := build_mermaid_preview_markdown('flowchart TD\nA[Start] --> B[Done]\n')
	assert wrapped.contains('# Mermaid Preview')
	assert wrapped.contains('```mermaid')
	assert wrapped.contains('flowchart TD')
	assert wrapped.ends_with('```')
}

fn test_build_diagram_preview_markdown() {
	wrapped := build_diagram_preview_markdown('Dependency Diagram', '[root] ─┬─▶ [preview] ┐\n        └─▶ [lexer]   ┴ ─▶ [parser]')
	assert wrapped.contains('# Dependency Diagram')
	assert wrapped.contains('```text')
	assert wrapped.contains('[root]')
	assert wrapped.ends_with('```')
}

fn test_build_diff_preview_markdown() {
	wrapped := build_diff_preview_markdown('Mermaid Diff', [
		'reused graph_node at nodes[0]',
		'changed graph_node label at nodes[1]',
	])
	assert wrapped.contains('# Mermaid Diff')
	assert wrapped.contains('```text')
	assert wrapped.contains('changed graph_node label at nodes[1]')
	assert wrapped.ends_with('```')
}

fn test_build_diff_preview_markdown_empty() {
	wrapped := build_diff_preview_markdown('', [])
	assert wrapped.contains('# Diagram Diff Preview')
	assert wrapped.contains('no changes')
}

fn test_render_diff_preview_terminal_styles_status_lines() {
	rendered := render_diff_preview_terminal([
		'added timeline_entry at entries[1]',
		'removed timeline_entry at entries[0]',
		'changed graph_node label at nodes[1]',
		'reused graph_node at nodes[0]',
	])
	lines := rendered.split_into_lines()
	assert lines.len == 4
	assert term.strip_ansi(lines[0]) == 'added timeline_entry at entries[1]'
	assert term.strip_ansi(lines[1]) == 'removed timeline_entry at entries[0]'
	assert term.strip_ansi(lines[2]) == 'changed graph_node label at nodes[1]'
	assert term.strip_ansi(lines[3]) == 'reused graph_node at nodes[0]'
	assert lines[0] != term.strip_ansi(lines[0])
	assert lines[1] != term.strip_ansi(lines[1])
	assert lines[2] != term.strip_ansi(lines[2])
	assert lines[3] != term.strip_ansi(lines[3])
}

fn test_render_diff_preview_terminal_empty() {
	rendered := render_diff_preview_terminal([])
	assert term.strip_ansi(rendered) == 'no changes'
	assert rendered != 'no changes'
}

fn test_preview_header_and_footer_labels() {
	header := term.strip_ansi(build_preview_header_line('/Users/guweigang/Source/vmarkdown/README.md', .terminal, 42, 72))
	footer := term.strip_ansi(build_preview_footer_line(.terminal, 10, 20, 100, 200))
	command := term.strip_ansi(build_preview_command_line('needle', false, '', 4, [
		'needle',
		'x',
		'needle',
		'y',
		'needle',
	]))
	assert header.contains('vmarkdown preview')
	assert header.contains('Terminal')
	assert header.contains('README.md')
	assert header.contains('Ln 42')
	assert footer.contains('[1] terminal')
	assert footer.contains('[h/j/k/l] move')
	assert footer.contains('[w/b] word')
	assert footer.contains('[x/dd] delete')
	assert footer.contains('[?] help')
	assert footer.contains('[i] insert')
	assert footer.contains('[/] search')
	assert footer.contains('11-30/100 30%')
	assert command.contains('match 3/3: needle')
}

fn test_preview_header_and_footer_fit_width() {
	header := term.strip_ansi(build_preview_header_line('/Users/guweigang/Source/vmarkdown/README.md', .terminal, 99, 32))
	footer := term.strip_ansi(build_preview_footer_line(.terminal, 10, 20, 100, 32))
	command := term.strip_ansi(pad_preview_line(build_preview_command_line('very-long-needle', false, '', 0, [
		'very-long-needle',
	]), 32))
	content :=
		term.strip_ansi(clip_preview_content_line('This is a very long content line that should not wrap into the header row.', 32))
	assert header.runes().len <= 32
	assert footer.runes().len <= 32
	assert command.runes().len <= 32
	assert content.runes().len <= 32
	assert editor_display_width(clip_preview_content_line('中文'.repeat(20), 20)) <= 18
}

fn test_preview_line_number_helpers() {
	app := PreviewApp{
		lines: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l']
	}
	assert app.line_number_gutter_width() >= 4
	plain := term.strip_ansi(format_preview_line_number(12, 3, false))
	current := term.strip_ansi(format_preview_line_number(12, 3, true))
	assert plain == '12  '
	assert current == '12  '
}

fn test_preview_position_label_for_small_document() {
	assert preview_position_label(0, 20, 3) == '1-3/3 100%'
	assert preview_position_label(2, 5, 10) == '3-7/10 70%'
}

fn test_preview_search_helpers() {
	lines := ['Alpha', 'Beta keyword', 'Gamma KEYWORD']
	assert find_preview_match(lines, 'keyword', 0, 1) or { panic(err) } == 1
	assert find_preview_match(lines, 'keyword', 2, -1) or { panic(err) } == 2
	assert preview_search_label('needle', true, '') == '/needle_'
	assert preview_search_label('needle', false, '') == 'search: needle'
	assert preview_search_label('needle', false, 'match: needle') == 'match: needle'
	assert count_preview_matches(lines, 'keyword') == 2
	assert preview_match_ordinal(lines, 'keyword', 2) == 2
	assert preview_line_matches('\x1b[31mKeyword\x1b[0m here', 'keyword')
	assert term.strip_ansi(highlight_preview_line('Beta keyword', 'keyword', false)).contains('Beta keyword')
	assert highlight_preview_line('Beta keyword', 'keyword', true) != 'Beta keyword'
	assert highlight_preview_match_segments('stable_id() / encode()', 'stable', true) != 'stable_id() / encode()'
	assert term.strip_ansi(highlight_preview_match_segments('stable_id() / encode()', 'stable', true)).contains('stable_id() / encode()')
}

fn test_preview_search_backspace_removes_complete_unicode_rune() {
	mut app := PreviewApp{
		search_active: true
		search_query:  '中文a'
	}
	backspace := &tui.Event{
		typ:  .key_down
		code: .backspace
	}
	app.handle_search_input(backspace)
	assert app.search_query == '中文'
	app.handle_search_input(backspace)
	assert app.search_query == '中'
}

fn test_preview_search_keeps_utf8_split_across_terminal_reads() {
	mut app := PreviewApp{ search_active: true }
	phrase := '中文搜索'
	app.handle_search_input(&tui.Event{ typ: .key_down, utf8: phrase[..4] })
	assert app.search_query == '中'
	app.handle_search_input(&tui.Event{ typ: .key_down, utf8: phrase[4..] })
	assert app.search_query == phrase
	app.handle_search_input(&tui.Event{ typ: .key_down, code: .left, utf8: '\x1b[D' })
	assert app.search_query == phrase
	app.handle_search_input(&tui.Event{ typ: .key_down, utf8: '错\x7f' })
	assert app.search_query == phrase
}

fn test_preview_normal_non_d_key_clears_pending_delete() {
	mut app := PreviewApp{
		editor: new_markdown_editor('word')
	}
	app.editor.pending_key = 'd'
	preview_event(&tui.Event{
		typ:  .key_down
		code: .question_mark
	}, voidptr(&app))
	assert app.editor.pending_key == ''
	assert app.show_help
}

fn test_tui_help_accepts_shifted_slash_and_full_width_question_mark() {
	for event in [
		tui.Event{ typ: .key_down, code: .slash, modifiers: .shift, utf8: '\x1b[47;2u' },
		tui.Event{ typ: .key_down, utf8: '？' },
	] {
		mut app := PreviewApp{}
		preview_event(&event, voidptr(&app))
		assert app.show_help
		assert !app.search_active
		preview_event(&event, voidptr(&app))
		assert !app.show_help
	}
}

fn test_tui_search_and_insert_keep_question_mark_as_text() {
	mut app := PreviewApp{
		tui:    &tui.Context{ window_width: 80, window_height: 24 }
		editor: new_markdown_editor('')
	}
	preview_event(&tui.Event{ typ: .key_down, code: .slash, utf8: '/' }, voidptr(&app))
	assert app.search_active
	ch := &tui.Event{ typ: .key_down, utf8: '？' }
	preview_event(ch, voidptr(&app))
	assert app.search_query == '？'
	assert !app.show_help

	app.search_active = false
	app.editing = true
	app.editor.mode = .insert
	preview_event(ch, voidptr(&app))
	assert app.editor.current_line() == '？'
	assert !app.show_help

	app.editor.mode = .normal
	preview_event(ch, voidptr(&app))
	assert app.show_help
}

fn test_editor_normal_nonmatching_key_clears_pending_operator() {
	mut app := PreviewApp{
		editing: true
		editor:  new_markdown_editor('one two')
	}
	app.editor.mode = .normal
	app.editor.pending_key = 'd'
	app.handle_editor_normal_input(&tui.Event{
		typ:  .key_down
		code: .w
	})
	assert app.editor.pending_key == ''
	assert app.editor.cursor_x == 4
}

fn test_preview_dismiss_search() {
	mut app := PreviewApp{
		search_active: true
		search_query:  'stable'
		search_status: ''
		current_match: 3
	}
	app.dismiss_search()
	assert !app.search_active
	assert app.search_query == 'stable'
	assert app.search_status == 'search canceled'
	assert app.current_match == 3

	app.dismiss_search()
	assert app.search_query == ''
	assert app.search_status == ''
	assert app.current_match == -1
}

fn test_preview_help_lines_and_width() {
	lines := preview_help_lines()
	assert lines.len > 4
	assert lines[0].contains('help')
	assert lines.join('\n').contains('Ctrl+d / Ctrl+u')
	assert lines.join('\n').contains('G goes to the bottom')
	assert lines.join('\n').contains('Esc returns to Normal')
	assert lines.join('\n').contains('h/j/k/l')
	assert lines.join('\n').contains('i enters Insert mode')
	assert lines.join('\n').contains('? toggles')
	assert preview_help_width(lines) >= 24
}

fn test_preview_edit_entry_starts_in_insert_mode() {
	mut app := PreviewApp{
		editor: new_markdown_editor('# Title\n')
	}
	app.start_editing()
	assert app.editing
	assert app.editor.mode == .insert
}

fn test_escape_returns_to_editor_normal_without_moving_cursor() {
	mut app := PreviewApp{
		editing: true
		editor:  new_markdown_editor('jjjj')
	}
	app.editor.mode = .insert
	app.editor.cursor_x = 4
	event := &tui.Event{
		typ:  .key_down
		code: .escape
	}
	app.handle_editor_insert_input(event)
	assert app.editing
	assert app.editor.mode == .normal
	assert app.editor.cursor_x == 4
}

fn test_one_preview_insert_session_undoes_as_one_change() {
	mut app := PreviewApp{
		editor: new_markdown_editor('before')
	}
	app.start_editing()
	for text in ['a', 'b', 'c'] {
		app.handle_editor_insert_input(&tui.Event{
			typ:  .key_down
			utf8: text
		})
	}
	app.handle_editor_insert_input(&tui.Event{
		typ:  .key_down
		code: .escape
	})
	app.handle_editor_normal_input(&tui.Event{
		typ:  .key_down
		code: .u
	})
	assert app.editor.text() == 'before'
}

fn test_preview_insert_batch_preserves_unicode_and_exits_on_trailing_escape() {
	mut app := PreviewApp{
		editor: new_markdown_editor('before')
	}
	app.start_editing()
	app.handle_editor_insert_input(&tui.Event{
		typ:  .key_down
		code: .a
		utf8: 'a中文🙂\x1b'
	})
	assert app.editor.mode == .normal
	assert app.editor.text() == 'a中文🙂before'
	assert app.editor.cursor_x == 4
	app.handle_editor_normal_input(&tui.Event{ typ: .key_down, code: .u })
	assert app.editor.text() == 'before'
}

fn test_preview_edit_frame_keeps_rendered_mapping_and_updates_visible_rows() {
	markdown := '# Title\n\nFirst line\n\nLast line'
	mut app := PreviewApp{
		markdown: markdown
		doc:      parse(markdown)!
		editor:   new_markdown_editor(markdown)
		tui:      &tui.Context{ window_width: 80, window_height: 24 }
	}
	app.ensure_lines()
	previous_lines := app.lines.clone()
	previous_sources := app.line_sources.clone()
	app.start_editing()
	app.editor.cursor_x = 0
	before := app.preview_frame_rows()
	app.editor.insert_text('中文')
	app.ensure_lines()
	after := app.preview_frame_rows()
	assert app.lines == previous_lines
	assert app.line_sources == previous_sources
	assert term.strip_ansi(after[1]).contains('中文# Title')
	assert before[2..after.len - 1] == after[2..after.len - 1]
}

fn test_preview_cached_block_layout_matches_cold_layout_after_an_edit() {
	markdown := '# Header\n\nPlain paragraph wraps over several columns.\n\nAnother paragraph [^note].\n\n[^note]: detail'
	options := ParseOptions{ footnotes: true }
	mut app := PreviewApp{
		markdown:      markdown
		doc:           parse_with_options(markdown, options)!
		parse_options: options
		tui:           &tui.Context{ window_width: 38, window_height: 12 }
	}
	app.ensure_lines()
	assert app.render_cache.paragraphs.entries.len > 0
	assert app.render_cache.columns.entries.len > 0
	updated := markdown.replace('# Header', '# Longer title\n\nInserted block')
	app.update_preview_document(updated)!
	app.ensure_lines()
	mut cold := PreviewApp{
		markdown:      updated
		doc:           app.doc
		parse_options: options
		tui:           &tui.Context{ window_width: 38, window_height: 12 }
	}
	cold.ensure_lines()
	assert app.lines == cold.lines
	assert app.line_sources == cold.line_sources
	assert app.footnote_layout.references == cold.footnote_layout.references
	assert app.footnote_layout.definitions == cold.footnote_layout.definitions
}

fn test_preview_cache_evicts_old_entries_within_budget() {
	mut cache := PreviewCache[string]{ budget: 250 }
	for i in 0 .. 300 {
		cache.add(i.str(), 'value', 5)
	}
	assert cache.bytes <= cache.budget
	assert cache.entries.keys().sorted() == ['298', '299']
	assert cache.order.len < 130
}

fn test_editor_normal_undo_still_works() {
	mut app := PreviewApp{
		editing: true
		editor:  new_markdown_editor('before')
	}
	app.editor.insert_text('after')
	app.editor.mode = .normal
	event := &tui.Event{
		typ:  .key_down
		code: .u
	}
	app.handle_editor_normal_input(event)
	assert app.editor.text() == 'before'
}

fn test_preview_normal_undo_refreshes_current_view_after_switching_modes() {
	mut app := PreviewApp{
		markdown: '# Before\n'
		doc:      parse('# Before\n') or { panic(err) }
		editor:   new_markdown_editor('# Before\n')
		mode:     .html
	}
	app.editor.cursor_x = app.editor.current_line().runes().len
	app.editor.insert_text(' changed')
	app.editor.mode = .normal
	app.open_editor_view(.html)
	assert !app.editing
	assert app.mode == .html
	app.editor.undo()
	app.refresh_normal_view()
	assert app.mode == .html
	assert app.markdown == '# Before\n'
	assert app.doc.to_markdown().contains('# Before')
}

fn test_editor_status_line_is_compact() {
	mut editor := new_markdown_editor('one\ntwo')
	editor.mode = .insert
	editor.cursor_y = 1
	editor.cursor_x = 2
	editor.dirty = true
	line := term.strip_ansi(build_editor_footer_line(editor, 80))
	command := term.strip_ansi(build_editor_command_line(editor))
	assert line.contains('INSERT')
	assert line.contains('[+]')
	assert line.contains('2:3')
	assert !line.contains('[Esc]')
	assert command.contains('-- INSERT --')
}

fn test_editor_preview_restores_the_original_preview_scroll() {
	mut app := PreviewApp{
		markdown: '# Title\n'
		doc:      parse('# Title\n') or { panic(err) }
		editor:   new_markdown_editor('# Changed\n')
		scroll:   12
	}
	app.start_editing()
	app.scroll = 3
	app.show_editor_preview()
	assert !app.editing
	assert app.mode == .terminal
	assert app.scroll == 12
}

fn test_editor_display_fit_handles_wide_characters() {
	assert fit_editor_display('中文abc', 4) == '中文'
	assert fit_editor_display('中文abc', 5) == '中文a'
}

fn test_preview_editor_save_and_return_to_rendered_view() {
	path := os.join_path(os.temp_dir(), 'vmarkdown-preview-editor-${os.getpid()}.md')
	os.write_file(path, '# Before\n') or { panic(err) }
	defer {
		os.rm(path) or {}
	}
	mut app := PreviewApp{
		markdown:    '# Before\n'
		doc:         parse('# Before\n') or { panic(err) }
		source_path: path
		editor:      new_markdown_editor('# Before\n')
	}
	app.editor.cursor_y = 1
	app.editor.insert_text('After')
	assert app.editor.dirty
	assert app.save_editor()
	written := os.read_file(path) or { panic(err) }
	assert written == '# Before\nAfter'
	assert !app.editor.dirty
	app.editing = true
	app.show_editor_preview()
	assert !app.editing
	assert app.mode == .terminal
}

fn test_preview_save_detects_external_change_and_force_overwrites() {
	path := os.join_path(os.temp_dir(), 'vmarkdown-preview-conflict-${os.getpid()}.md')
	os.write_file(path, '# Original\n') or { panic(err) }
	defer {
		os.rm(path) or {}
	}
	mut app := PreviewApp{
		markdown:    '# Original\n'
		doc:         parse('# Original\n') or { panic(err) }
		source_path: path
		editor:      new_markdown_editor('# Original\n')
	}
	app.editor.cursor_x = app.editor.current_line().runes().len
	app.editor.insert_text(' local')
	os.write_file(path, '# External\n') or { panic(err) }
	assert !app.save_editor()
	assert app.editor.status.contains('changed on disk')
	assert os.read_file(path) or { panic(err) } == '# External\n'
	assert app.save_editor_force()
	assert os.read_file(path) or { panic(err) } == '# Original local\n'
}

fn test_preview_editor_preserves_gbk_encoding_on_save() {
	path := os.join_path(os.temp_dir(), 'vmarkdown-preview-gbk-${os.getpid()}.md')
	raw := [u8(0x23), 0x20, 0xd6, 0xd0, 0xce, 0xc4]
	os.write_file_array(path, raw) or { panic(err) }
	defer {
		os.rm(path) or {}
	}
	source := read_markdown_file(path) or { panic(err) }
	mut app := PreviewApp{
		markdown:        source.text
		doc:             parse(source.text) or { panic(err) }
		source_path:     path
		source_encoding: source.encoding
		source_bom:      source.bom
		source_raw:      source.raw.clone()
		source_loaded:   true
		editor:          new_markdown_editor(source.text)
	}
	app.editor.cursor_x = app.editor.current_line().runes().len
	app.editor.insert_text(' OK')
	assert app.save_editor()
	expected := [u8(0x23), 0x20, 0xd6, 0xd0, 0xce, 0xc4, 0x20, 0x4f, 0x4b]
	assert os.read_bytes(path) or { panic(err) } == expected
}

fn test_preview_editor_rejects_unrepresentable_gbk_text() {
	path := os.join_path(os.temp_dir(), 'vmarkdown-preview-gbk-reject-${os.getpid()}.md')
	raw := [u8(0xd6), 0xd0, 0xce, 0xc4]
	os.write_file_array(path, raw) or { panic(err) }
	defer {
		os.rm(path) or {}
	}
	source := read_markdown_file(path) or { panic(err) }
	mut app := PreviewApp{
		markdown:        source.text
		doc:             parse(source.text) or { panic(err) }
		source_path:     path
		source_encoding: source.encoding
		source_raw:      source.raw.clone()
		source_loaded:   true
		editor:          new_markdown_editor(source.text)
	}
	app.editor.cursor_x = app.editor.current_line().runes().len
	app.editor.insert_text('😀')
	assert !app.save_editor()
	assert app.editor.status.contains('cannot be represented as GBK')
	assert os.read_bytes(path) or { panic(err) } == raw
}

fn test_atomic_preview_save_preserves_permissions_and_cleans_temp_file() {
	path := os.join_path(os.temp_dir(), 'vmarkdown-preview-atomic-${os.getpid()}.md')
	temporary := os.join_path(os.dir(path), '.${os.file_name(path)}.vmarkdown-${os.getpid()}.tmp')
	os.write_file(path, 'before') or { panic(err) }
	$if !windows {
		os.chmod(path, 0o640) or { panic(err) }
	}
	defer {
		os.rm(path) or {}
		os.rm(temporary) or {}
	}
	atomic_write_preview_file(path, 'after') or { panic(err) }
	assert os.read_file(path) or { panic(err) } == 'after'
	$if !windows {
		attributes := os.stat(path) or { panic(err) }
		assert int(attributes.mode & 0o777) == 0o640
	}
	assert !os.exists(temporary)
}

fn test_preview_editor_refuses_quit_with_unsaved_changes() {
	mut app := PreviewApp{
		editor: new_markdown_editor('before')
	}
	app.editor.insert_text('after')
	app.execute_editor_command('q')
	assert app.editor.status.contains('no write since last change')
}

fn test_preview_q_requests_confirmation_for_unsaved_buffer() {
	mut app := PreviewApp{
		editor: new_markdown_editor('before')
	}
	app.editor.insert_text('after')
	app.request_quit()
	assert app.show_quit_confirm
	lines := app.quit_confirm_lines()
	assert lines.join('\n').contains('Unsaved changes')
	assert lines.join('\n').contains('Quit without saving')
	assert lines.join('\n').contains('no writable file')

	cancel := &tui.Event{
		typ:  .key_down
		code: .escape
	}
	app.handle_quit_confirm_input(cancel)
	assert !app.show_quit_confirm
}

fn test_preview_quit_confirmation_offers_save_for_file_preview() {
	app := PreviewApp{
		source_path: '/tmp/document.md'
	}
	lines := app.quit_confirm_lines().join('\n')
	assert lines.contains('[s] Save and quit')
	assert lines.contains('[q] Quit without saving')
	assert lines.contains('[Esc] Cancel')
}

fn test_preview_chrome_uses_terminal_background() {
	for line in [
		build_preview_header_line('fixture.md', .terminal, 1, 100),
		build_preview_footer_line(.terminal, 0, 10, 20, 100),
		pad_preview_line('ready', 100),
		build_editor_footer_line(new_markdown_editor('fixture'), 100),
		style_preview_overlay_border('╭──╮'),
		style_preview_overlay_row('Help', ' ', true),
	] {
		assert line.starts_with('\x1b[39;49m') || line.starts_with('\x1b[49m')
		assert !line.contains('\x1b[48;')
	}
	footer := build_preview_footer_line(.terminal, 0, 10, 20, 100)
	assert footer.contains(term.bold(term.underline('[1] terminal')))
}

fn test_preview_overlay_uses_terminal_text_color() {
	border := style_preview_overlay_border('╭──╮')
	body := style_preview_overlay_row('Visible text', '  ', false)
	title := style_preview_overlay_row('Title', '  ', true)
	assert term.strip_ansi(border) == '╭──╮'
	assert term.strip_ansi(body) == '│Visible text  │'
	assert term.strip_ansi(title) == '│Title  │'
	assert border != '╭──╮'
	assert body.starts_with('\x1b[39;49m')
	assert title.contains(term.bold('Title'))
}

fn test_preview_redraw_starts_dirty_and_can_be_consumed() {
	mut app := PreviewApp{}
	assert app.needs_redraw
	app.needs_redraw = false
	assert !app.needs_redraw
	event := &tui.Event{
		typ:  .key_down
		code: .question_mark
	}
	preview_event(event, voidptr(&app))
	assert app.needs_redraw
	assert app.show_help
}

fn test_preview_scroll_helpers() {
	app := PreviewApp{
		lines: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']
	}
	mut app2 := app
	app2.tui = &tui.Context{
		window_height: 13
	}
	assert app2.viewport_height() == 10
	assert app2.half_page_step() == 5
	assert app2.max_scroll() == 0
	app2.lines = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12', '13']
	assert app2.max_scroll() == 3
}

fn test_preview_current_line_index() {
	app := PreviewApp{
		lines:         ['a', 'b', 'c']
		scroll:        1
		view_cursor:   1
		current_match: -1
	}
	assert app.current_line_index() == 1
	app2 := PreviewApp{
		lines:         ['a', 'b', 'c']
		scroll:        1
		current_match: 2
	}
	assert app2.current_line_index() == 2
}

fn test_preview_mode_switch_preserves_cursor_and_viewport() {
	mut app := PreviewApp{
		mode:          .terminal
		scroll:        12
		view_cursor:   17
		view_cursor_x: 9
	}
	app.set_mode(.html)
	assert app.mode == .html
	assert app.scroll == 12
	assert app.view_cursor == 17
	assert app.view_cursor_x == 9
}

fn test_preview_mode_switch_tracks_same_markdown_block() {
	mut source_lines := ['# Title', '']
	for i in 0 .. 12 {
		source_lines << 'Before ${i}.'
		source_lines << ''
	}
	target_source_line := source_lines.len
	source_lines << '## One-Minute Example'
	source_lines << ''
	for i in 0 .. 12 {
		source_lines << 'After ${i}.'
		source_lines << ''
	}
	markdown := source_lines.join('\n')
	mut app := PreviewApp{
		markdown: markdown
		doc:      parse(markdown) or { panic(err) }
		editor:   new_markdown_editor(markdown)
		mode:     .markdown
		tui:      &tui.Context{
			window_width:  80
			window_height: 24
		}
	}
	app.ensure_lines()
	app.view_cursor = find_preview_line_for_source(app.line_sources, target_source_line)
	app.scroll = max_int(app.view_cursor - 5, 0)
	app.sync_source_cursor_from_view()
	expected_row := app.view_cursor - app.scroll
	for mode in [PreviewMode.terminal, .html, .ast, .markdown] {
		app.set_mode(mode)
		app.ensure_lines()
		assert app.source_cursor_line == target_source_line
		assert app.line_sources[app.view_cursor].start_line == target_source_line
		assert app.view_cursor - app.scroll == expected_row
	}
}

fn test_preview_normal_hl_moves_horizontal_cursor() {
	mut app := PreviewApp{
		lines:           ['abcdef']
		view_cursor:     0
		view_cursor_x:   3
		source_cursor_x: 3
	}
	app.move_normal_cursor_horizontal(-1)
	assert app.view_cursor_x == 2
	assert app.source_cursor_x == 2
	app.move_normal_cursor_horizontal(1)
	assert app.view_cursor_x == 3
	assert app.source_cursor_x == 3
}

fn test_preview_normal_word_and_delete_commands_edit_source() {
	markdown := 'one two\nthree'
	mut app := PreviewApp{
		markdown:     markdown
		doc:          parse(markdown) or { panic(err) }
		editor:       new_markdown_editor(markdown)
		mode:         .markdown
		lines:        ['one two', 'three']
		line_sources: [
			PreviewLineSource{
				start_line:  0
				end_line:    0
				source_line: 0
			},
			PreviewLineSource{
				start_line:  1
				end_line:    1
				source_line: 1
			},
		]
		view_cursor:  0
		tui:          &tui.Context{
			window_width:  80
			window_height: 24
		}
	}
	app.move_preview_word(true)
	assert app.source_cursor_x == 4
	app.delete_normal_source_char()
	assert app.editor.text() == 'one wo\nthree'
	app.lines = app.editor.lines.clone()
	app.line_sources = [
		PreviewLineSource{
			start_line:  0
			end_line:    0
			source_line: 0
		},
		PreviewLineSource{
			start_line:  1
			end_line:    1
			source_line: 1
		},
	]
	app.view_cursor = 1
	app.view_cursor_x = 0
	app.delete_normal_source_line()
	assert app.editor.text() == 'one wo'
}

fn test_preview_delete_uses_exact_rendered_source_column() {
	markdown := '# Hello'
	columns, exact := build_preview_source_columns(markdown, '<h1>Hello</h1>', .html)
	mut app := PreviewApp{
		markdown:      markdown
		doc:           parse(markdown) or { panic(err) }
		editor:        new_markdown_editor(markdown)
		mode:          .html
		lines:         ['<h1>Hello</h1>']
		line_sources:  [
			PreviewLineSource{
				start_line:     0
				end_line:       0
				source_line:    0
				source_columns: columns
				exact_columns:  exact
			},
		]
		view_cursor:   0
		view_cursor_x: 4
	}
	app.delete_normal_source_char()
	assert app.editor.text() == '# ello'
}

fn test_preview_delete_refuses_render_only_column() {
	markdown := '# Hello'
	columns, exact := build_preview_source_columns(markdown, '<h1>Hello</h1>', .html)
	mut app := PreviewApp{
		markdown:      markdown
		doc:           parse(markdown) or { panic(err) }
		editor:        new_markdown_editor(markdown)
		mode:          .html
		lines:         ['<h1>Hello</h1>']
		line_sources:  [
			PreviewLineSource{
				start_line:     0
				end_line:       0
				source_line:    0
				source_columns: columns
				exact_columns:  exact
			},
		]
		view_cursor:   0
		view_cursor_x: 0
	}
	app.delete_normal_source_char()
	assert app.editor.text() == markdown
	assert app.search_status.contains('no source character')
}

fn test_preview_footer_mouse_hit_targets_views_and_actions() {
	plain, _ := preview_footer_layout(.terminal, 0, 24, 100, 250)
	for key, marker in {
		'1': '[1] terminal'
		'2': '[2] markdown'
		'3': '[3] html'
		'4': '[4] ast'
		'o': '[o] outline'
		'i': '[i] insert'
		'?': '[?] help'
		'q': '[q] quit'
	} {
		start := plain.index(marker) or { panic('missing footer marker ${marker}') }
		actual := preview_footer_key_at(plain, start + 1) or { panic('no hit for ${marker}') }
		assert actual == key
	}
}

fn test_preview_narrow_footer_keeps_the_active_view_help_and_quit() {
	for width in [24, 32, 50, 80, 141] {
		labels, _ := preview_footer_layout(.ast, 0, 20, 100, width)
		for marker in ['[4]', '[?]', '[q]'] {
			column := labels.index(marker) or { panic('missing ${marker} at width ${width}') }
			assert preview_footer_key_at(labels, column + 1)? == marker[1..2]
		}
		assert term.strip_ansi(build_preview_footer_line(.ast, 0, 20, 100, width)).runes().len <= width
	}
}

fn test_preview_mouse_click_positions_editor_on_wide_character() {
	mut app := PreviewApp{
		editing: true
		editor:  new_markdown_editor('a界b')
		lines:   ['a界b']
		tui:     &tui.Context{
			window_width:  80
			window_height: 24
		}
	}
	gutter := app.line_number_gutter_width()
	app.handle_preview_content_click(gutter + 2, 2)
	assert app.editor.cursor_y == 0
	assert app.editor.cursor_x == 1
	app.handle_preview_content_click(gutter + 3, 2)
	assert app.editor.cursor_x == 2
}

fn test_preview_mouse_scroll_moves_normal_cursor() {
	mut app := PreviewApp{
		lines:       []string{len: 12, init: 'line ${index}'}
		view_cursor: 6
		tui:         &tui.Context{
			window_width:  80
			window_height: 8
		}
	}
	app.handle_preview_mouse_scroll(.up)
	assert app.view_cursor == 3
	app.handle_preview_mouse_scroll(.down)
	assert app.view_cursor == 6
}

fn test_preview_mouse_click_closes_help() {
	mut app := PreviewApp{
		show_help: true
		tui:       &tui.Context{
			window_width:  80
			window_height: 24
		}
	}
	app.handle_preview_mouse_event(&tui.Event{
		typ:    .mouse_down
		button: .left
		x:      10
		y:      10
	})
	assert !app.show_help
}

fn test_preview_quit_confirmation_mouse_hit_targets_cancel() {
	mut editor := new_markdown_editor('before')
	editor.insert_text('after')
	app := &PreviewApp{
		editor: editor
		tui:    &tui.Context{
			window_width:  100
			window_height: 30
		}
	}
	lines := app.quit_confirm_lines()
	width := min_int(preview_help_width(lines), app.tui.window_width)
	left := (app.tui.window_width - width) / 2
	top := (app.tui.window_height - (lines.len + 2)) / 2
	marker_start := lines.last().index('[Esc] Cancel') or { panic('missing cancel action') }
	action := app.quit_confirm_action_at(left + 1 + marker_start, top + lines.len) or {
		panic('cancel action was not hit')
	}
	assert action == 'esc'
}

fn test_preview_mouse_position_survives_view_switches_on_wrapped_text() {
	markdown := 'alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo lima mike november'
	mut app := PreviewApp{
		markdown: markdown
		doc:      parse(markdown) or { panic(err) }
		editor:   new_markdown_editor(markdown)
		mode:     .terminal
		tui:      &tui.Context{
			window_width:  32
			window_height: 20
		}
	}
	app.ensure_lines()
	mut target_line := -1
	mut target_column := -1
	for line_index, source in app.line_sources {
		if line_index == 0 || source.source_line != 0 {
			continue
		}
		for column, exact in source.exact_columns {
			if exact {
				target_line = line_index
				target_column = column
				break
			}
		}
		if target_line >= 0 {
			break
		}
	}
	assert target_line > 0
	assert target_column >= 0
	app.handle_preview_content_click(app.line_number_gutter_width() + target_column, target_line + 2)
	expected_source_column := app.source_cursor_x
	assert expected_source_column > 0
	for mode in [PreviewMode.markdown, .html, .ast, .terminal] {
		app.set_mode(mode)
		app.ensure_lines()
		assert app.line_sources[app.view_cursor].source_line == 0
		assert source_column_at(app.line_sources[app.view_cursor], app.view_cursor_x) == expected_source_column, 'mode ${mode}'
	}
}

fn test_preview_emphasis_uses_terminal_palette_and_attributes() {
	renderer := TerminalRenderer{ color: true }
	assert renderer.style_line('Heading', TerminalStyle{'heading1'}) == term.bold(term.yellow('Heading'))
	assert renderer.style_line(' code ', TerminalStyle{'codespan'}) == term.bold(term.yellow(' code '))
	assert renderer.style_line('code', TerminalStyle{'code'}) == term.green('code')
	assert renderer.style_line('note', TerminalStyle{'admonition_note'}) == term.cyan('note')
	assert renderer.style_line('mark', TerminalStyle{'highlight'}) == term.underline(term.yellow('mark'))
	assert style_preview_match('match', false) == term.underline('match')
	assert style_preview_match('match', true) == term.inverse(term.bold('match'))
}
