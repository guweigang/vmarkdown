module main

import ui

fn test_sheet_projection_and_manual_breaks() ! {
	source := '第一页\n\n' + page_break_marker + '\n\nTail 中文\n\n| Name | Qty |\n| --- | --- |\n| tea | 3 |\n'
	mut app := Desktop{ source: source, preview: build_preview(source)!, paged: true }
	lay := app.preview_layout(860)
	assert app.sheets.count == 2
	assert app.sheets.manual[0]
	assert lay.document.text == app.preview.doc.text
	assert !lay.document.text.contains(page_break_marker)
	offset := lay.document.text.index('Tail') or { panic('tail') }
	row := lay.range_rect(offset, offset + 4) or { panic('row') }
	assert row.y >= app.sheets.origin(1) + app.sheets.top, row.str()
	regions := table_menu_regions(lay, app.preview.visual_blocks, none)
	assert regions.len == 1
	assert regions[0].frame.y > row.y
	for item in lay.items {
		if item.kind == .text && item.text == 'Tail' {
			assert item.text_x >= app.sheets.left
		}
	}
	app.paged = false
	app.reader_layout = none
	continuous := app.preview_layout(860)
	assert continuous.height < lay.height
	assert continuous.document.text == lay.document.text
}

fn test_sheet_long_paragraph_and_options() ! {
	raw := '{"paper":2,"horizontal":1,"margins":["12","13","14","15"],"initial":"8","footer":"{page}/{pages}"}'
	source := '一行文字 mixed text '.repeat(390)
	mut app := Desktop{ source: source, preview: build_preview(source)!, paper_options: raw, paged: true }
	lay := app.preview_layout(860)
	s := app.sheets
	assert s.width > s.height
	assert s.count > 2
	assert s.expand(s.options.footer, '', 1) == '9/' + s.count.str()
	for line in lay.lines {
		index := int(line.frame.y / (s.origin(1) - s.origin(0)))
		assert line.frame.y >= s.origin(index) + s.top - 0.01
		assert line.frame.y + line.frame.height <= s.origin(index) + s.top + s.body_height + 0.01
	}
	assert app.preview_layout(860).height == lay.height
	assert app.preview_layout(420).width < lay.width
}

fn test_sheet_blank_and_literal_markers() ! {
	for source in ['', '~~~\n' + page_break_marker + '\n~~~', 'text\n\n' + page_break_marker + '\n'] {
		mut app := Desktop{ source: source, preview: build_preview(source)!, paged: true }
		lay := app.preview_layout(820)
		assert app.sheets.count == if source.starts_with('text') { 2 } else { 1 }
		assert lay.height == app.sheets.origin(app.sheets.count)
	}
}

fn test_break_immediately_before_table_and_image() ! {
	for body in ['| X | Y |\n| --- | --- |\n| a | b |', '![cat](photo.png)'] {
		source := 'First\n\n' + page_break_marker + '\n\n' + body + '\n\nAfter'
		mut app := Desktop{ source: source, preview: build_preview(source)!, paged: true }
		lay := app.preview_layout(870)
		assert app.sheets.count == 2
		assert lay.items.any((it.kind == .image || it.role == .table_header) && it.frame.y > app.sheets.origin(1))
		assert !lay.items.any(it.text == sheet_sentinel)
	}
}

fn test_page_navigation_and_document_isolation() ! {
	source := 'First\n\n' + page_break_marker + '\n\nSecond 中文🙂'
	mut book := Desktop{ mode: .edit, source: source, preview: build_preview(source)!, paged: true }
	mut other := Desktop{ source: source, preview: build_preview(source)! }
	lay := book.preview_layout(820)
	blocks := book.preview.visual_blocks
	assert blocks.len == 2
	colors := ui.text_view_colors(desktop_theme())
	next := visual_vertical_target(lay, blocks, 0, 0, 1, none, colors) or { panic('no next page') }
	assert next.block == 1 && next.offset == blocks[1].range.start
	back := visual_vertical_target(lay, blocks, 1, next.offset, -1, next, colors) or { panic('no previous page') }
	assert back.block == 0 && back.offset == 0
	row := lay.range_rect(next.offset, next.offset + 1) or { panic('missing row') }
	hit := visual_pointer_item(lay, row.x + 1, row.y + 1, true) or { panic('hit') }
	assert hit.rendered_start == next.offset
	target := book.selection_format_target(ui.TextViewRange{ start: next.offset, end: next.offset + 6 }) or { panic('format') }
	assert source[target.source.start..target.source.end] == 'Second'
	assert other.preview_layout(820).height < row.y
	assert !other.paged && other.sheets.count == 0
	assert book.preview_layout(820).height == lay.height
}
