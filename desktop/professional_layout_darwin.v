module main

import ui
import json2
import math

#include "@VMODROOT/desktop/professional_layout_darwin.h"

fn C.vmd_paragraph_form(&char, bool, bool,&char) &char
fn C.vmd_section_form(&char, bool, bool, bool) &char

struct StyleCommand {
	operation string
	original  string
	design    ParagraphDesign
}

struct SectionField {
	value  string
	linked bool
}

fn (window &DesktopWindow) professional_menu() []ui.MenuItem {
	app := window.current()
	zh := window.preferences.chinese()
	ok := app.id != '' && !app.review.tracking
	return [
		ui.MenuItem{id:'style:show',title:pane_title(zh),shortcut:styles_shortcut,enabled:app.id!='',checked:app.sidebar_visible&&app.sidebar_tab==.styles},
		ui.MenuItem{ id: 'paper:ruler', title: if zh { '水平标尺' } else { 'Horizontal Ruler' }, enabled: app.id != '', checked: app.ruler_visible() },
		ui.MenuItem{
			id:      'paper:paragraph'
			shortcut: paragraph_shortcut
			title:   if zh {
				'段落与制表位…'
			} else {
				'Paragraph & Tabs…'
			}
			enabled: ok
		},
		ui.MenuItem{
			id:      'paper:styles'
			title:   if zh {
				'样式管理器…'
			} else {
				'Paragraph Styles…'
			}
			enabled: ok
		},
		ui.MenuItem{
			id:      'paper:section'
			title:   if zh {
				'插入分节符（下一页）'
			} else {
				'Section Break (Next Page)'
			}
			enabled: ok && app.mode == .edit
		},
		ui.MenuItem{
			id:      'paper:remove-section'
			title:   if zh {
				'删除本节分节符'
			} else {
				'Remove Section Break'
			}
			enabled: ok && app.mode == .edit
		},
	]
}

fn (app &Desktop) style_list(zh bool) []ParagraphDesign {
	mut list := [app.effective_design()]
	if book:=rendered_book(app.preview.doc.source) {
		for r in book.rules {list << book.resolve(r.design.name) or {continue}}
	}
	for entry in format_notes(app.source) {
		if entry.design.name != '' && !list[1..].any(it.name == entry.design.name) {
			list << entry.design
		}
	}
	for preset in [
		ParagraphDesign{ name: if zh { '公文正文' } else { 'Formal Body' }, size: 14, first: 28, leading: 1.6, after: 6 },
		ParagraphDesign{ name: if zh { '引文' } else { 'Indented Quote' }, left: 24, right: 24, leading: 1.4, before: 6, after: 6 },
		ParagraphDesign{
			name:    if zh { '悬挂条目' } else { 'Hanging Entry' }
			left:    36
			first:   -36
			leading: 1.3
			tabs:    [
				36.0,
				108,
				180,
			]
		},
	] {
		if !list[1..].any(it.name == preset.name) { list << preset }
	}
	return list
}

fn layout_message(zh bool) string {
	return if zh {
		'请将光标放在普通正文段落内，检查缩进和制表位是否超出正文宽度。'
	} else {
		'Choose a body paragraph and keep the indents and tabs within the text width.'
	}
}

fn (mut app Desktop) apply_design(cmd StyleCommand, zh bool) ! {
	d := cmd.design
	if app.review.tracking || app.mode != .edit || !d.valid() || visual_has_marked_text() {
		return error(tr(.visual_edit_source))
	}
	w := sheet_layout(app.paper_options, 0).print_width
	if d.left + d.right + math.max(0, d.first) > w - 24 || d.tabs.any(it >= w - d.left - d.right) {
		return error(layout_message(zh))
	}
	cover:=cover_range(app.source)!
	if app.format_positions().any(it>=cover.start && it<cover.end) {return error('请使用封面设计 / Use Cover Design')}
	if cmd.operation=='update' {
		book:=book_range(app.source)!.book
		if old:=book.rule(cmd.original) {
			base:=book.resolve(cmd.original)!
			mut inherit:=[]string{}
			for key in old.inherit {
				unchanged:=match key {
					'size' {d.size==base.size}
					'leading' {d.leading==base.leading}
					'spacing' {d.before==base.before && d.after==base.after}
					'indent' {d.left==base.left && d.first==base.first && d.right==base.right}
					else {d.tabs==base.tabs}
				}
				if unchanged {inherit<<key}
			}
			updated:=book.with_rule(StyleRule{...old,design:d,inherit:inherit},cmd.original)!
			text,pos:=write_book(app.source,app.source_caret(),updated,cmd.original,d.name)!
			app.install_object_source(text,pos)!
			return
		}
	}
	next, caret := app.format_change(d, cmd.operation, cmd.original) or { return error(layout_message(zh)) }
	if next == app.source { return }
	preview := build_preview(next)!
	if preview.doc.text != app.preview.doc.text && preview.doc.text.replace('\t', ' ') != app.preview.doc.text.replace('\t', ' ') {
		return error(tr(.visual_edit_source))
	}
	app.install_object_source(next, caret)!
	app.reveal_visual_caret()
}

fn (mut window DesktopWindow) professional_action(action string) ! {
	mut app := window.current()
	zh := window.preferences.chinese()
	if action == 'paper:ruler' {
		show := !app.ruler_visible()
		if show && app.mode != .edit { app.switch_mode(.edit) }
		if app.mode != .edit { return error(tr(.visual_edit_source)) }
		app.show_ruler = show
		app.ruler_drag = none
		if !app.paged {
			window.change_sheet_view('paper:toggle')
		} else {
			app.refresh_visual_at_scroll()
			window.install_menus()
		}
		return
	}
	if app.review.tracking { return error(tr(.visual_edit_source)) }
	if action == 'paper:remove-section' {
		notes := section_notes(app.source)
		at := app.source_caret()
		for i := notes.len - 1; i >= 0; i-- {
			n := notes[i]
			if n.ordinal > 0 && n.end <= at {
				app.install_object_source(app.source[..n.start] + app.source[n.end..], at - (n.end - n.start))!
				window.install_menus()
				return
			}
		}
		return error(tr(.break_position))
	}
	if app.mode != .edit { app.switch_mode(.edit) }
	if app.mode != .edit || app.format_positions().len == 0 { return error(layout_message(zh)) }
	id, before := app.id, app.source
	raw := C.vmd_paragraph_form(json2.encode(app.style_list(zh)).str, action == 'paper:styles', zh,c'')
	if isnil(raw) { return }
	if window.current().id != id || app.source != before { return error(tr(.review_changed)) }
	cmd := json2.decode[StyleCommand](unsafe { cstring_to_vstring(raw) })!
	app.apply_design(cmd, zh)!
}

fn (mut window DesktopWindow) edit_section(index int, field int) ! {
	mut app := window.current()
	if app.review.tracking { return error(tr(.visual_edit_source)) }
	s := app.sheets
	mut section := SectionNote{ start: -1 }
	for page, note in s.sections {
		if page <= index && note.start > section.start { section = note }
	}
	if section.start < 0 { return }
	header, footer := s.page_fields(index)
	mut design := section.design
	current := if field == 1 { header } else { footer }
	even := index % 2 == 1 && design.publication.facing
	linked := even || if field == 1 { !design.own_header } else { !design.own_footer }
	id, before := app.id, app.source
	raw := C.vmd_section_form(current.str, linked, field == 1, window.preferences.chinese())
	if isnil(raw) { return }
	if window.current().id != id || app.source != before { return error(tr(.review_changed)) }
	result := json2.decode[SectionField](unsafe { cstring_to_vstring(raw) })!
	if even {
		design.publication = if field == 1 {
			PublicationOptions{ ...design.publication, even_header: result.value }
		} else {
			PublicationOptions{ ...design.publication, even_footer: result.value }
		}
	} else if field == 1 {
		design.header = result.value
		design.own_header = !result.linked
	} else {
		design.footer = result.value
		design.own_footer = !result.linked
	}
	mut comment := design.comment()
	if parse_section(comment) == none { return error(tr(.visual_edit_source)) }
	if section.ordinal == 0 { comment = comment.replace(section_prefix, first_section_prefix) }
	if app.mode != .edit { app.switch_mode(.edit) }
	if app.mode != .edit || app.source != before { return error(tr(.review_changed)) }
	at := app.source_caret()
	caret := if at >= section.end { at + comment.len - (section.end - section.start) } else { at }
	app.install_object_source(before[..section.start] + comment + before[section.end..], caret)!
}

fn (mut app Desktop) insert_design_tab() bool {
	if (!app.source.contains(format_prefix) && !app.source.contains(book_prefix)) || app.review.tracking || app.effective_design().tabs.len == 0 || app.visual.selection.range() != none {
		return false
	}
	app.capture_view()
	at := app.source_caret()
	block := app.preview.visual_blocks[app.visual.active] or { return false }
	if !app.editor_selection.collapsed() || block.kind != .paragraph || at < block.spans[0].source_start || at > block.spans.last().source_end {
		return false
	}
	// Markdown trims literal edge tabs or turns them into indented code.
	tab := '&#9;'
	next := app.source[..at] + tab + app.source[at..]
	app.install_object_source(next, at + tab.len) or { return false }
	app.reveal_visual_caret()
	return true
}
