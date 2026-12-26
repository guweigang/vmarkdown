module main

fn test_figure_caption_moves_with_image_at_page_boundary() ! {
	source := '# Purchase report\n\nIntroduction.\n\n<img src="a.png" alt="Package" width="150" height="125">\n\n' +
		doc_marker('fig', 'package', '1') + '\n\n图 1　Package\n\nBody.'
	app := Desktop{ source: source }
	paper := app.paper_snapshot()!
	layout := paper.layout(310, 250)
	image := layout.items.filter(it.kind == .image)[0]
	limit := image.frame.y + image.frame.height + 1
	assert limit > image.frame.height + 30
	flow := publication_flow(layout, limit, paper.marker, true, paper.anchors,
		...paper.figure_captions)
	assert sheet_index(flow.pages, image.frame.y) == 1
	target := page_targets(flow.layout, flow.pages, paper.anchors)['#vmd-ref-package']
	assert target.page == 1
}

fn test_notes_split() ! {
	source := '# Title\n\nBody[^x] and again[^x]\n\nNext\n\n[^x]: ' + 'footnote example '.repeat(200)
	mut app := Desktop{ source: source, mode: .edit, paged: true }
	app.update_preview()!
	app.preview_layout(900)
	p := app.paper_snapshot()!
	l := p.layout(300, 240)
	plan := note_plan(l, p.anchors) or { panic('missing plan') }
	f := publication_flow(l, 240, p.marker, true, p.anchors)
	assert f.pages.len > 2
	assert f.pages[0].notes.len > 0
	assert f.pages[1].continued
	mut count := 0
	for page in f.pages {
		count += page.notes.len
		if page.notes.len > 0 {
			row := f.layout.lines[page.notes.last()].frame
			assert row.y + row.height == page.end
		}
	}
	assert count == l.lines.len - plan.first
	assert app.sheets.count > 1
}

fn test_page_fields_and_directories() ! {
	d := SectionDesign{ publication: PublicationOptions{ restart: 4, style: 2, facing: true, even_header: '偶数页', even_footer: '偶 {page}' } }
	base := '# Alpha\n\nFirst\n\n' + d.comment() + '\n\n# Beta\n\nSecond'
	a, _ := insert_annotation(base, base.len, 'fig', '图片', true)!
	b, _ := insert_annotation(a, a.len, 'table', '数据', true)!
	c, _ := refresh_fields(b, 0, 'toc', true)!
	e, _ := refresh_fields(c, 0, 'figures', true)!
	src, _ := refresh_fields(e, 0, 'tables', true)!
	assert src.contains('**图目录**') && src.contains('**表目录**')
	stable, _ := refresh_fields(src, 0, '', true)!
	assert src == stable
	mut app := Desktop{ mode: .edit, paged: true, source: src }
	app.update_preview()!
	lay := app.preview_layout(890)
	header, footer := app.sheets.page_fields(1)
	assert header == '偶数页' && footer == '偶 {page}'
	assert app.sheets.page_label(1) == 'iv'
	assert app.sheets.page_label(2) == 'v'
	assert lay.items.filter(it.text == 'iv').len == 3
	assert lay.items.filter(it.text.starts_with('...')).len == 4
	assert !lay.items.any(it.text == 'PAGE')
}

fn test_publication_persistence_and_locks() ! {
	src := '# One\n\nSee here.\n\n' + SectionDesign{}.comment() + '\n\n# Two'
	base, _ := set_publication(src, 0, PublicationOptions{ restart: 6, style: 3 })!
	data, _ := set_publication(base, base.len, PublicationOptions{ restart: 1, style: 1 })!
	bound, _ := refresh_fields(data, 0, 'toc', false)!
	idx := doc_index(bound, doc_ast(bound)!)!
	ref := '[PAGE](' + page_link + idx.targets.last().id + ')'
	draft := bound.replace('See here.', 'See ' + ref)
	fields := managed_fields(draft, true)!
	assert fields.len == 2
	f := fields.last()
	locked := draft[..f.start] + f.toggle('1')! + draft[f.end..]
	assert locked.contains('[1](#vmd-static-')
	assert managed_fields(locked, true)!.last().toggle('1')! == ref
	mut app := Desktop{ source: locked, mode: .edit, paged: true }
	app.update_preview()!
	app.preview_layout(940)
	assert app.sheets.count == 2
	assert app.sheets.page_label(0) == 'VI' && app.sheets.page_label(1) == '1'
	assert !app.preview.doc.text.contains('vmd-pub1')
	assert page_number_text(1994, 3) == 'MCMXCIV'
}
