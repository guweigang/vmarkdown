module main

import ui
import vmarkdown
import json2

#flag darwin -framework Security
#flag darwin -framework UniformTypeIdentifiers
#flag darwin -framework ImageIO
#include "@VMODROOT/desktop/online_share.h"

fn C.mdx_close_key_share() bool
fn C.mdx_open_share(&u8, int, &char, fn (&char) &char, bool)

fn online_manage_item(zh bool) ui.MenuItem {
	return ui.MenuItem{
		id:      'online-manage'
		title:   if zh { '管理在线分享…' } else { 'Manage Shared Links…' }
		enabled: true
	}
}

fn (mut window DesktopWindow) share_current() ! {
	mut app := window.current()
	if app.id == '' || visual_has_marked_text() || app.review.draft != none {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	if app.visual.pending_lines > 0 || app.source.trim_space() == '' {
		return error(if window.preferences.chinese() { '请先完成正文输入，再分享文稿。' } else { 'Finish entering text before sharing this document.' })
	}
	// Freeze the selected tab in memory. Never export review sidecars or macros.
	app.prepare_block_output(window.preferences.chinese())!
	mut records := []ReviewEntry{}
	if native_path(app.path) && app.native_round == '' && !app.dirty() {
		snapshot := window.review_store.load(app.path)!
		records = snapshot.entries.clone()
	}
	data := share_with_blocks(app.source, app.path, app.block_views, ...records)!
	binding := if app.path == '' { '' } else { online_binding(app.path, app.source) + '.p2' }
	C.mdx_open_share(data.data, data.len, binding.str, online_receive, window.preferences.chinese())
}

struct OnlineDiscussion {
	link string
	votes []OnlineVote
	automatic bool
	binding   string
	threads   []OnlineThread
}

struct OnlineThread {
	block    int = -1
	row      int = -1
	resolved string
	version  int
	id       string
	author   string
	text     string
	field    string
	prefix   string
	quote    string
	cells    []string
	col      int
	replies  []ReviewReply
}

fn online_binding(path string, text string) string {
	if path == '' { return '' }
	return review_digest(path) + '.' + review_digest(review_digest(path) + review_digest(text))
}

fn (t OnlineThread) anchor(source string) !ReviewAnchor {
	return t.locate_field(source, vmarkdown.reading_projection(source)!, false)
}

// The server derives prefix and quote with UTF-16 offsets. Use their UTF-8
// lengths here. Old or edited snapshots must match a unique field.
fn (t OnlineThread) locate_field(source string, view vmarkdown.Reading, same bool) !ReviewAnchor {
	if t.quote == '' || !t.field.starts_with(t.prefix + t.quote) { return error('unlocated') }
	mut match_at := -1
	mut offset := t.prefix.len
	for i, f in view.fields {
		if same && (t.block != f.block || t.row != f.row) { continue }
		if f.text != t.field { continue }
		if t.cells.len > 0 {
			if f.row < 0 || f.col != t.col || view.blocks[f.block].rows[f.row] != t.cells {
				continue
			}
		} else if f.row >= 0 {
			continue
		}
		if match_at >= 0 { return error('ambiguous') }
		match_at = i
	}
	// Legacy shares also accepted a document consisting of bare pipe rows.
	// Supply only the missing header to the same parser and undo its byte shift.
	if match_at < 0 && !same && t.cells.len > 0 && t.cells.len <= 50 && !view.blocks.any(it.kind == 'table')
		&& source.trim_space().split('\n').all(it.trim_space().starts_with('|') && it.trim_space().ends_with('|')) {
		header := '| x '.repeat(t.cells.len) + '|\n' + '| --- '.repeat(t.cells.len) + '|\n'
		legacy := vmarkdown.reading_projection(header + source)!
		mut hit := -1
		for f in legacy.fields {
			if f.row < 1 || f.col != t.col || f.text != t.field || legacy.blocks[f.block].rows[f.row] != t.cells {
				continue
			}
			if hit >= 0 { return error('ambiguous') }
			span := f.locate(offset, offset + t.quote.len) or { return error('unlocated') }
			if span.len() != t.quote.len || span.start < header.len { return error('unlocated') }
			hit = span.start - header.len
		}
		if hit < 0 { return error('unlocated') }
		return make_review_anchor(source, ui.TextViewRange{ start: hit, end: hit + t.quote.len })
	}
	if match_at < 0 && !same && t.cells.len == 0 {
		left_chars := t.prefix.runes()
		right_chars := t.field[t.prefix.len + t.quote.len..].runes()
		left := if left_chars.len > 8 {
			left_chars[left_chars.len - 8..].string()
		} else {
			t.prefix
		}
		right := if right_chars.len > 8 { right_chars[..8].string() } else { right_chars.string() }
		if left == '' || right == '' || (left + right).runes().len < 8 { return error('unlocated') }
		needle := left + t.quote + right
		for i, f in view.fields {
			if f.row >= 0 { continue }
			hit := f.text.index(needle) or { continue }
			if match_at >= 0 || f.text.last_index(needle) or { -1 } != hit {
				return error('ambiguous')
			}
			offset = hit + left.len
			match_at = i
		}
	}
	if match_at < 0 { return error('unlocated') }
	span := view.fields[match_at].locate(offset, offset + t.quote.len) or { return error('unlocated') }
	if !ui.text_view_valid_range(source, span.start, span.end) { return error('unlocated') }
	return make_review_anchor(source, ui.TextViewRange{ start: span.start, end: span.end })
}

fn online_receive(raw &char) &char {
	mut window := unsafe { desktop }
	batch := json2.decode[OnlineDiscussion](unsafe { cstring_to_vstring(raw) }) or { return c'无法读取讨论' }
	summary := window.import_online(batch) or { return err.msg().str }
	return summary.str
}

fn (mut window DesktopWindow) import_online(batch OnlineDiscussion) !string {
	mut app := window.current()
	if app.id == '' || app.read_only || app.review.draft != none || visual_has_marked_text() {
		return error('请先打开可编辑的原稿并完成输入')
	}
	if !batch.automatic { app.capture_view() }
	if app.path == '' || app.dirty() || app.visual.pending_lines > 0 || app.source != app.original.text || !(batch.binding.starts_with(review_digest(app.path) + '.') || (batch.binding.len == 64 && batch.binding == online_binding(app.path, app.source).all_after('.'))) {
		return error('请在创建分享的 Mac 上保存并打开原稿。旧版链接首次同步需使用原版本。未写入批注。')
	}
	if !app.review.loaded { window.load_review_entries(mut app)! }
	before := DecisionPoint{ text: app.source, entries: app.review.entries.clone() }
	snapshot := decision_snapshot(window.review_store, app.path, app.original, before)!
	mut entries := before.entries.clone()
	mut added := 0
	mut skipped := 0
	view := vmarkdown.reading_with_blocks(app.source, app.block_views)!
	same := batch.binding == online_binding(app.path, app.source) + '.p2'
	for t in batch.threads {
		id := 'online-' + t.id
		mut idx := -1
		for i, entry in entries {
			if entry.id == id {
				idx = i
				break
			}
		}
		anchor := t.locate_field(app.source, view, same) or {
			skipped++
			if idx < 0 { continue }
			// Keep replies and resolution, but prevent fallback to a stale position.
			ReviewAnchor{ ...entries[idx].anchor, detached: true }
		}
		if idx < 0 {
			idx = entries.len
			entries << ReviewEntry{ id: id, author: t.author, kind: .comment, anchor: anchor, message: t.text, resolved_by: t.resolved }
			added++
		} else {
			old := entries[idx]
			if old.kind != .comment || old.message != t.text || old.anchor.exact != t.quote {
				skipped++
				continue
			}
			if old.anchor != anchor { entries[idx] = ReviewEntry{ ...old, anchor: anchor } }
			if t.version > 0 { entries[idx].resolved_by = t.resolved }
		}
		mut replies := entries[idx].replies.clone()
		for r in t.replies {
			if !replies.any(it.id == r.id) {
				replies << r
				added++
			}
		}
		entries[idx].replies = replies
	}
	votes_only := batch.votes.len > 0 && entries == before.entries
	mut imported := 0
	if native_path(app.path) && app.native_round == '' {
		count, missed := merge_online_votes(mut entries, app.source, batch.link, batch.votes)
		imported = count
		skipped += missed
	}
	if entries != before.entries && (batch.automatic || votes_only) {
		commit_decision(window.review_store, app.path, app.original, snapshot, DecisionPoint{ text: app.source, entries: entries })!
		if votes_only {
			app.review.decisions.sync_ballots(app.path, before, entries)
		}
		app.review.entries = entries
		ui.refresh()
	} else if entries != before.entries {
		window.apply_decision(mut app, 'online-review', '', app.path, app.original, before, snapshot, DecisionPoint{ text: app.source, entries: entries })!
	}
	if batch.automatic { return '新增 ${added + imported} 条，未定位 ${skipped} 条' }
	app.review.clear_filters()
	window.show_review_tab(mut app)
	app.select_review_section(if batch.votes.len > 0 { ReviewSection.revisions } else { ReviewSection.comments })
	return '新增 ${added} 条批注或回复，${imported} 条建议意见，跳过 ${skipped} 条'
}

fn C.mdx_review_watch(fn () &char, fn (&char) &char, fn (&char, &char, &char))
fn C.mdx_review_send(&char, &char, &char, int) int

fn online_current() &char {
	app := (unsafe { desktop }).current()
	if app.id == '' || app.path == '' || app.read_only || app.dirty() || app.source != app.original.text || app.visual.pending_lines > 0 || visual_has_marked_text() {
		return c''
	}
	return review_digest(app.path).str
}

fn online_send(id string, text string, request string, mode int) ! {
	if text.runes().len > 1500 { return error('在线回复最多 1500 字') }
	if C.mdx_review_send(id.all_after('online-').str, text.str, request.str, mode) == 0 {
		return error('请先保存原稿，等待同步完成或从管理在线分享手动同步。')
	}
}

fn online_ack(path &char, parent &char, text &char) {
	mut app := (unsafe { desktop }).current()
	draft := app.review.draft or { return }
	if review_digest(app.path) == unsafe { cstring_to_vstring(path) } && draft.entry_id == 'online-' + unsafe { cstring_to_vstring(parent) } && draft.text.trim_space() == unsafe { cstring_to_vstring(text) } {
		app.review.draft = none
		ui.refresh()
	}
}

fn C.mdx_account_name() &char
fn C.mdx_initial() &char
fn C.mdx_avatar_path() &char
fn C.mdx_show_account(voidptr, f64, f64, bool)
fn C.mdx_start_account(fn (), fn ())

fn account_display_name() string {
	return unsafe { cstring_to_vstring(C.mdx_account_name()).clone() }
}

fn account_manage_links() {
	on_action('online-manage')
}

fn refresh_account_header() {
	window := unsafe { desktop }
	ui.refresh_element('document-header', window.tab_header(ui.bounds().width, desktop_theme()))
	C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, update_toolbar_glass)
}

fn account_control(frame ui.Rect, zh bool, theme ui.ComponentTheme) ui.Element {
	name := account_display_name()
	label := if zh { 'MarkDocX 账号' } else { 'MarkDocX Account' }
	if name == '' {
		return toolbar_icon_at('chrome:account', label, 'person.crop.circle', frame, 28, false, theme)
	}
	tooltip := label + ' · ' + name
	path := unsafe { cstring_to_vstring(C.mdx_avatar_path()).clone() }
	initial := unsafe { cstring_to_vstring(C.mdx_initial()).clone() }
	rect := ui.rect((frame.width - 28) / 2, (frame.height - 28) / 2, 28, 28)
	mut items := []ui.Element{}
	if path != '' {
		items << ui.image('', path, rect)
	} else {
		items << ui.view('', rect, ui.BoxStyle{ bg: 0x1674da, radius: 14 }, [
			ui.label('', initial, ui.rect(0, 0, 28, 28), ui.TextStyle{ size: 14, bold: true, color: 0xffffff, align: .center }),
		])
	}
	button := ui.button('chrome:account', '', ui.rect(0, 0, frame.width, frame.height), ui.BoxStyle{ transparent: true }, ui.TextStyle{})
	items << ui.with_tooltip(ui.Element{ ...button, accessibility_label: tooltip }, tooltip)
	return ui.view('', frame, ui.BoxStyle{ transparent: true }, items)
}
