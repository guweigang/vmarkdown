module main

import ui

const inspector_shortcut = 'cmd+alt+i'

fn property_title() string {
	return if (unsafe { desktop }).preferences.chinese() { '属性' } else { 'Properties' }
}

fn inspect_image_button(item ui.TextViewItem, inset f64, theme ui.ComponentTheme) ui.Element {
	button := image_control(item, inset, theme)
	return ui.Element{ ...button, id: 'inspector:' + button.id, frame: ui.Rect{ ...button.frame, x: button.frame.x - image_button_size - image_button_gap }, image_path: 'symbol:sidebar.right', accessibility_label: property_title(), tooltip: property_title() }
}

struct PropertyTool {
	id    string
	icon  string
	title string
}

struct PropertyContext {
	title  string
	icon   string
	tools  []PropertyTool
	values [][]string
	detail string
	label  string
}

fn (app &Desktop) property_icon() string {
	if app.mode != .edit { return 'slider.horizontal.3' }
	if app.visual.inspected_image != none { return 'photo' }
	if app.visual.selection.range() != none || app.visual.native_selection_active {
		return 'textformat'
	}
	if blank := app.current_blank() {
		if blank.kind == .table_cell { return 'tablecells' }
		return 'paragraphsign'
	}
	block := app.preview.visual_blocks[app.visual.active] or { return 'slider.horizontal.3' }
	return match block.kind {
		.table_cell { 'tablecells' }
		.code_block { 'chevron.left.forwardslash.chevron.right' }
		.heading { 'textformat.size' }
		else { 'paragraphsign' }
	}
}

// Use the existing structural index. Rendering the inspector must not parse a
// whole Markdown document to locate the cell on each cursor or scroll event.
fn (app &Desktop) cell_properties(zh bool) [][]string {
	s := app.preview.structure
	block := app.preview.visual_blocks[app.visual.active] or { return [] }
	span := block.spans[0] or { return [] }
	index := s.at(span.source_start) or { return [] }
	cell := s.nodes[index]
	if cell.kind != .table_cell || cell.parent < 0 { return [] }
	row := s.nodes[cell.parent]
	if row.kind != .table_row || row.parent < 0 { return [] }
	mut r, c := 0, 0
	for i := row.previous; i >= 0; i = s.nodes[i].previous { r++ }
	for i := cell.previous; i >= 0; i = s.nodes[i].previous { c++ }
	addr := grid_address(r, c)
	mut values := [[if zh { '单元格' } else { 'Cell' }, addr]]
	table := s.nodes[row.parent]
	if table.kind == .table && table.span.start >= 0 && table.span.start < app.source.len {
		_, spec := grid_metadata(app.source, markdown_line_start(app.source, table.span.start)) or { return values }
		if formula := spec.formulas[addr] {
			values << [if zh { '公式' } else { 'Formula' }, formula]
		}
	}
	values << [if zh { '内容' } else { 'Value' },
		app.preview.doc.text[block.range.start..block.range.end]]
	return values
}

fn (app &Desktop) properties(zh bool) PropertyContext {
	if app.inspect_document && app.sidebar_tab == .properties {
		return PropertyContext{title:if zh {'文稿'}else{'Document'},icon:'doc.text',detail:'document'}
	}
	if app.mode != .edit {
		return PropertyContext{
			title:  if app.mode == .source {
				tr(.source)
			} else {
				tr(.read_mode)
			}
			icon:   'doc.text'
			detail: 'edit'
			label:  if zh {
				'进入编辑'
			} else {
				'Start editing'
			}
		}
	}
	if app.review.tracking {
		return PropertyContext{ title: tr(.review_tracking), icon: 'pencil.and.outline', detail: 'review:show', label: tr(.review_title) }
	}
	if selected := app.rendered_selection() {
		mut tools := []PropertyTool{}
		if app.selection_format_target(selected) != none {
			for i, name in ['bold', 'italic', 'underline','strike'] {
				tools << PropertyTool{'format:' + name, if name=='strike' {'strikethrough'}else{name}, tr(edit_selection_actions[i].label)}
			}
		}
		tools << PropertyTool{'selection:copy', 'doc.on.doc', tr(.selection_copy)}
		return PropertyContext{
			title:  if zh { '所选文字' } else { 'Selection' }
			icon:   'textformat'
			tools:  tools
			values: [[
				if zh { '字符' } else { 'Characters' },
				app.preview.doc.text[selected.start..selected.end].runes().len.str(),
			]]
			detail: 'review:comment'
			label:  tr(.selection_comment)
		}
	}
	if img := app.visual.inspected_image {
		return PropertyContext{
			title:  if zh { '图片' } else { 'Image' }
			icon:   'photo'
			tools:  [
				PropertyTool{'center', 'text.aligncenter', if zh {
					'切换居中'
				} else {
					'Toggle centering'
				}},
				PropertyTool{'original', 'arrow.up.left.and.arrow.down.right', if zh {
					'恢复原始宽度'
				} else {
					'Reset width'
				}},
			]
			values: [
				[if zh { '宽度' } else { 'Width' }, if img.width > 0 {
					'${img.width} px'
				} else {
					if zh { '自动' } else { 'Auto' }
				}],
				[if zh { '对齐' } else { 'Alignment' }, if img.center {
					if zh { '居中' } else { 'Center' }
				} else {
					if zh { '默认' } else { 'Default' }
				}],
				[if zh { '来源' } else { 'Source' }, img.url],
			]
			detail: 'image-edit'
			label:  if zh { '图片设置…' } else { 'Image settings…' }
		}
	}
	icon := app.property_icon()
	if icon == 'tablecells' {
  if app.chart_panel_active() {
   return PropertyContext{title:if zh {'图表'} else {'Chart'},icon:'chart.bar',detail:'grid:edit'}
  }
  return PropertyContext{
			title:  if zh { '表格' } else { 'Table' }
			icon:   icon
			tools:  [
				PropertyTool{'row_below', 'rectangle.bottomthird.inset.filled', if zh {
					'在下方插入行'
				} else {
					'Insert row below'
				}},
				PropertyTool{'column_right', 'rectangle.rightthird.inset.filled', if zh {
					'在右侧插入列'
				} else {
					'Insert column right'
				}},
			]
			values: if app.current_blank() == none {
				app.cell_properties(zh)
			} else {
				[[if zh { '内容' } else { 'Value' }, if zh { '空白' } else { 'Blank' }]]
			}
			detail: 'grid:edit'
			label:  if zh { '表格属性与数据…' } else { 'Table & Data…' }
		}
	}
	if block := app.preview.visual_blocks[app.visual.active] {
		if app.current_blank() == none {
			if app.active_list_start()!=none {
				return PropertyContext{title:if zh {'列表'}else{'List'},icon:'list.bullet',detail:'paragraph:list'}
			}
			if block.kind == .heading {
				return PropertyContext{
					title:  if zh { '标题' } else { 'Heading' }
					icon:   icon
					detail: 'style:show'
					label:  pane_title(zh)
					values: [[
						if zh { '内容' } else { 'Text' },
						app.preview.doc.text[block.range.start..block.range.end],
					]]
				}
			}
			if block.kind == .code_block && block.fenced_code {
				return PropertyContext{
					title:  if zh { '代码块' } else { 'Code block' }
					icon:   icon
					detail: 'object:edit'
					label:  tr(.local_objects)
					values: [[
						if zh { '行数' } else { 'Lines' },
						(app.preview.doc.text[block.range.start..block.range.end].count('\n') + 1).str(),
					]]
				}
			}
			if block.kind == .paragraph && !block.html_text && block.spans.len > 0 {
				idx := app.preview.structure.at(block.spans[0].source_start) or { -1 }
				if idx >= 0 && app.preview.structure.nodes[idx].parent < 0 {
					d := app.effective_design()
					def := if zh { '默认' } else { 'Default' }
					return PropertyContext{
						title:  if zh { '段落' } else { 'Paragraph' }
						icon:   'paragraphsign'
						tools:  [
							PropertyTool{'less', 'decrease.indent', if zh {
								'减少缩进'
							} else {
								'Decrease indent'
							}},
							PropertyTool{'more', 'increase.indent', if zh {
								'增加缩进'
							} else {
								'Increase indent'
							}},
							PropertyTool{'style:brush', 'paintbrush', if zh {
								'格式刷'
							} else {
								'Format painter'
							}},
							PropertyTool{'style:clear', 'eraser', if zh {
								'清除段落格式'
							} else {
								'Clear formatting'
							}},
						]
						values: [
							[if zh { '样式' } else { 'Style' }, if d.name == '' {
								def
							} else {
								d.name
							}],
							[if zh { '字号' } else { 'Size' },
								if d.size == 0 { def } else { '${d.size:g} pt' }],
							[if zh { '左缩进' } else { 'Left' }, '${d.left:g} pt'],
							[if zh { '段后' } else { 'After' }, '${d.after:g} pt'],
							[if zh { '行距' } else { 'Spacing' },
								if d.leading == 0 { def } else { '${d.leading:g}×' }],
						]
						detail: 'paper:paragraph'
						label:  if zh { '段落与制表位…' } else { 'Paragraph & Tabs…' }
					}
				}
			}
		}
	}
	return PropertyContext{ title: if zh { '文档' } else { 'Document' }, icon: 'doc', detail: 'style:show', label: pane_title(zh) }
}

fn (app &Desktop) property_sidebar(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	zh := (unsafe { desktop }).preferences.chinese()
	ctx := app.properties(zh)
	if ctx.detail in ['document','grid:edit','image-edit'] {
		return app.object_inspector(ctx,width,height,zh,theme)
	}
	w := width - 24
	accent := if desktop_is_dark() { u32(0x8cbfff) } else { u32(0x185bb0) }
	mut items := []ui.Element{}
	mut y := 8.0
	if ctx.detail == 'paper:paragraph' || ctx.detail == 'style:show' {
		d := app.effective_design()
		name := if d.name != '' {d.name} else if ctx.icon == 'textformat.size' {ctx.title} else if zh {'正文'} else {'Body'}
		items << ui.with_tooltip(menu_caption('inspector:link:style:show',name,ui.rect(12,y,w,43),ui.BoxStyle{bg:theme.background,radius:10},ui.TextStyle{size:15,bold:true,color:theme.foreground,align:.center}),pane_title(zh))
		y += 56
	}
	if app.read_only {
		items << ui.label('property-readonly',tr(.read_only_mode),ui.rect(12,y,w,24),ui.TextStyle{size:12,color:theme.muted_foreground})
		y += 30
	}
	if ctx.detail=='paragraph:list' && !app.read_only {
		items<<ui.label('',if zh {'项目符号与编号'}else{'Bullets & Numbering'},ui.rect(12,y,w,24),ui.TextStyle{size:13,bold:true,color:theme.foreground})
		items<<app.list_inspector(12,w,y+34,zh,theme)
		return ui.scroll('property-scroll',ui.rect(0,0,width,height),theme.muted,items)
	}
	if ctx.detail=='paper:paragraph' && !app.read_only {
		items << app.paragraph_inspector(w,y,zh,theme)
		return ui.scroll('property-scroll',ui.rect(0,0,width,height),theme.muted,items)
	}
	if ctx.tools.len > 0 && !app.read_only {
		step := (w + 4) / ctx.tools.len
		for i, t in ctx.tools {
			button := ui.button('inspector:run:' + t.id, '', ui.rect(12 + i * step, y, step - 4, 31), ui.BoxStyle{ bg: theme.background, radius: 7 }, ui.TextStyle{ color: theme.foreground })
			items << ui.Element{ ...button, image_path: 'symbol:' + t.icon, button_image_size: 15, accessibility_label: t.title, tooltip: t.title }
		}
		y += 39
	}
	if ctx.values.len > 0 && ctx.icon != 'textformat.size' {
		mut rows := []ui.Element{}
		mut top := 4
		for i, pair in ctx.values {
			if i > 0 {
				rows << ui.view('', ui.rect(8, top, w - 16, 1), ui.BoxStyle{ bg: theme.border }, [])
			}
			if pair[0] in ['公式', 'Formula', '来源', 'Source'] {
				rows << ui.label('', pair[0], ui.rect(8, top, w - 16, 22), ui.TextStyle{ size: 12, color: theme.muted_foreground })
				rows << ui.with_tooltip(ui.label('property-value-${i}', pair[1], ui.rect(8, top + 20, w - 16, 24), ui.TextStyle{ size: 12, bold: true, color: theme.foreground }), pair[1])
				top += 46
				continue
			}
			rows << ui.label('', pair[0], ui.rect(8, top, w * 0.46 - 8, 30), ui.TextStyle{ size: 12, color: theme.muted_foreground })
			rows << ui.with_tooltip(ui.label('property-value-${i}', pair[1], ui.rect(w * 0.46, top, w * 0.54 - 8, 30), ui.TextStyle{ size: 12, bold: true, color: theme.foreground, align: .right }), pair[1])
			top += 30
		}
		h := top + 4
		items << ui.view('property-values', ui.rect(12, y, w, h), ui.BoxStyle{ bg: theme.background, radius: 9 }, rows)
		y += h + 8
	}
	if ctx.detail != 'style:show' && (!app.read_only || ctx.detail == 'review:show') {
	items << ui.with_tooltip(ui.button('inspector:run:' + ctx.detail, ctx.label, ui.rect(12, y, w, 32), ui.BoxStyle{ bg: theme.background, radius: 7 }, ui.TextStyle{ size: 12, bold: true, color: accent, align: .center }), ctx.label)
		y += 44
	}
	if ctx.icon == 'textformat.size' && !app.read_only {
		items << ui.label('heading-level',if zh {'标题级别'}else{'Heading level'},ui.rect(12,y,w,24),ui.TextStyle{size:12,bold:true,color:theme.muted_foreground})
		y += 28
		index := app.current_heading_index(app.preview.headings)
		level := if h := app.preview.headings[index] { h.level } else { 0 }
		ids := ['structure:level:1', 'structure:level:2', 'structure:level:3',
			'structure:level:4', 'structure:level:5', 'structure:level:6']
		mut levels := ObjectPanel{ w: w, theme: theme, zh: zh, y: y }
		labels := ['H1', 'H2', 'H3', 'H4', 'H5', 'H6']
		levels.row(ids, labels, labels, level - 1)
		levels.heading('文稿结构', 'Document Structure')
		items << levels.items
		y = levels.y
		for i,key in ['toc','ref','refresh'] {
			label := structure_labels(zh)[key]
			items << ui.button('structure:' + key, label, ui.rect(12, y + i * 34, w, 30),
				ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: 12, color: theme.primary, align: .center })
		}
	}
	return ui.scroll('property-scroll', ui.rect(0, 0, width, height), theme.muted, items)
}

fn (mut window DesktopWindow) inspect_action(action string) ! {
	mut app := window.current()
	if studio_is_key() || window.about_open || window.settings_open || (app.id == '' && action!='design:library') || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return
	}
	if action == 'spacing' {
		if app.sidebar_visible && app.sidebar_tab == .properties && app.properties(false).detail == 'paper:paragraph' {
			app.inspect_spacing = !app.inspect_spacing
			ui.refresh()
		}
		return
	}
	if action.starts_with('design:') {window.design_action(action.all_after('design:'))! return}
	if action.starts_with('refresh:') {window.refresh_action(action.all_after('refresh:'))! return}
 if action.starts_with('form:') {window.form_action(action.all_after('form:'))! return}
	if action.starts_with('data:') {
		app.update_data(action.all_after('data:'))!
		return
	}
	if action in ['show','document','data','back'] {
		doc:=action in ['document','data']
		same:=app.inspect_document==doc && (!doc || (action=='data')==(app.inspect_paper_page==2))
		if action=='data' {app.inspect_paper_page=2}
		if action=='document' && app.inspect_paper_page==2 {app.inspect_paper_page=0}
		app.inspect_document=doc
		if doc && app.paper_options=='' {
			raw:=C.vmd_main_paper(app.sheet_key().str, c'', 0, false)
			if !isnil(raw) {app.paper_options=unsafe{cstring_to_vstring(raw)}}
		}
		if !same {app.sidebar_offsets[int(SidebarTab.properties)]=0}
		app.compact_override = ui.bounds().width < 690 || (app.navigation!=.none && ui.bounds().width<850)
		if same && action!='back' && app.sidebar_visible && app.sidebar_tab == .properties {
			app.toggle_sidebar()
		} else {
			app.select_sidebar_tab(.properties)
		}
		return
	}
	passive := action.starts_with('select:object:image:')
	if passive || action.starts_with('object:image:') {
		if app.mode != .edit || app.review.tracking { return }
		objects := app.editable_objects()!
		img := objects[app.image_object_index(objects, action.trim_string_left('select:'))!]
		app.visual.selection = VisualSelection{}
		app.visual.native_selection_active = false
		app.visual.blank = none
		app.visual.active = -1
		app.set_source_caret(img.start)
		app.visual.inspected_image = img
		if passive && app.sidebar_visible && (app.sidebar_tab != .properties || app.inspect_document) {
			ui.refresh()
			return
		}
		app.inspect_document=false
		app.compact_override=ui.bounds().width<690 || (app.navigation!=.none && ui.bounds().width<850)
		app.sidebar_offsets[int(SidebarTab.properties)]=0
		app.select_sidebar_tab(.properties)
		return
	}
	if !app.sidebar_visible || app.sidebar_tab != .properties { return }
	if action.starts_with('link:') {
		key := action.all_after('link:')
		if key in ['style:show', 'object:edit', 'paper:show'] { on_action(key) }
		return
	}
	zh := window.preferences.chinese()
	ctx := app.properties(zh)
	if action.starts_with('tab:') || action.starts_with('panel:') {
		window.object_inspector_action(ctx,action)!
		return
	}
	if !action.starts_with('run:') || app.read_only { return }
	key := action.all_after('run:')
	if app.review.tracking && key != 'review:show' { return }
	if (ctx.detail=='paper:paragraph' && key.starts_with('paragraph:')) || (ctx.detail=='paragraph:list' && key.starts_with('paragraph:list:')) {
		app.change_paragraph(key.all_after('paragraph:'),zh)!
		return
	}
	if key == '' || (key != ctx.detail && !ctx.tools.any(it.id == key)) { return }
	match key {
		'row_below', 'column_right' {
			pos, cell := app.table_menu_target() or { return error(tr(.visual_edit_source)) }
			if !app.apply_table_edit(pos, cell, if key == 'row_below' {
				.row_below
			} else {
				.column_right
			}) {
				return error(tr(.visual_edit_source))
			}
			window.record_revision_or_restore(mut app)
			app.refresh_visual_at_scroll()
			app.restore_visual_selection()
			app.reveal_visual_caret()
		}
		'center', 'original', 'image-edit' {
			img := app.visual.inspected_image or { return }
			objects := app.editable_objects()!
			if img !in objects { return error(tr(.object_missing)) }
			if key == 'image-edit' {
				window.edit_local_object('object:edit')!
				return
			}
			app.quick_image(img,key)!
		}
		else { on_action(key) }
	}
}
