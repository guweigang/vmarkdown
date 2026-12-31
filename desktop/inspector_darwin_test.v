module main

import ui

fn test_property_context_and_responsive_toolbar() ! {
	mut window := DesktopWindow{}
	window.new_tab()
	mut app := window.current()
	app.source = '正文内容\n\n| 数量 | 金额 |\n| --- | --- |\n| 3 | 2400 |'
	app.update_preview()!
	app.visual.active = 0
	assert app.properties(true).detail == 'paper:paragraph'
	assert app.properties(false).title == 'Paragraph'
	theme := desktop_theme()
	for width in [550.0, 819.0, 820.0, 1100.0] {
		rail := window.tab_config(width, theme).frame
		for mode in [DesktopMode.preview, .source, .edit] {
			app.mode = mode
			assert window.tab_config(width, theme).frame == rail
			assert window.tab_header(width, theme).children.all(it.id != 'context-tools')
		}
	}
	app.visual.selection = VisualSelection{ anchor: 0, end: '正文'.len }
	assert app.properties(true).tools.any(it.id == 'format:bold')
	app.visual.selection = VisualSelection{}
	assert app.focus_table_position(app.source.index('2400')?)
	assert app.properties(true).detail == 'grid:edit'
	assert app.cell_properties(true)[0][1] == 'B2'
	app.review.tracking = true
	assert app.properties(true).detail == 'review:show'
	assert app.properties(true).tools.len == 0
	app.review.tracking = false
	app.mode = .source
	assert app.properties(false).detail == 'edit'
	assert document_menu_key(window.document_menus(), ui.KeyEvent{ cmd: true, alt: true, code: .i })? == 'inspector:show'
}

fn test_format_sidebar_only_restores_automatic_collapse() {
	mut window := DesktopWindow{}
	window.new_tab()
	mut doc := window.current()
	assert doc.sidebar_tab == .properties
	assert doc.fit_format_sidebar(550)
	assert !doc.sidebar_visible
	assert !doc.fit_format_sidebar(640)
	assert doc.fit_format_sidebar(740)
	assert doc.sidebar_visible
	doc.sidebar_visible = false
	assert !doc.fit_format_sidebar(590)
	assert !doc.fit_format_sidebar(1080)
	assert !doc.sidebar_visible
	doc.sidebar_visible = true
	doc.sidebar_tab = .review
	assert !doc.fit_format_sidebar(590)
	assert doc.sidebar_visible
	doc.sidebar_tab = .properties
	doc.compact_override = true
	assert !doc.fit_format_sidebar(590)
	assert doc.sidebar_visible
}

fn test_left_navigation_and_paragraph_font() ! {
	mut window:=DesktopWindow{}
	window.new_tab()
	mut app:=window.current()
	app.navigation=.outline
	assert app.fit_format_sidebar(810)
	assert window.left_width(810)>0
	assert app.fit_format_sidebar(1060)
	assert app.sidebar_visible && window.left_width(1060)>0
	window.new_tab()
	assert window.left_width(1060)==0
	assert app.navigation==.outline
	d:=ParagraphDesign{family:'Songti SC',size:18,first:24,before:4,after:6,leading:1.5}
	assert parse_design(d.comment())?==d
	assert !ParagraphDesign{family:'invalid\nname'}.valid()
	assert parse_design(ParagraphDesign{size:14}.comment())?.family==''
	app.source=d.comment()+'\n\n采购报告的正文。\n'
	app.update_preview()!
	lay:=app.preview_layout(610)
	assert lay.items.any(it.family=='Songti SC' && it.size==18)
	app.paged=true
	app.preview_layout(610)
	assert app.sheets.count>0
	assert app.sheets.miniatures[0].len>0
}

fn test_page_resize_and_navigation_offsets() {
	assert sheet_resize_offset(0,842,520,2220,645)==0
	assert sheet_resize_offset(1744,842,520,2220,645)==1100
	assert sheet_resize_offset(2610,842,520,2220,645)==1575
	mut app:=Desktop{paged:true,nav_view_height:645,preview_y:1575,sheets:SheetLayout{height:520,count:4}}
	assert app.current_sheet()==3
	app.preview_y=1100
	assert app.current_sheet()==2
}

fn test_paragraph_ink_placement_and_installed_family_roundtrip() ! {
	mut app:=Desktop{}
	for placement in placements {
		d:=ParagraphDesign{family:'Avenir Next',ink:0x1664c0,placement:placement}
		assert parse_design(d.comment())? == d
		app.source=d.comment()+'\n\n验收。\n'
		app.update_preview()!
		lay:=app.preview_layout(600)
		run:=lay.items.filter(it.kind==.text && it.text.contains('验'))[0]
		assert run.ink==d.ink && run.family==d.family
		match placement {
			'center' {assert run.text_x>200 && run.text_x<350}
			'right' {assert run.text_x>400}
			else {assert run.text_x<100}
		}
	}
	assert !ParagraphDesign{ink:0x1000000}.valid()
	assert !ParagraphDesign{placement:'invalid'}.valid()
}

fn test_list_keeps_paragraph_color() ! {
	d:=ParagraphDesign{family:'Songti SC',ink:0x1664c0}
	mut app:=Desktop{source:d.comment()+'\n\n- 采购条款\n'}
	app.update_preview()!
	lay:=app.preview_layout(600)
	assert lay.items.any(it.kind==.text && it.ink==d.ink && it.family==d.family)
}

fn test_object_panel_grid_format_keeps_source() ! {
	src:='采购报价\r\n\r\n| 品名 | 单价 |\r\n| --- | ---: |\r\n| 茶叶  |  85.00 |\r\n\r\n签收'
	pos:=src.index('85.00')?
	cell:=visual_table_cell(src,pos)?
	next,at:=grid_design_change(src,pos,cell,'shade:2')!
	assert next[at..]==src[pos..]
	assert next.ends_with(src[src.index('| 品名')?..])
	again,point:=grid_design_change(next,at,visual_table_cell(next,at)?,'repeat')!
	assert again.count(grid_prefix)==1
	grid:=read_grid(again,point,visual_table_cell(again,point)?)!
	assert grid.spec.shade==2 && grid.spec.repeat_head
	assert again.ends_with(src[src.index('| 品名')?..])
}

fn test_object_panel_image_and_paper_preserve_independent_choices() ! {
	img:=LocalObject{kind:'image',width:400,height:200,wrap:'left',body:'样品'}
	reduced:=image_panel_change(img,'smaller',ui.TextViewImage{},600)!
	assert reduced.width==360 && reduced.height==180 && reduced.wrap=='left'
	moved:=image_panel_change(LocalObject{...img,ratio_free:true},'wrap:2',ui.TextViewImage{},600)!
	assert moved.ratio_free && moved.height==200 && moved.width==400 && moved.wrap=='right'
	centered:=image_panel_change(img,'align:1',ui.TextViewImage{},600)!
	assert centered.center && centered.wrap=='' && centered.height==200
	raw:='{"paper":2,"horizontal":0,"numbers":1,"header":"采购","footer":"签收","margins":["20","18","15","16"],"preset":3,"initial":"5","first":1}'
	s:=sheet_layout(changed_paper_options(raw,'orientation:1')!,0).options
	assert s.horizontal==1 && s.paper==2 && s.numbers==1 && s.first==1
	assert s.preset==3 && s.header=='采购' && s.footer=='签收' && s.initial=='5' && s.margins[1]=='18'
}

fn test_object_panel_tab_state_and_capture() ! {
	mut w:=DesktopWindow{}
	w.new_tab()
	mut app:=w.current()
	app.inspect_document=true
	app.inspect_grid_page=2
	assert app.properties(true).detail=='document'
	w.new_tab()
	assert !w.current().inspect_document && w.current().inspect_grid_page==0
	assert app.inspect_grid_page==2
	r:=captured_style(StyleBook{},ParagraphDesign{family:'Avenir',ink:0x123456,placement:'center'},true)
	book:=StyleBook{}.with_rule(r,'')!
	assert book.resolve(r.design.name)!.ink==0x123456
	assert captured_style(book,r.design,true).design.name!=r.design.name
}

fn test_custom_style_book_preserves_heading_colour_and_compact_width() ! {
	book:=StyleBook{neutral:true,rules:[captured_style(StyleBook{},ParagraphDesign{size:14},true)]}
	mut app:=Desktop{source:book.comment()!+'\n\n# 报告\n\n采购明细',sidebar_visible:true,sidebar_tab:.properties}
	app.update_preview()!
	styles:=paragraph_styles(app.preview.doc)
	assert styles.len>0
	for _,style in styles {assert !style.accent}
	assert app.document_width(550)==306
}
