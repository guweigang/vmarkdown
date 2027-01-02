module main

import os
import rand
import json2
import ui

#include "@VMODROOT/desktop/mdocx.h"

#flag darwin -framework UniformTypeIdentifiers
fn C.mdx_default_editor(bool,bool)
fn C.mdx_native_save(&char, &char, int, int, int, bool, bool, &char) &char

struct NativeChoice {
	path    string
	indices []int
}

fn (mut window DesktopWindow) save_native_copy(share bool) ! {
	mut app := window.current()
	if app.id == '' || app.review.tracking || visual_has_marked_text() || app.review.draft != none {
		return error(tr(.review_save_first))
	}
	if !share && window.documents.len >= desktop_tab_limit { return error(tr(.document_tab_limit)) }
	app.capture_view()
	if app.visual.pending_lines > 0 { return error(tr(.review_save_first)) }
	path, id, src := app.path, app.id, app.source
	if share && (!native_path(path) || app.dirty()) { return error(tr(.review_save_first)) }
	mut entries := []ReviewEntry{}
	if path != '' {
		snapshot := window.review_store.load(path)!
		if snapshot.staged || snapshot.entries.any(it.state == .applying) {
			return error(tr(.review_conflict))
		}
		entries = snapshot.entries.clone()
	}
	mut layout := app.package_layout()
	if layout.paper == '' && !native_path(path) {
		paper := C.vmd_main_paper(app.sheet_key().str, c'', 0, window.preferences.chinese())
		if !isnil(paper) { layout = NativeLayout{unsafe { cstring_to_vstring(paper) }, app.paged} }
	}
	mut macros := app.native_macros.clone()
	zh := window.preferences.chinese()
	document_prefix := if zh { '文档 · ' } else { 'Document · ' }
	mut names := macros.map(document_prefix + it.name)
	shelf, _ := read_shelf(shelf_path())!
	for item in shelf.templates {
		macros << item
		names << (if zh { '个人 · ' } else { 'Personal · ' }) + item.name
	}
	for item in macro_templates(window.preferences.chinese()) {
		macros << PersonalMacro{item.key, item.name, MacroPlan{ version: visual_plan_version(item.steps), steps: item.steps, message: tr(.macro_empty) }}
		names << (if zh { '内置 · ' } else { 'Built-in · ' }) + item.name
	}
	suffix := if share {
		if zh { '-审阅.mdocx' } else { '-Review.mdocx' }
	} else if native_path(path) {
		if zh { '-副本.mdocx' } else { '-Copy.mdocx' }
	} else { '.mdocx' }
	filename := app.title().all_before_last('.') + suffix
	title := app.delivery_item(if share { 'native-share' } else { 'native-save' }, zh).title.trim_right('…')
	raw := C.mdx_native_save(filename.str, json2.encode(names).str, app.native_macros.len, entries.len, image_reference_count(app.preview.doc.root), share, zh, title.str)
	if isnil(raw) { return }
	answer := json2.decode[NativeChoice](unsafe { cstring_to_vstring(raw) })!
	dest := if native_path(answer.path) { answer.path } else { answer.path + '.mdocx' }
	if os.exists(dest) || os.is_link(dest) || window.documents.any(it.path == dest) {
		return error(if zh { '请使用新的文档名称，避免覆盖现有文件。' } else { 'Choose a new name to avoid overwriting an existing document.' })
	}
	if window.current().id != id || app.source != src || app.path != path || (path != '' && window.review_store.load(path)!.entries != entries) {
		return error(tr(.review_changed))
	}
	mut selected := []PersonalMacro{}
	for i in answer.indices { selected << macros[i] or { return error('宏选择无效') } }
	if share {
		_,original := native_read(path)!
		if original.text != src || original.entries != entries || original.layout != layout || original.macros != app.native_macros {return error(tr(.review_changed))}
	}
	mut book := package_native(src, path, layout, entries, selected)!
	if !share && window.open_text_bytes() + book.text.len > desktop_open_text_bytes {
		return error(tr(.document_buffer_limit))
	}
	if share { book.round_id = rand.uuid_v4() } else { book.history_id = rand.uuid_v4() }
	data := book.encode()!
	native_decode(data)!
	if share {
		original_bytes,mut current:=native_read(path)!
		if current.text!=src || current.layout!=layout || current.entries!=entries || current.macros!=app.native_macros {return error(tr(.review_changed))}
		if current.history_id=='' {
			if app.read_only {return error('首次分享需要写入文档标识，请先解除只读。')}
			current.history_id=rand.uuid_v4()
			current.publish(path,original_bytes)!
			app.history_key=current.history_id
		}
		if !find_project_history(path,current.history_id)! {return}
	dir:=version_home(path,current.history_id)
		version_add(dir,'分享',book.round_id,os.file_name(dest),'',data)!
		create_new_desktop_document(dest,data.bytestr()) or { os.rm(os.join_path(dir,review_digest(book.round_id)+'.json')) or {} return err }
		ui.alert('MarkDocX','审阅副本已保存到 '+dest+'。请发送给对方，直接编辑保存后发回。在当前原稿的「文件 → 分享与审阅」中选择「比较并合并原生回传稿…」。')
		return
	}
	create_new_desktop_document(dest, data.bytestr())!
	window.open_tab(dest)!
	window.restore_active()
	ui.refresh()
}

fn C.mdx_watch_native_files(fn (&char))

fn open_native_event(raw &char) {
	path := unsafe { cstring_to_vstring(raw) }
	mut window := unsafe { desktop }
	mut app := window.current()
	if visual_has_marked_text() { return }
	app.capture_view()
	window.open_tab(path) or {
		ui.alert('MarkDocX', err.msg())
		return
	}
	window.restore_active()
	ui.refresh()
}

fn markdown_export_item(zh bool, enabled bool) ui.MenuItem {
 return ui.MenuItem{id:'markdown-export',title:if zh {'导出 Markdown 副本…'}else{'Export Markdown Copy…'},enabled:enabled}
}
