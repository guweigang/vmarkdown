module main

import ui
import json2
import rand
import math

#include "@VMODROOT/desktop/agent_inline.h"

fn C.mdx_inline_open() bool
fn C.mdx_inline_focus()
fn C.mdx_inline_show(voidptr, &char)
fn C.mdx_inline_action() &char
fn C.mdx_inline_prompt() &char
fn C.mdx_inline_close()
fn C.mdx_inline_safe(&char, &char) bool

struct InlinePart {
	reason string
	start  int
	before string
	after  string
}

struct InlineEdit {
	check_summary string
	path     string
	full     bool
	baseline []ReviewEntry
	id       string
mut:
	check_answer string
	model   string
	port    int
	cursor  int
	prompt  string
	skipped int
	source  string
	parts   []InlinePart
	index   int
	delta   int
	ticket  string
	rows    []AgentRow
}

struct InlineView {
	checking bool
	full   bool
	ready  bool
	index  int
	total  int
	before string
	after  string
	model  string
	busy   bool
	clear  bool
	note   string
	dark   bool
	zh     bool
	x      f64
	y      f64
	width  f64
}

fn (app &Desktop) inline_editable() bool {
	return app.mode == .edit && !app.read_only && !app.review.tracking && app.review.draft == none && app.visual.pending_lines == 0 && app.active_table_axis_selection() == none
}

fn (app &Desktop) inline_parts() ![]InlinePart {
	if !app.inline_editable() { return error(tr(.visual_edit_source)) }
	r := app.rendered_selection() or { return error(agent_text('请先选中要修改的正文。', 'Select text to edit.')) }
	mut result := []InlinePart{}
	mut size := 0
	for block in app.preview.visual_blocks {
		if block.range.end <= r.start || block.range.start >= r.end { continue }
		if block.kind !in [.paragraph, .heading] || block.fenced_code || block.html_text {
			return error(tr(.visual_edit_source))
		}
		a := block.source_position_after_boundary(math.max(r.start, block.range.start))
		b := block.source_position(math.min(r.end, block.range.end))
		if a >= b || b > app.source.len { continue }
		mut cursor := a
		for raw in app.source[a..b].split('\n') {
			text := raw.trim_space()
			if text != '' {
				start := cursor + (raw.index(text) or { continue })
				if text.count('\x60') % 2 != 0 || text.contains('<!--') || text.contains('|') || app.source[markdown_line_start(app.source, start)..start].count('\x60') % 2 != 0 {
					return error(tr(.visual_edit_source))
				}
				result << InlinePart{ start: start, before: text }
				size += text.runes().len
			}
			cursor += raw.len + 1
		}
	}
	if result.len == 0 { return error(tr(.review_select)) }
	if result.len > 8 || size > 1600 {
		return error(agent_text('每次最多选择 8 段、1600 字。', 'Select up to 8 paragraphs and 1600 characters.'))
	}
	return result
}

fn (e InlineEdit) show(mut app Desktop, note string, clear bool) {
	part := e.parts[e.index]
	at := part.start + e.delta
	frame := app.content_frame(ui.bounds())
	mut x := frame.x + reader_inset(frame.width)
	mut y := frame.y + 32
	for block in app.preview.visual_blocks {
		if e.full { break }
		if block.spans.len == 0 || at < block.spans.first().source_start || at >= block.spans.last().source_end {
			continue
		}
		lay := app.reader_display_layout(frame)
		start := block.rendered_position(at)
		end := block.rendered_position(at + part.before.len)
		if rect := lay.range_rect(start, end) {
			scroll := ui.text_view_scroll_id(preview_id)
			ui.scroll_to_rect(scroll, rect.x, rect.y, rect.width, math.min(frame.height / 2, rect.height))
			x += rect.x - app.horizontal_offset()
			y = frame.y + rect.y + rect.height - ui.scroll_offset(scroll)
		}
		break
	}
	model := unsafe { cstring_to_vstring(C.mdx_agent_model()) }
	view := InlineView{
		checking: e.check_summary != ''
		full:   e.full
		ready:  review_ready(app)
		index:  if e.full { e.cursor } else { e.index + 1 }
		total:  e.parts.len
		before: part.before
		after:  if e.full { '' } else { part.after }
		model:  ai_model_title(if e.model != '' { e.model } else { model })
		busy:   e.ticket != ''
		clear:  clear
		note:   note
		dark:   desktop_is_dark()
		zh:     unsafe { desktop }.preferences.chinese()
		x:      math.max(frame.x + 6, math.min(x, frame.x + frame.width - math.min(520.0, frame.width - 24) - 8))
		y:      math.max(frame.y + 12, math.min(y, frame.y + frame.height))
		width:  frame.width
	}
	C.mdx_inline_show(ui.native_window_handle(), json2.encode(view).str)
}

fn begin_inline_edit(mut app Desktop) ! {
	if C.mdx_inline_open() || studio_is_key() || visual_has_marked_text() { return }
	app.capture_view()
	edit := InlineEdit{ path: app.path, id: app.id, source: app.source, parts: app.inline_parts()! }
	edit.show(mut app, '', true)
	ui.refresh()
	C.mdx_inline_focus()
	ui.after(0.08, fn [edit] () { poll_inline(edit) })
}

fn (mut e InlineEdit) generate(prompt string) ! {
	if !C.mdx_agent_enabled() {
		return error(agent_text('请先启用模型。', 'Enable a model first.'))
	}
	if prompt.runes().len > 400 {
		return error(agent_text('修改要求限 400 字。', 'Limit the request to 400 characters.'))
	}
	part := e.parts[e.index]
	mut rows := []AgentRow{}
	if part.after != '' {
		rows << AgentRow{e.index + 1, part.after, 0}
	} else {
		for i, item in e.parts { rows << AgentRow{i + 1, item.before, 0} }
	}
	e.launch_rewrite(prompt, rows)!
}

fn (mut e InlineEdit) launch_rewrite(prompt string, rows []AgentRow) ! {
	if !C.mdx_agent_enabled() {
		return error(agent_text('请先启用模型。', 'Enable a model first.'))
	}
	if e.model == '' {
		e.model = unsafe { cstring_to_vstring(C.mdx_agent_model()) }
		e.port = C.mdx_agent_port()
	}
	mode := if e.check_summary != '' { 0 } else { 4 }
	req := AgentRequest{ mode: mode, tool: 'read_passages', prompt: prompt, rows: rows, model: e.model, port: e.port }
	key := rand.uuid_v4()
	if !C.mdx_agent_start(key.str, json2.encode(req).str) {
		return error(agent_text('无法启动改写', 'Cannot start rewrite'))
	}
	e.ticket = key
	e.rows = rows
}

fn (mut e InlineEdit) receive(raw string) ! {
	fail := if e.check_summary != '' { agent_text('未获得审校分析，请重试。', 'Check failed. Retry.') } else { agent_text('未获得完整改写，请重试。', 'Incomplete response. Please retry.') }
	reply := json2.decode[AgentReply](raw) or { return error(fail) }
	if e.check_summary != '' {
		if reply.tool != 'read_passages' || reply.answer.trim_space() == '' { return error('模型未返回核查说明，请重试。') }
		// A model citation may prioritize an existing finding. Never present
		// free-form claims as verified discrepancies.
		if !reply.excerpt {
			for row in e.rows {
				if row.line == reply.line {
					e.check_answer = '建议优先复核' + row.text
					break
				}
			}
		}
		return
	}
	if reply.tool != 'read_passages' || reply.edits.len != e.rows.len { return error(fail) }
	mut next := e.parts.clone()
	for i, row in e.rows {
		edit := reply.edits[i]
		part := next[row.line - 1]
		if edit.line != row.line || edit.before != row.text || edit.after.trim_space() == '' || edit.after.len > 8192 || edit.after.contains('\x00') {
			return error(fail)
		}
		if !C.mdx_inline_safe(part.before.str, edit.after.str) {
			if e.full {
				e.skipped++
				continue
			}
			return error(agent_text('数字或格式发生变化，已拦截。请调整要求。', 'Numbers or formatting changed. Please refine the request.'))
		}
		next[row.line - 1] = InlinePart{ ...part, after: edit.after, reason: agent_clip(edit.reason.split_into_lines().join(' ').trim_space(), 60) }
	}
	e.parts = next
}

fn (mut e InlineEdit) decide(mut app Desktop, accept bool) ! {
	part := e.parts[e.index]
	if part.after == '' { return }
	if accept && part.before != part.after {
		start := part.start + e.delta
		end := start + part.before.len
		if !app.inline_editable() || app.id != e.id || app.source != e.source || start < 0 || end > app.source.len || app.source[start..end] != part.before {
			return error(tr(.visual_edit_source))
		}
		app.apply_desktop_plugin_patches([DesktopPluginPatch{ start: start, end: end, text: part.after }])!
		e.delta += part.after.len - part.before.len
		e.source = app.source
		ui.refresh()
	}
	e.index++
}

fn poll_inline(previous InlineEdit) {
	mut e := previous
	mut win := unsafe { desktop }
	mut app := win.current()
	action := unsafe { cstring_to_vstring(C.mdx_inline_action()) }
	if action == 'close' || app.id != e.id || app.source != e.source || !app.inline_editable() || studio_is_key() {
		if e.ticket != '' { C.mdx_agent_stop(e.ticket.str) }
		C.mdx_inline_close()
		ui.refresh()
		return
	}
	mut note := ''
	mut changed := action != ''
	mut clear := false
	mut queue := action == 'review' && !e.full && e.ticket == ''
	if e.ticket != '' {
		if action == 'stop' {
			C.mdx_agent_stop(e.ticket.str)
			e.ticket = ''
		} else {
			raw := C.mdx_agent_take(e.ticket.str)
			if !isnil(raw) {
				e.ticket = ''
				changed = true
				e.receive(unsafe { cstring_to_vstring(raw) }) or { note = err.msg() }
				if e.full && note == '' {
					if e.cursor == e.parts.len {
						queue = true
					} else {
						e.polish_batch() or { note = err.msg() }
					}
				}
				clear = !e.full && note == ''
			}
		}
	} else if action == 'submit' {
		prompt := unsafe { cstring_to_vstring(C.mdx_inline_prompt()) }.trim_space()
		if e.full {
			e.prompt = prompt
			e.cursor = 0
			e.model = unsafe { cstring_to_vstring(C.mdx_agent_model()) }
			e.port = C.mdx_agent_port()
			if prompt.runes().len > 400 {
				note = agent_text('修改要求限 400 字。', 'Limit the request to 400 characters.')
			} else if e.check_summary != '' {
				e.check_answer = ''
				e.cursor = e.parts.len
				e.launch_rewrite(prompt+'。从候选中选一项最应优先复核的风险。优先定位导致多处合计差异的源头，line 填该证据行号，answer 只返回风险类别，不列数字。',e.check_rows()) or { note = err.msg() }
			} else {
				e.polish_batch() or { note = err.msg() }
			}
		} else {
			e.generate(prompt) or { note = err.msg() }
		}
	} else if action in ['accept', 'reject'] {
		e.decide(mut app, action == 'accept') or { note = err.msg() }
		clear = true
	}
	if queue {
		win.submit_ai_review(mut app, e) or { note = err.msg() }
		if note == '' { e.index = e.parts.len }
	}
	if e.full && e.check_summary == '' && (note != '' || action == 'stop') {
		e.cursor = 0
		e.parts = e.parts.map(InlinePart{ ...it, after: '', reason: '' })
	}
	if e.index == e.parts.len {
		C.mdx_inline_close()
		if e.check_summary != '' {
			ui.alert('智能审校 · 已加入审阅',e.check_summary + if e.check_answer == '' { '' } else { '\n\n'+ai_model_title(e.model)+'\n'+e.check_answer })
		}
		ui.refresh()
		return
	}
	if changed {
		e.show(mut app, note, clear)
		C.mdx_inline_focus()
	}
	ui.after(0.09, fn [e] () { poll_inline(e) })
}
