module main

import json2
import ui

#include "@VMODROOT/desktop/review_proof_darwin.h"

fn C.vmd_review_popup(&char, int, int, int) int
fn C.vmd_review_proof(&char, bool, bool)

fn (mut window DesktopWindow) review_options(mut app Desktop, action string) ! {
	zh := window.preferences.chinese()
	if action == 'review:filter' {
		mut authors := []string{}
		for entry in app.review.entries {
			if entry.author != '' && entry.author !in authors { authors << entry.author }
		}
		authors.sort()
		mut labels := if zh {
			['清除筛选', '所有状态', '待处理', '已完成', '所有作者']
		} else {
			['Clear filters', 'Any status', 'Open', 'Done', 'All authors']
		}
		labels << authors
		if app.review.section == .revisions {
			labels << if zh { '仅 AI 建议' } else { 'AI suggestions only' }
		}
		data := json2.encode(labels)
		choice := C.vmd_review_popup(data.str, 1 + int(app.review.filter), if app.review.ai_only {
			5 + authors.len
		} else {
			5 + authors.index(app.review.author_filter)
		}, 4)
		if choice < 0 { return }
		if choice >= 4 { app.review.ai_only = false }
		match choice {
			0 { app.review.clear_filters() }
			1 { app.review.filter = .all }
			2 { app.review.filter = .open }
			3 { app.review.filter = .done }
			4 { app.review.author_filter = '' }
			else {
				if choice == 5 + authors.len {
					app.review.ai_only = true
					app.review.author_filter = ''
				} else {
					app.review.author_filter = authors[choice - 5] or { return }
				}
			}
		}
		ui.scroll_to_offset(review_scroll_id, 0)
		ui.refresh()
		return
	}
	mut command := action
	if action == 'review:display' {
		data := json2.encode([tr(.review_all_markup), tr(.review_simple), tr(.review_original),
			tr(.review_final)])
		index := C.vmd_review_popup(data.str, if app.review.simple { 1 } else { 0 }, -1, 2)
		command = ['review:all', 'review:simple', 'review:original', 'review:final'][index] or { return }
	}
	if command in ['review:simple', 'review:all'] {
		app.review.simple = command == 'review:simple'
		app.review.target = none
		window.install_menus()
		ui.refresh()
		return
	}
	app.capture_view()
	if app.dirty() || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return error(tr(.review_save_first))
	}
	base := app.original.text
	disk := read_desktop_document(app.path)!
	snapshot := window.review_store.load(app.path)!
	if disk.text != base || snapshot.entries != app.review.entries || snapshot.entries.any(it.state == .applying) {
		return error(tr(.review_changed))
	}
	proof := review_proof(base, snapshot.entries)
	original := build_preview(base)!
	final_doc := build_preview(proof.text)!
	mut skipped := []string{}
	for item in proof.omitted {
		skipped << item.author + '  ·  ' + item.anchor.exact + ' → ' + item.replacement
	}
	data := json2.encode([original.doc.text, final_doc.doc.text, base, proof.text, skipped.join('\n'),
		skipped.len.str()])
	C.vmd_review_proof(data.str, command == 'review:final', zh)
}
