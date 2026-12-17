module main

import ui

fn test_visual_erase_last_character_keeps_an_empty_editable_position() {
	for text in ['# 标题\n\nf', '# 标题\n\n**🙂**\n\n后续', 'f'] {
		mut app := Desktop{ source: text, mode: .edit }
		app.update_preview()!
		block := app.preview.visual_blocks[if text == 'f' { 0 } else { 1 }]
		assert app.erase_visual_block(block)
		assert !app.source.contains('f')
		assert !app.source.contains('**')
		blank := app.current_blank()?
		layout := app.preview_layout(800)
		assert layout.items.any(it.alt == visual_blank_id)
		assert app.blank_field(layout, 0, ui.text_view_colors(desktop_theme())) != none
		app.type_in_visual_blank(blank, '新正文', 3)
		assert app.visual_text() == '新正文'
		assert app.source.contains('新正文')
	}
}

fn test_visual_enter_continues_existing_and_typed_lists_and_quotes() {
	cases := {
		'\\- fsadf':    '- fsadf\n- '
		'- **第一项**': '- **第一项**\n- '
		'3) 第一项':    '3) 第一项\n4) '
		'- [x] 完成':   '- [x] 完成\n- [ ] '
		'> 引用':       '> 引用\n>\n> '
		'# **标题** #': '# **标题** #\n\n'
	}
	for source, expected in cases {
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		assert app.continue_visual_block(app.preview.visual_blocks[0]), source
		assert app.source == expected
		blank := app.current_blank()?
		assert app.preview_layout(800).items.any(it.alt == visual_blank_id)
		app.type_in_visual_blank(blank, '继续', 2)
		assert app.visual_text() == '继续'
		assert app.source == expected + '继续'
	}
}

fn test_visual_enter_adds_to_the_same_table_column() {
	mut app := Desktop{ source: '| 左 | 右 |\n| --- | --- |\n| A | B |', mode: .edit }
	app.update_preview()!
	assert app.enter_visual_table(app.preview.visual_blocks.last())
	blank := app.current_blank()?
	assert app.preview_layout(800).items.any(it.alt == visual_blank_id)
	app.type_in_visual_blank(blank, '新', 1)
	assert app.source.ends_with('\n| | 新 |')
}

fn test_visual_enter_splits_list_and_quote_in_the_middle() {
	for source, expected in {
		'- first second':   '- first\n- second'
		'\\- first second': '- first\n- second'
		'> first second':   '> first\n>\n> second'
	} {
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		block := app.preview.visual_blocks[0]
		text := app.preview.doc.text[block.range.start..block.range.end]
		assert app.split_structured_visual_block(block, text.index('second')?)
		assert app.source == expected
		assert app.visual_text() == 'second'
		assert app.source_caret() == app.source.index('second')?
	}
}

fn test_return_on_an_empty_list_item_opens_a_paragraph_after_the_list() {
	mut app := Desktop{ source: '- item\n\nfollowing', mode: .edit }
	app.update_preview()!
	assert app.continue_visual_block(app.preview.visual_blocks[0])
	assert app.leave_visual_container(app.current_blank()?)
	blank := app.current_blank()?
	assert app.preview_layout(800).items.any(it.alt == visual_blank_id)
	app.type_in_visual_blank(blank, 'body', 4)
	assert app.source == '- item\n\nbody\n\nfollowing'
}

fn test_visual_list_tab_nests_the_next_item_and_empty_returns_leave_one_level() {
	for example in [
		['- parent', '- ', '  - ', '  - ', '\n\n'],
		['9. parent', '10. ', '   1. ', '   2. ', '\n\n'],
		['> - [x] parent', '> - [ ] ', '>   - [ ] ', '>   - [ ] ', '\n>\n> '],
	] {
		parent, sibling, child, next_child, exit := example[0], example[1], example[2], example[3], example[4]
		mut app := Desktop{ source: parent, mode: .edit }
		app.update_preview()!
		assert app.continue_visual_block(app.preview.visual_blocks[0])
		assert app.source == parent + '\n' + sibling
		assert app.indent_blank_list_item(app.current_blank()?)
		assert app.source == parent + '\n' + child
		app.type_in_visual_blank(app.current_blank()?, '中文🙂', 3)
		assert app.continue_visual_block(app.preview.visual_blocks.last())
		stem := parent + '\n' + child + '中文🙂'
		assert app.source == stem + '\n' + next_child
		assert app.enter_visual_blank(app.current_blank()?)
		assert app.source == stem + '\n' + sibling
		assert app.enter_visual_blank(app.current_blank()?)
		assert app.source == stem + exit
		if parent.starts_with('>') {
			assert app.current_blank()?.exit_at >= 0
			assert app.enter_visual_blank(app.current_blank()?)
		}
		assert app.current_blank()?.exit_at == -1
	}
}

fn test_visual_list_tab_appends_to_existing_children_and_keeps_the_following_item() {
	source := '9. parent\n\n   7. child\n10. \n11. following'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	assert app.focus_empty_list_item(source.index('10.')?)
	assert app.indent_blank_list_item(app.current_blank()?)
	assert app.source == '9. parent\n\n   7. child\n   8. \n11. following'
	assert app.enter_visual_blank(app.current_blank()?)
	assert app.source == source
}

fn test_visual_list_moves_populated_item_with_children_and_selection() {
	for example in [
		['- Parent\n- 中文 item\n  continuation\n  - Child\n    - Grandchild\n- Next',
			'- Parent\n  - 中文 item\n    continuation\n    - Child\n      - Grandchild\n- Next'],
		['> 9. Parent\n> 10. 中文 item\n>     - Child\n>       - Grandchild\n> 11. Next',
			'> 9. Parent\n>    1. 中文 item\n>       - Child\n>         - Grandchild\n> 11. Next'],
		['- Parent\r\n- [x] 中文 item\r\n  - Child\r\n- Next',
			'- Parent\r\n  - [x] 中文 item\r\n    - Child\r\n- Next'],
	] {
		mut app := Desktop{ source: example[0], mode: .edit }
		app.update_preview()!
		app.set_source_caret(app.source.index('中文')?)
		app.visual.active = app.block_for_source()?
		text := app.visual_text()
		assert app.shift_rendered_list_item(text, ui.TextSelection{2, 1}, false)
		assert app.source == example[1]
		assert app.visual_text() == text
		assert app.source_caret() == app.source.index('文')?
		assert byte_offset(app.source, app.editor_selection.anchor) == app.source.index(' item')?
		assert app.shift_rendered_list_item(text, ui.TextSelection{2, 1}, true)
		assert app.source == example[0]
		assert app.visual_text() == text
	}
}

fn test_visual_list_outdent_keeps_other_children_under_their_original_parent() {
	source := '- Parent\n  - Move\n    - Child\n  - Stay'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.set_source_caret(app.source.index('Move')?)
	app.visual.active = app.block_for_source()?
	assert app.shift_rendered_list_item('Move', ui.TextSelection{2, 2}, true)
	assert app.source == '- Parent\n  - Stay\n- Move\n  - Child'
	assert app.visual_text() == 'Move'
	assert app.source_caret() == app.source.index('Move')? + 2
	assert !app.shift_rendered_list_item('Move', ui.TextSelection{2, 2}, true)
}

fn test_visual_enter_keeps_repeated_returns_after_a_heading() {
	mut app := Desktop{ source: '# 标题', mode: .edit }
	app.update_preview()!
	assert app.continue_visual_block(app.preview.visual_blocks[0])
	assert app.enter_visual_blank(app.current_blank()?)
	app.type_in_visual_blank(app.current_blank()?, '正文🙂', 3)
	assert app.source == '# 标题\n\n\n正文🙂'
	assert app.visual_text() == '正文🙂'
	assert app.source_caret() == app.source.len
}

fn test_visual_backspace_returns_to_the_previous_line() {
	for line in ['# 标题🙂', '\\# afad', '**正文**'] {
		mut app := Desktop{ source: line, mode: .edit }
		app.update_preview()!
		rendered := app.preview.doc.text
		assert app.continue_visual_block(app.preview.visual_blocks[0])
		assert app.erase_visual_blank(app.current_blank()?)
		assert app.current_blank() == none
		assert app.source == line
		assert app.visual_text() == rendered
		assert app.rendered_caret()? == rendered.len
	}
}

fn test_visual_backspace_removes_one_visible_blank_and_preserves_following_text() {
	mut app := Desktop{ source: '# **标题** #\n\n后续', mode: .edit }
	app.update_preview()!
	assert app.continue_visual_block(app.preview.visual_blocks[0])
	assert app.enter_visual_blank(app.current_blank()?)
	assert app.erase_visual_blank(app.current_blank()?)
	assert app.current_blank() != none
	assert app.erase_visual_blank(app.current_blank()?)
	assert app.source == '# **标题** #\n\n后续'
	assert app.visual_text() == '标题'
	assert app.rendered_caret()? == '标题'.len
}

fn test_visual_backspace_removes_an_empty_continued_list_item() {
	mut app := Desktop{ source: '- item\n- following', mode: .edit }
	app.update_preview()!
	assert app.continue_visual_block(app.preview.visual_blocks[0])
	assert app.erase_visual_blank(app.current_blank()?)
	assert app.source == '- item\n- following'
	assert app.visual_text() == 'item'
}

fn test_visual_return_and_backspace_after_uncommitted_list_whitespace() {
	source := '# 是地地\n\n- asdjj'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.visual.active = 1
	app.visual.pending_lines = 1
	assert app.enter_visual_text(app.preview.visual_blocks[1], 'asdjj ', 6)
	assert app.source == source + '\n- '
	assert app.visual.pending_lines == 0
	assert app.enter_visual_blank(app.current_blank()?)
	assert app.source == source + '\n\n'
	assert app.erase_visual_blank(app.current_blank()?)
	assert app.source == source
	assert app.visual_text() == 'asdjj'
	assert app.source_caret() == source.len
}

fn test_visual_backspace_removes_an_empty_first_list_marker() {
	for example in [
		['- \n- 是是是\n- 寺地地\n\n地地地', '\n\n- 是是是\n- 寺地地\n\n地地地'],
		['3) [ ] \r\n4) [x] 原文', '\r\n\r\n4) [x] 原文'],
		['- ', ''],
	] {
		source, expected := example[0], example[1]
		end := source.index_any('\r\n')
		offset := if end >= 0 { end } else { source.len }
		mut app := Desktop{ mode: .edit }
		assert app.open_visual_blank(source, offset, 0)
		assert app.erase_visual_blank(app.current_blank()?)
		assert app.source == expected
		assert app.source_caret() == 0
		blank := app.current_blank()?
		assert blank.exit_at == -1
		app.type_in_visual_blank(blank, '正文', 2)
		assert app.source == '正文' + expected
		assert app.visual_text() == '正文'
	}
}

fn test_visual_backspace_accepts_spaces_exposed_at_the_end_of_a_list_item() {
	mut app := Desktop{ source: '- 霸地地\n- 是是是\n- j j 是\n', mode: .edit }
	app.update_preview()!
	app.visual.active = 2
	for text in ['j j ', 'j '] {
		block := app.preview.visual_blocks[app.visual.active]
		change := visual_change(app.visual_text(), text, text.len)
		patch := block.source_change(change)?
		app.apply_visual_change(patch, change, block.range, block.kind, text.len, false)
		assert app.status == .none
		assert app.visual_text() == text.trim_right(' ')
		assert app.source_caret() == app.preview.visual_blocks[2].spans.last().source_end
	}
	assert app.erase_visual_block(app.preview.visual_blocks[2])
	assert app.erase_visual_blank(app.current_blank()?)
	assert app.source == '- 霸地地\n- 是是是\n'
}

fn test_visual_typing_promotes_explicit_block_prefixes() {
	for before, expected in {
		'##':  '## '
		'-':   '- '
		'3.':  '3. '
		'3)':  '3) '
		'>':   '> '
		'[ ]': '- [ ] '
		'[x]': '- [x] '
	} {
		prefix := if before.starts_with('[') { '- ' } else { '' }
		mut app := Desktop{ source: prefix + visual_prose_source(before), mode: .edit }
		app.update_preview()!
		app.visual.active = 0
		caret := before.runes().len + 1
		assert app.promote_visual_prefix(before, before + ' ', ui.TextSelection{caret, caret}), before
		assert app.source == expected
		blank := app.current_blank()?
		app.type_in_visual_blank(blank, '中文🙂', 3)
		assert app.source == expected + '中文🙂'
		assert app.visual_text() == '中文🙂'
	}
}

fn test_visual_empty_quote_and_heading_exit_into_prose() {
	for before in ['>', '#'] {
		mut app := Desktop{ source: visual_prose_source(before), mode: .edit }
		app.update_preview()!
		app.visual.active = 0
		assert app.promote_visual_prefix(before, before + ' ', ui.TextSelection{2, 2})
		assert app.enter_visual_blank(app.current_blank()?)
		app.type_in_visual_blank(app.current_blank()?, '正文', 2)
		assert app.source.trim_space() == '正文'
	}
}

fn test_visual_return_opens_and_leaves_fenced_code() {
	opening := '```v'
	mut app := Desktop{ source: visual_prose_source(opening), mode: .edit }
	app.update_preview()!
	assert app.enter_visual_fence(app.preview.visual_blocks[0], opening)
	blank := app.current_blank()?
	assert blank.kind == .code_block
	app.type_in_visual_blank(blank, 'x := 1', 6)
	assert app.source == '```v\nx := 1\n```'
	block := app.preview.visual_blocks[app.visual.active]
	assert app.leave_visual_fence(block.fence_end)
	app.type_in_visual_blank(app.current_blank()?, 'after', 5)
	assert app.source.ends_with('\n```\n\nafter')
}

fn test_return_at_start_of_first_list_item_focuses_the_new_empty_item() {
	for example in [
		['- 是是\n\n是是\n\n地地', '- \n- 是是\n\n是是\n\n地地',
			'- 新项\n- 是是\n\n是是\n\n地地'],
		['3) [x] **原文**\n4) 另一项', '3) [ ] \n4) [x] **原文**\n4) 另一项',
			'3) [ ] 新项\n4) [x] **原文**\n4) 另一项'],
	] {
		source, after_return, after_typing := example[0], example[1], example[2]
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		assert app.split_structured_visual_block(app.preview.visual_blocks[0], 0)
		assert app.source == after_return
		blank := app.current_blank()?
		assert blank.offset == after_return.index('\n')?
		layout := app.preview_layout(700)
		field := app.blank_field(layout, 0, ui.text_view_colors(desktop_theme()))?
		placeholder := layout.items.filter(it.alt == visual_blank_id)[0]
		line := layout.lines[placeholder.line]
		assert field.frame.y == line.frame.y
		assert app.visual.metrics.caret_rows == [VisualCaretRow{
			height:   line.frame.height
			baseline: line.baseline - line.frame.y
		}]
		following := layout.items.filter(it.kind == .text && it.rendered_start >= 0)[0]
		assert field.text == ''
		assert field.frame.y < following.frame.y
		app.type_in_visual_blank(blank, '新项', 2)
		assert app.source == after_typing
		assert app.visual_text() == '新项'
	}
}

fn test_visual_table_empty_row_supports_return_and_backspace() {
	for newline in ['\n', '\r\n'] {
		table := ['| 列一 | 列二 |', '| --- | --- |', '| 单元格一 | 单元格二 |'].join(newline)
		for suffix in ['', newline.repeat(2) + '表后正文'] {
			source := table + suffix
			mut app := Desktop{ source: source, mode: .edit }
			app.update_preview()!
			last_cell := app.preview.visual_blocks[3]
			assert app.enter_visual_table(last_cell)
			blank := app.current_blank()?
			assert blank.kind == .table_cell
			assert app.erase_visual_blank(blank)
			assert app.source == source
			assert app.visual_text() == '单元格二'
			assert app.source_caret() == source.index('单元格二')? + '单元格二'.len

			assert app.enter_visual_table(app.preview.visual_blocks[app.visual.active])
			assert app.enter_visual_blank(app.current_blank()?)
			assert app.current_blank()?.kind == .paragraph
			assert app.erase_visual_blank(app.current_blank()?)
			assert app.source == source
			assert app.visual_text() == '单元格二'
		}
	}
}

fn test_visual_table_backspace_keeps_other_cells_in_a_populated_row() {
	source := '| 列一 | 列二 |\n| --- | --- |\n| 保留 |  |'
	offset := source.len - 1
	mut app := Desktop{ mode: .edit }
	assert app.open_visual_blank(source, offset, -1)
	assert app.erase_visual_blank(app.current_blank()?)
	assert app.source == source
	assert app.visual_text() == '保留'
}

fn test_new_code_block_keyboard_editing() {
	opening := '```php'
	mut app := Desktop{ mode: .edit }
	assert app.open_visual_blank('', 0, -1)
	app.type_in_visual_blank(app.current_blank()?, opening, opening.len)
	assert app.enter_visual_text(app.preview.visual_blocks[0], opening, opening.len)
	blank := app.current_blank()?
	assert blank.kind == .code_block
	assert app.source == opening + '\n\n```'
	app.type_in_visual_blank(blank, '    ', 4)
	app.type_in_visual_blank(blank, '    alpha', 9)
	assert app.visual_text() == '    alpha'
	assert app.enter_visual_code(app.preview.visual_blocks[app.visual.active], '    alpha', 9)
	assert app.visual_text() == '    alpha\n    '
	assert app.source_caret() == opening.len + 1 + 14

	two_lines := '    alpha\n    beta'
	edit_code_flow_text(mut app, two_lines, 18)!
	assert app.source == opening + '\n' + two_lines + '\n```'
	colors := ui.text_view_colors(desktop_theme())
	layout := app.preview_layout(800)
	blocks := app.preview.visual_blocks
	active := app.visual.active
	block := blocks[active]
	up := visual_vertical_target(layout, blocks, active, block.range.end, -1, none, colors)?
	assert up.block == active
	assert up.offset == block.range.start + 8
	down := visual_vertical_target(layout, blocks, up.block, up.offset, 1, up, colors)?
	assert down.block == active
	assert down.offset == block.range.end

	// Backspace at the second line's start removes the newline.
	joined := '    alpha    beta'
	edit_code_flow_text(mut app, joined, 9)!
	assert app.source == opening + '\n' + joined + '\n```'
	assert app.source_caret() == opening.len + 1 + 9

	assert app.enter_visual_code(app.preview.visual_blocks[app.visual.active], joined, 9)
	split := '    alpha\n        beta'
	assert app.visual_text() == split
	assert app.enter_visual_code(app.preview.visual_blocks[app.visual.active], split, 14)
	three_lines := '    alpha\n    \n        beta'
	assert app.source == opening + '\n' + three_lines + '\n```'
	assert app.source_caret() == opening.len + 1 + 19

	three_line_layout := app.preview_layout(800)
	three_line_blocks := app.preview.visual_blocks
	three_line_active := app.visual.active
	three_line_block := three_line_blocks[three_line_active]
	assert app.visual_field(three_line_block, three_line_layout, 0, colors, []) != none
	assert app.visual.metrics.caret_rows.len == 3
	middle := visual_vertical_target(three_line_layout, three_line_blocks, three_line_active,
		three_line_block.range.end, -1, none, colors)?
	assert middle.block == three_line_active
	assert middle.offset >= three_line_block.range.start + 10
	assert middle.offset <= three_line_block.range.start + 14
}

fn edit_code_flow_text(mut app Desktop, text string, caret int) ! {
	block := app.preview.visual_blocks[app.visual.active]
	change := visual_change(app.visual_text(), text, caret)
	patch := block.source_change(change) or { return error('Code edit did not map to source') }
	app.apply_visual_change(patch, change, block.range, block.kind, caret, false)
	assert app.status == .none
	assert app.visual_text() == text
}

fn test_new_code_block_double_return_exits_and_preserves_line_endings() {
	opening := '```v'
	for newline in ['\n', '\r\n'] {
		prefix := '# Heading' + newline.repeat(2)
		mut app := Desktop{ source: prefix + visual_prose_source(opening), mode: .edit }
		app.update_preview()!
		app.visual.active = 1
		assert app.enter_visual_text(app.preview.visual_blocks[1], opening, opening.len)
		assert app.source == prefix + [opening, '', '```'].join(newline)
		indent := '  \t'
		line := indent + 'println(1 < 2 && 3 > 2)'
		app.type_in_visual_blank(app.current_blank()?, line, line.len)
		assert app.visual_text() == line
		assert app.enter_visual_code(app.preview.visual_blocks[app.visual.active], line, line.len)
		body := line + '\n' + indent
		assert app.visual_text() == body
		assert app.enter_visual_code(app.preview.visual_blocks[app.visual.active], body, body.len)
		blank := app.current_blank()?
		assert blank.kind == .paragraph
		app.type_in_visual_blank(blank, '正文', 2)
		assert app.source == prefix + [opening, line, '```', '', '正文'].join(newline)
		assert app.source_caret() == app.source.len
	}
}

fn test_visual_nested_quote_leaves_one_level_at_a_time_with_crlf() {
	mut app := Desktop{ mode: .edit, source: '> > 内层\r\n\r\n后文' }
	app.update_preview()!
	assert app.continue_visual_block(app.preview.visual_blocks[0])
	assert app.source.starts_with('> > 内层\r\n> >\r\n> > ')
	assert app.enter_visual_blank(app.current_blank()?)
	assert app.current_blank()?.exit_at >= 0
	app.type_in_visual_blank(app.current_blank()?, '外层', 2)
	assert app.source.contains('\r\n> 外层\r\n')
	assert app.continue_visual_block(app.preview.visual_blocks[app.visual.active])
	assert app.enter_visual_blank(app.current_blank()?)
	app.type_in_visual_blank(app.current_blank()?, '正文', 2)
	assert app.source.contains('\r\n正文\r\n\r\n后文')
	assert !app.source.replace('\r\n', '').contains('\n')
}

fn test_visual_quoted_fence_returns_to_its_parent_quote() {
	mut app := Desktop{ mode: .edit, source: '> ' + visual_prose_source('```php') + '\r\n\r\n尾段' }
	app.update_preview()!
	app.visual.active = 0
	assert app.apply_visual_enter('```php', 6)
	assert app.current_blank()?.kind == .code_block
	app.type_in_visual_blank(app.current_blank()?, 'echo 1;', 7)
	assert app.source.starts_with('> ```php\r\n> echo 1;\r\n> ```')
	assert app.apply_visual_enter('echo 1;', 7)
	assert app.apply_visual_enter('echo 1;\n', 8)
	assert app.current_blank()?.exit_at >= 0
	app.type_in_visual_blank(app.current_blank()?, '仍是引用', 4)
	assert app.source.contains('\r\n> 仍是引用\r\n')
	assert !app.source.replace('\r\n', '').contains('\n')
}

fn test_enter_uses_the_enclosing_list_for_a_second_paragraph_without_a_marker() {
	source := '- 项目第一段\n\n  项目第二段'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.set_source_caret(source.len)
	app.visual.active = app.block_for_source()?
	assert app.visual_text() == '项目第二段'
	assert app.apply_visual_enter('项目第二段', 5)
	assert app.source == source + '\n- '
	blank := app.current_blank()?
	assert blank_list_context(blank) != none
	app.type_in_visual_blank(blank, '兄弟项', 3)
	assert app.source == source + '\n- 兄弟项'
}

fn test_editor_structure_keeps_literal_list_markers_inside_code() {
	source := '> > 引用\n> >\n> > ```text\n> > - literal\n> > ```'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	start := source.index('- literal')?
	index := app.preview.structure.at(start)?
	assert app.preview.structure.nodes[index].kind == .code_block
	assert app.preview.structure.ancestor(index, [.list_item]) == none
	inner := app.preview.structure.ancestor(index, [.blockquote])?
	assert app.preview.structure.ancestor(app.preview.structure.nodes[inner].parent, [.blockquote]) != none
	app.set_source_caret(start + '- literal'.len)
	app.visual.active = app.block_for_source()?
	assert app.apply_visual_enter('- literal', '- literal'.len)
	assert app.source == source.replace('- literal\n', '- literal\n> > \n')
}

fn test_indented_code_return_exits_before_following_prose() {
	for newline in ['\n', '\r\n'] {
		code := '# 标题' + newline.repeat(2) + '\tfirst' + newline + '\t  second'
		following := newline.repeat(2) + 'Next paragraph'
		mut app := Desktop{ source: code + following, mode: .edit }
		app.update_preview()!
		app.visual.active = 1
		block := app.preview.visual_blocks[1]
		assert block.kind == .code_block && !block.fenced_code
		committed := app.visual_text()
		assert !app.enter_visual_code(block, committed, committed.len)
		draft := committed + '\n  '
		assert app.enter_visual_code(block, draft, draft.len)
		blank := app.current_blank()?
		assert blank.kind == .paragraph
		app.type_in_visual_blank(blank, '正文', 2)
		assert app.source == code + newline.repeat(2) + '正文' + following
		assert app.source_caret() == code.len + newline.len * 2 + '正文'.len
	}
}
