module main

import math
import os

fn test_professional_paragraph() ! {
	d := ParagraphDesign{
		name:    '正文'
		left:    24
		right:   12
		first:   16
		leading: 2
		before:  6
		after:   8
		tabs:    [
			110.0,
			200,
		]
	}
	source := 'First\n\n' + d.comment() + '\n\nHello\t中文 world.\n\nThird'
	mut app := Desktop{ source: source, mode: .edit, paged: true }
	app.update_preview()!
	app.visual.active = 1
	lay := app.preview_layout(900)
	assert app.preview.visual_blocks.len == 3
	assert app.active_design() == d
	assert paragraph_styles(app.preview.doc).len == 1
	assert lay.document.text.contains('Hello\t中文')
	row := lay.lines[1]
	assert math.abs(row.frame.x - app.sheets.left - 40) < 0.01
	assert row.frame.height >= 23
	assert lay.items.any(it.text.contains('中文') && math.abs(it.text_x - app.sheets.left - 134) < 0.1)
	paper := app.paper_snapshot()!
	raw := paper.layout(app.sheets.print_width, app.sheets.print_height)
	assert raw.lines[1].frame.height == row.frame.height
	assert math.abs(raw.lines[1].frame.x - 40) < 0.01
}

fn test_professional_sections() ! {
	a := SectionDesign{ own_header: true, header: '章一' }
	b := SectionDesign{ own_footer: true, footer: '第二节 {page}' }
	source := 'First\n\n' + a.comment() + '\n\nSecond\n\n' + page_break_marker + '\n\nThird\n\n' + b.comment() + '\n\nLast'
	mut app := Desktop{ source: source, mode: .edit, paged: true }
	app.update_preview()!
	app.preview_layout(900)
	assert app.sheets.count == 4
	assert app.sheets.sections.len == 2
	header, footer := app.sheets.page_fields(3)
	assert header == a.header && footer == b.footer
	paper := app.paper_snapshot()!
	assert paper.breaks == 3
	assert paper_pages(paper.layout(450, 690), 690, paper.marker).len == 4
	assert section_notes('~~~\n' + a.comment() + '\n~~~').len == 0
}

fn test_style_manager_roundtrip() ! {
	source := '**Hello** world\r\n\r\n中文\r\n\r\n~~~\r\ncode\r\n~~~'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.visual.selection = VisualSelection{ anchor: 0, end: app.preview.doc.text.len }
	assert app.format_positions() == [0, 19]
	style := ParagraphDesign{ name: '业务正文', left: 30, first: -12, leading: 1.5 }
	formatted, _ := app.format_change(style, 'apply', '') or { panic('apply') }
	assert format_notes(formatted).len == 2
	app.source = formatted
	app.update_preview()!
	assert paragraph_styles(app.preview.doc).len == 2
	modified := ParagraphDesign{ ...style, name: '合同', size: 16 }
	updated, _ := app.format_change(modified, 'update', style.name) or { panic('update') }
	assert format_notes(updated).all(it.design == modified)
	app.source = updated
	app.update_preview()!
	unlinked, _ := app.format_change(modified, 'unlink', modified.name) or { panic('unlink') }
	assert format_notes(unlinked).all(it.design.name == '' && it.design.size == 16)
	app.source = unlinked
	app.update_preview()!
	app.visual.selection = VisualSelection{ anchor: 0, end: app.preview.doc.text.len }
	cleared, _ := app.format_change(ParagraphDesign{}, 'clear', '') or { panic('clear') }
	assert cleared == source
	assert format_notes('~~~\n' + style.comment() + '\n~~~').len == 0
	assert parse_design(ParagraphDesign{ tabs: [20.0, 12] }.comment()) == none
	assert parse_design(ParagraphDesign{ first: -30 }.comment()) == none
	assert parse_design(format_prefix + '!!!! -->') == none
}

fn test_tab_edges() ! {
	d := ParagraphDesign{ tabs: [60.0] }
	for text in ['Hello&#9;', '&#9;Hello', 'Hello&#9;中文'] {
		source := d.comment() + '\n\n' + text
		p := build_preview(source)!
		assert p.doc.text.contains(text.replace('&#9;', '\t'))
		assert p.visual_blocks.len == 1
		assert p.visual_blocks[0].spans.last().source_end == source.len
	}
}

fn test_reopen_professional_layout() ! {
	dir := os.join_path(os.temp_dir(), 'vmd-formatted-${os.getpid()}')
	os.mkdir(dir)!
	path := os.join_path(dir, '合同.md')
	defer {
		os.rm(path) or {}
		os.rmdir(dir) or {}
	}
	os.write_file(path, 'Initial')!
	mut app := Desktop{}
	app.open_document(path)!
	d := ParagraphDesign{ name: '合同', left: 24, leading: 1.6, tabs: [72.0, 144] }
	section := SectionDesign{ own_footer: true, footer: '附件 {page}' }
	app.source = d.comment() + '\n\n金额&#9;500\n\n' + section.comment() + '\n\n附件'
	app.update_preview()!
	app.save_document()!
	mut reopened := Desktop{}
	reopened.open_document(path)!
	reopened.paged = true
	reopened.visual.active = 0
	reopened.preview_layout(850)
	assert reopened.active_design() == d
	assert reopened.preview.doc.text.contains('金额\t500')
	assert reopened.sheets.sections[1].design == section
	assert !reopened.dirty()
}

fn test_panel_preserves_other_paragraph_properties() ! {
	a:=ParagraphDesign{family:'Avenir Next',size:18}
	b:=ParagraphDesign{family:'Songti SC',first:12,placement:'right'}
	mut app:=Desktop{source:a.comment()+'\n\n采购金额\n\n'+b.comment()+'\n\n验收条款',mode:.edit}
	app.update_preview()!
	app.visual.selection=VisualSelection{anchor:0,end:app.preview.doc.text.len}
	next,_:=app.format_change(ParagraphDesign{...a,ink:0x1664c0},'panel:ink','') or {panic('ink')}
	notes:=format_notes(next)
	assert notes.len==2
	assert notes[0].design==ParagraphDesign{...a,ink:0x1664c0}
	assert notes[1].design==ParagraphDesign{...b,ink:0x1664c0}
}
