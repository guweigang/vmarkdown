module main

import encoding.base64
import json2
import math
import ui

const book_prefix = '<!-- vmd-styles1:'
const cover_prefix = '<!-- vmd-cover1:'
const cover_end = '<!-- vmd-cover-end -->'

struct StyleRule {
	design  ParagraphDesign
	parent  string
	inherit []string
	role    string
}

struct StyleBook {
	// Capturing a paragraph in an unthemed document must not recolour headings.
	neutral bool @[omitempty]
	theme int
	rules []StyleRule
}

struct BookRange {
	start int = -1
	end   int
	book  StyleBook
}

fn (book StyleBook) accent(dark bool) u32 {
	light := [u32(0x205497), 0x087064, 0x94374a, 0x4c426e, 0x343b45]
	night := [u32(0x89bdff), 0x78dcc4, 0xffa1af, 0xc6b5ff, 0xc5cdda]
	return if dark { night[book.theme] } else { light[book.theme] }
}

fn (book StyleBook) rule(name string) ?StyleRule {
	for r in book.rules { if r.design.name == name { return r } }
	return none
}

fn (book StyleBook) resolve(name string) !ParagraphDesign {
	mut chain := []StyleRule{}
	mut current := name
	for current != '' {
		if chain.len >= book.rules.len {
			return error('样式继承循环 / Cyclic style inheritance')
		}
		r := book.rule(current) or { return error('基准样式不存在 / Unknown base style: ' + current) }
		chain << r
		current = r.parent
	}
	mut d := ParagraphDesign{}
	for i := chain.len - 1; i >= 0; i-- {
		r := chain[i]
		mut child := r.design
		if 'size' in r.inherit { child.size = d.size }
		if 'leading' in r.inherit { child.leading = d.leading }
		if 'spacing' in r.inherit {
			child.before = d.before
			child.after = d.after
		}
		if 'indent' in r.inherit {
			child.left = d.left
			child.first = d.first
			child.right = d.right
		}
		if 'tabs' in r.inherit { child.tabs = d.tabs.clone() }
		if !child.valid() { return error('段落参数无效 / Invalid paragraph settings') }
		d = child
	}
	return d
}

fn (book StyleBook) validate() ! {
	if book.theme !in 0 .. 5 || book.rules.len > 48 {
		return error('样式或主题超出范围 / Invalid style sheet')
	}
	mut names := map[string]bool{}
	mut roles := map[string]bool{}
	for r in book.rules {
		name := r.design.name
		if name.trim_space() == '' || name in names || !r.design.valid() || (r.parent == '' && r.inherit.len > 0) || r.inherit.any(it !in [
			'indent',
			'spacing',
			'size',
			'leading',
			'tabs',
		]) {
			return error('样式名称或属性无效 / Invalid or duplicate style')
		}
		if r.role != '' && (r.role in roles || r.role !in ['body', 'caption', 'list', 'footnote',
			'h1', 'h2', 'h3', 'h4', 'h5', 'h6']) {
			return error('重复的样式用途 / Duplicate role')
		}
		names[name] = true
		roles[r.role] = true
		book.resolve(name)!
	}
}

fn (book StyleBook) comment() !string {
	book.validate()!
	text := book_prefix + base64.encode_str(json2.encode(book)) + ' -->'
	if text.len > 16384 { return error('样式表过大 / Style sheet too large') }
	return text
}

fn parse_book(raw string) ?StyleBook {
	book := json2.decode[StyleBook](layout_payload(raw, book_prefix)?, strict: true) or { return none }
	book.validate() or { return none }
	return book
}

fn book_range(source string) !BookRange {
	if !source.contains(book_prefix) { return BookRange{} }
	mut result := BookRange{}
	for frag in preview_html_fragments(source) {
		if !frag.block { continue }
		start := frag.span.start
		raw := source[start..frag.span.end].trim_right(' \t\r\n')
		if !raw.starts_with(book_prefix) || markdown_line_start(source, start) != start { continue }
		if result.start >= 0 { return error('多个样式表 / Multiple style sheets') }
		book := parse_book(raw) or { return error('无法解析样式表 / Invalid style sheet') }
		result = BookRange{start, start + raw.len, book}
	}
	return result
}

fn rendered_book(html string) ?StyleBook {
	start := html.index(book_prefix)?
	end := html.index_after(' -->', start)?
	return parse_book(html[start..end + 4])
}

fn (book StyleBook) with_rule(rule StyleRule, original string) !StyleBook {
	mut rules := []StyleRule{}
	mut found := false
	for r in book.rules {
		if r.design.name == original {
			found = true
			rules << rule
		} else if original != '' && r.parent == original {
			rules << StyleRule{ ...r, parent: rule.design.name }
		} else {
			rules << r
		}
	}
	if !found { rules << rule }
	next := StyleBook{ ...book, rules: rules }
	next.validate()!
	return next
}

fn write_book(source string, caret int, book StyleBook, old string, name string) !(string, int) {
	prev := book_range(source)!
	comment := book.comment()!
	mut edits := []VisualChange{}
	for note in format_notes(source) {
		if note.design.name == '' { continue }
		target := if note.design.name == old { name } else { note.design.name }
		if book.rule(target) == none { continue }
		d := book.resolve(target)!
		if d != note.design { edits << VisualChange{note.start, note.end, d.comment()} }
	}
	if prev.start >= 0 {
		edits << VisualChange{prev.start, prev.end, comment}
		return structure_edits(source, caret, edits)
	}
	text, pos := structure_edits(source, caret, edits)!
	head := comment + markdown_newline(source, 0).repeat(2)
	return head + text, pos + head.len
}

fn template_book(kind int, theme int) StyleBook {
	size := [16.0, 12, 12, 13][kind]
	body := ParagraphDesign{
		name:    '正文'
		size:    size
		leading: if kind == 0 { 1.8 } else { 1.5 }
		first:   if kind == 3 {
			0.0
		} else {
			size * 2
		}
		after:   6
	}
	mut rules := [StyleRule{ design: body, role: 'body' }]
	for i, n in [22.0, 18, 16, 15, 14, 13] {
		rules << StyleRule{ design: ParagraphDesign{ name: '标题 ${i + 1}', size: n, leading: 1.25, before: 8, after: 4 }, role: 'h${i + 1}', parent: '正文' }
	}
	rules << StyleRule{
		design:  ParagraphDesign{ name: '引文', left: 24, right: 24 }
		parent:  '正文'
		inherit: [
			'size',
			'leading',
			'spacing',
		]
	}
	rules << StyleRule{ design: ParagraphDesign{ name: '题注', size: 11, leading: 1.25, after: 6 }, role: 'caption', parent: '正文' }
	rules << StyleRule{
		design:  ParagraphDesign{ name: '列表' }
		parent:  '正文'
		role:    'list'
		inherit: [
			'size',
			'leading',
		]
	}
	rules << StyleRule{ design: ParagraphDesign{ name: '脚注', size: 10, leading: 1.25 }, role: 'footnote', parent: '正文' }
	return StyleBook{ theme: theme, rules: rules }
}

fn (book StyleBook) by_role() map[string]ParagraphDesign {
	mut roles := map[string]ParagraphDesign{}
	for r in book.rules {
		if r.role == '' { continue }
		roles[r.role] = book.resolve(r.design.name) or { continue }
	}
	return roles
}

fn nested_styles(node ui.TextViewNode, roles map[string]ParagraphDesign, foot int, mut styles map[int]ui.TextViewParagraphStyle) {
	if node.kind == .paragraph {
		role := if foot >= 0 && node.source_start >= foot { 'footnote' } else { 'list' }
		if d := roles[role] { styles[node.source_start] = d.style() }
	}
	for child in node.children { nested_styles(child, roles, foot, mut styles) }
}

fn (app &Desktop) effective_design() ParagraphDesign {
	mut at := 0
	if app.visual.selection.range() == none {
		block := app.preview.visual_blocks[app.visual.active] or { return ParagraphDesign{} }
		if block.kind != .paragraph || block.html_text || block.spans.len == 0 {
			return ParagraphDesign{}
		}
		at = markdown_line_start(app.source, block.spans[0].source_start)
	} else {
		at = app.format_positions()[0] or { return ParagraphDesign{} }
	}
	if direct := preceding_design(app.source, at) { return direct }
	if book := rendered_book(app.preview.doc.source) { return book.by_role()['body'] }
	return ParagraphDesign{}
}

fn fits_style(d ParagraphDesign, w f64) bool {
	return d.left + d.right + math.max(0, d.first) <= w - 24 && !d.tabs.any(it >= w - d.left - d.right)
}

fn (app &Desktop) style_catalog() StyleBook {
	stored := rendered_book(app.preview.doc.source) or { StyleBook{} }
	mut rules := stored.rules.clone()
	presets := template_book(3, stored.theme)
	if app.source.contains(format_prefix) {
		for n in format_notes(app.source) {
			if n.design.name != '' && !rules.any(it.design.name == n.design.name) {
				// A preset applied before the first sheet is saved still inherits its base.
				if preset := presets.resolve(n.design.name) {
					if preset == n.design { continue }
				}
				rules << StyleRule{ design: n.design }
			}
		}
	}
	for r in presets.rules {
		if rules.any(it.design.name == r.design.name || (r.role != '' && it.role == r.role)) {
			continue
		}
		mut parent := r.parent
		if parent == '正文' {
			for rule in rules {
				if rule.role == 'body' {
					parent = rule.design.name
					break
				}
			}
		}
		rules << StyleRule{ ...r, parent: parent }
	}
	return StyleBook{ ...stored, rules: rules }
}

fn style_tab_title() string {
	return if (unsafe { desktop }).preferences.chinese() { '样式' } else { 'Styles' }
}

fn (app &Desktop) style_sidebar(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	zh := (unsafe { desktop }).preferences.chinese()
	book := app.style_catalog()
	active := app.effective_design()
	accent := book.accent(desktop_is_dark())
	w := width - 16
	mut items := []ui.Element{}
	for i, key in ['templates', 'cover', 'new', 'check'] {
		label := if zh {
			['模板库', '封面设计', '新建样式', '排版检查'][i]
		} else {
			['Templates', 'Cover', 'New style', 'Check'][i]
		}
		items << action_button('style:' + key, label, ui.rect(8 + f64(i % 2) * (w + 4) / 2, 8 + f64(i / 2) * 31, (w - 4) / 2, 27), true, theme)
	}
	items << ui.label('', if zh { '主题配色' } else { 'Theme' }, ui.rect(12, 75, w, 20), ui.TextStyle{ size: 12, color: theme.muted_foreground, bold: true })
	for i in 0 .. 5 {
		color := StyleBook{ theme: i }.accent(desktop_is_dark())
		names := if zh {
			['海蓝', '松绿', '酒红', '紫罗兰', '墨灰']
		} else {
			['Ocean', 'Pine', 'Wine', 'Violet', 'Ink']
		}
		items << ui.with_tooltip(ui.button('style:theme:${i}', if i == book.theme && !book.neutral {
			'✓'
		} else {
			''
		}, ui.rect(9 + i * w / 5, 101, w / 5 - 3, 23), ui.BoxStyle{ bg: color, radius: 6 }, ui.TextStyle{
			color: if desktop_is_dark() {
				u32(0x111111)
			} else {
				u32(0xffffff)
			}
			size:  13
			align: .center
		}), names[i])
	}
	brush := app.paint_design != none
	items << action_button('style:brush', if brush {
		if zh { '取消格式刷' } else { 'Cancel' }
	} else {
		if zh { '格式刷' } else { 'Painter' }
	}, ui.rect(8, 133, w / 2 - 2, 28), brush, theme)
	items << action_button('style:clear', if zh { '清除格式' } else { 'Clear' }, ui.rect(10 + w / 2, 133, w / 2 - 2, 28), false, theme)
	items << ui.label('', if brush {
		if zh { '选择目标段落' } else { 'Pick a paragraph' }
	} else {
		if zh { '段落样式' } else { 'Paragraph styles' }
	}, ui.rect(12, if desktop_uses_appkit {176.0}else{168.0}, if desktop_uses_appkit { w / 2 - 6 } else { w }, 22), ui.TextStyle{
		size:  12
		bold:  true
		color: if brush {
			accent
		} else {
			theme.muted_foreground
		}
	})
	mut y:=196.0
	$if macos {
		items << ui.view('', ui.rect(12, 165, width - 24, 1), ui.BoxStyle{ bg: theme.border }, [])
		items<<ui.Element{...action_button('style:capture',if zh {'保存当前样式'}else{'Save Style'},ui.rect(10+w/2,172,w/2-2,29),true,theme),enabled:app.editing_surface() && !app.review.tracking && app.visual.active>=0}
		y += 12
	}
	for i, r in book.rules {
		d := book.resolve(r.design.name) or { continue }
		title := r.role.starts_with('h')
		chosen := if title {
			app.selected >= 0 && app.selected < app.preview.headings.len && app.preview.headings[app.selected].level == r.role[1..].int() && app.visual.active >= 0 && app.visual.active < app.preview.visual_blocks.len && app.preview.visual_blocks[app.visual.active].kind == .heading
		} else {
			active.name == d.name
		}
		size := if d.size > 0 { d.size } else { 14.0 }
		desc := if d.size > 0 {
			'${d.size:g} pt'
		} else {
			if zh { '默认字号' } else { 'Default' }
		}
		parent := if r.parent != '' { '  ← ' + r.parent } else { '' }
		leading := if d.leading > 0 { ' · ${d.leading:g}×' } else { '' }
		surface := $if macos {
			ui.BoxStyle{ bg: if chosen { theme.background } else { theme.muted },
				border_left: if chosen { 3 } else { 0 }, border_color: accent, radius: 6 }
		} $else {
			ui.BoxStyle{
			bg:            theme.background
			radius:        7
			border_top:    1
			border_bottom: 1
			border_right:  1
			border_left:   if chosen {
				2.0
			} else {
				1.0
			}
			border_color:  if chosen { accent } else { theme.border }
		}
		}
		card := ui.button_view('style:apply:${i}', ui.rect(8, y, w - 32, 58), surface, [
			ui.label('', d.name, ui.rect(9, 3, w - 48, 29), ui.TextStyle{
				size:  math.min(21, math.max(11, size))
				font_family: d.family
				color: if title {
					accent
				} else {
					theme.foreground
				}
				bold:  title
			}),
			ui.label('', desc + leading + parent, ui.rect(9, 32, w - 48, 20), ui.TextStyle{ size: 11, color: theme.muted_foreground }),
		])
		items << ui.with_tooltip(ui.Element{ ...card, accessibility_label: d.name }, d.name + ' · ' + desc + leading + parent)
		items << ui.with_tooltip(action_button('style:edit:${i}', '•••', ui.rect(8 + w - 31, y + 12, 31, 32), false, theme), if zh {
			'修改样式'
		} else {
			'Modify style'
		})
		y += 64
	}
	return ui.scroll('style-scroll', ui.rect(0, 0, width, height), theme.muted, items)
}
