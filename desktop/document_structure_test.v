module main

fn test_fields_roundtrip() ! {
	src := '# 标题 **B**\n\n## Next\n\nBody\n\n# Last\n\n~~~\n# false\n~~~'
	s, _ := refresh_fields(src, 0, 'on', true)!
	assert s.contains('# 1　标题 **B**')
	assert s.contains('## 1.1　Next')
	t, _ := refresh_fields(s, 0, 'toc', true)!
	assert t.contains('[1　标题 B]')
	u, _ := refresh_fields(t, 0, '', true)!
	assert t == u
	p := build_preview(u)!
	assert p.headings.len == 3
	assert !p.doc.text.contains('vmd-d1')
	assert p.visual_blocks.any(it.kind == .heading)
	no, _ := refresh_fields(t, 0, 'off', true)!
	assert no.contains('# 标题 **B**')
	assert no.contains('[标题 B]')
}

fn test_structure_reorder_and_reference() ! {
	base := '# A\n\n## Child\n\nBody\n\n# B\n\nMore\n\n# C\n\nLast'
	a, _ := refresh_fields(base, 0, 'on', true)!
	idx := doc_index(a, doc_ast(a)!)!
	link := doc_link('old', idx.targets[1].id)
	b, _ := refresh_fields(a + ' ' + link, 0, 'toc', true)!
	rows := doc_index(b, doc_ast(b)!)!.targets
	c, _ := chapter_move(b, rows[0].line, rows[3].line, true)!
	assert c.contains('# 3　A')
	assert c.contains('## 3.1　Child')
	assert c.contains('Last [3.1　Child]')
	assert c.contains('# 1　B')
	p := build_preview(c)!
	assert p.anchors.len == 4
	assert p.anchor_source[field_link + idx.targets[1].id] == (c.index('## 3.1') or { -1 })
}

fn test_structure_annotations() ! {
	base := '# Title\n\nText'
	a, _ := insert_annotation(base, base.len, 'fig', '图片', true)!
	assert a.contains('图 1　图片')
	b, _ := insert_annotation(a, base.len, 'end', '背景', true)!
	assert b.contains('[尾注 1]') && b.contains('尾注 1　背景')
	c, _ := insert_annotation(b, base.len, 'foot', '来源', true)!
	p := build_preview(c)!
	assert p.doc.text.contains('来源')
	assert '#fn-1' in p.anchors
	assert p.anchors.keys().any(it.starts_with(field_link))
}

fn test_structure_lists() ! {
	base := '1. a\n   1. b\n   4. c\n8. d\n\n~~~\n8. code\n~~~'
	s, _ := refresh_fields(base, 0, 'lists', true)!
	assert s == '1. a\n   1. b\n   2. c\n2. d\n\n~~~\n8. code\n~~~'
}

fn test_numbered_markers_paginate_with_their_own_text() ! {
	for source in ['1. Alpha\n2. Beta', '正文[^x]\n\n[^x]: 来源'] {
		mut app := Desktop{ mode: .edit, paged: true, source: source }
		app.update_preview()!
		screen := app.preview_layout(880)
		snapshot := app.paper_snapshot()!
		paper := snapshot.layout(400, 640)
		assert paper_pages(paper, 640, snapshot.marker).len == 1
		for lay in [screen, paper] {
			markers := lay.items.filter(it.kind == .text && it.rendered_start < 0 && it.text.ends_with('.'))
			assert markers.len > 0
			for marker in markers {
				assert marker.line >= 0 && marker.line < lay.lines.len
				line := lay.lines[marker.line]
				assert marker.frame.y < line.frame.y + line.frame.height && marker.frame.y + marker.frame.height > line.frame.y
			}
		}
	}
}

fn test_structure_editing_and_protection() ! {
	mut app := Desktop{ source: 'First\r\n\r\nSecond\r\n\r\nThird', mode: .edit }
	app.update_preview()!
	app.set_source_caret(2)
	leveled, _ := app.set_heading_level(3)!
	assert leveled.starts_with('### First\r\n')
	app.visual.selection = VisualSelection{ anchor: 0, end: app.preview.doc.text.len }
	list, _ := app.make_ordered_list()!
	assert list.contains('1. First\r\n\r\n2. Second\r\n\r\n3. Third')
	ordered, _ := refresh_fields(list.replace('2. Second', '7. Second'), 0, '', true)!
	assert ordered == list
	base := '# 合同\r\n\r\n### 条款\r\n\r\n## 条款\r\n\r\n# 结尾'
	numbered, _ := refresh_fields(base, 0, 'on', true)!
	assert numbered.contains('### 1.1　条款') && numbered.contains('## 1.2　条款')
	with_toc, _ := refresh_fields(numbered, 0, 'toc', true)!
	assert !with_toc.replace('\r\n', '').contains('\n')
	rows := doc_index(with_toc, doc_ast(with_toc)!)!.targets
	assert rows[1].id != rows[2].id
	mut rejected := false
	refresh_fields(with_toc.replace('**目录**', '**手动修改**'), 0, '', true) or { rejected = true }
	assert rejected
	rejected = false
	chapter_move(with_toc, rows[0].line, rows[1].line, true) or { rejected = true }
	assert rejected
}

fn test_structure_link_refresh_and_missing_target() ! {
	base, _ := refresh_fields('# Alpha\n\nBody', 0, 'bind', true)!
	idx := doc_index(base, doc_ast(base)!)!
	ref := doc_link('Alpha', idx.targets.first().id)
	renamed, _ := refresh_fields(base.replace('# Alpha', '# Beta') + ' ' + ref, 0, '', true)!
	assert renamed.contains('Body [Beta]')
	missing, _ := refresh_fields('Body ' + ref, 0, '', true)!
	assert missing.contains('[引用目标已删除]')
	assert !missing.contains('Alpha')
}
