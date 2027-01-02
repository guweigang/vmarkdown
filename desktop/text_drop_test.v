module main

import ui

fn test_text_drop_moves_backwards_and_keeps_code_delimiters() ! {
	source := '确认：待核。\r\n\r\n采购 `B2` 数量。\r\n'
	mut app := Desktop{ mode: .edit, source: source, preview: build_preview(source)! }
	text := app.preview.doc.text
	a := text.index('B2') or { panic(text) }
	to := text.index('待核') or { panic(text) }
	r := ui.TextViewRange{ start: a, end: a + 2 }
	edit := app.plan_text_drop(r, to, false) or { panic('drop refused') }
	assert edit.source == '确认：`B2`待核。\r\n\r\n采购  数量。\r\n'
	assert app.plan_text_drop(r, a + 1, false) == none
	assert app.plan_text_drop(r, text.len + 1, true) == none
	app.read_only = true
	assert app.plan_text_drop(r, to, false) == none
	assert app.source == source
}

fn test_cross_document_drop_validates_both_documents_before_commit() ! {
	source := '原文：采购 `B2` 数量。\n\n供应商确认交付。'
	dest := '记录：待核。\r\n\r\n保留。'
	mut origin := Desktop{ mode: .edit, source: source, preview: build_preview(source)! }
	mut target := Desktop{ mode: .edit, source: dest, preview: build_preview(dest)! }
	text := origin.preview.doc.text
	r := ui.TextViewRange{ start: text.index('采购') or { panic(text) }, end: text.index('交付') or { panic(text) } }
	part := origin.drop_fragment(r) or { panic('no fragment') }
	visible := text[r.start..r.end]
	to := '记录：'.len
	insert := target.receive_drop(part, visible, to) or { panic('insert rejected') }
	assert insert.source == '记录：采购 `B2` 数量。\r\n\r\n供应商确认待核。\r\n\r\n保留。'
	remove := origin.remove_drop(part, r) or { panic('remove rejected') }
	assert remove.source == '原文：交付。'
	target.read_only = true
	assert target.receive_drop(part, visible, to) == none
	origin.read_only = true
	assert origin.remove_drop(part, r) == none
	assert origin.source == source && target.source == dest
}
