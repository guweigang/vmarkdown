module main

fn test_passage_edit_preserves_unselected_inline_markdown() ! {
	source := '首段 **加粗甲乙** 尾部。\n\n' + page_break_marker + '\n\n后段 `CODE789` 收尾。\n\n段外 **不能动**。\n'
	mut app := Desktop{ mode: .edit, source: source, preview: build_preview(source)! }
	rendered := app.preview.doc.text
	a := (rendered.index('加粗') or { panic('missing bold text') }) + '加粗'.len
	b := (rendered.index('CODE789') or { panic('missing code') }) + 'CO'.len
	app.visual.selection = VisualSelection{ anchor: b, end: a }
	edit := app.plan_passage_edit('替换🙂')!
	assert edit.source == '首段 **加粗**替换🙂`DE789` 收尾。\n\n段外 **不能动**。\n'
	assert edit.source[..edit.caret].ends_with('替换🙂')
	assert edit.preview.doc.text == rendered[..a] + '替换🙂' + rendered[b..]
	assert app.source == source
}

fn test_passage_paste_preserves_other_lines_and_crlf() ! {
	source := '~~~\r\n  有缩进的代码\r\n~~~\r\n\r\n保留首段，删。\r\n\r\n删末段，保留。\r\n'
	mut app := Desktop{ mode: .edit, source: source, preview: build_preview(source)! }
	rendered := app.preview.doc.text
	a := rendered.index('删。') or { panic('missing start') }
	b := rendered.last_index('保留。') or { panic('missing end') }
	app.visual.selection = VisualSelection{ anchor: a, end: b }
	edit := app.plan_passage_edit('甲🙂\n乙')!
	assert edit.source == '~~~\r\n  有缩进的代码\r\n~~~\r\n\r\n保留首段，甲🙂\r\n\r\n乙保留。\r\n'
	assert edit.preview.doc.text == rendered[..a] + '甲🙂\n乙' + rendered[b..]
	assert edit.source[..edit.caret].ends_with('乙')
}

fn test_passage_edit_does_not_remove_hidden_document_metadata() ! {
	source := '第一段，保留。\n\n<!-- vmd-specimen -->\n\n第二段，保留。\n'
	mut app := Desktop{ mode: .edit, source: source, preview: build_preview(source)! }
	rendered := app.preview.doc.text
	app.visual.selection = VisualSelection{ anchor: '第一段，'.len, end: rendered.len - '保留。'.len }
	if _ := app.plan_passage_edit('') {
		assert false, 'The selection spans metadata that is not shown in the editor'
	}
	assert app.source == source
	assert app.visual.selection.range() != none
}
