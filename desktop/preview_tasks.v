module main

import strings
import ui

const preview_task_action = 'preview-task:'
const task_offset_attribute = '<li class="task-list-item" data-task-mark-offset="'
// Keep the private HTML source coordinates stable when a task offset crosses
// a decimal digit boundary during an incremental edit.
const task_offset_width = 10

fn normalize_task_offsets(html string) string {
	if !html.contains(task_offset_attribute) {
		return html
	}
	mut output := strings.new_builder(html.len)
	mut at := 0
	for {
		open := html.index_after(task_offset_attribute, at) or { break }
		start := open + task_offset_attribute.len
		end := html.index_after('"', start) or { return html }
		output.write_string(html[at..start])
		value := html[start..end]
		output.write_string('0'.repeat(if value.len < task_offset_width {
			task_offset_width - value.len
		} else {
			0
		}))
		output.write_string(value)
		at = end
	}
	output.write_string(html[at..])
	return output.str()
}

struct PreviewTaskChange {
	offset int
	before u8
	after  u8
}

struct PreviewTaskHistory {
mut:
	source   string
	base     string
	tracking bool
	undo     []PreviewTaskChange
	redo     []PreviewTaskChange
}

fn task_mark_at(source string, offset int) ?u8 {
	if offset < 1 || offset + 1 >= source.len || source[offset - 1] != `[`
		|| source[offset + 1] != `]` || source[offset] !in [` `, `x`, `X`] {
		return none
	}
	return source[offset]
}

// TextView emits each checkbox after laying out that item's children.
// Follow the same order, including tasks nested inside another task.
fn collect_preview_task_marks(node ui.TextViewNode, html string, preview PreviewHtml, source string, mut offsets []int) {
	for child in node.children {
		collect_preview_task_marks(child, html, preview, source, mut offsets)
	}
	if node.kind != .list_item || node.task == .plain {
		return
	}
	mut offset := -1
	if tag := read_preview_html_tag(html, node.source_start) {
		if value := tag.attributes['data-task-mark-offset'] {
			at := preview.source_offset(value.int())
			if mark := task_mark_at(source, at) {
				if (mark != ` `) == (node.task == .checked) {
					offset = at
				}
			}
		}
	}
	offsets << offset
}

fn preview_task_marks(root ui.TextViewNode, html string, preview PreviewHtml, source string) []int {
	if !html.contains('data-task-mark-offset=') {
		return []
	}
	mut offsets := []int{}
	collect_preview_task_marks(root, html, preview, source, mut offsets)
	return offsets
}

fn (app &Desktop) preview_task_projection() ReviewProjection {
	return if app.review.tracking {
		project_review_edits(app.original.text, app.review.entries, app.review.author)
	} else {
		ReviewProjection{ source: app.source }
	}
}

fn (projection ReviewProjection) task_offset(accepted_offset int) ?int {
	start := projection.map_offset(accepted_offset, false, false)
	end := projection.map_offset(accepted_offset + 1, false, true)
	if end != start + 1 {
		return none
	}
	task_mark_at(projection.source, start)?
	return start
}

fn (app &Desktop) preview_task_layout(layout ui.TextViewLayout) ui.TextViewLayout {
	return app.preview_task_slice(layout, app.preview.task_marks)
}

fn (app &Desktop) preview_task_slice(layout ui.TextViewLayout, marks []int) ui.TextViewLayout {
	if marks.len == 0 {
		return layout
	}
	projection := if app.mode == .edit { ReviewProjection{ source: app.source } } else { app.preview_task_projection() }
	mut items := layout.items.clone()
	mut index := 0
	for i, item in items {
		if item.kind != .check {
			continue
		}
		accepted_offset := marks[index] or { return layout }
		index++
		if item.container != -1 || accepted_offset < 0 {
			continue
		}
		offset := projection.task_offset(accepted_offset) or { continue }
		items[i] = ui.TextViewItem{
			...item
			checked: projection.source[offset] != ` `
			alt:     preview_task_action + accepted_offset.str()
		}
	}
	return if index == marks.len {
		ui.TextViewLayout{ ...layout, items: items }
	} else {
		layout
	}
}

fn wire_preview_task_boxes(content ui.Element, layout ui.TextViewLayout) ui.Element {
	boxes := layout.items.filter(it.kind == .check && it.container == -1)
	if !boxes.any(it.alt.starts_with(preview_task_action)) {
		return content
	}
	mut children := content.children.clone()
	mut index := 0
	for i, child in children {
		if child.accessibility_role != 'checkbox' {
			continue
		}
		box := boxes[index] or { return content }
		index++
		if box.alt.starts_with(preview_task_action) {
			label := tr(if box.checked { .uncheck_task } else { .check_task })
			children[i] = ui.with_tooltip(ui.with_button_behavior(ui.Element{
				...child
				id:                  box.alt
				accessibility_label: label
			}), label)
		}
	}
	return ui.Element{ ...content, children: children }
}

fn (app &Desktop) can_undo_preview_task(redo bool) bool {
	if app.mode != .preview || app.task_history.tracking != app.review.tracking
		|| (app.review.tracking && app.task_history.base != app.original.text)
		|| (if redo { app.task_history.redo.len } else { app.task_history.undo.len }) == 0 {
		return false
	}
	return app.task_history.source == app.preview_task_projection().source
}

fn (window &DesktopWindow) commit_preview_task(mut app Desktop, projection ReviewProjection, change PreviewTaskChange) !string {
	if task_mark_at(projection.source, change.offset) or { return error(tr(.review_changed)) } != change.before {
		return error(tr(.review_changed))
	}
	source := projection.source[..change.offset] + change.after.ascii_str() +
		projection.source[change.offset + 1..]
	if app.review.tracking {
		window.save_revision(mut app, projection, source, source[..change.offset + 1].runes().len)!
		app.set_status(if source == app.original.text { .none } else { .review_changes_saved }, '')
	} else {
		preview := build_preview(source)!
		references := app.returns.clone()
		app.visual.history = VisualEditHistory{}
		app.source = source
		app.replace_preview(preview)
		app.returns = references
		app.review.target = none
		app.set_status(.none, '')
	}
	return source
}

fn (window &DesktopWindow) toggle_preview_task(mut app Desktop, accepted_offset int) ! {
	if app.read_only || accepted_offset < 0 || accepted_offset !in app.preview.task_marks {
		return
	}
	if app.editing_surface() {
		if visual_has_marked_text() || app.visual.pending_lines > 0 || app.current_blank() != none {
			return
		}
		before := task_mark_at(app.source, accepted_offset) or { return }
		after := if before == ` ` { 'x' } else { ' ' }
		source := app.source[..accepted_offset] + after + app.source[accepted_offset + 1..]
		preview := build_preview(source)!
		caret := app.source_caret()
		if app.review.tracking {
			app.install_visual_source(source, preview, caret)
			window.record_revision_or_restore(mut app)
		} else {
			app.accept_visual_source(source, preview, caret)
		}
		return
	}
	if app.mode != .preview {
		return
	}
	projection := app.preview_task_projection()
	offset := projection.task_offset(accepted_offset) or { return }
	before := projection.source[offset]
	checked := if app.review.tracking && app.original.text[accepted_offset] == `X` {
		u8(`X`)
	} else {
		u8(`x`)
	}
	change := PreviewTaskChange{
		offset: offset
		before: before
		after:  if before == ` ` {
			checked
		} else {
			u8(` `)
		}
	}
	keep_history := app.task_history.tracking == app.review.tracking
		&& (!app.review.tracking || app.task_history.base == app.original.text)
		&& app.task_history.source == projection.source
	next := window.commit_preview_task(mut app, projection, change)!
	if !keep_history {
		app.task_history = PreviewTaskHistory{ tracking: app.review.tracking, base: app.original.text }
	}
	app.task_history.source = next
	app.task_history.redo.clear()
	app.task_history.undo << change
}

fn (window &DesktopWindow) undo_preview_task(mut app Desktop, redo bool) ! {
	if !app.can_undo_preview_task(redo) {
		return
	}
	change := if redo {
		app.task_history.redo.last()
	} else {
		old := app.task_history.undo.last()
		PreviewTaskChange{ offset: old.offset, before: old.after, after: old.before }
	}
	projection := app.preview_task_projection()
	app.task_history.source = window.commit_preview_task(mut app, projection, change)!
	if redo {
		app.task_history.undo << app.task_history.redo.pop()
	} else {
		app.task_history.redo << app.task_history.undo.pop()
	}
}

fn (mut window DesktopWindow) handle_preview_task(action string) bool {
	if !action.starts_with(preview_task_action) {
		return false
	}
	mut app := window.current()
	switch_action := action.all_after(preview_task_action)
	offset := ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	if switch_action in ['undo', 'redo'] {
		window.undo_preview_task(mut app, switch_action == 'redo') or {
			app.set_status(if app.review.tracking { .review_record_failed } else { .preview_failed }, err.msg())
		}
	} else {
		window.toggle_preview_task(mut app, switch_action.int()) or {
			app.set_status(if app.review.tracking { .review_record_failed } else { .preview_failed }, err.msg())
		}
	}
	app.preview_y = offset
	ui.refresh()
	ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), offset)
	focus_document_preview()
	return true
}

fn run_preview_task_history(redo bool) bool {
	window := unsafe { desktop }
	if !window.current().can_undo_preview_task(redo) {
		return false
	}
	on_action(preview_task_action + if redo { 'redo' } else { 'undo' })
	return true
}
