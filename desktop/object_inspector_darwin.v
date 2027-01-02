module main

import ui
import math
import json2
import encoding.base64
import os

fn C.vmd_store_sheet_preferences(&char, &char)

struct ObjectPanel {
	w      f64
	theme  ui.ComponentTheme
	zh     bool
	locked bool
mut:
	y     f64 = 8
	items []ui.Element
}

fn (p &ObjectPanel) name(cn string, en string) string {
	return if p.zh { cn } else { en }
}

fn (mut p ObjectPanel) heading(cn string, en string) {
	if p.y > 58 {
		p.items << ui.view('', ui.rect(12, p.y + 5, p.w, 1), ui.BoxStyle{ bg: p.theme.border }, [])
		p.y += 20
	}
	p.items << ui.label('', p.name(cn, en), ui.rect(13, p.y, p.w - 2, 21), ui.TextStyle{ size: 12, bold: true, color: p.theme.muted_foreground })
	p.y += 26
}

fn (mut p ObjectPanel) value(cn string, en string, value string) {
	p.items << ui.label('', p.name(cn, en), ui.rect(13, p.y, 72, 25), ui.TextStyle{ size: 12, color: p.theme.muted_foreground })
	p.items << ui.with_tooltip(ui.label('', value, ui.rect(85, p.y, p.w - 74, 25), ui.TextStyle{ size: 12, bold: true, color: p.theme.foreground, align: .right }), value)
	p.y += 29
}

fn (mut p ObjectPanel) row(ids []string, cn []string, en []string, selected int) {
	tab := ids[0].starts_with('inspector:tab:')
	labels := if p.zh { cn } else { en }
	if tab {
		p.items << panel_segments('object-segments', ids, labels, selected, ui.rect(12, p.y, p.w, 30), p.theme)
		p.y += 40
		return
	}
	// A single track groups mutually exclusive settings. Actions keep separate hit targets.
	grouped := ids.len > 1 && (selected >= 0 || ids[0].starts_with('inspector:panel:paper:'))
	gap := if grouped { 0.0 } else { 6.0 }
	step := (p.w + gap) / ids.len
	if grouped {
		p.items << ui.view('', ui.rect(12, p.y, p.w, 30), ui.BoxStyle{ bg: p.theme.background, radius: 7 }, [])
	}
	for i, id in ids {
		chosen := i == selected
		bg := if chosen { u32(0x007aff) } else { p.theme.background }
		if grouped && i > 0 && !chosen && i - 1 != selected {
			p.items << ui.view('', ui.rect(12 + step * i, p.y + 7, 1, 16), ui.BoxStyle{ bg: p.theme.border }, [])
		}
		btn := ui.button(id, labels[i], ui.rect(12 + i * step, p.y, step - gap, 30),
			ui.BoxStyle{ transparent: grouped && !chosen, bg: bg, radius: 7 },
			ui.TextStyle{ size: 12, bold: chosen, color: if chosen { u32(0xffffff) } else { p.theme.foreground }, align: .center })
		p.items << ui.Element{ ...btn, enabled: !p.locked, accessibility_label: labels[i], tooltip: labels[i] }
	}
	p.y += 36
}

fn (mut p ObjectPanel) choices(key string, cn []string, en []string, selected int) {
	mut ids := []string{}
	for i in 0 .. cn.len { ids << 'inspector:' + key + ':' + i.str() }
	p.row(ids, cn, en, selected)
}

fn (mut p ObjectPanel) action(id string, cn string, en string) {
	title := p.name(cn, en)
	btn := ui.button(id, title, ui.rect(12, p.y, p.w, 30), ui.BoxStyle{ transparent: true },
		ui.TextStyle{ size: 12, color: p.theme.primary, align: .center })
	p.items << ui.Element{ ...btn, enabled: !p.locked, tooltip: title, accessibility_label: title }
	p.y += 34
}

// During layout use the cached edit tree, reserving the full table parser for writes.
fn (app &Desktop) inspected_grid() ?(GridSpec, int, int) {
	if blank := app.current_blank() {
		if blank.kind != .table_cell { return none }
		return grid_inspector_at(app.source, blank.preview.structure, blank.offset)
	}
	block := app.preview.visual_blocks[app.visual.active] or { return none }
	span := block.spans[0] or { return none }
	return grid_inspector_at(app.source, app.preview.structure, span.source_start)
}

fn grid_inspector_at(source string, s &EditStructure, pos int) ?(GridSpec, int, int) {
	idx := s.at(pos)?
	cell := s.nodes[idx]
	if cell.kind != .table_cell || cell.parent < 0 { return none }
	row := s.nodes[cell.parent]
	if row.kind != .table_row || row.parent < 0 { return none }
	table := s.nodes[row.parent]
	if table.kind != .table { return none }
	mut r, mut c := 0, 0
	for i := row.previous; i >= 0; i = s.nodes[i].previous { r++ }
	for i := cell.previous; i >= 0; i = s.nodes[i].previous { c++ }
	_, spec := grid_metadata(source, markdown_line_start(source, table.span.start)) or { return none }
	return spec, r, c
}

fn (mut p ObjectPanel) grid_panel(app &Desktop, ctx PropertyContext) {
	if app.chart_panel_active() {p.chart_panel(app.chart_draft) return}
 page := app.inspect_grid_page
	p.choices('tab:grid', ['表格', '单元格', '排列'], ['Table', 'Cell', 'Arrange'], page)
	mut spec := GridSpec{}
	mut row := 0
	if data, r, c := app.inspected_grid() {
		spec = data
		row = r
		p.value('当前位置', 'Cell', grid_address(r, c))
  if page==0 {p.action('chart:new','从表格创建图表…','Create Chart from Table…')}
		links:=app.component_links()
		if links.active!='' {
			mut ids:=links.blocks.keys()
			ids.sort()
			for index in ids {
				if links.active in links.blocks[index].targets {
					p.action('binding:back:${index}','查看看板 · ${index+1}','Show dashboard · ${index+1}')
				}
			}
		}
	}
	match page {
		0 {
			p.heading('底纹', 'Shading')
			p.choices('panel:shade', ['隔行', '纯白', '海蓝', '松绿'], [
				'Stripe',
				'White',
				'Blue',
				'Pine',
			], spec.shade)
			p.heading('边框', 'Borders')
			p.choices('panel:border', ['网格', '横线', '无边框'], ['Grid', 'Rows', 'None'], spec.border)
			p.heading('跨页排版', 'Pagination')
			p.row(['inspector:panel:repeat'], [if spec.repeat_head {
				'✓  重复标题行'
			} else {
				'重复标题行'
			}], [if spec.repeat_head { '✓  Repeat header' } else { 'Repeat header' }], if spec.repeat_head {
				0
			} else {
				-1
			})
		}
		1 {
			p.heading('内容', 'Content')
			for pair in ctx.values {
				if pair[0] !in ['单元格', 'Cell'] { p.value(pair[0], pair[0], pair[1]) }
			}
			p.action('grid:formula', '设置公式…', 'Set Formula…')
			p.action('grid:dependencies', '查看公式依赖…', 'Dependencies…')
			p.heading('数据处理', 'Data')
			p.row(['inspector:panel:asc', 'inspector:panel:desc'], ['升序', '降序'], [
				'Ascending',
				'Descending',
			], -1)
			p.action('inspector:panel:sum', '末行汇总此列', 'Sum Column')
		}
		else {
			p.heading('插入', 'Insert')
			p.row(['inspector:run:row_below', 'inspector:run:column_right'], [
				'下方插行',
				'右侧插列',
			], ['Row below', 'Column right'], -1)
			p.heading('最小行高', 'Minimum row height')
			height := spec.heights[row] or { 0 }
			p.value('当前行', 'Current', if height == 0 {
				p.name('自动', 'Auto')
			} else {
				'${height} pt'
			})
			p.choices('panel:height', ['自动', '28', '36', '48'], ['Auto', '28', '36', '48'], [
				0,
				28,
				36,
				48,
			].index(height))
		}
	}
	p.y += 6
	p.action('inspector:run:grid:edit', '高级表格设置…', 'Advanced Table Settings…')
}

fn (mut p ObjectPanel) image_panel(app &Desktop, img LocalObject) {
	page := app.inspect_image_page
	p.choices('tab:image', ['样式', '图片', '排列'], ['Style', 'Image', 'Arrange'], page)
	p.value('来源', 'Source', if native_path(app.path) && os.base(img.url).len > 32 {
		p.name('文稿内嵌图片', 'Embedded image')
	} else {
		os.base(img.url)
	})
	match page {
		0 {
			p.heading('图题与说明', 'Caption & description')
			p.value('替代文本', 'Alt text', if img.body == '' { '—' } else { img.body })
			p.value('题注', 'Caption', if img.caption == '' { '—' } else { img.caption })
			p.heading('对齐方式', 'Alignment')
			p.choices('panel:align', ['默认', '居中'], ['Default', 'Center'], if img.center {
				1
			} else {
				0
			})
		}
		1 {
			p.heading('尺寸', 'Size')
			dim := app.images[img.url] or { ui.TextViewImage{} }
			auto := p.name('自动', 'Auto')
			p.value('宽度', 'Width', if img.width > 0 { '${img.width} px' } else { auto })
			p.value('高度', 'Height', if img.height > 0 { '${img.height} px' } else { auto })
			if dim.width > 0 {
				p.value('原图', 'Original', '${int(dim.width)} × ${int(dim.height)}')
			}
			p.row(['inspector:panel:smaller', 'inspector:panel:larger'], ['缩小 10%', '放大 10%'], [
				'− 10%',
				'+ 10%',
			], -1)
			p.row(['inspector:panel:ratio'], [if img.ratio_free {
				'锁定宽高比'
			} else {
				'✓  锁定宽高比'
			}], [if img.ratio_free { 'Lock aspect ratio' } else { '✓  Lock aspect ratio' }], if img.ratio_free {
				-1
			} else {
				0
			})
			p.action('inspector:run:original', '恢复原始尺寸', 'Original Size')
		}
		else {
			p.heading('文字环绕', 'Text wrap')
			p.choices('panel:wrap', ['嵌入', '图居左', '图居右'], ['Inline', 'Left', 'Right'], ['',
				'left', 'right'].index(img.wrap))
			p.heading('版心占比', 'Body width')
			p.choices('panel:width', ['25%', '50%', '75%', '100%'], ['25%', '50%', '75%', '100%'], -1)
		}
	}
	p.y += 6
	p.action('inspector:run:image-edit', '替换图片与详细设置…', 'Replace & Edit Image…')
}

fn (mut p ObjectPanel) paper_panel(app &Desktop) {
	opts := sheet_layout(app.paper_options, 0).options
	page := app.inspect_paper_page
	p.choices('tab:paper', ['文稿', '分节', '数据'], ['Document', 'Section', 'Data'], page)
	if page == 2 { p.data_panel(app) return }
	if page == 0 {
		p.heading('纸张大小', 'Paper size')
		p.choices('panel:paper', ['A4', 'A3', 'A5'], ['A4', 'A3', 'A5'], opts.paper)
		p.row(['inspector:panel:paper:3', 'inspector:panel:paper:4'], ['Letter', 'Legal'], [
			'Letter',
			'Legal',
		], opts.paper - 3)
		p.heading('页面方向', 'Orientation')
		p.choices('panel:orientation', ['纵向', '横向'], ['Portrait', 'Landscape'], opts.horizontal)
		p.heading('页边距', 'Margins')
		p.choices('panel:margin', ['常规', '窄', '宽'], ['Normal', 'Narrow', 'Wide'], opts.preset)
		edges := if opts.margins.len == 4 { opts.margins } else { ['25', '25', '25', '25'] }
		p.value('上 / 下', 'Top / Bot.', edges[0] + ' / ' + edges[2] + ' mm')
		p.value('左 / 右', 'Left / Right', edges[3] + ' / ' + edges[1] + ' mm')
		p.heading('页码位置', 'Page numbers')
		p.choices('panel:numbers', ['隐藏', '居中', '右侧'], ['Off', 'Center', 'Right'], opts.numbers)
	} else {
		p.heading('文稿页眉与页脚', 'Document header & footer')
		p.value('页眉', 'Header', if opts.header == '' { '—' } else { opts.header })
		p.value('页脚', 'Footer', if opts.footer == '' { '—' } else { opts.footer })
		p.row(['inspector:panel:header', 'inspector:panel:footer'], ['编辑页眉…',
			'编辑页脚…'], ['Header…', 'Footer…'], -1)
		p.heading('分节符', 'Sections')
		p.action('paper:section', '在光标处插入分节符', 'Insert Section Break')
		p.action('paper:remove-section', '移除当前分节符', 'Remove Section Break')
		if app.paged && app.sheets.sections.len > 0 {
			p.action('inspector:panel:section', '当前节设置…', 'Section Settings…')
		}
	}
	p.y += 6
	p.action('paper:show', '页面设置与导出 PDF…', 'Page Setup & Export PDF…')
}

fn (app &Desktop) object_inspector(ctx PropertyContext, width f64, height f64, zh bool, theme ui.ComponentTheme) ui.Element {
	mut p := ObjectPanel{ w: width - 24, theme: theme, zh: zh, locked: !app.editing_surface() || app.review.tracking }
	if p.locked {
		p.value('状态', 'Status', if app.read_only {
			tr(.read_only_mode)
		} else {
			p.name('仅查看', 'View only')
		})
	}
	match ctx.detail {
		'document' { p.paper_panel(app) }
		'image-edit' {
			if img := app.visual.inspected_image { p.image_panel(app, img) }
		}
		else { p.grid_panel(app, ctx) }
	}
	return ui.scroll('property-scroll', ui.rect(0, 0, width, height), theme.muted, p.items)
}

fn (mut window DesktopWindow) object_inspector_action(ctx PropertyContext, action string) ! {
	mut app := window.current()
	key := action.all_after(':')
	n := key.all_after_last(':').int()
	if action.starts_with('tab:') {
		if n !in 0 .. 3 { return }
		match ctx.detail {
			'grid:edit' {
				if key.starts_with('grid:') { app.inspect_grid_page = n }
			}
			'image-edit' {
				if key.starts_with('image:') { app.inspect_image_page = n }
			}
			'document' {
				if key.starts_with('paper:') { app.inspect_paper_page = n }
			}
			else { return }
		}
		ui.refresh()
		ui.scroll_to_offset('property-scroll', 0)
		return
	}
	if !app.editing_surface() || app.review.tracking { return }
	match ctx.detail {
		'document' {
			if key == 'section' {
				window.edit_section(app.current_sheet(), 1)!
				return
			}
			if key in ['header', 'footer'] {
				id := app.id
				raw := C.vmd_main_paper(c'', app.paper_options.str, if key == 'header' {
					1
				} else {
					2
				}, window.preferences.chinese())
				if isnil(raw) || window.current().id != id || !app.editing_surface() { return }
				app.commit_paper_options(unsafe { cstring_to_vstring(raw) })!
			} else {
				app.commit_paper_options(changed_paper_options(app.paper_options, key)!)!
			}
			window.install_menus()
		}
		'image-edit' {
			img := app.visual.inspected_image or { return }
			app.quick_image(img, key)!
		}
		'grid:edit' {
			pos, cell := app.table_menu_target() or { return error(tr(.visual_edit_source)) }
			if key in ['asc', 'desc', 'sum'] {
				mut g := read_grid(app.source, pos, cell)!
				window.submit_grid_command(pos, cell, mut g, GridCommand{ op: key })!
			} else {
				next, caret := grid_design_change(app.source, pos, cell, key)!
				app.install_object_source(next, caret)!
				if cell.marker_offset >= 0 && app.focus_empty_table_cell(caret) {
					app.refresh_visual_at_scroll()
					app.restore_visual_selection()
				}
			}
		}
		else {}
	}
}

fn grid_design_change(src string, pos int, cell VisualTableCell, key string) !(string, int) {
	lines := table_source_lines(src, pos, cell) or { return error(tr(.visual_edit_source)) }
	at := lines[0].start
	start, stored := grid_metadata(src, at)!
	if stored.rows != 0 && (stored.rows != cell.rows.len || stored.cols != cell.columns) {
		return error(tr(.review_changed))
	}
	if lines.any(it.prefix != '' || it.cells().len != cell.columns) {
		return error(tr(.visual_edit_source))
	}
	mut spec := GridSpec{ ...stored, rows: cell.rows.len, cols: cell.columns, heights: stored.heights.clone() }
	n := key.all_after_last(':').int()
	match key.all_before(':') {
		'shade' { spec.shade = n }
		'border' { spec.border = n }
		'repeat' { spec.repeat_head = !spec.repeat_head }
		'height' {
			h := [0, 28, 36, 48][n] or { return error(tr(.visual_edit_source)) }
			for spec.heights.len <= cell.row { spec.heights << 0 }
			spec.heights[cell.row] = h
		}
		else { return error(tr(.visual_edit_source)) }
	}
	if !spec.valid() { return error(tr(.visual_edit_source)) }
	if spec.shade == stored.shade && spec.border == stored.border && spec.heights == stored.heights && spec.repeat_head == stored.repeat_head {
		return src, pos
	}
	meta := grid_prefix + base64.encode_str(json2.encode(spec)) + ' -->'
	if meta.len > 16384 { return error('表格属性过大 / Grid metadata too large') }
	prefix := meta + lines[0].newline + lines[0].newline
	next := src[..start] + prefix + src[at..]
	if next.len > desktop_document_bytes { return error(tr(.visual_edit_source)) }
	return next, pos + next.len - src.len
}

fn changed_paper_options(raw string, key string) !string {
	opts := if raw == '' { SheetOptions{} } else { json2.decode[SheetOptions](raw)! }
	n := key.all_after_last(':').int()
	next := match key.all_before(':') {
		'paper' { SheetOptions{ ...opts, paper: n } }
		'orientation' { SheetOptions{ ...opts, horizontal: n } }
		'numbers' { SheetOptions{ ...opts, numbers: n } }
		'margin' {
			value := ['25', '12.7', '32'][n] or { return error(tr(.page_layout)) }
			SheetOptions{ ...opts, preset: n, margins: [value, value, value, value] }
		}
		else { return error(tr(.page_layout)) }
	}
	if next.paper !in 0 .. 5 || next.numbers !in 0 .. 3 || next.horizontal !in 0 .. 2 {
		return error(tr(.page_layout))
	}
	data := json2.encode(next)
	if next.margins.len == 4 {
		lay := sheet_layout(data, 0)
		if math.abs(lay.top - next.margins[0].replace(',', '.').f64() * 72 / 25.4) > 0.01 || math.abs(lay.left - next.margins[3].replace(',', '.').f64() * 72 / 25.4) > 0.01 {
			return error(tr(.page_layout))
		}
	}
	return data
}

fn (mut app Desktop) commit_paper_options(raw string) ! {
	if !app.editing_surface() || app.review.tracking { return }
	previous := app.paper_options
	app.paper_options = raw
	app.store_native_layout() or {
		app.paper_options = previous
		return err
	}
	C.vmd_store_sheet_preferences(app.sheet_key().str, raw.str)
	app.set_sheet_view(true)
}

fn image_panel_change(img LocalObject, key string, natural ui.TextViewImage, body f64) !ObjectChange {
	base := ObjectChange{ body: img.body, center: img.center, width: img.width, height: img.height, wrap: img.wrap, ratio_free: img.ratio_free }
	n := key.all_after_last(':').int()
	match key.all_before(':') {
		'align', 'center' {
			center := if key == 'center' { !img.center } else { n == 1 }
			return ObjectChange{ ...base, center: center, wrap: if center { '' } else { img.wrap } }
		}
		'wrap' {
			wrap := ['', 'left', 'right'][n] or { return error(tr(.object_boundary)) }
			return ObjectChange{ ...base, wrap: wrap, center: wrap == '' && img.center }
		}
		'ratio' { return ObjectChange{ ...base, ratio_free: !img.ratio_free } }
		'original' { return ObjectChange{ ...base, width: 0, height: 0 } }
		'smaller', 'larger', 'width' {
			ratio := if img.width > 0 && img.height > 0 {
				f64(img.width) / img.height
			} else if natural.height > 0 {
				natural.width / natural.height
			} else {
				0.0
			}
			current := if img.width > 0 {
				f64(img.width)
			} else if img.height > 0 {
				img.height * ratio
			} else {
				math.min(natural.width, body)
			}
			width := int(math.round(if key.starts_with('width:') {
				body * (n + 1) / 4
			} else if key == 'larger' {
				current * 1.1
			} else {
				current * 0.9
			}))
			if width < 1 || (img.height > 0 && !img.ratio_free && ratio <= 0) {
				return error(tr(.object_boundary))
			}
			height := if img.height > 0 && !img.ratio_free {
				math.max(1, int(math.round(width / ratio)))
			} else {
				img.height
			}
			return ObjectChange{ ...base, width: width, height: height }
		}
		else { return error(tr(.object_boundary)) }
	}
}

fn (mut app Desktop) quick_image(img LocalObject, key string) ! {
	if img !in app.editable_objects()! { return error(tr(.object_missing)) }
	body := if app.paged {
		app.sheets.print_width
	} else {
		app.content_frame(ui.bounds()).width - 2 * reader_inset(app.content_frame(ui.bounds()).width)
	}
	change := image_panel_change(img, key, app.images[img.url] or { desktop_image(img.path) }, body)!
	result := img.replace_in(app.source, change)!
	if result == app.source { return }
	next := local_objects(result)!.filter(it.kind == 'image' && it.start == img.start)[0] or { return error(tr(.object_missing)) }
	app.install_object_source(result, next.start)!
	app.visual.active = -1
	app.visual.inspected_image = LocalObject{ ...next, path: img.path, caption: img.caption }
	app.refresh_visual_at_scroll()
}
