module main

import ui
import json2

fn C.vmd_template_form(&char, bool, bool, bool) &char
fn C.vmd_style_check(&char, int, bool) int

fn (mut app Desktop) apply_painter() bool {
	d := app.paint_design or { return false }
	app.paint_design = none
	app.apply_design(StyleCommand{ operation: 'apply', design: d }, (unsafe { desktop }).preferences.chinese()) or { ui.alert(style_tab_title(), err.msg()) }
	ui.refresh()
	return true
}

fn (mut window DesktopWindow) style_action(key string) ! {
	mut app := window.current()
	zh := window.preferences.chinese()
	create := key == 'templates'
	if studio_is_key() || window.settings_open || window.about_open || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return error(tr(.visual_edit_source))
	}
	if !create {
		if app.id == '' { return }
		if key == 'show' {
			if app.sidebar_visible && app.sidebar_tab==.styles {
				app.toggle_sidebar()
			}else{
				app.select_sidebar_tab(.styles)
			}
			return
		}
		if app.read_only {return}
		if app.mode != .edit { app.switch_mode(.edit) }
		if app.mode != .edit || app.review.tracking { return error(tr(.visual_edit_source)) }
	}
	if app.id != '' { app.capture_view() }
	id, src := app.id, app.source
	at := app.source_caret()
	width := sheet_layout(app.paper_options, 0).print_width
	if key == 'brush' {
		if app.paint_design != none {
			app.paint_design = none
		} else {
			if app.format_positions().len == 0 { return error(layout_message(zh)) }
			app.paint_design = ParagraphDesign{ ...app.effective_design(), name: '' }
		}
		ui.refresh()
		return
	}
	mut next, mut pos := src, at
	if key=='capture' {
		if app.format_positions().len==0 {return error(layout_message(zh))}
		catalog:=app.style_catalog()
		stored:=book_range(src)!
		book:=StyleBook{...stored.book,neutral:stored.start<0 || stored.book.neutral}
		rule:=captured_style(catalog,app.effective_design(),zh)
		next,pos=write_book(src,at,book.with_rule(rule,'')!,'','')!
	}else if create || key == 'cover' {
		if create && window.documents.len >= desktop_tab_limit {
			return error(tr(.document_tab_limit))
		}
		old := if create { CoverRange{} } else { cover_range(src)! }
		theme := if create { 0 } else { book_range(src)!.book.theme }
		spec := if old.start >= 0 {
			CoverSpec{ ...old.spec, theme: theme }
		} else {
			CoverSpec{
				kind:  3
				theme: theme
				title: if zh {
					'文档标题'
				} else {
					'Document title'
				}
			}
		}
		raw := C.vmd_template_form(json2.encode(spec).str, create, old.start >= 0, zh)
		if isnil(raw) { return }
		if window.current().id != id || app.source != src { return error(tr(.review_changed)) }
		response := unsafe { cstring_to_vstring(raw) }
		if response == 'remove' {
			next, pos = update_cover(src, at, none)!
		} else {
			c := json2.decode[CoverSpec](response)!
			if create {
				source := template_source(c)!
				preview := build_preview(source)!
				window.new_tab()
				mut draft := window.current()
				draft.source = source
				draft.replace_preview(preview)
				draft.paged = true
				draft.sidebar_tab = .styles
				draft.sidebar_visible = true
				draft.set_source_caret(cover_range(source)!.end)
				window.restore_active()
				return
			}
			next, pos = update_cover(src, at, c)!
			book := book_range(next)!.book
			if c.theme != book.theme {
				next, pos = write_book(next, pos, StyleBook{ ...book, neutral:false, theme: c.theme }, '', '')!
			}
		}
	} else if key == 'check' {
		report := check_style_source(src, at, width, zh)!
		if report.issues.len == 0 {
			ui.alert(style_tab_title(), if zh {
				'未发现排版问题'
			} else {
				'No formatting issues found.'
			})
			return
		}
		mut labels := []string{}
		for f in report.issues {
			mark := if f.automatic {
				if zh { '可修复' } else { 'Fix' }
			} else {
				if zh { '手动' } else { 'Review' }
			}
			labels << '${src[..f.at].count('\n') + 1} · ${mark} · ${f.message}'
		}
		result := C.vmd_style_check(json2.encode(labels).str, report.issues.filter(it.automatic).len, zh)
		if window.current().id != id || app.source != src { return error(tr(.review_changed)) }
		if result == -2 {
			next, pos = report.source, report.caret
		} else {
			f := report.issues[result] or { return }
			app.visual.selection = VisualSelection{}
			app.set_source_caret(f.at)
			app.prepare_visual_editor()
			app.refresh_visual_at_scroll()
			app.restore_visual_selection()
			app.reveal_visual_caret()
			return
		}
	} else if key.starts_with('theme:') {
		book := book_range(src)!.book
		next, pos = write_book(src, at, StyleBook{ ...book, neutral:false, theme: key.all_after(':').int() }, '', '')!
	} else if key == 'clear' {
		app.apply_design(StyleCommand{ operation: 'clear' }, zh)!
		return
	} else {
		book := app.style_catalog()
		r := if key == 'new' {
			StyleRule{ design: ParagraphDesign{ ...app.effective_design(), name: '' } }
		} else {
			book.rules[key.all_after(':').int()] or { return }
		}
		name := r.design.name
		if key.starts_with('apply:') {
			if r.role.starts_with('h') {
				next, pos = app.set_heading_level(r.role[1..].int())!
				next, pos = refresh_fields(next, pos, '', zh)!
				if book_range(src)!.book.rule(name) == none {
					next, pos = write_book(next, pos, book, '', '')!
				}
			} else {
				app.apply_design(StyleCommand{ operation: 'apply', design: book.resolve(name)! }, zh)!
				return
			}
		} else if key == 'new' || key.starts_with('edit:') {
			mut list := [if name == '' { r.design } else { book.resolve(name)! }]
			for rule in book.rules {
				if rule.design.name != name { list << book.resolve(rule.design.name)! }
			}
			raw := C.vmd_paragraph_form(json2.encode(list).str, false, zh, json2.encode(r).str)
			if isnil(raw) { return }
			if window.current().id != id || app.source != src { return error(tr(.review_changed)) }
			rule := json2.decode[StyleRule](unsafe { cstring_to_vstring(raw) })!
			mut updated := book.with_rule(rule, name)!
			if name == '' && rule.parent == '' {
				updated = book_range(src)!.book.with_rule(rule, '')!
			}
			for entry in updated.rules {
				if !fits_style(updated.resolve(entry.design.name)!, width) {
					return error(layout_message(zh))
				}
			}
			next, pos = write_book(src, at, updated, name, rule.design.name)!
		}
	}
	if window.current().id != id || app.source != src { return error(tr(.review_changed)) }
	app.install_object_source(next, pos)!
	app.reveal_visual_caret()
	window.install_menus()
}


fn captured_style(catalog StyleBook,design ParagraphDesign,zh bool) StyleRule {
	base:=if zh {'自定义样式 '}else{'Custom Style '}
	mut number:=1
	for catalog.rules.any(it.design.name==base+number.str()) {number++}
	return StyleRule{design:ParagraphDesign{...design,name:base+number.str()}}
}
