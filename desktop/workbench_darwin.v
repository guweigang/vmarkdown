module main

import ui
import json2

#include "@VMODROOT/desktop/workbench_darwin.h"

fn C.mdx_workbench(&char, bool, bool) &char

struct WorkLine {
	line     int
	at       int
	text     string
	selected string
	editable bool
}

struct WorkResult {
	model_name string
	locate    int
	selection bool
	model     bool
	edits     []WorkEdit
}

fn work_prose(s string) bool {
	if s.trim_space() == '' || s.contains_any('|<>[]*_~`#\\{}$\n\r\t') || [
		'- ',
		'+ ',
		'!',
		'    ',
		'---',
		'===',
	].any(s.starts_with(it)) {
		return false
	}
	first := s.all_before(' ')
	if first.ends_with('.') || first.ends_with(')') {
		if first.len > 1 && first[..first.len - 1].is_int() { return false }
	}
	return !s.runes().any(it < 32 || it in [0x2028, 0x2029, 0x202e])
}

fn work_lines(source string, selection ui.TextViewRange) []WorkLine {
	mut out := []WorkLine{}
	mut at := 0
	mut fence := ''
	mut comment := false
	for i, raw in source.split('\n') {
		start := at
		at += raw.len + 1
		text := raw.trim_right('\r')
		line := text.trim_space()
		if fence != '' {
			if line.starts_with(fence) && line.trim_left(fence[..1]) == '' { fence = '' }
			continue
		}
		if comment {
			comment = !line.contains('-->')
			continue
		}
		if line.contains('<!--') {
			comment = !line.contains('-->')
			continue
		}
		if line.starts_with('```') || line.starts_with('~~~') {
			fence = line[..line.len - line.trim_left(line[..1]).len]
			continue
		}
		if line == '' || line.starts_with('<') || line.contains('#vmd-') || text.len > 4096 || [
			'图 ',
			'表 ',
			'Figure ',
			'Table ',
		].any(line.starts_with(it)) {
			continue
		}
		a := if selection.start > start { selection.start - start } else { 0 }
		b := if selection.end < start + text.len { selection.end - start } else { text.len }
		selected := if a < b { text[a..b] } else { '' }
		out << WorkLine{i + 1, start, text, selected, work_prose(text)}
	}
	return out
}

fn work_numbers(s string) []string {
	mut values := []string{}
	mut current := ''
	for r in s.runes() {
		if (r >= 48 && r <= 57) || (r >= 0xff10 && r <= 0xff19) || (current != '' && r in [
			`.`,
			`,`,
			`%`,
		]) {
			current += r.str()
		} else if current != '' {
			values << current
			current = ''
		}
	}
	if current != '' { values << current }
	return values
}

fn work_suggestions(before DecisionPoint, rows []WorkLine, answer WorkResult, selection ui.TextViewRange) !DecisionPoint {
	mut entries := before.entries.clone()
	mut spans := []ui.TextViewRange{}
	for e in entries {
		if e.kind != .replacement || e.state != .pending { continue }
		r := e.anchor.locate(before.text) or { return error(tr(.review_changed)) }
		spans << r
	}
	author := if answer.model { 'MarkDocX AI' } else { 'MarkDocX · 本地规则' }
	if answer.edits.len > 40 { return error(tr(.review_changed)) }
	mut index := map[int]int{}
	for i, row in rows { index[row.line] = i }
	for edit in answer.edits {
		row := rows[index[edit.line] or { continue }]
		old := edit.before
		new := edit.after
		if !row.editable || old.trim_space() == '' || old == new || !work_prose(new) || new.len > 4096 || work_numbers(old) != work_numbers(new) {
			continue
		}
		offset := row.text.index(old) or { continue }
		if row.text[offset + 1..].contains(old) { continue }
		changed := row.text[..offset] + new + row.text[offset + old.len..]
		if !work_prose(changed) || work_numbers(changed) != work_numbers(row.text) { continue }
		r := ui.TextViewRange{ start: row.at + offset, end: row.at + offset + old.len }
		if answer.selection && (r.start < selection.start || r.end > selection.end) { continue }
		if spans.any((it.start < r.end && it.end > r.start) || (it.start == it.end && it.start >= r.start && it.start <= r.end)) {
			continue
		}
		anchor := make_review_anchor(before.text, r)!
		id := 'assistant-' + review_digest(json2.encode([anchor.base, r.start.str(), old, new]))
		if entries.any(it.id == id) { continue }
		entries << ReviewEntry{ id: id, kind: .replacement, author: author, anchor: anchor, replacement: new, message: if answer.model && answer.model_name != '' { ai_model_title(answer.model_name) + ' · ' + agent_clip(edit.reason, 80) } else { agent_clip(edit.reason, 160) } }
		spans << r
	}
	return DecisionPoint{ text: before.text, entries: entries }
}

fn (mut window DesktopWindow) workbench() ! {
	mut app := window.current()
	if visual_has_marked_text() || app.visual.pending_lines > 0 || app.review.draft != none || studio_is_key() {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	path := app.path
	file := app.original
	source := app.source
	zh := window.preferences.chinese()
	selection := app.review_selection(.comment) or { ui.TextViewRange{} }
	rows := work_lines(source, selection)
	if rows.len == 0 {
		return error(if zh { '没有可分析的正文。' } else { 'No text to analyze.' })
	}
	writable := path != '' && !app.read_only && !app.review.tracking && !app.dirty() && source == file.text
	if writable && !app.review.loaded { window.load_review_entries(mut app)! }
	before := DecisionPoint{ text: source, entries: app.review.entries.clone() }
	mut snapshot := ReviewSnapshot{}
	if writable { snapshot = decision_snapshot(window.review_store, path, file, before)! }
	data := json2.encode(rows)
	raw := C.mdx_workbench(data.str, zh, writable)
	if isnil(raw) { return }
	result := json2.decode[WorkResult](unsafe { cstring_to_vstring(raw) }, strict: true)!
	if window.current().id != app.id || app.path != path || app.source != source || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return error(tr(.review_changed))
	}
	if result.locate > 0 {
		for row in rows {
			if row.line != result.locate { continue }
			mut r := ui.TextViewRange{ start: row.at, end: row.at + row.text.len }
			if result.selection {
				if row.selected == '' { return error(tr(.review_changed)) }
				r = ui.TextViewRange{
					start: if selection.start > r.start {
						selection.start
					} else {
						r.start
					}
					end:   if selection.end < r.end { selection.end } else { r.end }
				}
			}
			app.show_review_target(r)
			ui.refresh()
			return
		}
		return error(tr(.review_changed))
	}
	if !writable || app.read_only || app.review.tracking || app.review.draft != none {
		return error(tr(.review_save_first))
	}
	latest := decision_snapshot(window.review_store, path, file, before) or {
		return error(if zh {
			'原稿或审阅记录已变化或不可用，未添加建议。请重新载入后再试。'
		} else {
			'The document or reviews changed or are unavailable. No suggestions added. Reload and retry.'
		})
	}
	if latest.token != snapshot.token { return error(tr(.review_changed)) }
	after := work_suggestions(before, rows, result, selection)!
	added := after.entries.len - before.entries.len
	if added == 0 {
		return error(if zh {
			'没有可安全定位的新建议。请检查重复修订、选区、数字或格式。'
		} else {
			'No new suggestions with safe anchors. Check duplicates, selection, numbers or formatting.'
		})
	}
	first := after.entries[before.entries.len].id
	window.apply_decision(mut app, 'workbench', first, path, file, before, snapshot, after)!
	app.review.clear_filters()
	app.review.ai_only = result.model
	window.show_review_tab(mut app)
	ui.refresh()
	if added < result.edits.len {
		ui.alert('MarkDocX', if zh {
			'已加入 ${added} 条，跳过 ${result.edits.len - added} 条重复或不安全的建议。'
		} else {
			'Added ${added}. Skipped ${result.edits.len - added} duplicate or unsafe suggestions.'
		})
	}
}
