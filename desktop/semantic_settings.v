module main

import math
import os
import time
import ui

const semantic_model_download_url = 'https://huggingface.co/unsloth/embeddinggemma-300m-GGUF/tree/main'

fn workspace_index_scope(root string) string {
	return if root == '' {
		tr(.workspace_search_no_folder)
	} else {
		tr(.workspace_index_scope).replace('{folder}', root)
	}
}

fn workspace_index_error(detail string) string {
	return match detail {
		'helper-missing' { tr(.workspace_semantic_helper_missing) }
		'model-missing' { tr(.workspace_semantic_model_missing) }
		else { diagnostic(.workspace_index_failed, detail) }
	}
}

fn (pane &WorkspaceSearchPane) index_caption(root string) string {
	if root == '' {
		return tr(.workspace_search_no_folder)
	}
	if pane.semantic_status_root != root {
		return tr(.workspace_index_preparing)
	}
	if pane.semantic_error != '' {
		return workspace_index_error(pane.semantic_error)
	}
	progress := pane.semantic_progress
	return match progress.phase {
		'indexing' {
			tr(.workspace_index_progress).replace('{done}', progress.completed.str()).replace('{total}', progress.total.str())
		}
		'committing' { tr(.workspace_index_committing) }
		'ready' {
			if progress.total >= 0 {
				tr(.workspace_index_ready_count).replace('{total}', progress.total.str())
			} else {
				tr(.workspace_index_ready)
			}
		}
		else { tr(.workspace_index_preparing) }
	}
}

fn (pane &WorkspaceSearchPane) index_details(root string) string {
	progress := pane.semantic_progress
	status := pane.index_caption(root)
	if progress.phase != 'indexing' || progress.file == '' || pane.semantic_status_root != root {
		return status
	}
	detail := if progress.segments > 0 {
		tr(.workspace_index_segments).replace('{file}', progress.file).replace('{done}', progress.embedded.str()).replace('{total}', progress.segments.str())
	} else {
		progress.file
	}
	return status + ' · ' + detail
}

fn (pane &WorkspaceSearchPane) show_index_activity(root string) bool {
	return pane.semantic_status_root == root && (pane.semantic_indexing
		&& time.ticks() - pane.semantic_started >= 400)
}

fn index_progress_fraction(progress WorkspaceIndexProgress) f64 {
	if progress.total <= 0 {
		return 0
	}
	file_fraction := if progress.segments > 0 {
		f64(progress.embedded) / progress.segments
	} else {
		0.0
	}
	return math.min(1.0, (progress.completed + file_fraction) / progress.total)
}

fn (pane &WorkspaceSearchPane) index_activity(root string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	progress := pane.semantic_progress
	height := frame.height
	show_passages := progress.phase == 'indexing' && progress.segments > 0
	style := ui.TextStyle{ color: theme.primary, size: 11, align: .center, valign: .middle }
	caption := pane.index_caption(root)
	files := if progress.phase == 'indexing' && ui.measure_text_width(caption, style) + 4 > frame.width {
		tr(.workspace_index_files_count).replace('{done}', progress.completed.str()).replace('{total}', progress.total.str())
	} else {
		caption
	}
	mut elements := [ui.label('semantic-index-progress', files,
		ui.rect(0, 0, frame.width, if show_passages { 13.0 } else { height - 6 }),
		style)]
	if show_passages {
		passages := tr(.workspace_index_passage_count).replace('{done}', progress.embedded.str()).replace('{total}', progress.segments.str())
		elements << ui.label('semantic-index-passages', passages,
			ui.rect(0, 13, frame.width, 13), ui.TextStyle{ ...style, color: theme.foreground })
	}
	if progress.total > 0 {
		width := math.min(120.0, frame.width * 0.75)
		start := (frame.width - width) / 2
		fill := width * index_progress_fraction(progress)
		elements << ui.view('', ui.rect(start, height - 4, width, 2), ui.BoxStyle{ bg: theme.border, radius: 1 }, [])
		if fill > 0 {
			elements << ui.view('', ui.rect(start, height - 4, fill, 2), ui.BoxStyle{ bg: theme.primary, radius: 1 }, [])
		}
	}
	return ui.with_tooltip(ui.view('semantic-index-activity', frame,
		ui.BoxStyle{ transparent: true }, elements), pane.index_details(root) + '\n' + workspace_index_scope(root))
}

fn (window &DesktopWindow) settings_index_file() ?string {
	pane := window.search
	index := pane.semantic_index
	if pane.semantic_indexing || pane.semantic_progress.phase != 'ready'
		|| index.root != window.directory.root || index.revision != pane.semantic_revision
		|| index.model_path != window.settings_model || !os.is_file(index.database) {
		return none
	}
	stamp := workspace_file_stamp(window.settings_model) or { return none }
	if stamp != index.model_stamp {
		return none
	}
	return index.database
}

fn (window &DesktopWindow) semantic_settings_view(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	width := math.max(0.0, math.min(620.0, frame.width - 40))
	x := (frame.width - width) / 2
	top := 24.0
	has_model := os.is_file(window.settings_model)
	model_height := if window.settings_error != '' { 184.0 } else { 144.0 }
	return ui.scroll('semantic-settings', frame, theme.background, [
		ui.label('settings-section', if window.preferences.chinese() { '设置  /  工作区' } else { 'Settings  /  Workspace' },
			ui.rect(x, top, width - 98, 18), ui.TextStyle{ size: 12, color: theme.muted_foreground }),
		ui.label('settings-title', tr(.workspace_semantic_search),
			ui.rect(x, top + 18, math.max(0.0, width - 98), 30),
			ui.TextStyle{ size: 20, bold: true, color: theme.foreground }),
		semantic_settings_button('settings-close', tr(.settings_close),
			ui.rect(x + width - 80, top + 12, 80, 30), true, true, theme),
		window.semantic_model_card(ui.rect(x, top + 56, width, model_height), has_model, theme),
		window.settings_workspace_index_card(frame, theme),
	])
}

fn (window &DesktopWindow) settings_workspace_index_card(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	width := math.max(0.0, math.min(620.0, frame.width - 40))
	model_height := if window.settings_error != '' { 184.0 } else { 144.0 }
	return window.semantic_index_card(ui.rect((frame.width - width) / 2, 96 + model_height, width, 136),
		os.is_file(window.settings_model), theme)
}

fn (window &DesktopWindow) empty_index_activity(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	root := window.directory.root
	return ui.view('semantic-empty-activity', frame, ui.BoxStyle{ transparent: true },
		if window.search.show_index_activity(root) {
			[window.search.index_activity(root, ui.rect(0, 0, frame.width, frame.height), theme)]
		} else {
			[]ui.Element{}
		})
}

fn semantic_settings_card_style(theme ui.ComponentTheme) ui.BoxStyle {
	return ui.BoxStyle{
		bg:            theme.muted
		radius:        10
		border_top:    1
		border_bottom: 1
		border_left:   1
		border_right:  1
		border_color:  theme.border
	}
}

fn semantic_settings_card_heading(title string, symbol string, width f64, theme ui.ComponentTheme) []ui.Element {
	return [
		ui.view('', ui.rect(16, 14, 30, 30),
			ui.BoxStyle{ bg: theme.background, radius: 8 }, [
				ui.Element{
					...ui.image('', 'symbol:' + symbol, ui.rect(7, 7, 16, 16))
					text_style: ui.TextStyle{ color: theme.primary }
				},
			]),
		ui.label('', title, ui.rect(56, 14, math.max(0.0, width - 56), 30),
			ui.TextStyle{ size: 14, bold: true, color: theme.foreground }),
	]
}

fn semantic_settings_button(id string, label string, frame ui.Rect, primary bool, enabled bool, theme ui.ComponentTheme) ui.Element {
	button := ui.Element{
		...ui.button(id, label, frame,
			ui.BoxStyle{
				bg:     if primary { theme.primary } else { theme.background }
				radius: 8
			}, ui.TextStyle{
				size:  12
				bold:  primary
				align: .center
				color: if primary { theme.primary_foreground } else { theme.foreground }
			})
		enabled: enabled
	}
	return if primary { primary_action_button(button, theme) } else { button }
}

fn semantic_settings_path(path string) string {
	home := os.home_dir().trim_right(os.path_separator)
	if home != '' && path.starts_with(home + os.path_separator) {
		return '~' + path[home.len..]
	}
	return path
}

fn (window &DesktopWindow) semantic_model_card(frame ui.Rect, has_model bool, theme ui.ComponentTheme) ui.Element {
	width := frame.width
	muted := ui.TextStyle{ size: 12, color: theme.muted_foreground }
	button_title := if has_model {
		tr(.settings_change_model)
	} else {
		tr(.workspace_semantic_choose_model)
	}
	button_width := math.ceil(ui.measure_text_width(button_title, muted)) + 26
	button_x := width - 16 - button_width
	mut elements := semantic_settings_card_heading(tr(.settings_model_path), 'cpu', button_x - 10,
		theme)
	elements << semantic_settings_button('settings-choose-model', button_title,
		ui.rect(button_x, 14, button_width, 30), false, true, theme)
	elements << ui.view('', ui.rect(16, 53, math.max(0.0, width - 32), 1),
		ui.BoxStyle{ bg: theme.border }, [])
	if has_model {
		elements << ui.with_tooltip(ui.label('settings-model-name', os.file_name(window.settings_model),
			ui.rect(16, 61, width - 32, 22), ui.TextStyle{ size: 14, bold: true, color: theme.foreground }),
			window.settings_model)
		elements << ui.with_tooltip(ui.label('settings-model-path', semantic_settings_path(window.settings_model),
			ui.rect(16, 85, width - 32, 19), muted), window.settings_model)
	} else {
		elements << ui.label('settings-model-path', tr(.workspace_semantic_model_missing),
			ui.rect(16, 65, width - 32, 40), ui.TextStyle{ ...muted, lines: 2 })
	}
	download := tr(.settings_model_download)
	link_style := ui.TextStyle{ size: 12, color: theme.primary, align: .left }
	link_width := math.min(width - 32, math.ceil(ui.measure_text_width(download, link_style)) + 12)
	elements << ui.with_tooltip(ui.button('settings-download-model', download,
		ui.rect(16, 108, link_width, 25), ui.BoxStyle{ transparent: true }, link_style),
		semantic_model_download_url)

	if window.settings_error != '' {
		elements << ui.with_tooltip(ui.label('settings-model-error', window.settings_error,
			ui.rect(16, 143, width - 32, 32),
			ui.TextStyle{ ...muted, color: theme.danger, lines: 2 }), window.settings_error)
	}
	return ui.view('settings-model-card', frame, semantic_settings_card_style(theme), elements)
}

fn (window &DesktopWindow) semantic_index_card(frame ui.Rect, has_model bool, theme ui.ComponentTheme) ui.Element {
	width := frame.width
	root := window.directory.root
	pane := window.search
	muted := ui.TextStyle{ size: 12, color: theme.muted_foreground }
	index_file := window.settings_index_file()
	mut heading_width := width - 16
	mut elements := []ui.Element{}
	$if macos {
		button_title := tr(.workspace_index_show_in_finder)
		button_width := math.ceil(ui.measure_text_width(button_title, muted)) + 26
		button_x := width - 16 - button_width
		heading_width = button_x - 10
		elements << semantic_settings_button('settings-reveal-index', button_title,
			ui.rect(button_x, 14, button_width, 30), false, index_file != none, theme)
	}
	elements << semantic_settings_card_heading(tr(.settings_workspace_index), 'folder',
		heading_width, theme)
	elements << ui.view('', ui.rect(16, 53, math.max(0.0, width - 32), 1),
		ui.BoxStyle{ bg: theme.border }, [])
	if root == '' {
		elements << ui.label('settings-index-state', tr(.workspace_search_no_folder),
			ui.rect(16, 65, width - 32, 40), ui.TextStyle{ ...muted, lines: 2 })
	} else {
		elements << ui.with_tooltip(ui.label('settings-index-scope', semantic_settings_path(root),
			ui.rect(16, 62, width - 32, 23), ui.TextStyle{ size: 13, color: theme.foreground }), root)
		if has_model {
			status := pane.index_caption(root)
			color := if pane.semantic_status_root == root && pane.semantic_error != '' {
				theme.danger
			} else if index_file != none {
				theme.success
			} else {
				theme.muted_foreground
			}
			elements << ui.with_tooltip(ui.label('settings-index-state', status,
				ui.rect(16, 86, width - 32, 28), ui.TextStyle{ ...muted, color: color }),
				pane.index_details(root))
		}
		if has_model && pane.semantic_status_root == root && pane.semantic_progress.phase == 'indexing'
			&& pane.semantic_progress.total > 0 {
			progress_width := math.max(0.0, width - 32)
			elements << ui.view('', ui.rect(16, 115, progress_width, 3),
				ui.BoxStyle{ bg: theme.border, radius: 2 }, [])
			fill := progress_width * index_progress_fraction(pane.semantic_progress)
			if fill > 0 {
				elements << ui.view('', ui.rect(16, 115, fill, 3),
					ui.BoxStyle{ bg: theme.primary, radius: 2 }, [])
			}
		}
	}
	return ui.view('settings-index-card', frame, semantic_settings_card_style(theme), elements)
}

fn (mut window DesktopWindow) handle_settings_action(action string) bool {
	if action == 'settings' {
		if !window.settings_open {
			mut app := window.current()
			if !window.search.visible {
				app.capture_view()
			}
			window.settings_model = if folder := workspace_semantic_directory() {
				workspace_semantic_model(folder)
			} else {
				''
			}
			window.settings_error = ''
			window.settings_open = true
			ui.refresh()
		}
		return true
	}
	if !window.settings_open { return false }
	match action {
		'settings-close', 'close' {
			window.settings_open = false
			window.restore_active()
			if window.search.visible {
				ui.focus(workspace_query_id)
			}
		}
		'settings-choose-model' { window.choose_workspace_semantic_model() }
		'settings-download-model' {
			if !ui.open_url(semantic_model_download_url) {
				window.settings_error = tr(.settings_model_download_failed)
				ui.refresh()
			}
		}
		'settings-reveal-index' {
			$if macos {
				if path := window.settings_index_file() {
					reveal_workspace_index_in_finder(path)
				}
			}
		}
		else {
			if action.starts_with('appearance:') || action.starts_with('language:') {
				return window.handle_preferences(action)
			}
		}
	}
	return true
}
