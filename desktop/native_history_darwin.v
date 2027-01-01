module main

import os
import json2
import time
import ui
import rand

#include "@VMODROOT/desktop/native_history.h"

fn C.mdx_version_list(&char, int, int, bool) &char
fn C.mdx_version_review(&char, &char) &char
fn C.mdx_version_diff(&char, &char, bool) bool

struct VersionPick {
	action int
	index  int
	other  int
}

fn version_home(path string, doc string) string {
	return os.join_path(os.home_dir(), 'Library', 'Application Support', app_name, 'Versions', review_digest(os.real_path(path)), review_digest(doc))
}

fn version_digest(data []u8) string {
	return review_digest(data.bytestr())
}

fn version_file(dir string, digest string) !string {
	if digest.len != 64 || digest.bytes().any(!it.is_hex_digit()) {
		return error('无效的历史版本标识')
	}
	return os.join_path(dir, digest + '.mdocx')
}

fn version_read(dir string, e VersionEvent) !NativeBook {
	file := version_file(dir, e.digest)!
	if os.is_link(file) { return error('不能读取链接版本') }
	data, book := native_read(file)!
	if version_digest(data) != e.digest || (e.kind in ['分享', '回传'] && book.round_id != e.round_id) {
		return error('历史快照已变化，请检查本机版本库。')
	}
	return book
}

fn version_events(dir string) ![]VersionEvent {
	mut rows := []VersionEvent{}
	if !os.exists(dir) { return rows }
	for name in os.ls(dir)! {
		if !name.ends_with('.json') { continue }
		file := os.join_path(dir, name)
		if os.is_link(file) || os.file_size(file) > 65536 { return error('历史记录异常') }
		e := json2.decode[VersionEvent](os.read_file(file)!, strict: true)!
		version_file(dir, e.digest)!
		if e.round_id.len != 36 || !e.round_id.is_ascii() || e.kind !in ['分享', '回传', '合并前',
			'合并', '恢复前', '恢复'] {
			return error('版本元数据错误')
		}
		rows << e
	}
	rows.sort(a.stamp > b.stamp)
	return rows
}

// Events are immutable. Re-packing the same logical return need not create another event.
fn version_key(b NativeBook) string {
	mut assets := b.assets.keys()
	assets.sort()
	return review_digest(json2.encode([b.round_id, b.text, json2.encode(b.entries),
		json2.encode(b.layout), json2.encode(b.macros), assets.join(',')]))
}

fn version_add(dir string, kind string, round string, who string, source string, data []u8) !VersionEvent {
	book := native_decode(data)!
	digest := version_digest(data)
	if round.len != 36 || !round.is_ascii() || (kind in ['分享', '回传'] && book.round_id != round) {
		return error('版本轮次不匹配')
	}
	os.mkdir_all(dir, mode: 0o700)!
	file := version_file(dir, digest)!
	if !os.exists(file) { create_new_desktop_document(file, data.bytestr())! }
	if os.is_link(file) || os.file_size(file) != u64(data.len) || version_digest(os.read_bytes(file)!) != digest {
		return error('无法验证历史快照')
	}
	e := VersionEvent{kind, round, who, digest, source, time.now().unix_milli(), '${book.text.runes().len} 字符   ·   ${book.assets.len} 张图片   ·   ${book.entries.len} 条审阅记录'}
	key := if kind == '回传' {
		source
	} else if kind == '分享' {
		review_digest(round)
	} else {
		rand.uuid_v4()
	}
	if kind == '回传' && source != version_key(book) { return error('回传内容不匹配') }
	create_new_desktop_document(os.join_path(dir, key + '.json'), json2.encode(e))!
	return e
}

fn version_author(base NativeBook, remote NativeBook) !string {
	before := native_records(base.entries)!
	mut names := []string{}
	for e in remote.entries {
		b := before[e.id]
		for vote in e.ai_votes {
   if vote !in b.ai_votes && vote.who != '' && vote.who !in names { names << vote.who }
  }
  if b.id == '' && e.author != '' && e.author !in names { names << e.author }
		for r in e.replies {
			if r !in b.replies && r.author != '' && r.author !in names { names << r.author }
		}
	}
	letters := names.join('、').runes()
	return if letters.len > 120 { letters[..120].string() } else { letters.string() }
}

fn version_base(path string, doc string, round string, rows []VersionEvent) !NativeBook {
	if round.len != 36 || !round.is_ascii() {
		return error('请选择带有分享轮次的回传稿。')
	}
	for e in rows {
		if e.kind == '分享' && e.round_id == round {
			return version_read(version_home(path, doc), e)!
		}
	}
	// Pre-history shares never had a document identifier.
	if doc == '' {
		_, book := native_read(native_base_path(path, round)!) or { return error('找不到本原稿的分享基线。') }
		if book.round_id == round { return book }
	}
	return error('此回传稿与当前原稿不匹配，未写入。')
}

fn version_title(e VersionEvent) string {
	return e.kind + ' · ' + e.who + ' · ' + time.unix_milli(e.stamp).local().format_ss()
}

fn version_diff(a NativeBook, b NativeBook) !string {
	mut lines := []string{}
	for item in native_text_items(a, a, b)! {
		lines << '第 ${item.row.line} 行 · ${item.row.label}\n− ' + item.row.local.trim_right('\n') + '\n+ ' + item.row.remote.trim_right('\n')
	}
	if a.layout != b.layout {
		lines << '页面设置\n− ' + native_layout_label(a.layout) + '\n+ ' + native_layout_label(b.layout)
	}
	left, right := native_records(a.entries)!, native_records(b.entries)!
	for e in a.entries {
		if e.id !in right { lines << '移除审阅\n− ' + native_review_label(e) }
	}
	for e in b.entries {
		prev := left[e.id]
		if native_content(e) != native_content(prev) {
			lines << '审阅记录\n− ' + native_review_label(prev) + '\n+ ' + native_review_label(e)
		}
	}
	if a.macros != b.macros { lines << '文档宏不同，恢复时沿用当前宏。' }
	return if lines.len == 0 {
		'正文、页面和审阅内容一致。'
	} else {
		lines.join('\n\n')
	}
}

fn version_record_saved(dir string, path string, kind string, origin VersionEvent, after DecisionPoint, layout NativeLayout) ! {
	data, book := native_read(path)!
	if book.text != after.text || book.entries != after.entries || book.layout != layout {
		return error(tr(.review_changed))
	}
	version_add(dir, kind, origin.round_id, origin.who, origin.source, data)!
}

fn (mut window DesktopWindow) native_history() ! {
	mut app := window.current()
	if !native_path(app.path) || visual_has_marked_text() || app.review.draft != none || app.visual.pending_lines > 0 || app.review.tracking {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	if app.dirty() { return error(tr(.review_save_first)) }
	path, file, id := app.path, app.original, app.id
	raw, current := native_read(path)!
	if !find_project_history(path,current.history_id)! {return}
	dir := version_home(path, current.history_id)
	rows := version_events(dir)!
	if rows.len == 0 {
		ui.alert('版本历史', '暂无历史记录。通过「文件 → 分享与审阅 → 分享审阅副本」创建第一轮分享，或导入旧版回传稿。')
		return
	}
	before := DecisionPoint{ text: current.text, entries: current.entries }
	snapshot := decision_snapshot(window.review_store, path, file, before)!
	mut selected := 0
	mut reference := -1
	for {
		response := C.mdx_version_list(json2.encode(rows).str, selected, reference, !app.read_only)
		if isnil(response) { return }
		pick := json2.decode[VersionPick](unsafe { cstring_to_vstring(response) })!
		selected = pick.index
		reference = pick.other
		e := rows[selected] or { return error('请选择历史版本') }
		target := version_read(dir, e)!
		if pick.action == 2 && e.kind == '回传' && !app.read_only {
			if window.current().id != id || app.path != path { return error(tr(.review_changed)) }
			window.compare_native(version_file(dir, e.digest)!)!
			return
		}
		restore := pick.action == 3
		mut ref := current
		mut title := '当前稿'
		if !restore && pick.other >= 0 {
			other := rows[pick.other] or { return error('无效参照版本') }
			ref = version_read(dir, other)!
			title = version_title(other)
		}
		diff := version_diff(ref, target)!
		confirmed := C.mdx_version_diff((title + ' → ' + version_title(e)).str, diff.str, restore)
		if !restore || !confirmed { continue }
		if window.current().id != id || app.read_only || app.review.tracking || app.review.draft != none || app.source != before.text || app.package_layout() != current.layout || app.path != path || app.dirty() {
			return error(tr(.review_changed))
		}
		after := DecisionPoint{ text: target.text, entries: target.entries }
		if after == before && target.layout == current.layout {
			ui.alert('版本恢复', '当前稿与此版本一致。')
			return
		}
		for url in build_preview(target.text)!.image_urls {
			bytes := target.assets[url] or { return error('历史版本缺少图片：' + url) }
			cache_native_asset(path, url, bytes)!
		}
		version_add(dir, '恢复前', e.round_id, e.who, e.digest, raw)!
		window.apply_decision(mut app, 'native-restore', '', path, file, before, snapshot, after, NativeTransition{current.layout, target.layout, version_digest(raw)})!
		version_record_saved(dir, path, '恢复', VersionEvent{ ...e, source: e.digest }, after, target.layout) or { return error('已恢复并保存，但未能记录恢复事件：' + err.msg()) }
		window.show_review_tab(mut app)
		return
	}
}
