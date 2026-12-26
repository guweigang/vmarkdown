module main

fn test_book_inheritance() ! {
	book := template_book(3, 1)
	assert book.resolve('引文')!.size == 13
	body := StyleRule{ role: 'body', design: ParagraphDesign{ name: '正文', size: 16, after: 12, leading: 2 } }
	changed := book.with_rule(body, '正文')!
	assert changed.resolve('引文')!.size == 16
	assert changed.resolve('引文')!.after == 12
	assert changed.resolve('引文')!.first == 0
	mut failed := false
	changed.with_rule(StyleRule{ ...body, parent: '引文' }, '正文') or { failed = true }
	assert failed
	src := book.comment()! + '\n\n' + book.resolve('引文')!.comment() + '\n\nOld'
	s, _ := write_book(src, src.len, changed, '正文', '正文')!
	assert format_notes(s)[0].design.after == 12
	assert book_range(s)!.book.theme == 1
}

fn test_template_and_cover() ! {
	for kind in 0 .. 4 {
		c := CoverSpec{ kind: kind, layout: kind % 3, title: '技术手册', author: '测试', theme: 2 }
		source := template_source(c)!
		cover := cover_range(source)!
		assert cover.spec == c
		t, _ := refresh_fields(source, 0, 'toc', true)!
		assert (t.index('**目录**') or { -1 }) > cover.start
		mut app := Desktop{ source: t, mode: .edit, paged: true }
		app.update_preview()!
		lay := app.preview_layout(900)
		assert app.sheets.count >= 2
		assert app.preview.headings.len >= 3
		assert !app.preview.doc.text.contains('vmd-')
		assert lay.items.any(it.bold && it.role == .link && it.size > 18)
		paper := app.paper_snapshot()!
		assert paper.layout(450, 690).items.any(it.bold && it.role == .link && it.size == 22)
		bare, _ := update_cover(t, 0, none)!
		assert !bare.contains(cover_prefix) && bare.contains('**目录**')
	}
}

fn test_style_fixes_are_idempotent_and_protect_code_and_cover() ! {
	book := template_book(1, 2)
	note := ParagraphDesign{ name: '引文', size: 18 }.comment()
	bad := ParagraphDesign{ left: 610, tabs: [100.0, 700] }.comment()
	code := '```md\n' + bad + '\n```'
	source := [book.comment()!, note, 'Hello', bad, 'Wide', '### Jump', code].join('\n\n')
	report := check_style_source(source, source.len, 420, true)!
	assert report.issues.filter(it.automatic).len == 2
	assert report.issues.filter(!it.automatic).len == 1
	assert report.source.ends_with(code)
	assert format_notes(report.source)[0].design == book.resolve('引文')!
	assert fits_style(format_notes(report.source)[1].design, 420)
	assert check_style_source(report.source, report.caret, 420, true)!.source == report.source
	c := CoverSpec{ title: 'Original' }
	s, _ := update_cover(source, 0, c)!
	mut refused := false
	update_cover(s.replace('**Original**', '**Edited**'), 0, none) or { refused = true }
	assert refused
}

fn test_applied_preset_retains_base_when_creating_sheet() ! {
	d := template_book(3, 0).resolve('引文')!
	mut app := Desktop{ source: d.comment() + '\n\nBody', mode: .edit }
	app.update_preview()!
	book := app.style_catalog()
	assert (book.rule('引文') or { panic('missing') }).parent == '正文'
	changed := book.with_rule(StyleRule{ role: 'body', design: ParagraphDesign{ name: '段落', size: 19 } }, '正文')!
	s, _ := write_book(app.source, 0, changed, '正文', '段落')!
	assert format_notes(s)[0].design.size == 19
	assert book_range(s)!.book.resolve('引文')!.left == 24
}
