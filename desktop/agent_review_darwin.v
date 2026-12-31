module main

import ui
import rand

// Split at sentence boundaries only when the line has no inline markup.
fn polish_line(text string, start int) []InlinePart {
	if text.len_utf8() <= 700 { return [InlinePart{ start: start, before: text }] }
	if text.contains_any('*_[]\x60<>~$\\') { return [] }
	mut parts := []InlinePart{}
	mut left := 0
	mut size := 0
	mut cut := 0
	for i, c in text {
		if c & 0xc0 == 0x80 { continue }
		if size >= 700 {
			if cut <= left { return [] }
			parts << InlinePart{ start: start + left, before: text[left..cut] }
			left = cut
			size = text[left..i].len_utf8()
		}
		size++
		if text[i..].starts_with('。') || text[i..].starts_with('！') || text[i..].starts_with('？') {
			cut = i + 3
		}
		if c == 46 && i + 1 < text.len && text[i + 1] == 32 { cut = i + 1 }
	}
	if size > 700 { return [] }
	parts << InlinePart{ start: start + left, before: text[left..] }
	return parts
}

fn polish_parts(app &Desktop) ([]InlinePart, int) {
	mut out := []InlinePart{}
	mut skipped := 0
	for block in app.preview.visual_blocks {
		if block.kind != .paragraph || block.html_text || block.spans.len == 0 { continue }
		a := block.spans.first().source_start
		b := block.spans.last().source_end
		if a >= b || b > app.source.len { continue }
		mut cursor := a
		for raw in app.source[a..b].split('\n') {
			line := raw.trim_space()
			at := cursor
			cursor += raw.len + 1
			if line == '' { continue }
			start := at + (raw.index(line) or { continue })
			prefix := app.source[markdown_line_start(app.source, start)..start]
			if line.contains_any_substr(['<!--', '![', '|', '<img', '<script']) || line.count('\x60') % 2 != 0 || prefix.count('\x60') % 2 != 0 || prefix.contains('![') {
				skipped++
				continue
			}
			pieces := polish_line(line, start)
			if pieces.len == 0 { skipped++ }
			out << pieces
		}
	}
	return out, skipped
}

fn ai_model_title(model string) string {
	return if model.contains('deepseek-v4.1-flash') {
		'DeepSeek V4.1 Flash'
	} else {
		agent_clip(model, 64)
	}
}

fn review_ready(app &Desktop) bool {
	return app.inline_editable() && app.path != '' && !app.dirty() && app.original.text == app.source
}

fn (mut window DesktopWindow) start_polish() ! {
	mut app := window.current()
	if C.mdx_inline_open() || studio_is_key() || visual_has_marked_text() { return }
	app.capture_view()
	if !review_ready(app) { return error(tr(.review_save_first)) }
	if !app.review.loaded { window.load_review_entries(mut app)! }
	parts, skipped := polish_parts(app)
	if parts.len == 0 {
		return error(agent_text('没有可安全润色的正文。', 'No eligible prose.'))
	}
	edit := InlineEdit{ id: app.id, path: app.path, source: app.source, parts: parts, full: true, skipped: skipped, baseline: app.review.entries.clone() }
	edit.show(mut app, '', true)
	ui.refresh()
	C.mdx_inline_focus()
	ui.after(0.09, fn [edit] () { poll_inline(edit) })
}

fn ai_proposals(before DecisionPoint, parts []InlinePart, model string, full bool) !DecisionPoint {
	return reviewed_parts(before,parts,model,full,false)
}

fn reviewed_parts(before DecisionPoint, parts []InlinePart, model string, full bool, check bool) !DecisionPoint {
	if check {
		verified := smart_check(before.text)!.parts
		if parts.any(it !in verified) { return error(tr(.review_changed)) }
	}
	mut entries := before.entries.clone()
	mut occupied := []ui.TextViewRange{}
	for entry in entries {
		if entry.kind == .replacement && entry.state == .pending {
			occupied << entry.anchor.locate(before.text) or { return error(tr(.review_changed)) }
		}
	}
	for p in parts {
		if p.after == '' || p.after == p.before { continue }
		r := ui.TextViewRange{ start: p.start, end: p.start + p.before.len }
		if r.start < 0 || r.end > before.text.len || before.text[r.start..r.end] != p.before {
			return error(tr(.review_changed))
		}
		if occupied.any((it.start < r.end && r.start < it.end) || (it.start == it.end && it.start >= r.start && it.start <= r.end)) {
			continue
		}
		if !check && !C.mdx_inline_safe(p.before.str, p.after.str) { continue }
		reason := if p.reason != '' {
			p.reason
		} else if full {
			agent_text('全文润色', 'Polish document')
		} else {
			agent_text('选区改写', 'Inline rewrite')
		}
		entries << ReviewEntry{
			id:          (if check { 'ai-review-check-' } else if model == '专业审校 · 术语' { 'ai-review-term-' } else { 'ai-review-' }) + rand.uuid_v4()
			kind:        .replacement
			author:      'MarkDocX AI'
			message:     ai_model_title(model) + ' · ' + reason
			anchor:      make_review_anchor(before.text, r)!
			replacement: p.after
		}
		occupied << r
	}
	return DecisionPoint{ text: before.text, entries: entries }
}

fn (mut window DesktopWindow) submit_ai_review(mut app Desktop, e InlineEdit) ! {
	if !review_ready(app) || visual_has_marked_text() { return error(tr(.review_save_first)) }
	if !app.review.loaded { window.load_review_entries(mut app)! }
	if app.id != e.id || app.path != e.path || app.source != e.source || (e.full && e.baseline != app.review.entries) {
		return error(tr(.review_changed))
	}
	before := DecisionPoint{ text: app.source, entries: app.review.entries.clone() }
	snapshot := decision_snapshot(window.review_store, app.path, app.original, before)!
	after := reviewed_parts(before, e.parts[e.index..], e.model, e.full, e.check_summary != '')!
	added := after.entries.len - before.entries.len
	if added == 0 {
		return error(agent_text('没有新建议。内容未变化、格式不安全或与待处理修订重叠。', 'No new suggestions. Text unchanged, unsafe or already under review.'))
	}
	first := after.entries[before.entries.len].id
	window.apply_decision(mut app, 'ai-review', first, app.path, app.original, before, snapshot, after)!
	app.review.clear_filters()
	app.review.ai_only = true
	window.show_review_tab(mut app)
	ui.scroll_to_offset(review_scroll_id, 0)
	reveal_review_view('review-card:' + first)
	skipped := e.skipped + e.parts[e.index..].filter(it.after != '' && it.before != it.after).len - added
	if skipped > 0 {
		ui.alert(agent_text('已加入审阅', 'Added to review'), agent_text('已跳过 ' + skipped.str() + ' 项格式或定位不安全的内容。', 'Skipped ' + skipped.str() + ' unsafe or overlapping passages.'))
	}
}

fn (mut e InlineEdit) polish_batch() ! {
	if e.model != unsafe { cstring_to_vstring(C.mdx_agent_model()) } || e.port != C.mdx_agent_port() {
		return error(agent_text('模型已变化，请重新生成。', 'Model changed. Restart.'))
	}
	mut rows := []AgentRow{}
	mut n := 0
	for i in e.cursor .. e.parts.len {
		part := e.parts[i]
		n += part.before.len_utf8()
		if n > 1000 || rows.len >= 6 { break }
		rows << AgentRow{i + 1, part.before, 0}
	}
	e.launch_rewrite(e.prompt, rows)!
	e.cursor += rows.len
}
