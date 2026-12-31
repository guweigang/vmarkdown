module main

import os
import json2
import ui

struct ReturnBase {
	paragraphs []WordParagraph
	thumbs     map[string]string
	objects    []WordObject
	source     string
	word       string
	sent       []ReviewEntry
}

fn return_dir(path string) string {
	return os.join_path(os.home_dir(), 'Library', 'Caches', app_name, 'Word Returns', review_digest(os.real_path(path)))
}

fn save_return_base(path string, source string, copy string, token string, entries []ReviewEntry, zh bool) ! {
	report := word_import_source(copy, zh)!
	if token == '' || token != report.return_id { return error('Missing return ID') }
	dir := return_dir(path)
	os.mkdir_all(dir, mode: 0o700)!
	mut thumbs := map[string]string{}
	mut total := 0
	for name, bytes in report.assets {
		thumb := object_thumb(bytes)
		total += thumb.len
		if total > 4 * 1024 * 1024 { break }
		thumbs[name] = thumb
	}
	data := json2.encode(ReturnBase{ paragraphs: report.paragraphs, source: source, word: report.source, sent: entries, objects: report.objects, thumbs: thumbs })
	if data.len > 32 * 1024 * 1024 { return error('Comparison snapshot too large') }
	file := os.join_path(dir, review_digest(token) + '.json')
	os.write_file(file, data)!
	mut files := os.ls(dir)!.filter(it.len == 69 && it.ends_with('.json') && it != os.file_name(file)).map(os.join_path(dir, it))
	files.sort_with_compare(fn (a &string, b &string) int {
		return int(os.file_last_mod_unix(*b) - os.file_last_mod_unix(*a))
	})
	for i, old in files {
		if i >= 11 && !os.is_link(old) && os.is_file(old) { os.rm(old) or {} }
	}
}

fn load_return_base(path string, token string) !ReturnBase {
	file := os.join_path(return_dir(path), review_digest(token) + '.json')
	if token.len != 36 || !os.is_file(file) || os.is_link(file) || os.file_size(file) > 32 * 1024 * 1024 {
		return error('找不到此原稿对应的导出版本。请使用本机新版导出的副本，或单独导入 Word 文档。 / Missing export baseline for this document. Import separately or export a new copy.')
	}
	return json2.decode[ReturnBase](os.read_file(file)!)!
}

struct ReturnLine {
	text string
	at   int
	line int
}

fn return_lines(text string) []ReturnLine {
	mut lines := []ReturnLine{}
	mut at := 0
	for i, raw in text.split('\n') {
		s := raw.trim_right('\r')
		if s.trim_space() != '' && !s.starts_with('|') && !s.starts_with(grid_prefix) {
			lines << ReturnLine{s, at, i + 1}
		}
		at += raw.len + 1
	}
	return lines
}

struct ReturnPair {
	a int
	b int
}

// Bound memory on large reports. Pair changed lines only inside equal-sized
// gaps between unchanged paragraphs. A negative index represents a gap.
fn return_pairs(a []ReturnLine, b []ReturnLine) ![]ReturnPair {
	n := b.len + 1
	if i64(a.len + 1) * n > 6000000 {
		return error('段落过多，请分章比较 / Too many paragraphs')
	}
	mut lengths := []int{len: (a.len + 1) * n}
	for i := a.len - 1; i >= 0; i-- {
		for j := b.len - 1; j >= 0; j-- {
			k := i * n + j
			lengths[k] = if a[i].text == b[j].text {
				1 + lengths[k + n + 1]
			} else if lengths[k + n] > lengths[k + 1] {
				lengths[k + n]
			} else {
				lengths[k + 1]
			}
		}
	}
	mut result := []ReturnPair{}
	mut i := 0
	mut j := 0
	for i < a.len || j < b.len {
		x, y := i, j
		for i < a.len && j < b.len && a[i].text != b[j].text {
			if lengths[(i + 1) * n + j] >= lengths[i * n + j + 1] { i++ } else { j++ }
		}
		if i == a.len { j = b.len }
		if j == b.len { i = a.len }
		if i - x == j - y {
			for k in x .. i { result << ReturnPair{k, y + k - x} }
		} else {
			for k in x .. i { result << ReturnPair{k, -1} }
			for k in y .. j { result << ReturnPair{-1, k} }
		}
		if i < a.len && j < b.len {
			result << ReturnPair{i, j}
			i++
			j++
		}
	}
	return result
}

struct ReturnPreview {
	pictures []string
	line     int
	label    string
	base     string
	local    string
	remote   string
	conflict bool
	safe     bool
}

struct ReturnItem {
	structure  ReturnStructure
	pictures   []string
	object     bool
	asset      string
	local_file string
	local_hash string

	table    int = -1
	grid     ReturnGridEdit
	line     int
	label    string
	base     string
	local    string
	remote   string
	conflict bool
	entry    ReviewEntry
	existing string
	dismiss  bool
}

struct ReturnPlan {
	zh    bool
	token string
mut:
	warnings      []string
	accounted     int
	heading_order []int
	local_order   []int
	reordered     bool
	tables        []ReturnGrid
	items         []ReturnItem
	skipped       int
}

fn return_plain(s string) bool {
	return !s.starts_with('|') && !s.starts_with('<') && !s.contains('<img ') && !s.contains('![') && !s.contains('<!--') && !s.starts_with('```') && !s.starts_with('~~~')
}

// Disjoint digits can still be parts of one amount. Treat that number
// as an indivisible token instead of synthesizing a third price.
fn return_number_gap(base string, left int, right int) bool {
	if left < 1 || right >= base.len || left > right { return false }
	for c in base[left - 1..right + 1] {
		if !c.is_digit() && c !in [`.`, `,`] { return false }
	}
	return true
}

fn return_range(base string, local string, start int, end int) ?ui.TextViewRange {
	if base == local { return ui.TextViewRange{ start: start, end: end } }
	d := visual_change(base, local, base.len)
	if return_number_gap(base, d.end, start) || return_number_gap(base, end, d.start) {
		return none
	}
	if start == end && start > 0 && d.start < start && d.end <= start && base[start - 1].is_digit() && base[d.start..start].bytes().all(it.is_digit()) {
		return none
	}
	if end <= d.start && start < d.start { return ui.TextViewRange{ start: start, end: end } }
	if start >= d.end && (start != end || start > d.end) {
		shift := local.len - base.len
		return ui.TextViewRange{ start: start + shift, end: end + shift }
	}
	return none
}

fn return_edit(text string, l ReturnLine, start int, end int, value string, author string) !ReviewEntry {
	return ReviewEntry{ kind: .replacement, author: author, anchor: make_review_anchor(text, ui.TextViewRange{ start: l.at + start, end: l.at + end })!, replacement: value }
}

fn (mut plan ReturnPlan) add_edit(point DecisionPoint, l ReturnLine, old string, change VisualChange, edit ReviewEntry, conflict bool) {
	if edit.anchor.exact == edit.replacement { return }
	mut existing := ''
	mut clash := conflict
	at := edit.anchor.start - l.at
	value := l.text[..at] + edit.replacement + l.text[at + edit.anchor.exact.len..]
	// The base paragraph is unique in this export. An earlier accepted
	// edit can shift every absolute offset without changing this decision.
	key := 'word-' + review_digest(json2.encode([plan.token, old, change.start.str(), change.end.str(),
		edit.author, change.text]))
	for e in point.entries {
		if e.id == key { return }
		if e.kind != .replacement || e.state != .pending { continue }
		r := e.anchor.locate(point.text) or { continue }
		if r.start < l.at || r.end > l.at + l.text.len { continue }
		// Word may accept a whole replacement even if the minimal diff is
		// one character. Compare the resulting paragraph, not the run split.
		if l.text[..r.start - l.at] + e.replacement + l.text[r.end - l.at..] == value {
			if edit.author != 'Word' && e.author == edit.author { return }
			existing = e.id
		} else if r.start == edit.anchor.start || (r.start < edit.anchor.start + edit.anchor.exact.len && r.end > edit.anchor.start) {
			clash = true
		}
	}
	entry := if existing != '' {
		point.entries[review_index(point.entries, existing) or { return }]
	} else {
		ReviewEntry{ ...edit, id: key }
	}
	plan.items << ReturnItem{ line: l.line, label: entry.author, base: old, local: l.text, remote: value, conflict: clash, entry: entry, existing: existing }
}

fn return_index(a []ReturnLine, b []ReturnLine) !map[int]int {
	mut m := map[int]int{}
	for p in return_pairs(a, b)! {
		if p.a >= 0 && p.b >= 0 { m[p.a] = p.b }
	}
	return m
}

fn (mut plan ReturnPlan) thread(point DecisionPoint, l ReturnLine, e ReviewEntry, zh bool) {
	mut merged := e
	mut existing := ''
	mut local := ''
	for item in point.entries {
		if item.kind != .comment || item.author != e.author || item.message != e.message {
			continue
		}
		r := item.anchor.locate(point.text) or { continue }
		if r.start != e.anchor.start || item.anchor.exact != e.anchor.exact { continue }
		existing = item.id
		mut replies := item.replies.clone()
		for reply in e.replies {
			if !replies.any(it.author == reply.author && it.text == reply.text) { replies << reply }
		}
		if replies.len == item.replies.len && (item.resolved_by != '' || e.resolved_by == '') {
			return
		}
		local = item.message + '\n' + item.replies.map(it.author + ' · ' + it.text).join('\n')
		merged = ReviewEntry{
			...item
			replies:     replies
			resolved_by: if item.resolved_by != '' {
				item.resolved_by
			} else {
				e.resolved_by
			}
		}
		break
	}
	status := if merged.resolved_by != '' {
		if zh { '［已解决］' } else { '[Resolved] ' }
	} else {
		''
	}
	plan.items << ReturnItem{
		line:     l.line
		label:    if zh {
			'批注 · ' + e.author
		} else {
			'Comment · ' + e.author
		}
		base:     e.anchor.exact
		local:    local
		remote:   status + merged.message + '\n' + merged.replies.map(it.author + ' · ' + it.text).join('\n')
		entry:    merged
		existing: existing
	}
}

fn compare_return(base ReturnBase, point DecisionPoint, report WordImport, zh bool) !ReturnPlan {
	return compare_return_at(base, point, report, zh, '')
}

fn compare_return_at(base ReturnBase, point DecisionPoint, report WordImport, zh bool, path string) !ReturnPlan {
	old := return_lines(base.word)
	source := return_lines(base.source)
	orig := return_index(old, source)!
	mut plan := ReturnPlan{ token: report.return_id, skipped: report.skipped, zh: zh }
	plan.checkpoint('导入', 'Import')
	mut managed := plan.compare_objects(base, point, report, path, zh)!
	plan.checkpoint('图片与域', 'Objects and fields')
	plan.compare_chapters(base, point, report, mut managed)!
	plan.compare_formats(base, point, report, mut managed)!
	plan.checkpoint('章节与格式', 'Structure and formatting')
	local := align_return_chapters(return_lines(point.text), plan.local_order)!
	now := return_index(old, local)!
	remote := align_return_chapters(return_lines(report.source), plan.heading_order)!
	pairs := return_pairs(old, remote)!
	mut freq := map[string]int{}
	for l in old { freq[l.text]++ }
	mut last := -1
	for pi, p in pairs {
		if p.a < 0 {
			// Only insert after an unchanged, unique paragraph. Never infer
			// insertion from an unequal replacement gap.
			s := remote[p.b].text
			if s in managed { continue }
			if last < 0 || last !in now || last !in orig || freq[old[last].text] != 1 || !return_plain(s) || !return_plain(old[last].text) || pi == 0 || pairs[pi - 1].b < 0 || (pi + 1 < pairs.len && pairs[pi + 1].a < 0) || pairs[pi - 1].a < 0 {
				plan.skipped++
				continue
			}
			l := local[now[last]]
			if l.text != old[last].text || source[orig[last]].text != l.text {
				plan.skipped++
				continue
			}
			if now[last] + 1 < local.len && local[now[last] + 1].text == s { continue }
			edit := return_edit(point.text, l, l.text.len, l.text.len, '\n\n' + s, 'Word')!
			plan.add_edit(point, l, l.text, VisualChange{ start: l.text.len, end: l.text.len, text: edit.replacement }, edit, now[last] + 1 < local.len && last + 1 in now && now[last + 1] != now[last] + 1)
			continue
		}
		last = p.a
		b := old[p.a].text
		other := if p.b >= 0 { remote[p.b].text } else { '' }
		if b in managed || other in managed { continue }
		mut annotations := []ReviewEntry{}
		if p.b >= 0 {
			row := remote[p.b]
			for e in report.entries {
				if e.anchor.start >= row.at && e.anchor.start <= row.at + row.text.len {
					annotations << e
				}
			}
		}
		if p.a !in orig || p.a !in now || source[orig[p.a]].text != b || freq[b] > 1 || !return_plain(b) || !return_plain(other) {
			if b != other || annotations.len > 0 { plan.skipped++ }
			continue
		}
		l := local[now[p.a]]
		if !return_plain(l.text) {
			plan.skipped++
			continue
		}
		if b != other && l.text != other {
			if p.b < 0 && pi + 1 < pairs.len && pairs[pi + 1].a < 0 {
				plan.skipped++
				continue
			}
			d := visual_change(b, other, b.len)
			r := return_range(b, l.text, d.start, d.end)
			span := r or { ui.TextViewRange{ start: 0, end: l.text.len } }
			value := if r == none { other } else { d.text }
			edit := return_edit(point.text, l, span.start, span.end, value, 'Word')!
			plan.add_edit(point, l, b, d, edit, r == none)
		}
		for e in annotations {
			start := e.anchor.start - remote[p.b].at
			end := start + e.anchor.exact.len
			if end > other.len {
				plan.skipped++
				continue
			}
			r := return_range(other, l.text, start, end)
			if r == none && e.kind == .comment {
				plan.skipped++
				continue
			}
			span := r or { ui.TextViewRange{ start: 0, end: l.text.len } }
			a := make_review_anchor(point.text, ui.TextViewRange{ start: l.at + span.start, end: l.at + span.end })!
			if e.kind == .comment {
				plan.thread(point, l, ReviewEntry{ ...e, anchor: a }, zh)
			} else {
				value := if r == none {
					other[..start] + e.replacement + other[end..]
				} else {
					e.replacement
				}
				plan.add_edit(point, l, b, VisualChange{ start: start, end: end, text: e.replacement }, ReviewEntry{ ...e, anchor: a, replacement: value }, r == none)
			}
		}
		if b != other { continue }
		for sent in base.sent {
			if sent.kind != .replacement || sent.anchor.start < source[orig[p.a]].at || sent.anchor.start > source[orig[p.a]].at + b.len {
				continue
			}
			if annotations.any(it.kind == .replacement && it.anchor.start - remote[p.b].at == sent.anchor.start - source[orig[p.a]].at) {
				continue
			}
			for entry in point.entries {
				if entry.id != sent.id || entry.state != .pending || entry.replacement != sent.replacement || entry.anchor.locate(point.text) == none {
					continue
				}
				plan.items << ReturnItem{
					line:     l.line
					label:    if zh {
						'回传稿已移除建议'
					} else {
						'Suggestion removed'
					}
					base:     b
					local:    entry.anchor.exact + ' → ' + entry.replacement
					remote:   if zh {
						'拒绝此建议，保留正文'
					} else {
						'Reject suggestion and keep text'
					}
					entry:    entry
					existing: entry.id
					dismiss:  true
				}
			}
		}
	}
	plan.checkpoint('段落与审阅', 'Paragraphs and reviews')
	if plan.reordered && report.tables > 1 {
		plan.skipped += report.tables
	} else {
		plan.compare_tables(base, point, report, zh) or { plan.skipped++ }
	}
	plan.checkpoint('表格', 'Tables')
	if plan.items.len > 2000 { return error('变更过多 / Too many changes') }
	return plan
}

fn (plan ReturnPlan) apply(point DecisionPoint, choices []int) !DecisionPoint {
	if choices.len != plan.items.len { return error(tr(.review_changed)) }
	mut entries := point.entries.clone()
	mut accept := []string{}
	mut patches := []string{}
	mut structures := []ReturnStructure{}
	mut fields := false
	mut grouped := [][]ReturnGridEdit{len: plan.tables.len}
	for i, item in plan.items {
		if choices[i] == 0 { continue }
		if choices[i] !in [1, 2] { return error(tr(.review_changed)) }
		if item.structure.order.len > 0 || item.structure.level > 0 || item.structure.paragraph != '' {
			if choices[i] == 1 { structures << item.structure }
			continue
		}
		if item.table >= 0 {
			if choices[i] == 1 { grouped[item.table] << item.grid }
			continue
		}
		if item.object {
			if choices[i] == 1 {
				entries << item.entry
				patches << item.entry.id
				accept << item.entry.id
				if item.asset == '' { fields = true }
			}
			continue
		}
		mut e := item.entry
		if item.dismiss {
			if choices[i] == 1 { entries[review_index(entries, item.existing)!].state = .rejected }
			continue
		}
		if e.kind == .comment {
			if choices[i] == 2 { continue }
			if item.existing != '' {
				entries[review_index(entries, item.existing)!] = e
			} else {
				entries << e
			}
			continue
		}
		if item.existing != '' {
			if choices[i] == 2 { continue }
			e = entries[review_index(entries, item.existing)!]
		} else {
			if choices[i] == 2 { e.state = .rejected }
			entries << e
		}
		if choices[i] == 1 { accept << e.id }
	}
	for i, edits in grouped {
		if edits.len == 0 { continue }
		patch := plan.tables[i].patch(point.text, edits)!
		entries << patch
		accept << patch.id
		patches << patch.id
	}
	result := DecisionPoint{ text: point.text, entries: entries }
	if accept.len == 0 { return plan.apply_structure(result, structures)! }
	after := result.decide(accept, true)!
	clean := DecisionPoint{ text: after.text, entries: after.entries.filter(it.id !in patches) }
	refreshed := if fields { refresh_return_objects(clean, plan.zh)! } else { clean }
	return plan.apply_structure(refreshed, structures)!
}

#include "@VMODROOT/desktop/docx_compare_darwin.h"

fn C.mdx_compare_word(&char, int, bool, &char, &char) &char
fn C.mdx_return_preview(&char, &char, &char, &char, bool, bool) int

fn (mut window DesktopWindow) compare_word() ! {
	mut app := window.current()
	if app.read_only || app.review.tracking || app.path == '' || app.review.draft != none || visual_has_marked_text() || app.visual.pending_lines > 0 || studio_is_key() {
		return error('请先保存原稿、结束输入并关闭只读和修订开关。 / Save the original and turn off read-only and tracking first.')
	}
	app.capture_view()
	if app.dirty() { return error(tr(.review_save_first)) }
	zh := window.preferences.chinese()
	path := app.path
	file := app.original
	before := DecisionPoint{ text: file.text, entries: app.review.entries.clone() }
	snapshot := decision_snapshot(window.review_store, path, file, before)!
	title := if zh {
		'比较并合并 Word 回传稿'
	} else {
		'Compare and Merge Returned Word Document'
	}
	paths := ui.open_file_dialog(
		title:   title
		filters: [ui.FileDialogFilter{ name: 'Word', extensions: ['docx'] }]
	)
	copy := paths[0] or { return }
	fingerprint := return_fingerprint(copy)!
	report := word_import_source(copy, zh)!
	base := load_return_base(path, report.return_id)!
	plan := compare_return_at(base, before, report, zh, path)!
	checks := plan.checks(report)
	if plan.items.len == 0 {
		ui.alert(title, if zh {
			'未发现可合并的变更。跳过 ${plan.skipped} 项。\n\n${checks}'
		} else {
			'No mergeable changes. Skipped ${plan.skipped}.\n\n${checks}'
		})
		return
	}
	// Send only the display fields across the native panel boundary.
	data := json2.encode(plan.items.map(it.preview()))
	mut choices := []int{len: plan.items.len}
	for {
		raw := C.mdx_compare_word(data.str, plan.skipped, zh, json2.encode(choices).str, checks.str)
		if isnil(raw) { return }
		choices = json2.decode[[]int](unsafe { cstring_to_vstring(raw) })!
		after := plan.apply(before, choices) or {
			ui.alert(title, err.msg())
			continue
		}
		if after.text != before.text {
			build_preview(after.text) or {
				ui.alert(title, err.msg())
				continue
			}
		}
		action := C.mdx_return_preview(plan.decisions(choices).str, after.text.str, before.text.str, checks.str, zh, after != before)
		if action == 2 { continue }
		if action != 1 || after == before { return }
		if (return_fingerprint(copy) or { '' }) != fingerprint {
			return error(if zh {
				'Word 回传稿已更改或不可用，未保存。请重新选择文件并比较。'
			} else {
				'The returned Word file changed or is unavailable. Nothing saved. Select it again to compare.'
			})
		}
		if window.current().id != app.id || app.path != path || app.original != file || app.dirty() || app.read_only || app.review.tracking || app.review.draft != none || app.source != before.text || app.review.entries != before.entries || app.visual.pending_lines > 0 || visual_has_marked_text() {
			return error(tr(.review_changed))
		}
		latest := decision_snapshot(window.review_store, path, file, before) or {
			return error(if zh {
				'本地原稿或审阅记录已变化或不可用，未保存。请重新载入并比较。'
			} else {
				'Local document or review data changed or is unavailable. Nothing saved. Reload and compare again.'
			})
		}
		if latest.token != snapshot.token { return error(tr(.review_changed)) }
		plan.publish_images(report, choices, path)!
		window.apply_decision(mut app, 'compare-word', '', path, file, before, snapshot, after)!
		window.show_review_tab(mut app)
		return
	}
}
