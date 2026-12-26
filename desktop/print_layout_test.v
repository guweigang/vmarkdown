module main

import ui

fn test_manual_breaks_respect_code_and_line_endings() ! {
	source := '中文🙂正文\r\n'
	at := '中文🙂'.len
	add := page_break_insertion(source, at) or { panic('break') }
	assert add == '\r\n\r\n<!-- pagebreak -->\r\n\r\n'
	assert page_break_insertion('~~~\nhello\n~~~', 6) == none
	assert page_break_insertion('| A | B |\n| --- | --- |\n| x | y |', 3) == none
	assert page_break_insertion('a **bold** b', 5) == none
	full := source[..at] + add + source[at..] + '\r\n~~~\r\n<!-- pagebreak -->\r\n~~~\r\n'
	app := Desktop{ source: full }
	paper := app.paper_snapshot()!
	assert paper.breaks == 1
	layout := paper.layout(430, 660)
	pages := paper_pages(layout, 660, paper.marker)
	assert pages.len == 2, layout.document.text
	assert pages[0].items.map(layout.items[it].text).join('').contains('中文')
	assert pages[1].items.map(layout.items[it].text).join('').contains('正文')
	assert pages[1].items.map(layout.items[it].text).join('').contains(page_break_marker)
}

fn test_pagination_never_loses_or_repeats_text_runs() ! {
	app := Desktop{ source: ('# 标题\n\n' + 'This is 中文 text. '.repeat(13) + '\n\n| Header | B |\n|---|---|\n| cell | other |\n\n').repeat(22) }
	paper := app.paper_snapshot()!
	layout := paper.layout(310, 210)
	pages := paper_pages(layout, 210, paper.marker)
	assert pages.len > 5
	mut drawn := []int{len: layout.items.len}
	for page in pages {
		assert page.end > page.start && page.end - page.start <= 210.001
		for i in page.items {
			drawn[i]++
			item := layout.items[i]
			if item.kind == .text && item.line >= 0 {
				r := layout.lines[item.line].frame
				assert r.y >= page.start - 0.001 && r.y + r.height <= page.end + 0.001
			}
		}
	}
	for i, item in layout.items {
		if item.kind == .text {
			assert drawn[i] == 1
		}
	}
	assert paper_pages(ui.TextViewLayout{}, 210, 'marker').len == 1
}

fn test_break_after_paragraph_and_consecutive_breaks() ! {
	mut app := Desktop{ mode: .edit, source: '最后一行' }
	app.update_preview()!
	offset := app.source.len
	add := page_break_insertion(app.source, offset) or { panic('no break') }
	assert app.open_visual_blank(app.source + add, offset + add.len, -1)
	blank := app.current_blank() or { panic('no insertion point') }
	app.type_in_visual_blank(blank, '下一页', 3)
	assert app.source.ends_with(page_break_marker + '\n\n下一页')
	app.undo_visual_edit(false)!
	app.undo_visual_edit(false)!
	assert app.source == '最后一行'
	app.source = 'A\n\n' + page_break_marker + '\n\n' + page_break_marker + '\n\nB'
	paper := app.paper_snapshot()!
	assert paper.breaks == 2
	assert paper_pages(paper.layout(410, 650), 650, paper.marker).len == 3
}

fn test_paged_edit_session() ! {
	app := Desktop{ source: '甲🙂乙\n\n' + page_break_marker + '\n\nHello' }
	mut s := app.paper_session()!
	assert s.paper.blocks.len == 3, s.paper.blocks.str()
	assert s.change(3, 0, '字', 0)! == 4
	assert s.clean().text.starts_with('甲🙂字乙')
	mark := s.paper.blocks[1]
	assert s.is_break(mark)
	assert s.break_start(mark)? == s.draft.text.index(page_break_marker)?
	pos := visual_utf16_length(s.paper.doc.text, 0, s.paper.blocks[2].range.start)
	s.change(pos, 5, '世界', 0)!
	assert s.clean().text.ends_with('世界')
	s.change(3, pos + 1 - 3, '插入', 0)!
	assert s.clean().text == '甲🙂插入界', s.clean().text
	s.change(0, 0, '', 2)!
	assert s.clean().text.contains(page_break_marker)
	s.change(0, 0, '', 3)!
	assert s.clean().text == '甲🙂插入界'
	s.change(3, 0, '', 1)!
	assert s.paper.breaks == 1
	index := visual_utf16_length(s.paper.doc.text, 0, s.paper.blocks[1].range.start)
	s.change(index, 1, '', 0)!
	assert s.clean().text == '甲🙂\n\n插入界', s.clean().text
}

fn test_paged_typing_at_end_and_blank() ! {
	mut s := Desktop{}.paper_session()!
	mut at := 0
	for value in ['A', ' ', 'B', '\n', '中文', '🙂'] {
		at = s.change(at, 0, value, 0)!
	}
	assert s.clean().text == 'A B\n\n中文🙂', s.clean().text
	at = s.change(at, 0, '', 1)!
	s.change(at, 0, 'next', 0)!
	assert s.clean().text.ends_with(page_break_marker + '\n\nnext'), s.clean().text
}

fn test_paged_edit_protects_hidden_content_and_unicode_boundaries() ! {
	mut s := Desktop{ source: 'A🙂B\n\n![image](cat.png)\n\nNext' }.paper_session()!
	before := s.clean().text
	if _ := s.change(2, 0, 'bad', 0) {
		assert false
	}
	if _ := s.change(0, visual_utf16_length(s.paper.doc.text, 0, s.paper.doc.text.len), 'bad', 0) {
		assert false
	}
	assert s.clean().text == before
	assert s.undo.len == 0
	mut styled := Desktop{ source: 'Make **this** bold.' }.paper_session()!
	styled.change(5, 4, '文字', 0)!
	assert styled.clean().text == 'Make **文字** bold.'
}
