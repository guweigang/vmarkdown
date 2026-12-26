module main

import ui
import os

fn test_object_boundaries() ! {
	source := 'Hello \$a+b\$.\n\n\$\$x^2\$\$\n\n![cat](test.png)\n\n~~~v\nprintln(3)\n~~~\n'
	objects := local_objects(source)!
	assert objects.map(it.kind) == ['formula', 'formula', 'image', 'code'], objects.str()
	assert objects[0].replace_in(source, ObjectChange{ body: 'α+β' })! == source.replace('a+b', 'α+β')
	if _ := objects[0].replace_in(source, ObjectChange{ body: 'a\$oops' }) {
		assert false
	}
	assert objects[3].replace_in(source, ObjectChange{ body: 'hello\n中文' })! == source.replace('println(3)', 'hello\n中文')
	if _ := objects[3].replace_in(source, ObjectChange{ body: '~~~' }) {
		assert false
	}
	changed := objects[2].replace_in(source, ObjectChange{ width: 320, body: '测试 & "猫"', center: true })!
	again := local_objects(changed)!
	assert again.len == 4, changed
	assert again[2].width == 320 && again[2].center && again[2].body == '测试 & "猫"'
	assert build_preview(changed)!.center_images == [0]
}

fn test_navigation_and_grid_paste() ! {
	source := '| A | B |\r\n| :--- | ---: |\r\n| x |  |\r\n| a | b |\r\n'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	pos := source.index('x') or { panic('missing') }
	cell := visual_table_cell(source, pos) or { panic('missing cell') }
	assert app.tab_table(pos, cell, false)
	blank := app.current_blank() or { panic('missing blank') }
	active := app.blank_table_cell(blank) or { panic('cell') }
	assert app.tab_table(blank.offset, active, true)
	assert app.visual_text() == 'x'
	edit := table_paste(source, pos, cell, '中文\t左|右\r\n🙂\tOK\r\n') or { panic('paste') }
	assert edit.source == '| A | B |\r\n| :--- | ---: |\r\n| 中文 | 左\\|右 |\r\n| 🙂 | OK |\r\n', edit.source
	assert app.install_table_edit(edit)
	assert app.visual.history.undo.len == 1
	if _ := table_paste(source, pos, cell, '1\t2\t3') {
		assert false, 'Invalid rectangle was accepted'
	}
	if _ := table_paste(source, pos, cell, '1\t2\n3') {
		assert false, 'Invalid rectangle was accepted'
	}
}

fn test_image_edit_preserves_title_url_and_other_occurrences() ! {
	source := '![图](logo.png "报价 ]( 说明")\n\n<img src="logo.png" alt="原图" title="A &amp; B" width="120">\n'
	objects := local_objects(source)!
	assert objects.len == 2
	assert objects[0].title == '报价 ]( 说明'
	assert objects[1].title == 'A & B'
	assert objects[1].replace_in(source, ObjectChange{ body: '原图', width: 120 })! == source
	renamed := objects[0].replace_in(source, ObjectChange{ body: '新图' })!
	assert renamed == source.replace('![图]', '![新图]')
	resized := objects[0].replace_in(source, ObjectChange{ body: '图', width: 240, center: true })!
	updated := local_objects(resized)!
	assert updated[0].title == objects[0].title
	assert updated[0].url == objects[0].url && updated[0].width == 240 && updated[0].center
	assert resized.ends_with(source[objects[1].start..])
}

fn test_image_edit_updates_the_linked_caption_and_figure_directory() ! {
	base := '# Report\n\n![包装图](original.png "采购图示")\n\n' +
		doc_marker('fig', 'figure1', '1') + '\n\n图 1　原图\n\n[图 1](#vmd-ref-figure1)\n'
	source, _ := refresh_fields(base, 0, 'figures', true)!
	image := (local_objects(source)!)[0]
	next := image.replace_image_and_caption(source, ObjectChange{
		body: image.body
		width: 260
		height: 164
		ratio_free: true
		url: 'new%20image.png'
		caption: '定稿'
	}, true)!
	updated := (local_objects(next)!)[0]
	assert updated.width == 260 && updated.height == 164 && updated.ratio_free
	assert updated.title == '采购图示' && updated.url == 'new%20image.png'
	assert next.contains(doc_marker('fig', 'figure1', '1'))
	assert next.contains('[图 1](#vmd-ref-figure1)')
	assert next.contains('[图 1　定稿](#vmd-ref-figure1)')
	preview := build_preview(next)!
	assert preview.figure_captions == ['#vmd-ref-figure1']
}

fn test_view_selection_reversed_and_multiline() ! {
	mut app := Desktop{ source: '前 **中文🙂**\n\n末尾。', mode: .preview }
	app.update_preview()!
	text := app.preview.doc.text
	sel := VisualSelection{ anchor: text.len, end: text.index('中') or { panic('text') } }
	app.visual.selection = sel
	app.remember_passage()
	assert app.editor_selection.anchor > app.editor_selection.caret
	app.visual.selection = VisualSelection{}
	app.restore_passage()
	assert app.visual.selection == sel
}

fn test_local_object_protection_and_crlf() ! {
	source := '中文\r\n\r\n~~~js\r\nsum(1)\r\n~~~\r\n\r\n![图](cat.png)\r\n'
	items := local_objects(source)!
	assert items.map(it.kind) == ['code', 'image'], items.str()
	assert items[0].replace_in(source, ObjectChange{ body: 'a\nb' })! == source.replace('sum(1)', 'a\r\nb')
	assert items[1].replace_in(source, ObjectChange{ body: '新图' })! == source.replace('[图]', '[新图]')
	assert local_objects('[![linked](a.png)](https://example.org)\n\n~~~\n\$x\$\n~~~\n\n~~~open\n')!.map(it.kind) == ['code']
}

$if macos {
	fn test_drop_image_reference() ! {
		path := os.join_path(@VMODROOT, 'assets', 'vmarkdown_logo.png')
		ref := dropped_image(path, os.join_path(os.dir(path), 'doc.md')) or { panic('missing fixture') }
		assert build_preview(ref)!.image_urls == ['vmarkdown_logo.png']
		absolute := dropped_image(path, '') or { panic('missing absolute reference') }
		assert build_preview(absolute)!.image_urls == [path]
		assert dropped_image(os.join_path(@VMODROOT, 'README.md'), '') == none
	}
}

fn test_column_width_preserves_alignment_and_reflows() ! {
	source := 'Intro\r\n\r\n| A | B |\r\n| :---: | ---: |\r\n| x | y |\r\n'
	at := source.index('A') or { panic('header') }
	changed := resize_column(source, at, 0, 144) or { panic('resize') }
	assert changed == source.replace(':---:', ':------------------:')
	assert resize_column(source, at, 2, 144) == none
	assert resize_column(source, at, 0, 2) == none
	preview := build_preview(changed)!
	layout := ui.text_view_layout(preview.doc, width: 640)
	edges := layout.items.filter(it.role == .border && it.frame.width == 1)
	assert edges.len == 3
	assert edges[1].frame.x - edges[0].frame.x == 144, edges.str()
}

$if macos {
	fn test_paste_converts_only_supported_content() {
		html := '<h2>标题</h2><p><b>Word</b> <i>Text</i><script>run()</script><a href="javascript:bad">bad</a><img src="https://invalid.example/a.jpg"></p><ul><li>中文</li></ul>'
		md := paste_html(html) or { panic('HTML') }
		assert md.block
		assert md.text.contains('## 标题') && md.text.contains('**Word**') && md.text.contains('*Text*') && md.text.contains('- 中文'), md.text
		assert !md.text.contains('javascript') && !md.text.contains('run()') && !md.text.contains('https://')
		link := paste_html('<a href="https://example.org/a(b)">Read</a>') or { panic('link') }
		assert link.text == '[Read](https://example.org/a%28b%29)'
		table := paste_html('<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>左|右</td></tr></table>') or { panic('grid') }
		tsv := paste_tsv('A\tB\r\n1\t左|右\r\n') or { panic('TSV') }
		assert table == tsv, table.str()
		assert table.text == '| A | B |\n| --- | --- |\n| 1 | 左\\|右 |', table.text
		assert paste_tsv('A\tB\nC') == none
		assert paste_html('<p>ordinary text</p>') == none
	}
}
