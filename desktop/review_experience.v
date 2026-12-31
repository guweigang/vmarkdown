module main

import ui
import strings
import math

enum ReviewFilter {
	all
	open
	done
}

struct ReviewRow {
	entry    ReviewEntry
	position int
	index    int
	end      int
mut:
	overlap bool
}

fn (entry ReviewEntry) completed() bool {
	return entry.resolved_by != '' || entry.state in [.accepted, .rejected]
}

fn (entry ReviewEntry) ai_suggestion() bool {
	return entry.kind == .replacement && entry.author == 'MarkDocX AI' && (entry.id.starts_with('ai-review-') || entry.id.starts_with('assistant-'))
}

fn (pane &ReviewPane) matches(entry ReviewEntry) bool {
	if pane.ai_only && !entry.ai_suggestion() { return false }
	return (pane.author_filter == '' || pane.author_filter == entry.author) && match pane.filter {
		.all { true }
		.open { !entry.completed() }
		.done { entry.completed() }
	}
}

fn (mut pane ReviewPane) clear_filters() {
	pane.ai_only = false
	pane.author_filter = ''
	pane.filter = .all
}

fn (app &Desktop) review_rows() []ReviewRow {
	mut rows := []ReviewRow{}
	draft := app.review.draft or { ReviewDraft{} }
	for i, entry in app.review.entries {
		if entry.kind.section() != app.review.section || (!app.review.matches(entry) && draft.entry_id != entry.id) {
			continue
		}
		// Order decisions by the accepted original, even when tracked edits
		// are projected into a working copy with different offsets.
		range := if entry.kind == .replacement && app.review.projection != none {
			entry.anchor.locate(app.original.text)
		} else {
			app.review_entry_range(entry)
		}
		r := range or { ui.TextViewRange{ start: max_int, end: max_int } }
		rows << ReviewRow{ entry: entry, position: r.start, end: r.end, index: i }
	}
	rows.sort_with_compare(fn (a &ReviewRow, b &ReviewRow) int {
		if a.position == b.position { return a.index - b.index }
		return a.position - b.position
	})
	mut farthest := -1
	for i, row in rows {
		if row.entry.kind != .replacement || !row.navigable() { continue }
		if farthest >= 0 && (row.position < rows[farthest].end || row.position == rows[farthest].position) {
			rows[farthest].overlap = true
			rows[i].overlap = true
		}
		if farthest < 0 || row.end >= rows[farthest].end { farthest = i }
	}
	return rows
}

fn (row ReviewRow) navigable() bool {
	return row.entry.state == .pending && !row.entry.completed() && row.position != max_int
}

fn next_review(rows []ReviewRow, selected string, back bool) ?string {
	ids := rows.filter(it.navigable()).map(it.entry.id)
	if ids.len == 0 { return none }
	i := ids.index(selected)
	if i < 0 { return if back { ids.last() } else { ids.first() } }
	return ids[(i + ids.len + if back { -1 } else { 1 }) % ids.len]
}

fn resolve_thread(store ReviewStore, path string, entry ReviewEntry, author string) ! {
	mut snapshot := store.load(path)!
	i := review_index(snapshot.entries, entry.id)!
	if snapshot.entries[i] != entry { return error(tr(.review_changed)) }
	if entry.kind != .comment || entry.state != .pending || (entry.resolved_by != '') == (author != '') {
		return error(tr(.review_unavailable))
	}
	snapshot.entries[i].resolved_by = author
	store.save(path, snapshot)!
}

struct ReviewProof {
	patches []ProjectedRevision
	text    string
	omitted []ReviewEntry
}

// A preview must not choose a winner among overlapping proposals.
fn review_proof(base string, entries []ReviewEntry) ReviewProof {
	mut edits := []ProjectedRevision{}
	mut omitted := []ReviewEntry{}
	for entry in entries {
		if entry.kind != .replacement || entry.state != .pending { continue }
		span := entry.anchor.locate(base) or {
			omitted << entry
			continue
		}
		edits << ProjectedRevision{ entry: entry, accepted: span }
	}
	edits.sort(a.accepted.start < b.accepted.start)
	mut patches := []ProjectedRevision{}
	mut output := strings.new_builder(base.len)
	mut cursor := 0
	mut i := 0
	for i < edits.len {
		first := edits[i]
		mut end := first.accepted.end
		mut j := i + 1
		for j < edits.len && (edits[j].accepted.start < end || edits[j].accepted.start == first.accepted.start) {
			end = math.max(end, edits[j].accepted.end)
			j++
		}
		if j == i + 1 {
			output.write_string(base[cursor..first.accepted.start])
			start := output.len
			output.write_string(first.entry.replacement)
			patches << ProjectedRevision{ ...first, working: ui.TextViewRange{ start: start, end: output.len } }
			cursor = end
		} else {
			for e in edits[i..j] { omitted << e.entry }
		}
		i = j
	}
	output.write_string(base[cursor..])
	return ReviewProof{ text: output.str(), omitted: omitted, patches: patches }
}

fn review_tool(id string, label string, tip string, frame ui.Rect, theme ui.ComponentTheme, on bool) ui.Element {
	return ui.with_tooltip(ui.Element{
		...ui.button(id, label, frame, ui.BoxStyle{ bg: theme.background, radius: 6, transparent: !on }, ui.TextStyle{
			size:  12
			color: if on {
				theme.primary
			} else {
				theme.foreground
			}
			align: .center
		})
		accessibility_label: tip
	}, tip)
}

const review_controls_inset = 10.0
const review_control_height = 26.0
const review_control_gap = 4.0
const review_tools_height = 62.0

fn review_control(id string, label string, tip string, symbol string, frame ui.Rect, theme ui.ComponentTheme, enabled bool, highlighted bool) ui.Element {
	style := ui.TextStyle{
		size: 12
		color: if !enabled { theme.muted_foreground } else if highlighted { theme.primary } else { theme.foreground }
		align: .center
		valign: .middle
	}
	return ui.with_tooltip(ui.Element{
		...ui.button(id, label, frame, ui.BoxStyle{
			bg: theme.background
			radius: 6
			transparent: symbol != ''
		}, style)
		enabled: enabled
		image_path: if symbol != '' { 'symbol:${symbol}' } else { '' }
		button_image_size: 13
		accessibility_label: tip
	}, tip)
}

fn review_control_caption(full string, short string, width f64, size f64) string {
	return if ui.measure_text_width(full, ui.TextStyle{ size: size }) + 10 <= width {
		full
	} else {
		short
	}
}

fn review_icon_pair_x(width f64) f64 {
	return width - review_controls_inset - 2 * review_control_height - review_control_gap
}

fn (app &Desktop) review_tools(rows []ReviewRow, w f64, y f64, theme ui.ComponentTheme, zh bool) []ui.Element {
	count := rows.filter(!it.entry.completed()).len
	selected := app.review.ai_only || app.review.filter != .all || app.review.author_filter != ''
	status := match app.review.filter {
		.all {
			if zh { '筛选' } else { 'Filter' }
		}
		.open {
			if zh { '待处理' } else { 'Open' }
		}
		.done {
			if zh { '已完成' } else { 'Done' }
		}
	}
	filter := if app.review.ai_only && app.review.filter == .all {
		if zh { 'AI 建议' } else { 'AI only' }
	} else if app.review.ai_only {
		'AI · ' + status
	} else if app.review.author_filter != '' {
		app.review.author_filter + ' · ' + status
	} else {
		status
	}
	mode := translated(if app.review.simple { UiText.review_simple } else { .review_all_markup }, zh)
	x := review_controls_inset
	h := review_control_height
	half := (w - 2 * x - review_control_gap) / 2
	icons := review_icon_pair_x(w)
	open := if zh { count.str() + ' 待处理' } else { count.str() + ' open' }
	summary := open + ' · ' + rows.len.str() + if zh { ' 条' } else { ' total' }
	filter_label := review_control_caption(filter + ' ▾', status + ' ▾', half, 12)
	mode_label := review_control_caption(mode + ' ▾', if zh || app.review.simple { mode + ' ▾' } else { 'All ▾' },
		half, 12)
	display_y := y + h + review_control_gap
	return [
		ui.with_tooltip(ui.label('review-count', review_control_caption(summary, open, icons - x, 11),
			ui.rect(x, y, icons - x, h), ui.TextStyle{ size: 11, color: theme.muted_foreground }), summary),
		review_control('review:previous', '', translated(.review_previous, zh), 'arrow.up',
			ui.rect(icons, y, h, h), theme, rows.len > 0, false),
		review_control('review:next', '', translated(.review_next, zh), 'arrow.down',
			ui.rect(icons + h + review_control_gap, y, h, h), theme, rows.len > 0, false),
		review_control('review:filter', filter_label, filter, '', ui.rect(x, display_y, half, h),
			theme, app.path != '', selected),
		review_control('review:display', mode_label, mode, '', ui.rect(x + half + review_control_gap,
			display_y, half, h), theme, app.path != '', false),
	]
}

fn review_display_menu(app &Desktop) []ui.MenuItem {
	$if macos {
		return [
			ui.MenuItem{ id: 'review:batch', title: tr(.revision_batch), enabled: app.path != '' },
			ui.MenuItem{ id: 'review:undo-decision', title: tr(.revision_undo), enabled: app.review.decisions.undo.len > 0 },
			ui.MenuItem{ id: 'review:redo-decision', title: tr(.revision_redo), enabled: app.review.decisions.redo.len > 0 },
			ui.MenuItem{ separator: true },
			ui.MenuItem{ id: 'review:previous', title: tr(.review_previous), enabled: app.path != '' },
			ui.MenuItem{ id: 'review:next', title: tr(.review_next), enabled: app.path != '' },
			ui.MenuItem{ separator: true },
			ui.MenuItem{ id: 'review:all', title: tr(.review_all_markup), checked: !app.review.simple, enabled: app.path != '' },
			ui.MenuItem{ id: 'review:simple', title: tr(.review_simple), checked: app.review.simple, enabled: app.path != '' },
			ui.MenuItem{ id: 'review:original', title: tr(.review_original), enabled: app.path != '' },
			ui.MenuItem{ id: 'review:final', title: tr(.review_final), enabled: app.path != '' },
			ui.MenuItem{ separator: true },
		]
	}
	return []
}
