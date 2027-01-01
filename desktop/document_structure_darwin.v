module main

import ui
import math
import json2

#include "@VMODROOT/desktop/document_structure_darwin.h"

fn C.vmd_chapter_marker(voidptr, int, int)
fn C.vmd_structure_input(&char, bool) &char
fn C.vmd_structure_pick(&char, bool) int

fn structure_title(zh bool) string { return if zh { '结构' } else { 'Structure' } }

fn structure_labels(zh bool) map[string]string {
	return if zh {
		{
			'on':          '启用标题自动编号'
			'off':         '取消标题编号'
			'list':        '设为多级有序列表'
			'lists':       '重排全文有序列表'
			'toc':         '插入或更新文首目录'
			'figures':     '插入或更新图目录'
			'tables':      '插入或更新表目录'
			'pageref':     '插入页码引用…'
			'publication': '本节页码与奇偶页…'
			'fields':      '域管理器…'
			'fig':         '插入图片题注…'
			'table':       '插入表格题注…'
			'eq':          '插入公式题注…'
			'ref':         '插入交叉引用…'
			'foot':        '插入脚注…'
			'end':         '插入尾注…'
			'up':          '上移本章'
			'down':        '下移本章'
			'refresh':     '更新全部域'
		}
	} else {
		{
			'on':          'Number Headings'
			'off':         'Remove Heading Numbers'
			'list':        'Apply Multilevel List'
			'lists':       'Renumber Ordered Lists'
			'toc':         'Insert or Update Contents'
			'figures':     'List of Figures'
			'tables':      'List of Tables'
			'pageref':     'Page Reference…'
			'publication': 'Section Page Numbers & Facing Pages…'
			'fields':      'Field Manager…'
			'fig':         'Figure Caption…'
			'table':       'Table Caption…'
			'eq':          'Equation Caption…'
			'ref':         'Cross-Reference…'
			'foot':        'Footnote…'
			'end':         'Endnote…'
			'up':          'Move Chapter Up'
			'down':        'Move Chapter Down'
			'refresh':     'Update All Fields'
		}
	}
}

fn (window &DesktopWindow) structure_menu() ui.Menu {
	app := window.current()
	zh := window.preferences.chinese()
	ok := app.id != '' && app.mode == .edit && !app.review.tracking
	mut levels := []ui.MenuItem{}
	for level in 1 .. 7 {
		levels << ui.MenuItem{
			id:      'structure:level:${level}'
			title:   if zh {
				'标题 ${level}'
			} else {
				'Heading ${level}'
			}
			enabled: ok
		}
	}
	mut items := [ui.MenuItem{ title: if zh { '设置标题级别' } else { 'Heading Level' }, items: levels, enabled: ok }]
	for key, title in structure_labels(zh) {
		if key in ['list', 'toc', 'foot', 'up', 'refresh'] {
			items << ui.MenuItem{ separator: true }
		}
		items << ui.MenuItem{ id: 'structure:' + key, title: title, enabled: ok }
	}
	return ui.Menu{ title: structure_title(zh), items: items }
}

fn (app &Desktop) can_edit_structure() bool {
	return app.id != '' && app.mode == .edit && !app.review.tracking && app.visual.pending_lines == 0 && app.visual.blank == none && !visual_has_marked_text()
}

fn (mut app Desktop) update_doc_fields(zh bool) ! {
	if !app.can_edit_structure() || (!app.source.contains(field_prefix) && !app.source.contains(field_link)) {
		return
	}
	next, caret := refresh_fields(app.source, app.source_caret(), '', zh)!
	app.install_object_source(next, caret)!
}

fn (mut window DesktopWindow) structure_action(key string) ! {
	mut app := window.current()
	if !app.can_edit_structure() || studio_is_key() || window.about_open || window.settings_open {
		return error(tr(.visual_edit_source))
	}
	app.capture_view()
	src := app.source
	zh := window.preferences.chinese()
	at := app.source_caret()
	id := app.id
	mut next := src
	mut caret := at
	mut command := ''
	if key == 'fields' {
		app.field_manager(zh)!
		return
	} else if key == 'publication' {
		current := section_at(src, at)
		raw := C.vmd_publication_form(json2.encode(current.design.publication).str, zh)
		if isnil(raw) { return }
		opt := json2.decode[PublicationOptions](unsafe { cstring_to_vstring(raw) })!
		next, caret = set_publication(src, at, opt)!
	} else if key.starts_with('level:') {
		next, caret = app.set_heading_level(key.all_after(':').int())!
	} else if key == 'list' {
		next, caret = app.make_ordered_list()!
	} else if key in ['on', 'off', 'lists', 'toc', 'figures', 'tables', 'refresh'] {
		command = key
	} else if key in ['up', 'down'] {
		rows := doc_index(src, doc_ast(src)!)!.targets.filter(it.level > 0)
		mut current := -1
		for i, r in rows { if r.line <= at { current = i } }
		if current < 0 { return error('请选择章节 / Select a chapter') }
		direction := if key == 'up' { -1 } else { 1 }
		mut dest := current + direction
		for dest >= 0 && dest < rows.len && rows[dest].level > rows[current].level {
			dest += direction
		}
		if dest < 0 || dest >= rows.len { return error('没有相邻章节 / No adjacent chapter') }
		next, caret = chapter_move(src, rows[current].line, rows[dest].line, zh)!
	} else {
		i := app.preview.structure.at(at) or { return error(tr(.visual_edit_source)) }
		node := app.preview.structure.nodes[i]
		mut annotation_end := node.span.end
		mut valid := node.parent < 0 && node.kind == .paragraph
		if key == 'table' {
			if cell := visual_table_cell(src, at) {
				if lines := table_source_lines(src, at, cell) {
					annotation_end = lines.last().end
					valid = true
				}
			}
		}
		if !valid || app.visual.selection.range() != none || !app.editor_selection.collapsed() {
			return error(if zh {
				'请在普通正文段落内放置光标。'
			} else {
				'Place the caret in a body paragraph.'
			})
		}
		if key in ['ref', 'pageref'] {
			bound, pos := refresh_fields(src, at, 'bind', zh)!
			rows := doc_index(bound, doc_ast(bound)!)!.targets
			if rows.len == 0 {
				return error('请先添加标题或题注 / Add a heading or caption')
			}
			mut names := []string{}
			for j, t in rows { names << '${j + 1} · ' + doc_prefix(t.kind, t.number) + t.title }
			choice := C.vmd_structure_pick(json2.encode(names).str, zh)
			target := rows[choice] or { return }
			label := if target.level > 0 {
				doc_prefix(target.kind, target.number) + target.title
			} else {
				doc_prefix(target.kind, target.number).trim_right('　')
			}
			link := if key == 'pageref' {
				'[PAGE](' + page_link + target.id + ')'
			} else {
				doc_link(label, target.id)
			}
			next = bound[..pos] + link + bound[pos..]
			caret = pos + link.len
		} else if key in ['fig', 'table', 'eq', 'foot', 'end'] {
			title := structure_labels(zh)[key]
			raw := C.vmd_structure_input(title.str, zh)
			if isnil(raw) { return }
			value := unsafe { cstring_to_vstring(raw) }
			end := if key in ['fig', 'table', 'eq'] { annotation_end } else { at }
			next, caret = insert_annotation(src, end, key, value, zh)!
		} else {
			return
		}
	}
	if window.current().id != id || app.source != src || !app.can_edit_structure() {
		return error(tr(.review_changed))
	}
	final_source, final_caret := refresh_fields(next, caret, command, zh)!
	app.install_object_source(final_source, final_caret)!
	app.reveal_visual_caret()
}

fn (mut window DesktopWindow) chapter_pointer(action string) bool {
	event := ui.parse_pointer_event(action) or { return false }
	if !event.action.starts_with('chapter:') { return false }
	mut app := window.current()
	i := event.action.all_after(':').int()
	if event.phase != 'drag' || !app.can_edit_structure() { C.vmd_chapter_marker(ui.native_window_handle(), i, -1) }
	if !app.can_edit_structure() {
		app.chapter_drag = none
		return true
	}
	if event.phase == 'down' {
		app.capture_view()
		app.chapter_drag = ChapterDrag{i, i, event.y, app.source}
		return true
	}
	drag := app.chapter_drag or { return true }
	if drag.index != i || drag.source != app.source {
		app.chapter_drag = none
		return true
	}
	target := i + int(math.round((event.y - drag.y) / outline_row_height))
	if event.phase == 'drag' {
		if target != drag.target {
			app.chapter_drag = ChapterDrag{ ...drag, target: target }
			C.vmd_chapter_marker(ui.native_window_handle(), i, target)
		}
	} else if event.phase == 'up' {
		app.chapter_drag = none
		defer { ui.refresh() }
		headings := app.headings()
		if i == target || i < 0 || i >= headings.len || target < 0 || target >= headings.len {
			return true
		}
		a, b := headings[i].source_offset, headings[target].source_offset
		if a < 0 || b < 0 { return true }
		zh := window.preferences.chinese()
		next, at := chapter_move(app.source, markdown_line_start(app.source, a), markdown_line_start(app.source, b), zh) or {
			ui.alert(structure_title(zh), err.msg())
			return true
		}
		app.install_object_source(next, at) or {
			ui.alert(structure_title(zh), err.msg())
			return true
		}
		app.reveal_visual_caret()
	}
	return true
}

fn C.vmd_publication_form(&char, bool) &char
fn C.vmd_field_form(&char, bool) int

fn (mut app Desktop) field_manager(zh bool) ! {
	src := app.source
	fields := managed_fields(src, zh)!
	if fields.len == 0 {
		return error(if zh {
			'尚未插入目录或引用。'
		} else {
			'Insert a directory or reference first.'
		})
	}
	mut labels := []string{}
	for i, f in fields { labels << '${i + 1} · ' + f.label }
	choice := C.vmd_field_form(json2.encode(labels).str, zh)
	if choice < 0 { return }
	if app.source != src || (unsafe { desktop }).current().id != app.id || !app.can_edit_structure() {
		return error(tr(.review_changed))
	}
	f := fields[choice / 4] or { return }
	match choice % 4 {
		0 {
			app.set_source_caret(f.start + 1)
			app.prepare_visual_editor()
			app.refresh_visual_at_scroll()
			app.restore_visual_selection()
			app.reveal_visual_caret()
		}
		2 { app.update_doc_fields(zh)! }
		else {
			mut value := f.value
			if f.prefix == page_link {
				paper := app.paper_snapshot()!
				mut sheet := sheet_layout(app.paper_options, 0)
				flow := publication_flow(paper.layout(sheet.print_width, sheet.print_height), sheet.print_height, paper.marker, !app.allow_orphans, paper.anchors, ...paper.figure_captions)
				sheet.sections = page_sections(flow.pages, paper.sections)
				t := page_targets(flow.layout, flow.pages, paper.anchors)[field_link + f.id] or { return error('引用目标已删除 / Missing target') }
				value = sheet.page_label(t.page)
			}
			next := src[..f.start] + f.toggle(value)! + src[f.end..]
			updated, caret := refresh_fields(next, f.start, '', zh)!
			app.install_object_source(updated, caret)!
			app.reveal_visual_caret()
		}
	}
}
