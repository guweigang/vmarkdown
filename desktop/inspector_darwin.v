module main

import ui

const inspector_shortcut = 'cmd+alt+i'

fn property_title() string {
	return if (unsafe { desktop }).preferences.chinese() { '属性' } else { 'Properties' }
}

fn inspect_image_button(item ui.TextViewItem, inset f64, theme ui.ComponentTheme) ui.Element {
	button := image_control(item, inset, theme)
	return ui.Element{ ...button, id: 'inspector:' + button.id, frame: ui.rect(button.frame.x - 31, button.frame.y, 28, 25), image_path: 'symbol:sidebar.right', accessibility_label: property_title(), tooltip: property_title() }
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
			for i, name in ['bold', 'italic', 'underline'] {
				tools << PropertyTool{'format:' + name, name, tr(edit_selection_actions[i].label)}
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
	w := width - 24
	accent := if desktop_is_dark() { u32(0x8cbfff) } else { u32(0x185bb0) }
	mut items := [
		ui.Element{ ...ui.image('', 'symbol:' + ctx.icon, ui.rect(12, 12, 18, 18)), text_style: ui.TextStyle{ color: accent } },
		ui.label('property-title', ctx.title, ui.rect(38, 8, w - 26, 26), ui.TextStyle{ size: 15, bold: true, color: theme.foreground }),
	]
	mut y := 42.0
	if ctx.tools.len > 0 {
		step := (w + 4) / ctx.tools.len
		for i, t in ctx.tools {
			button := ui.button('inspector:run:' + t.id, '', ui.rect(12 + i * step, y, step - 4, 31), ui.BoxStyle{ bg: theme.background, radius: 7 }, ui.TextStyle{ color: theme.foreground })
			items << ui.Element{ ...button, image_path: 'symbol:' + t.icon, button_image_size: 15, accessibility_label: t.title, tooltip: t.title }
		}
		y += 39
	}
	if ctx.values.len > 0 {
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
	if ctx.detail == 'paper:paragraph' {
		d := app.effective_design()
		for i, n in [1.0, 1.5, 2.0] {
			step := (w + 4) / 3
			selected := d.leading == n
			name := '${n:g}×'
			hint := if zh { '行距 ' + name } else { 'Line spacing ' + name }
			items << ui.with_tooltip(ui.Element{
				...ui.button('inspector:run:line${i}', name, ui.rect(12 + i * step, y, step - 4, 30), ui.BoxStyle{
					bg:     if selected {
						accent
					} else {
						theme.background
					}
					radius: 7
				}, ui.TextStyle{
					size:  12
					bold:  true
					color: if selected {
						theme.background
					} else {
						theme.foreground
					}
					align: .center
				})
				accessibility_label: hint
			}, hint)
		}
		y += 38
	}
	items << ui.with_tooltip(ui.button('inspector:run:' + ctx.detail, ctx.label, ui.rect(12, y, w, 32), ui.BoxStyle{ bg: theme.background, radius: 7 }, ui.TextStyle{ size: 12, bold: true, color: accent, align: .center }), ctx.label)
	y += 48
	items << ui.view('', ui.rect(12, y, w, 1), ui.BoxStyle{ bg: theme.border }, [])
	for i, key in ['style:show', 'object:edit', 'paper:show'] {
		if key == ctx.detail || (app.review.tracking && key == 'object:edit') { continue }
		label := [pane_title(zh), tr(.local_objects), tr(.page_layout)][i]
		items << ui.with_tooltip(action_button('inspector:link:' + key, label, ui.rect(12, y + 8, w, 30), false, theme), label)
		y += 32
	}
	return ui.scroll('property-scroll', ui.rect(0, 0, width, height), theme.muted, items)
}

fn (mut window DesktopWindow) inspect_action(action string) ! {
	mut app := window.current()
	if studio_is_key() || window.about_open || window.settings_open || app.id == '' || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return
	}
	if action == 'show' {
		if app.sidebar_visible && app.sidebar_tab == .properties {
			app.toggle_sidebar()
		} else {
			app.select_sidebar_tab(.properties)
		}
		return
	}
	if action.starts_with('object:image:') {
		if app.mode != .edit || app.review.tracking { return }
		objects := app.editable_objects()!
		img := objects[app.image_object_index(objects, action)!]
		app.visual.selection = VisualSelection{}
		app.visual.native_selection_active = false
		app.visual.blank = none
		app.visual.active = -1
		app.set_source_caret(img.start)
		app.visual.inspected_image = img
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
	if !action.starts_with('run:') { return }
	key := action.all_after('run:')
	if app.review.tracking && key != 'review:show' { return }
	if key in ['less', 'more', 'line0', 'line1', 'line2'] && ctx.detail == 'paper:paragraph' {
		mut d := app.effective_design()
		if key.starts_with('line') {
			d.leading = [1.0, 1.5, 2.0][key[4..].int()]
		} else {
			d.left += if key == 'more' { 12.0 } else { -12.0 }
			if d.left < 0 { d.left = 0 }
			if d.first < -d.left { d.first = -d.left }
		}
		d.name = ''
		app.apply_design(StyleCommand{ operation: 'apply', design: d }, zh)!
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
			result := img.replace_in(app.source, ObjectChange{
				body:   img.body
				width:  if key == 'original' {
					0
				} else {
					img.width
				}
				center: if key == 'center' { !img.center } else { img.center }
			})!
			if result == app.source { return }
			next := local_objects(result)!.filter(it.kind == 'image' && it.start == img.start)[0] or { return error(tr(.object_missing)) }
			app.install_object_source(result, next.start)!
			app.visual.active = -1
			app.visual.inspected_image = LocalObject{ ...next, path: img.path }
			app.refresh_visual_at_scroll()
		}
		else { on_action(key) }
	}
}
