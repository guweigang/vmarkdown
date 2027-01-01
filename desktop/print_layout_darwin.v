module main

import math
import ui

#flag darwin -framework PDFKit
#flag darwin -lz
#flag darwin -framework CoreText
#include "@VMODROOT/desktop/print_panel_darwin.h"

fn C.vmd_family_index(&char) int
fn C.vmd_families() &char
fn C.vmd_paper_begin(voidptr, int, int, f64)
fn C.vmd_writer_option(voidptr, int) &char
fn C.vmd_print_fields(voidptr, &char, &char, &char)
fn C.vmd_bookmark(voidptr, &char, int, int, f64, f64)
fn C.vmd_internal_link(voidptr, &char, f64, f64, f64, f64)
fn C.vmd_pdf_target(voidptr, &char, f64, f64)
fn C.vmd_paper_end(voidptr)
fn C.mdx_plot_context(voidptr) voidptr
fn C.vmd_paper_draw(voidptr, int, int, &char, f64, f64, f64, f64, f64, int)
fn C.vmd_insert_break(voidptr, &char) bool
fn C.vmd_show_paper(voidptr, voidptr, voidptr, &char, &char, &char, bool, bool, bool) &char
fn C.vmd_page_model(voidptr, &char, int, &char)
fn C.vmd_page_run(voidptr, int, int, int, f64, f64, f64, f64, f64, int)
fn C.vmd_page_boundary(voidptr, int, int, f64)

fn paper_modify(raw voidptr, start int, length int, value &char, command int) int {
	mut session := unsafe { &PaperSession(raw) }
	text := unsafe { cstring_to_vstring(value) }
	return session.change(start, length, text, command) or { -1 }
}

fn draw_paper(snapshot voidptr, writer voidptr, width f64, height f64) bool {
	session := unsafe { &PaperSession(snapshot) }
	paper := session.paper
	accent:=if book:=rendered_book(paper.doc.source) {if book.neutral {0x18589b}else{int(book.accent(false))}}else{0x18589b}
	offsets := paper_offsets(paper.doc.text)
	model := paper.doc.text.replace(paper.marker, '\x0c')
	C.vmd_page_model(writer, model.str, offsets[session.rendered_at(session.draft.caret)], session.pad.str)
	flow := publication_flow(paper.layout(width, height), height, paper.marker, !session.allow_orphans, paper.anchors, ...paper.figure_captions)
	mut pages := flow.pages.clone()
	options := SheetOptions{
		header:  unsafe { cstring_to_vstring(C.vmd_writer_option(writer, 0)) }
		footer:  unsafe { cstring_to_vstring(C.vmd_writer_option(writer, 1)) }
		initial: unsafe { cstring_to_vstring(C.vmd_writer_option(writer, 2)) }
	}
	sheet := SheetLayout{ options: options, sections: page_sections(pages, paper.sections) }
	mut anchors := paper.anchors.clone()
	mut offsets_by_heading := map[int]string{}
	for h in plugin_headings(paper.headings) { offsets_by_heading[h.offset] = '#' + h.anchor }
	for i, h in paper.headings {
		anchors['bookmark:${i}'] = h.range
		if key := offsets_by_heading[h.source_offset] { anchors[key] = h.range }
	}
	targets := page_targets(flow.layout, pages, anchors)
	layout := fill_page_fields(flow.layout, sheet, targets)
	for i, h in paper.headings {
		if t := targets['bookmark:${i}'] {
			C.vmd_bookmark(writer, h.label.str, h.level, t.page, t.x, t.y)
		}
	}
	for i in flow.layout.items.len .. layout.items.len {
		page_index := sheet_index(pages, layout.items[i].frame.y)
		pages[page_index].items << i
	}
	if pages.len == 0 || pages.len > 10000 || layout.items.filter(it.kind == .text && it.text == paper.marker).len != paper.breaks {
		return false
	}
	mut destinations := map[int][]string{}
	for name, target in targets {
		if !name.starts_with('bookmark:') { destinations[target.page] << name }
	}
	mut boundary := 0
	for item in layout.items {
		if item.kind == .text && item.text == paper.marker {
			for boundary + 1 < pages.len && pages[boundary].end < layout.lines[item.line].frame.y {
				boundary++
			}
			C.vmd_page_boundary(writer, boundary, offsets[item.rendered_start], pages[boundary].end - pages[boundary].start)
		}
	}
	for index, page in pages {
		header, footer := sheet.page_fields(index)
		C.vmd_print_fields(writer, header.str, footer.str, sheet.page_label(index).str)
		C.vmd_paper_begin(writer, index, pages.len, page.end - page.start)
		for name in destinations[index] {
			t := targets[name]
			C.vmd_pdf_target(writer, name.str, t.x, t.y)
		}
		for i in page.items {
			item := layout.items[i]
			frame := item.frame
			mut x := if item.kind == .text { item.text_x } else { frame.x }
			mut scale := 1.0
			if item.container >= 0 {
				container := layout.items[item.container]
				if container.content_width > container.frame.width {
					scale = container.frame.width / container.content_width
					x = container.frame.x + (x - container.frame.x) * scale
				}
			}
			y := frame.y - page.start
			w := frame.width * scale
			if url := paper.doc.links[item.link] {
				name := publication_target(url)
				if name in targets {
					C.vmd_internal_link(writer, name.str, x, y, w, frame.height)
				}
			}
			match item.kind {
				.text {
					line := layout.lines[item.line] or { continue }
					family := C.vmd_family_index(item.family.str)
					mut flags := (if family > 0 && !item.mono {family*256}else{0}) + int(item.bold) + 2 * int(item.mono) + 4 * int(item.italic) + 8 * int(item.underline) + 16 * int(item.strike)
					if !item.underline && paper.underline.any(it.start < item.rendered_end && it.end > item.rendered_start) {
						flags += 8
					}
					color := if item.ink != 0 && !item.mono {int(item.ink)} else if item.role == .link {
						accent
					} else if item.role == .muted {
						0x546277
					} else {
						0x161c27
					}
					run_width := if item.advance > 0 { item.advance * scale } else { w }
					if item.rendered_start >= 0 && item.rendered_end <= paper.doc.text.len && item.rendered_start < item.rendered_end {
						C.vmd_page_run(writer, index, offsets[item.rendered_start], offsets[item.rendered_end], x, line.frame.y - page.start, math.min(run_width, width - x), line.frame.height, item.size, flags)
					}
					C.vmd_paper_draw(writer, 0, color, item.text.str, x, line.baseline - page.start, math.min(run_width, width - x), 0, item.size, flags)
				}
				.fill {
					if item.grid_hidden {continue}
					color := if item.grid_color!=0 {int(item.grid_color)}else{match item.role {
						.table_header { 0xe5ebf3 }
						.code_background, .table_stripe, .code { 0xf2f5f8 }
						.background { 0xffffff }
						.border, .code_border { 0xc5ced9 }
						.quote_bar { 0x8294ac }
						else { 0x384557 }
					}}
					C.vmd_paper_draw(writer, 1, color, c'', x, y, w, frame.height, 0, 0)
				}
				.plugin {
					if card := paper.cards[item.block] {
						if card.typ=='composition' {
							for m in component_canvas(card,w,false).marks {
								if m.size<0 {
									$if swift_charts ? {
										C.mdx_swift_plot(m.text.str,m.w,m.h,C.mdx_plot_context(writer),x+m.x,y+m.y)
									}
								} else if m.text=='' {
									C.vmd_paper_draw(writer,1,int(m.color),c'',x+m.x,y+m.y,m.w,m.h,0,0)
								} else {
									C.vmd_paper_draw(writer,0,int(m.color),m.text.str,x+m.x,y+m.y+m.size+2,m.w,0,m.size,int(m.bold))
								}
							}
							continue
						}
						accent_color := int(card_color(card,false))
						C.vmd_paper_draw(writer, 1, 0xf4f6fa, c'', x, y, w, frame.height, 0, 0)
						C.vmd_paper_draw(writer, 1, accent_color, c'', x, y, 3, frame.height, 0, 0)
						for j, row in card_lines(card,w) {
							ink := if row.bold { accent_color } else { 0x161c27 }
							C.vmd_paper_draw(writer,0,ink,row.text.str,x+14,y+26+22*j,w-26,0,14,int(row.bold))
						}
					} else if diagram := paper.diagrams[item.block] {
						dw := math.min(w, diagram.width)
						C.vmd_paper_draw(writer, 2, 0, diagram.path.str, x + (w - dw) / 2, y, dw, frame.height, 0, 0)
					}
				}
				.image {
					C.vmd_paper_draw(writer, 2, 0, item.path.str, x, y, w, frame.height, 0, 0)
					if item.path == '' && item.alt != '' {
						C.vmd_paper_draw(writer, 0, 0x516074, item.alt.str, x, y + frame.height / 2 + 15, w, 0, 9, 0)
					}
				}
				.check {
					C.vmd_paper_draw(writer, 3, 0, c'', x, y, w, frame.height, 0, int(item.checked))
				}
				else {}
			}
		}
		C.vmd_paper_end(writer)
	}
	return true
}

fn (mut window DesktopWindow) page_action(action string) ! {
	mut app := window.current()
	if app.id == '' || studio_is_key() || window.about_open || window.settings_open || visual_has_marked_text() {
		return
	}
	if !app.permits_document_action(action) { return }
	if app.visual.pending_lines > 0 { return error(tr(.visual_edit_source)) }
	if action == 'paper:docx' {
		window.export_word_copy(app) or { ui.alert('Word', err.msg()) }
		return
	}
	app.capture_view()
	if action in ['paper:toggle', 'paper:spread', 'paper:widows'] || action.starts_with('paper:zoom:') {
		window.change_sheet_view(action)
		return
	}
	if action in ['paper:ruler', 'paper:paragraph', 'paper:styles', 'paper:remove-section'] {
		window.professional_action(action)!
		return
	}
	if action in ['paper:break', 'paper:section'] {
		if app.review.tracking || app.mode == .preview || !app.editor_selection.collapsed() || app.visual.selection.range() != none {
			return error(tr(.break_position))
		}
		mut at := app.source_caret()
		// Keep the paragraph's metadata together with its text.
		if app.mode == .edit && at == markdown_line_start(app.source, at) {
			if note := design_at(app.source, format_notes(app.source), at) { at = note.start }
		}
		plain := page_break_insertion(app.source, at) or { return error(tr(.break_position)) }
		add := if action == 'paper:section' {
			plain.replace(page_break_marker, SectionDesign{}.comment())
		} else {
			plain
		}
		if app.mode == .source {
			view := native_text_view(app.editor_text_id()) or { return error(tr(.break_position)) }
			if !C.vmd_insert_break(view, add.str) { return error(tr(.break_position)) }
		} else {
			source := app.source[..at] + add + app.source[at..]
			next := at + add.len
			if at == visual_table_line_end(app.source, at) {
				if !app.open_visual_blank(source, next, -1) { return error(tr(.break_position)) }
				app.table_menu = none
				app.slash_menu = none
				app.snippet = none
				app.refresh_visual_at_scroll()
				app.sync_visual_editor_text()
				app.restore_visual_selection()
			} else {
				app.install_object_source(source, next)!
			}
			app.reveal_visual_caret()
			if action == 'paper:section' { window.install_menus() }
		}
		return
	}
	if !app.read_only { app.update_doc_fields(window.preferences.chinese())! }
	before := app.source
	id := app.id
	path := app.path
	app.prepare_block_output(window.preferences.chinese())!
	mut session := app.paper_session()!
	key := app.sheet_key()
	saved := C.vmd_show_paper(voidptr(&session), voidptr(draw_paper), voidptr(paper_modify), app.title().str, key.str, app.paper_options.str, window.preferences.chinese(), app.review.tracking || app.read_only, action == 'paper:preview')
	if window.current().id != id || path != app.path || before != app.source {
		return error(tr(.review_changed))
	}
	result := session.clean()
	if !app.review.tracking && !app.read_only && result.text != app.source {
		app.switch_mode(.edit)
		if app.mode != .edit || before != app.source { return error(tr(.review_changed)) }
		app.install_object_source(result.text, result.caret)!
		app.reveal_visual_caret()
	}
	if !isnil(saved) {
		app.paper_options = unsafe { cstring_to_vstring(saved) }
		app.store_native_layout()!
		if app.paged && app.mode != .source {
			app.set_sheet_view(true)
		} else if app.paged {
			app.reader_layout = none
			app.blank_reader_layout = none
		}
	}
}
