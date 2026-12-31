module main

import ui

fn C.mdx_confirm_answer(&char, &char, &char, int, bool, bool, bool) bool

fn checked_answer(answer string, row int, offset int) !string {
	mut lines := answer.split('\n')
	line := lines[row] or { return error('Invalid task') }
	if offset < 0 || offset + 3 > line.len || line[offset..offset + 3] !in ['[ ]', '[x]', '[X]'] {
		return error('Invalid checkbox')
	}
	lines[row] = line[..offset] + if line[offset + 1] == 32 { '[x]' } else { '[ ]' } + line[offset + 3..]
	return lines.join('\n')
}

fn (mut pane AgentPane) check_answer(action string) ! {
	fields := action.split(':')
	if fields.len != 5 { return }
	i := fields[4].int()
	t := pane.turns[i] or { return }
	answer := checked_answer(t.answer, fields[2].int(), fields[3].int())!
	mut next := pane.turns.clone()
	next[i] = AgentTurn{ ...t, answer: answer }
	save_chats(pane.key, next, pane.archives)!
	pane.turns = next
	ui.refresh()
}

fn (app &Desktop) answer_patch(answer string, replace bool) !DesktopPluginPatch {
	if app.read_only || app.review.tracking || app.review.draft != none || app.visual.pending_lines > 0 || app.active_table_axis_selection() != none {
		return error(agent_text('请在可编辑的正文中操作，并关闭修订。', 'Use editable text with tracking off.'))
	}
	mut a := byte_offset(app.source, app.editor_selection.anchor)
	mut b := byte_offset(app.source, app.editor_selection.caret)
	if a > b { a, b = b, a }
	if r := app.rendered_selection() {
		blocks := app.preview.visual_blocks
		first := block_at_rendered(blocks, r.start, r.start + 1) or { return error(tr(.visual_edit_source)) }
		last := block_at_rendered(blocks, r.end - 1, r.end) or { return error(tr(.visual_edit_source)) }
		a = blocks[first].source_position_after_boundary(r.start)
		b = blocks[last].source_position(r.end)
	}
	if a < 0 || b < a || b > app.source.len || (replace && a == b) {
		return error(agent_text('请先选中要替换的正文。', 'Select text to replace first.'))
	}
	if !replace { a = b }
	if answer.trim_space() == '' || answer.to_lower().contains('<!-- vmd-') || app.source[a..b].contains('<!-- vmd-') {
		return error(tr(.visual_edit_source))
	}
	nl := markdown_newline(app.source, a)
	mut text := answer.replace('\r\n', '\n').replace('\n', nl)
	if !replace || text.contains('\n') {
		if a > 0 && !app.source[..a].ends_with(nl + nl) {
			text = if app.source[..a].ends_with(nl) { nl } else { nl + nl } + text
		}
		if b < app.source.len && !app.source[b..].starts_with(nl + nl) {
			text += if app.source[b..].starts_with(nl) { nl } else { nl + nl }
		}
	}
	return DesktopPluginPatch{ start: a, end: b, text: text }
}

fn (mut window DesktopWindow) write_answer(turn AgentTurn, replace bool) ! {
	mut app := window.current()
	id, key := app.id, app.agent.key
	patch := app.answer_patch(turn.answer, replace)!
	old := if replace {
		app.source[patch.start..patch.end]
	} else {
		left := app.source[..patch.start].runes()
		left[if left.len > 52 { left.len - 52 } else { 0 }..].string() + '▏' + agent_clip(app.source[patch.start..], 52)
	}
	line := app.source[..patch.start].count('\n') + 1
	if !C.mdx_confirm_answer(app.path.str, old.str, patch.text.str, line, replace, window.preferences.chinese(), desktop_is_dark()) {
		return
	}
	mut current := window.current()
	if current.id != id || current.agent.key != key || visual_has_marked_text() { return }
	current.capture_view()
	if review_digest(current.source) != turn.version || current.answer_patch(turn.answer, replace)! != patch {
		return error(agent_text('正文或选区已改变，请重新确认。', 'Text or selection changed. Review again.'))
	}
	current.apply_desktop_plugin_patches([patch])!
	ui.refresh()
}
