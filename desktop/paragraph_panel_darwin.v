module main

import macos
import ui

const paragraph_sizes = [0, 9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24, 26, 28, 32, 36, 42,
	48, 56, 64, 72]
const paragraph_lines = [0.0, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]
const dimension_keys = ['first', 'left', 'right', 'before', 'after']

fn font_label(index int, zh bool) string {
	if index <= 0 { return if zh { '系统字体' } else { 'System' } }
	if zh && index <= 3 { return ['', '苹方-简', '宋体-简', '楷体-简'][index] }
	return paragraph_fonts[index]
}

fn (app &Desktop) paragraph_inspector(w f64, y f64, zh bool, theme ui.ComponentTheme) ui.Element {
	d := app.effective_design()
	base := ui.BoxStyle{ bg: theme.background, radius: 7 }
	text := ui.TextStyle{ size: 12, color: theme.foreground, align: .center }
	label := ui.TextStyle{ size: 12, color: theme.foreground }
	head := ui.TextStyle{ ...label, bold: true, color: theme.muted_foreground }
	auto := if zh { '默认' } else { 'Auto' }
	size := if d.size > 0 { '${d.size:g}' } else { auto }
	font := if d.family in paragraph_fonts {
		font_label(paragraph_fonts.index(d.family), zh)
	} else {
		d.family
	}
	prefix := 'inspector:run:paragraph:'
	mut items := [
		ui.label('', if zh { '字体' } else { 'Font' }, ui.rect(1, 0, w, 21), head),
		menu_caption(prefix + 'family', font, ui.rect(0, 27, w, 32), base, ui.TextStyle{ ...text, size: 14, font_family: d.family }),
		ui.label('', if zh { '字号' } else { 'Size' }, ui.rect(1, 66, w - 114, 29), label),
		ui.with_tooltip(menu_caption(prefix + 'size', size, ui.rect(w - 112, 66, 56, 29), base, text), if zh {
			'选择字号'
		} else {
			'Font size'
		}),
	]
	for i, sign in ['−', '+'] {
		items << ui.with_tooltip(ui.button(prefix + 'size:' + i.str(), sign, ui.rect(w - 52 + 27 * i, 66, 25, 29), base, ui.TextStyle{ ...text, size: 15 }), if zh {
			'字号 ' + sign
		} else {
			'Size ' + sign
		})
	}
	items << ui.label('', if zh { '文字颜色' } else { 'Color' }, ui.rect(1, 104, 65, 28), label)
	for i, ink in paragraph_inks {
		name := if zh {
			['自动颜色', '石墨', '蓝色', '绿色', '橙色', '红色', '紫色'][i]
		} else {
			['Automatic', 'Graphite', 'Blue', 'Green', 'Orange', 'Red', 'Purple'][i]
		}
		step := (w - 65) / paragraph_inks.len
		selected := d.ink == ink
		btn := ui.button(prefix + 'ink:' + i.str(), if i == 0 {
			'A'
		} else if selected {
			'✓'
		} else {
			''
		}, ui.rect(65 + i * step, 107, step - 3, 22), ui.BoxStyle{
			bg:            if i == 0 {
				theme.background
			} else {
				ink
			}
			radius:        6
			border_bottom: if selected { 2 } else { 0 }
			border_color:  theme.foreground
		}, ui.TextStyle{
			...text
			bold:  true
			color: if i == 0 {
				theme.foreground
			} else {
				u32(0xffffff)
			}
		})
		items << ui.Element{ ...btn, accessibility_label: name, tooltip: name }
	}
	for i, icon in ['text.alignleft', 'text.aligncenter', 'text.alignright'] {
		title := if zh {
			['左对齐', '居中', '右对齐'][i]
		} else {
			['Align left', 'Center', 'Align right'][i]
		}
		items << format_segment(prefix + 'align:' + i.str(), icon, title, i, 3, w, 181, d.placement == placements[i], theme)
	}

	items << ui.view('', ui.rect(0, 146, w, 1), ui.BoxStyle{ bg: theme.border }, [])
	items << ui.label('', if zh { '段落' } else { 'Paragraph' }, ui.rect(1, 155, w, 21), head)
	leading := if d.leading == 0 { auto } else { '${d.leading:g} ×' }
	items << ui.label('', if zh { '行距' } else { 'Line' }, ui.rect(1, 219, w - 88, 29), label)
	items << menu_caption(prefix + 'leading', leading, ui.rect(w - 85, 219, 85, 29), base, text)
	labels := if zh {
		['首行', '左缩进', '右缩进', '段前间距', '段后间距']
	} else {
		['First line', 'Left', 'Right', 'Before', 'After']
	}
	values := [d.first, d.left, d.right, d.before, d.after]
	expanded := app.inspect_spacing
	summary := if zh { '缩进与段间距' } else { 'Indentation & Spacing' }
	items << ui.button('inspector:spacing', (if expanded { '⌄   ' } else { '›   ' }) + summary,
		ui.rect(0, 256, w, 30), ui.BoxStyle{ transparent: true }, ui.TextStyle{ ...label, bold: true })
	for i, key in dimension_keys {
		if !expanded { break }
		top := 292 + i * 34
		items << ui.label('', labels[i], ui.rect(1, top, w - 107, 28), label)
		items << ui.label('dimension-' + key, '${values[i]:g} pt', ui.rect(w - 108, top, 52, 28), text)
		for j, sign in ['−', '+'] {
			title := labels[i] + ' ' + sign
			items << ui.with_tooltip(ui.Element{ ...ui.button(prefix + key + ':' + j.str(), sign, ui.rect(w - 52 + 27 * j, top, 25, 28), base, ui.TextStyle{ ...text, size: 15 }), accessibility_label: title }, title)
		}
	}
	bottom := if expanded { 464.0 } else { 292.0 }
	items << ui.view('', ui.rect(0, bottom, w, 1), ui.BoxStyle{ bg: theme.border }, [])
	items << ui.label('', if zh { '项目符号与编号' } else { 'Bullets & Numbering' }, ui.rect(1, bottom + 10, w, 21), head)
	items << app.list_inspector(0, w, bottom + 36, zh, theme)
	items << ui.button('inspector:run:paper:paragraph', if zh {
		'段落与制表位…'
	} else {
		'Paragraph & Tabs…'
	}, ui.rect(0, bottom + 74, w, 32), ui.BoxStyle{ transparent: true }, ui.TextStyle{ ...text, color: theme.primary })
	for i, id in ['style:brush', 'style:clear'] {
		title := if zh { ['格式刷', '清除格式'][i] } else { ['Painter', 'Clear'][i] }
		items << ui.button('inspector:run:' + id, title, ui.rect(i * (w + 6) / 2, bottom + 112, (w - 6) / 2, 30), base, text)
	}
	return ui.view('paragraph-controls', ui.rect(12, y, w, bottom + 156), ui.BoxStyle{ transparent: true }, items)
}

fn (mut app Desktop) change_paragraph(key string, zh bool) ! {
	if !app.editing_surface() || app.review.tracking || visual_has_marked_text() { return }
	mut d := app.effective_design()
	old := d
	if key.starts_with('list:') {
		app.convert_list(key.all_after(':').int())!
		return
	}
	if key.starts_with('align:') {
		d.placement = placements[key.all_after(':').int()] or { return }
	} else if key.starts_with('ink:') {
		d.ink = paragraph_inks[key.all_after(':').int()] or { return }
	} else if key in ['family', 'size', 'leading'] {
		mut families := paragraph_fonts.clone()
		if key == 'family' {
			for name in unsafe { cstring_to_vstring(C.vmd_families()) }.split_into_lines() {
				if name !in paragraph_fonts && !name.starts_with('.') { families << name }
			}
		}
		menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
		defer { macos.release(menu) }
		mut items := []ui.MenuItem{}
		count := match key {
			'family' { families.len }
			'size' { paragraph_sizes.len }
			else { paragraph_lines.len }
		}
		for i in 0 .. count {
			title := if key == 'family' {
				if i < paragraph_fonts.len { font_label(i, zh) } else { families[i] }
			} else if i == 0 {
				if zh { '默认' } else { 'Auto' }
			} else if key == 'size' {
				'${paragraph_sizes[i]} pt'
			} else {
				'${paragraph_lines[i]:g} ×'
			}
			active := match key {
				'family' { families[i] == d.family }
				'size' { paragraph_sizes[i] == d.size }
				else { paragraph_lines[i] == d.leading }
			}
			items << ui.MenuItem{ id: i.str(), title: title, checked: active }
		}
		mut ids := []string{}
		append_native_menu_commands(menu, items, mut ids)
		b := ui.bounds()
		x := app.content_frame(b).x + app.content_frame(b).width + 12
		y := document_top() + 46 + 64 + if key == 'family' {
			58
		} else if key == 'size' {
			95
		} else {
			248
		}
		src := app.source
		index := int(C.vmd_run_workspace_menu(ui.native_window_handle(), menu, x, y - ui.scroll_offset('property-scroll'))) - 1
		if index < 0 || index >= count || app.source != src || (unsafe { desktop }).current().id != app.id {
			return
		}
		match key {
			'family' { d.family = families[index] }
			'size' { d.size = paragraph_sizes[index] }
			else { d.leading = paragraph_lines[index] }
		}
	} else {
		sign := if key.ends_with(':1') { 1.0 } else { -1.0 }
		match key.all_before(':') {
			'size' {
				d.size = (if d.size > 0 {
					d.size
				} else if app.paged {
					paper_style(app.sheets.print_height).font_size
				} else {
					16.0
				}) + sign
			}
			'first' { d.first += sign * 6 }
			'left' { d.left += sign * 6 }
			'right' { d.right += sign * 6 }
			'before' { d.before += sign * 2 }
			'after' { d.after += sign * 2 }
			else { return }
		}
		if d.first < -d.left { d.first = -d.left }
	}
	if !d.valid() || (d == old && app.visual.selection.range() == none) { return }
	d.name = ''
	app.apply_design(StyleCommand{ operation: 'panel:' + key.all_before(':'), design: d }, zh)!
}

const paragraph_inks = [u32(0), 0x30343b, 0x1664c0, 0x15805b, 0xbb550c, 0xc13038, 0x8040bb]
const placements = ['', 'center', 'right']

fn format_segment(id string, icon string, title string, i int, count int, w f64, y f64, selected bool, theme ui.ComponentTheme) ui.Element {
	step := (w + 3) / count
	btn := ui.button(id, '', ui.rect(step * i, y, step - 3, 30), ui.BoxStyle{
		bg:     if selected {
			u32(0x007aff)
		} else {
			theme.background
		}
		radius: 7
	}, ui.TextStyle{ color: if selected { u32(0xffffff) } else { theme.foreground } })
	return ui.Element{ ...btn, image_path: 'symbol:' + icon, button_image_size: 15, accessibility_label: title, tooltip: title }
}

fn (app &Desktop) active_list_start() ?int {
	block := app.preview.visual_blocks[app.visual.active] or { return none }
	if block.kind != .paragraph || block.html_text { return none }
	span := block.spans[0] or { return none }
	pos := span.source_start
	idx := app.preview.structure.at(pos)?
	ctx := app.preview.structure.list_context(idx)?
	start := markdown_line_start(app.source, ctx.item.span.start)
	if markdown_line_start(app.source, pos) != start { return none }
	return start
}

fn (app &Desktop) list_inspector(x f64, w f64, y f64, zh bool, theme ui.ComponentTheme) ui.Element {
	mut selected := 0
	if start := app.active_list_start() {
		pre := markdown_line_prefix(app.source[start..].all_before('\n'))
		selected = if pre.task != '' {
			3
		} else if pre.marker.len > 1 {
			2
		} else {
			1
		}
	}
	mut buttons := []ui.Element{}
	for i, icon in ['textformat', 'list.bullet', 'list.number', 'checklist'] {
		title := if zh {
			['取消列表', '项目符号', '编号列表', '任务列表'][i]
		} else {
			['No list', 'Bullets', 'Numbered list', 'Checklist'][i]
		}
		buttons << format_segment('inspector:run:paragraph:list:' + i.str(), icon, title, i, 4, w, 0, i == selected, theme)
	}
	return ui.view('paragraph-lists', ui.rect(x, y, w, 30), ui.BoxStyle{ transparent: true }, buttons)
}

fn (mut app Desktop) convert_list(kind int) ! {
	if kind !in 0 .. 4 { return }
	mut targets := app.format_positions()
	existing := app.active_list_start()
	if start := existing { targets = [start] }
	mut text := app.source
	mut caret := app.source_caret()
	for i := targets.len - 1; i >= 0; i-- {
		start := targets[i]
		line := text[start..].all_before('\n')
		pre := markdown_line_prefix(line)
		if pre.quote != '' { continue }
		mut a := start + pre.indent.len
		mut b := a
		if existing != none {
			if pre.marker == '' { continue }
			a = start + pre.marker_start
			b = start + pre.body
			if (kind == 3 && pre.task != '') || (kind == 2 && pre.marker.len > 1 && pre.task == '') || (kind == 1 && pre.marker.len == 1 && pre.task == '') {
				continue
			}
		} else if kind == 0 {
			continue
		}
		mark := ['', '- ', '${i + 1}. ', '- [ ] '][kind]
		text = text[..a] + mark + text[b..]
		if caret >= a { caret = if caret < b { a + mark.len } else { caret + mark.len - (b - a) } }
	}
	if text != app.source { app.install_object_source(text, caret)! }
}
