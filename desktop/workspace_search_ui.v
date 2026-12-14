module main

import math
import ui

const workspace_query_id = 'workspace-search-query'
const workspace_results_id = 'workspace-search-results'

struct WorkspaceSearchPane {
mut:
	visible    bool
	mode       DesktopMode
	query      string
	generation int
	running    bool
	cancel     chan bool = chan bool{cap: 1}
	result     WorkspaceSearchResult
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

fn workspace_hit_caption(hit WorkspaceHit) string {
	text := hit.text.runes()
	before := int(math.min(hit.column, hit.text.len))
	start := int(math.max(0, hit.text[..before].runes().len - 24))
	end := int(math.min(text.len, start + 96))
	left := if start > 0 { '…' } else { '' }
	right := if end < text.len { '…' } else { '' }
	return '${hit.line}   ' + left + text[start..end].string().trim_space() + right
}

fn (pane &WorkspaceSearchPane) overlay(root string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	width := math.max(240, math.min(frame.width - 32, 640))
	height := math.max(180, math.min(frame.height - 100, 490))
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
	mut previous := WorkspaceHit{}
	mut y := 0.0
	for i, hit in pane.result.hits {
		if i == 0 || hit.path != previous.path || hit.tab_id != previous.tab_id {
			rows << ui.with_tooltip(ui.label('', hit.label, ui.rect(10, y, width - 62, 26),
				ui.TextStyle{ ...style, bold: true }), hit.label)
			y += 27
		}
		caption := workspace_hit_caption(hit)
		button := ui.button_view('workspace-search-hit:' + i.str(),
			ui.rect(6, y, width - 44, 28), ui.BoxStyle{ bg: theme.background, radius: 4 },
			[ui.label('', caption, ui.rect(9, 0, width - 66, 28), style)])
		rows << ui.with_tooltip(ui.Element{ ...button, accessibility_label: caption }, hit.text)
		y += 30
		previous = hit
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
		ui.scroll(workspace_results_id, ui.rect(14, 112, width - 28, height - 126), theme.muted,
			rows),
	])
}
