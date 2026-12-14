module main

import math
import ui

const workspace_query_id = 'workspace-search-query'
const workspace_results_id = 'workspace-search-results'
const workspace_group_height = 27.0
const workspace_hit_step = 30.0
const workspace_hit_height = 28.0

fn workspace_match_background(dark bool) u32 {
	return if dark { u32(0x665020) } else { u32(0xffe391) }
}

struct WorkspaceSearchPane {
mut:
	visible    bool
	mode       DesktopMode
	query      string
	generation int
	running    bool
	cancel     chan bool = chan bool{cap: 1}
	result     WorkspaceSearchResult
	selected   int
	scroll_y   f64
	mount_y    f64
}

fn handle_workspace_search_key(key ui.KeyCode) bool {
	mut window := unsafe { desktop }
	if !window.search.visible {
		return false
	}
	match key {
		.escape {
			window.handle_workspace_search('workspace-search-close')
		}
		.enter, .kp_enter {
			if hit := window.search.result.hits[window.search.selected] {
				window.open_workspace_hit(hit)
			}
		}
		.up, .down {
			hits := window.search.result.hits
			next := window.search.selected + if key == .up { -1 } else { 1 }
			if next >= 0 && next < hits.len {
				window.search.selected = next
				mut y := f64(next) * workspace_hit_step
				for i in 0 .. next + 1 {
					if workspace_hit_starts_group(hits, i) {
						y += workspace_group_height
					}
				}
				ui.scroll_to_rect(workspace_results_id, 0, y, 1, workspace_hit_height)
				window.search.scroll_y = ui.scroll_offset(workspace_results_id)
				ui.request_refresh()
			}
		}
		else {
			return false
		}
	}
	return true
}

fn (mut window DesktopWindow) handle_workspace_search(action string) bool {
	match action {
		'workspace-search', 'workspace-search-open' {
			if window.search.visible {
				ui.focus(workspace_query_id)
				return true
			}
			mut app := window.current()
			app.capture_view()
			window.search.mode = app.mode
			window.search.visible = true
			window.schedule_workspace_search()
			ui.focus(workspace_query_id)
		}
		'workspace-search-close' {
			window.close_workspace_search()
			window.restore_active()
			if window.current().mode == .preview {
				focus_document_preview()
			}
		}
		workspace_query_id {
			if window.search.visible {
				value := ui.text(workspace_query_id)
				if value != window.search.query {
					window.search.query = value
					window.schedule_workspace_search()
				}
			}
		}
		else {
			if !window.search.visible || !action.starts_with('workspace-search-hit:') {
				return false
			}
			index := action.all_after('workspace-search-hit:').int()
			if hit := window.search.result.hits[index] {
				window.open_workspace_hit(hit)
			}
		}
	}
	return true
}

fn (mut window DesktopWindow) close_workspace_search() {
	window.search.cancel.try_push(true)
	window.search.visible = false
	window.search.generation++
	ui.refresh()
}

fn (mut window DesktopWindow) schedule_workspace_search() {
	window.search.cancel.try_push(true)
	window.search.generation++
	window.search.result = WorkspaceSearchResult{}
	window.search.selected = 0
	window.search.scroll_y = 0
	window.search.running = window.directory.root != '' && window.search.query.trim_space() != ''
	if window.search.running {
		generation := window.search.generation
		ui.after(0.18, fn [generation] () {
			begin_workspace_search(generation)
		})
	}
	ui.refresh()
}

fn (window &DesktopWindow) workspace_search_buffers() []SearchBuffer {
	mut buffers := []SearchBuffer{}
	for document in window.documents {
		if document.path == '' {
			if document.source != '' {
				buffers << SearchBuffer{
					id:     document.id
					label:  document.title()
					source: document.source
				}
			}
		} else if document.dirty() {
			path := window.directory.relative_file(document.path) or { continue }
			buffers << SearchBuffer{
				id:     document.id
				path:   document.path
				label:  path
				source: document.source
			}
		}
	}
	return buffers
}

fn begin_workspace_search(generation int) {
	mut window := unsafe { desktop }
	if !window.search.visible || window.search.generation != generation {
		return
	}
	cancel := chan bool{cap: 1}
	completed := chan WorkspaceSearchResult{cap: 1}
	window.search.cancel = cancel
	spawn workspace_search_job(WorkspaceSearchInput{
		root:    window.directory.root
		query:   window.search.query
		buffers: window.workspace_search_buffers()
	}, cancel, completed)
	collect_workspace_search(generation, completed)
}

fn collect_workspace_search(generation int, completed chan WorkspaceSearchResult) {
	mut window := unsafe { desktop }
	if !window.search.visible || window.search.generation != generation {
		return
	}
	mut result := WorkspaceSearchResult{}
	if completed.try_pop(mut result) == .success {
		window.search.result = result
		window.search.running = false
		ui.refresh()
		ui.scroll_to_offset(workspace_results_id, 0)
		return
	}
	ui.after(0.05, fn [generation, completed] () {
		collect_workspace_search(generation, completed)
	})
}

fn (mut window DesktopWindow) open_workspace_hit(hit WorkspaceHit) {
	query := window.search.query
	mut active := window.current()
	active.capture_view()
	previous := window.active
	if hit.path != '' {
		window.open_tab(hit.path) or {
			window.search.result.detail = err.msg()
			ui.refresh()
			return
		}
	} else {
		mut index := -1
		for i, document in window.documents {
			if document.id == hit.tab_id {
				index = i
				break
			}
		}
		if index < 0 {
			window.schedule_workspace_search()
			return
		}
		window.active = index
	}
	mut document := window.current()
	if !document.prepare_workspace_hit(hit, query, window.search.mode) {
		window.active = previous
		window.schedule_workspace_search()
		return
	}
	window.close_workspace_search()
	window.restore_active()
	document.reveal_workspace_hit_horizontally()
	if document.mode == .preview {
		focus_document_preview()
	}
}

fn workspace_hit_excerpt(hit WorkspaceHit, query string, width f64, style ui.TextStyle) (string, []ui.TextViewRange) {
	text := hit.text.runes()
	column := int(math.max(0, math.min(hit.column, hit.text.len)))
	first := hit.text[..column].runes().len
	match_end := int(math.min(text.len, first + query.runes().len))
	line := '${hit.line}   '
	mut start := int(math.max(0, first - 24))
	for start < first {
		// Keep the hit in view when a narrow pane cannot show all its context.
		prefix := line + if start > 0 { '…' } else { '' }
		if ui.measure_text_width(prefix + text[start..match_end].string() + '…', style) <= width {
			break
		}
		start++
	}
	prefix := line + if start > 0 { '…' } else { '' }
	mut end := int(math.min(text.len, start + 96))
	mut caption := prefix + text[start..end].string() + if end < text.len { '…' } else { '' }
	if ui.measure_text_width(caption, style) > width {
		mut low := start
		mut high := end
		for low < high {
			mid := (low + high + 1) / 2
			if ui.measure_text_width(prefix + text[start..mid].string() + '…', style) <= width {
				low = mid
			} else {
				high = mid - 1
			}
		}
		end = low
		caption = prefix + text[start..end].string() + '…'
	}
	mut matches := []ui.TextViewRange{}
	if query != '' {
		from := text[..start].string().len
		to := from + text[start..end].string().len
		mut offset := 0
		for offset < to {
			match_start := hit.text.index_after(query, offset) or { break }
			offset = match_start + query.len
			lo := math.max(from, match_start)
			hi := math.min(to, offset)
			if lo < hi {
				matches << ui.TextViewRange{ start: prefix.len + lo - from, end: prefix.len + hi - from }
			}
		}
	}
	return caption, matches
}

fn workspace_hit_labels(caption string, matches []ui.TextViewRange, style ui.TextStyle, background u32) []ui.Element {
	mut labels := []ui.Element{}
	mut cursor := 0
	mut x := 9.0
	reference := ui.measure_text_width('nn', style)
	for i in 0 .. matches.len + 1 {
		match_ := matches[i] or { ui.TextViewRange{ start: caption.len, end: caption.len } }
		if cursor < match_.start {
			plain := caption[cursor..match_.start]
			labels << ui.label('', plain, ui.rect(x, 0, ui.measure_text_width(plain, style) + 2,
				workspace_hit_height), style)
			x += ui.measure_text_width('n' + plain + 'n', style) - reference
		}
		if match_.start < match_.end {
			keyword := caption[match_.start..match_.end]
			advance := ui.measure_text_width('n' + keyword + 'n', style) - reference
			label_width := ui.measure_text_width(keyword, style) + 2
			labels << ui.view('', ui.rect(x, 4, label_width, workspace_hit_height - 8), ui.BoxStyle{
				bg:     background
				radius: 3
			}, [ui.label('', keyword, ui.rect(0, 0, label_width, workspace_hit_height - 8), style)])
			x += advance
		}
		cursor = match_.end
	}
	return labels
}

fn workspace_hit_starts_group(hits []WorkspaceHit, index int) bool {
	return index == 0 || hits[index].path != hits[index - 1].path
		|| hits[index].tab_id != hits[index - 1].tab_id
}

fn workspace_search_height(window_height f64) f64 {
	return math.max(180, math.min(window_height - 100, 490)) - 126
}

fn (mut pane WorkspaceSearchPane) track_scroll() {
	pane.scroll_y = ui.scroll_offset(workspace_results_id)
	if math.abs(pane.scroll_y - pane.mount_y) > workspace_search_height(ui.bounds().height) / 2 {
		ui.request_refresh()
	}
}

fn (mut pane WorkspaceSearchPane) overlay(root string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	width := math.max(240, math.min(frame.width - 32, 640))
	results_height := workspace_search_height(frame.height)
	height := results_height + 126
	input_height := $if windows { 30.0 } $else { 34.0 }
	input_frame := ui.rect(14, 44 + (34 - input_height) / 2, width - 28, input_height)
	style := ui.TextStyle{ color: theme.foreground, size: 13, valign: .middle }
	muted := ui.TextStyle{ color: theme.muted_foreground, size: 11, valign: .middle }
	input := ui.text_field_with_change(workspace_query_id, tr(.workspace_search_placeholder), pane.query,
		input_frame, ui.BoxStyle{
			bg:            theme.background
			radius:        7
			border_top:    1
			border_bottom: 1
			border_left:   1
			border_right:  1
			border_color:  theme.border
		}, ui.TextStyle{ ...style, size: 16 }, 0)
	close_frame := ui.rect(width - 44, 7, 30, 30)
	close_glass := control_glass('workspace-search-close', close_frame, theme)
	mut close_button := toolbar_icon_at('workspace-search-close', tr(.close_search), 'xmark',
		close_frame, 14, false, theme)
	$if windows {
		close_button = ui.Element{ ...close_button, box: close_glass.box }
	}
	mut rows := []ui.Element{}
	mut y := 0.0
	hits := pane.result.hits
	match_background := workspace_match_background(desktop_is_dark())
	pane.mount_y = pane.scroll_y
	top := pane.mount_y - results_height
	bottom := pane.mount_y + 2 * results_height
	for i, hit in hits {
		if workspace_hit_starts_group(hits, i) {
			if y + workspace_group_height > top && y < bottom {
				rows << ui.with_tooltip(ui.label('workspace-search-group:${i}', hit.label,
					ui.rect(10, y, width - 62, 26), ui.TextStyle{ ...style, bold: true }), hit.label)
			}
			y += workspace_group_height
		}
		if y + workspace_hit_height <= top || y >= bottom {
			y += workspace_hit_step
			continue
		}
		selected := pane.selected == i
		border := if selected { 1.0 } else { 0.0 }
		row_style := ui.TextStyle{ ...style, bold: selected }
		caption, matches := workspace_hit_excerpt(hit, pane.query, width - 66, row_style)
		button := ui.button_view('workspace-search-hit:' + i.str(),
			ui.rect(6, y, width - 44, workspace_hit_height), ui.BoxStyle{
				bg:            theme.background
				radius:        4
				border_top:    border
				border_right:  border
				border_bottom: border
				border_left:   border
				border_color:  theme.primary
			}, workspace_hit_labels(caption, matches, row_style, match_background))
		rows << ui.with_tooltip(ui.Element{ ...button, accessibility_label: caption }, hit.text)
		y += workspace_hit_step
	}
	if y > 0 {
		rows << ui.view('workspace-search-extent', ui.rect(0, y - 1, 1, 1),
			ui.BoxStyle{ transparent: true }, [])
	}
	status := if root == '' {
		tr(.workspace_search_no_folder)
	} else if pane.running {
		tr(.workspace_search_running)
	} else if pane.result.detail != '' {
		diagnostic(.workspace_search_failed, pane.result.detail)
	} else if pane.result.hits.len > 0 {
		tr(.workspace_search_count).replace('{count}', pane.result.hits.len.str() +
			if pane.result.limited { '+' } else { '' })
	} else if pane.query.trim_space() != '' {
		tr(.workspace_search_empty)
	} else {
		root
	}
	return ui.view('workspace-search', ui.rect((frame.width - width) / 2, header_height + 12, width,
		height), ui.BoxStyle{ bg: theme.muted, radius: 9, border_top: 1, border_bottom: 1, border_left: 1, border_right: 1, border_color: theme.border }, [
		ui.label('', tr(.workspace_search), ui.rect(16, 11, width - 72, 23),
			ui.TextStyle{ ...style, size: 15, bold: true }),
		close_glass,
		close_button,
		input,
		ui.with_tooltip(ui.label('', status, ui.rect(16, 85, width - 32, 23), muted), status),
		ui.scroll(workspace_results_id, ui.rect(14, 112, width - 28, results_height), theme.muted,
			rows),
	])
}
