module main

import os
import ui
import json2

fn native_base_path(path string, id string) !string {
	if id.len != 36 {
		return error('缺少分享标识，请选择通过「分享审阅副本」创建的回传文件。')
	}
	return os.join_path(os.home_dir(), 'Library', 'Application Support', app_name, 'Review Copies', review_digest(os.real_path(path)), review_digest(id) + '.mdocx')
}

// Keep every byte including line terminators, empty paragraphs and metadata.
fn native_lines(s string) []ReturnLine {
	mut lines := []ReturnLine{}
	mut start := 0
	for i, c in s {
		if c == 10 {
			lines << ReturnLine{s[start..i + 1], start, lines.len + 1}
			start = i + 1
		}
	}
	if start < s.len { lines << ReturnLine{s[start..], start, lines.len + 1} }
	return lines
}

struct NativePatch {
	start    int
	end      int
	value    string
	incoming bool
}

fn native_changes(base string, other string, incoming bool) ![]NativePatch {
	if base == other { return []NativePatch{} }
	a, b := native_lines(base), native_lines(other)
	mut changes := []NativePatch{}
	mut x, y := 0, 0
	for p in return_pairs(a, b)! {
		if p.a < 0 || p.b < 0 { continue }
		l, r := a[p.a], b[p.b]
		if x != l.at || y != r.at { changes << NativePatch{x, l.at, other[y..r.at], incoming} }
		x = l.at + l.text.len
		y = r.at + r.text.len
		if l.text != r.text { changes << NativePatch{l.at, x, r.text, incoming} }
	}
	if x < base.len || y < other.len { changes << NativePatch{x, base.len, other[y..], incoming} }
	return changes
}

struct NativeItem {
	row    ReturnPreview
	start  int
	end    int
	review ReviewEntry
	layout bool
}

fn native_piece(base string, start int, end int, edits []NativePatch, incoming bool) string {
	mut s := ''
	mut pos := start
	for e in edits {
		if e.incoming != incoming { continue }
		s += base[pos..e.start] + e.value
		pos = e.end
	}
	return s + base[pos..end]
}

fn native_thumb(book NativeBook, s string) string {
	if !s.contains('assets/') { return '' }
	for name, data in book.assets {
		if s.contains(name) { return object_thumb(data) }
	}
	return ''
}

fn native_text_items(base NativeBook, local NativeBook, remote NativeBook) ![]NativeItem {
	mut patches := native_changes(base.text, local.text, false)!
	patches << native_changes(base.text, remote.text, true)!
	patches.sort(a.start < b.start)
	mut items := []NativeItem{}
	mut shift := 0
	mut i := 0
	for i < patches.len {
		first := i
		start := patches[i].start
		mut end := patches[i].end
		i++
		for i < patches.len && (patches[i].start < end || patches[i].start == start) {
			if patches[i].end > end { end = patches[i].end }
			i++
		}
		prev := base.text[start..end]
		l := native_piece(base.text, start, end, patches[first..i], false)
		r := native_piece(base.text, start, end, patches[first..i], true)
		at := start + shift
		shift += l.len - prev.len
		if r == prev || r == l { continue }
		if at < 0 || at + l.len > local.text.len || local.text[at..at + l.len] != l {
			return error(tr(.review_conflict))
		}
		conflict := l != prev
		pic := r.contains('assets/') || l.contains('assets/')
		structured := pic || [l, r].any(it.contains('|') || it.contains('<!--') || it.contains('![') || it.contains('<img'))
		label := if pic {
			'图片'
		} else if structured {
			'表格 / 格式'
		} else if r == '' {
			'删除'
		} else if l == '' {
			'新增'
		} else {
			'正文'
		}
		pics := if pic {
			[native_thumb(base, prev), native_thumb(local, l), native_thumb(remote, r)]
		} else {
			[]string{}
		}
		row := ReturnPreview{pics, local.text[..at].count('\n') + 1, label, prev, l, r, conflict, !conflict && !structured && r.trim_space() != ''}
		items << NativeItem{ row: row, start: at, end: at + l.len }
	}
	return items
}

fn native_records(entries []ReviewEntry) !map[string]ReviewEntry {
	mut result := map[string]ReviewEntry{}
	for e in entries {
		if e.id == '' || e.id in result { return error('审阅记录缺少唯一标识') }
		result[e.id] = e
	}
	return result
}

fn native_content(e ReviewEntry) ReviewEntry {
	return ReviewEntry{ ...e, anchor: ReviewAnchor{ exact: e.anchor.exact } }
}

fn native_review_label(e ReviewEntry) string {
	if e.id == '' { return '' }
	state := match e.state {
		.pending { '待处理' }
		.applying { '应用中' }
		.accepted {
			if e.kind == .comment { '已解决' } else { '已接受' }
		}
		.rejected { '已拒绝' }
	}
	mut lines := ['${e.author} · ${state}  「${e.anchor.exact}」',
		if e.kind == .replacement { '→ ' + e.replacement } else { e.message }]
	if e.ai_group!='' {lines<<e.message;lines<<e.opinions(true)}
 for reply in e.replies { lines << reply.author + ' · ' + reply.text }
	return lines.join('\n')
}

fn native_thread(b ReviewEntry, l ReviewEntry, r ReviewEntry) ?ReviewEntry {
	if b.id == '' || b.kind != .comment || l.replies.len < b.replies.len || r.replies.len < b.replies.len || l.replies[..b.replies.len] != b.replies || r.replies[..b.replies.len] != b.replies {
		return none
	}
	if native_content(ReviewEntry{ ...l, replies: b.replies }) != native_content(b) || native_content(ReviewEntry{ ...r, replies: b.replies }) != native_content(b) {
		return none
	}
	mut replies := l.replies.clone()
	for reply in r.replies[b.replies.len..] {
		if reply in replies { continue }
		if replies.any(it.id == reply.id) { return none }
		replies << reply
	}
	return ReviewEntry{ ...r, replies: replies }
}

fn native_layout_label(layout NativeLayout) string {
	mode := if layout.paged { '分页' } else { '连续' }
	if layout.paper == '' { return mode + ' · 默认页面' }
	settings := json2.decode[SheetOptions](layout.paper) or { return mode + '\n' + layout.paper }
	return mode + ' · 页眉 ' + settings.header + ' · 页脚 ' + settings.footer + '\n页边距 ' + settings.margins.join(' / ') + ' mm\n' + layout.paper
}

fn native_items(base NativeBook, local NativeBook, remote NativeBook) ![]NativeItem {
	if base.round_id == '' || base.round_id != remote.round_id {
		return error('回传轮次不匹配')
	}
	mut items := native_text_items(base, local, remote)!
	bm, lm := native_records(base.entries)!, native_records(local.entries)!
	native_records(remote.entries)!
	for entry in remote.entries {
		b, l := bm[entry.id], lm[entry.id]
		if native_content(entry) == native_content(b) || native_content(entry) == native_content(l) {
			continue
		}
		mut r := entry
		mut conflict := native_content(l) != native_content(b)
		if b.ai_group!='' || entry.ai_group!='' || l.ai_group!='' {
   r,conflict=merge_votes(b,l,entry,base.round_id)!
   if r==l {continue}
  }else if merged := native_thread(b, l, entry) {
			if native_content(merged) == native_content(l) { continue }
			r = merged
			conflict = false
		}
		line := if rg := entry.anchor.locate(remote.text) {
			remote.text[..rg.start].count('\n') + 1
		} else {
			0
		}
		label := if r.ai_group!='' {if r.divided() {'AI · 意见分歧'}else{'AI · 审阅意见'}}else if r.kind == .replacement {
			'修订'
		} else if r.kind == .comment {
			'批注'
		} else {
			'标记'
		}
		row := ReturnPreview{[], line, label + ' · ' + r.author, native_review_label(b), native_review_label(l), native_review_label(r), conflict, !conflict && r.state == .pending}
		items << NativeItem{ row: row, review: r }
	}
	if remote.layout != base.layout && remote.layout != local.layout {
		items << NativeItem{ layout: true, row: ReturnPreview{[], 1, '页面设置', native_layout_label(base.layout), native_layout_label(local.layout), native_layout_label(remote.layout), local.layout != base.layout, false} }
	}
	return items
}

// Rebase only unchanged spans. Never jump to a matching quote elsewhere.
fn native_rebase(anchor ReviewAnchor, src string, dst string, changes []NativePatch) !ReviewAnchor {
	r := anchor.locate(src) or { return error('审阅原文无法定位：' + anchor.exact) }
	mut shift := 0
	for p in changes {
		old := src[p.start..p.end]
		mut a, b := 0, 0
		for a < old.len && a < p.value.len && old[a] == p.value[a] { a++ }
		for b < old.len - a && b < p.value.len - a && old[old.len - b - 1] == p.value[p.value.len - b - 1] {
			b++
		}
		if p.end - b <= r.start {
			shift += p.value.len - old.len
		} else if p.start + a < r.end {
			return error('审阅内容与所选正文冲突，请核对相关修改：' + anchor.exact)
		}
	}
	result := make_review_anchor(dst, ui.TextViewRange{ start: r.start + shift, end: r.end + shift })!
	if result.exact != anchor.exact { return error(tr(.review_conflict)) }
	return result
}

// Plain editor saves can leave the original anchor context in the package.
// Only recover an unchanged anchor from this exact sharing baseline.
fn native_aligned(base NativeBook, book NativeBook) !NativeBook {
	mut entries := book.entries.clone()
	digest := review_digest(book.text)
	original := native_records(base.entries)!
	mut edits := []NativePatch{}
	for mut e in entries {
		if e.state != .pending || e.anchor.base == digest { continue }
		b := original[e.id] or { continue }
		if e.anchor != b.anchor { continue }
		if edits.len == 0 { edits = native_changes(base.text, book.text, false)! }
		if anchor := native_rebase(b.anchor, base.text, book.text, edits) {
			e = ReviewEntry{ ...e, anchor: anchor }
		}
	}
	return NativeBook{ ...book, entries: entries }
}

fn native_result(local NativeBook, remote NativeBook, items []NativeItem, choices []int) !NativeBook {
	if choices.len != items.len || choices.any(it !in [0, 1, 2]) {
		return error(tr(.review_changed))
	}
	mut result := NativeBook{ ...local, assets: local.assets.clone(), entries: local.entries.clone() }
	mut incoming := map[string]bool{}
	mut pos := 0
	mut parts := []string{}
	for i, item in items {
		if choices[i] != 1 { continue }
		if item.layout {
			result.layout = remote.layout
		} else if item.review.id != '' {
			incoming[item.review.id] = item.review.ai_group==''
			if idx := review_index(result.entries, item.review.id) {
				result.entries[idx] = item.review
			} else {
				result.entries << item.review
			}
		} else {
			parts << local.text[pos..item.start]
			parts << item.row.remote
			pos = item.end
		}
	}
	parts << local.text[pos..]
	result.text = parts.join('')
	if result.text.len > desktop_document_bytes { return error(tr(.document_size_limit)) }
	left, right := native_changes(local.text, result.text, false)!, native_changes(remote.text, result.text, false)!
	for mut e in result.entries {
		from_remote := incoming[e.id]
		src := if from_remote { remote.text } else { local.text }
		edits := if from_remote { right } else { left }
		if e.state == .pending {
			e = ReviewEntry{ ...e, anchor: native_rebase(e.anchor, src, result.text, edits)! }
		} else if from_remote && e.kind == .replacement && e.state == .accepted {
			needle := e.anchor.prefix + e.replacement + e.anchor.suffix
			if needle == '' || src.count(needle) != 1 {
				return error('无法核实已接受修订，请核对正文。')
			}
			at := (src.index(needle) or { return error(tr(.review_conflict)) }) + e.anchor.prefix.len
			check := make_review_anchor(src, ui.TextViewRange{ start: at, end: at + e.replacement.len })!
			native_rebase(check, src, result.text, edits)!
		}
	}
	for url in build_preview(result.text)!.image_urls {
		if url in local.assets { continue }
		bytes := remote.assets[url] or { return error('回传稿缺少图片：' + url) }
		result.assets[url] = bytes
	}
	return result
}

fn (mut window DesktopWindow) compare_native(archive ...string) ! {
	mut app := window.current()
	if !native_path(app.path) || app.read_only || app.review.tracking || app.review.draft != none || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	if app.dirty() { return error(tr(.review_save_first)) }
	path, file, id := app.path, app.original, app.id
	raw, local := native_read(path)!
	before := DecisionPoint{ text: local.text, entries: local.entries }
	snapshot := decision_snapshot(window.review_store, path, file, before)!
	if local.layout != app.package_layout() || local.entries != app.review.entries {
		return error(tr(.review_changed))
	}
	title := '比较并合并原生回传稿'
	mut incoming_path := ''
	if archive.len > 0 {
		incoming_path = archive[0]
	} else {
		paths := ui.open_file_dialog(
			title:   title
			filters: [ui.FileDialogFilter{ name: 'MarkDocX', extensions: ['mdocx'] }]
		)
		incoming_path = paths[0] or { return }
	}
	if os.real_path(incoming_path) == os.real_path(path) {
		return error('请选择对方发回的审阅副本。')
	}
	data, remote := native_read(incoming_path)!
	if !find_project_history(path,local.history_id)! {return}
	dir := version_home(path, local.history_id)
	rows_before := version_events(dir)!
	base := version_base(path, local.history_id, remote.round_id, rows_before)!
	key := version_key(remote)
	mut origin := VersionEvent{}
	for row in rows_before {
		if row.kind == '回传' && row.source == key {
			origin = row
			break
		}
	}
	if origin.kind == '' {
		author := version_author(base, remote)!
		answer := C.mdx_version_review(author.str, os.file_name(incoming_path).str)
		if isnil(answer) { return }
		label := unsafe { cstring_to_vstring(answer) }
		who := label[1..].trim_space().replace('\n', ' ').replace('\r', ' ')
		if who.len > 512 { return error('审阅人名称过长') }
		origin = version_add(dir, '回传', remote.round_id, if who == '' {
			'未署名'
		} else {
			who
		}, key, data)!
		if label.starts_with('0') { return }
	} else {
		version_read(dir, origin)!
	}
	repeated := rows_before.any(it.kind == '合并' && it.source == key)
	aligned := native_aligned(base, local)!
	returned := native_aligned(base, remote)!
	mut items := native_items(base, aligned, returned)!
	if repeated {
		for mut item in items {
			item = NativeItem{ ...item, row: ReturnPreview{ ...item.row, safe: false, label: '再次审阅 · ' + item.row.label } }
		}
	}
	mut checks := '已匹配分享基线。冲突、删除、表格、图片和页面设置请逐项核对。宏沿用本地版本。'
	checks = origin.who + ' · ' + remote.round_id[..8] + '。' + checks
	if repeated { checks += ' 此回传版本已合并过，请逐项复核剩余差异。' }
	if remote.macros != base.macros { checks += ' 回传稿的宏有变化，不导入。' }
	remote_ids := native_records(remote.entries)!
	if base.entries.any(it.id !in remote_ids) {
		checks += ' 回传稿缺少部分审阅记录，保留本地记录。'
	}
	if items.len > 2000 { return error('变更过多，请分段审阅。') }
	if items.len == 0 {
		ui.alert(title, '没有可合并的变化。\n' + checks)
		return
	}
	rows := json2.encode(items.map(it.row))
	mut choices := []int{len: items.len}
	zh := window.preferences.chinese()
	for {
		answer := C.mdx_compare_word(rows.str, 0, zh, json2.encode(choices).str, checks.str)
		if isnil(answer) { return }
		choices = json2.decode[[]int](unsafe { cstring_to_vstring(answer) })!
		result := native_result(aligned, returned, items, choices) or {
			ui.alert(title, err.msg())
			continue
		}
		after := DecisionPoint{ text: result.text, entries: result.entries }
		mut labels := []string{}
		for i, item in items {
			mark := ['暂缓', '采用回传', '保留本地'][choices[i]]
			labels << '${mark} · L${item.row.line} · ${item.row.label}' + if choices[i] == 1 {
				'\n' + item.row.remote
			} else {
				''
			}
		}
		changed := 1 in choices && (before != after || result.layout != local.layout)
		action := C.mdx_return_preview(labels.join('\n\n').str, result.text.str, local.text.str, checks.str, zh, changed)
		if action == 2 { continue }
		if action != 1 || !changed { return }
		if window.current().id != id || app.read_only || app.review.tracking || app.review.draft != none || app.source != before.text || app.package_layout() != local.layout || os.file_size(incoming_path) > native_max || os.read_bytes(incoming_path)! != data {
			return error(tr(.review_changed))
		}
		for name, bytes in result.assets {
			if name !in local.assets { cache_native_asset(path, name, bytes)! }
		}
		version_add(dir, '合并前', origin.round_id, origin.who, key, raw)!
		window.apply_decision(mut app, 'native-compare', '', path, file, before, snapshot, after, NativeTransition{local.layout, result.layout, review_digest(raw.bytestr())})!
		version_record_saved(dir, path, '合并', origin, after, result.layout) or { return error('已保存合并结果，但未能记录版本：' + err.msg()) }
		window.show_review_tab(mut app)
		return
	}
}
