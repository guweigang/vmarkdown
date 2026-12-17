module main

import os
import ui

#include "@VMODROOT/desktop/plugin_error_dialog_darwin.m"

fn C.vmd_show_plugin_error(voidptr, &char, &char, &char, &char, bool) bool

const plugin_error_bar_height = 36.0

fn show_plugin_failure(failure PluginRunFailure, source_link bool) bool {
	title := diagnostic(.plugin_run_failed, failure.command)
	location := failure.location(if failure.file == '' {
		tr(.plugin_studio_draft)
	} else {
		failure.file
	})
	close := tr(.settings_close)
	return C.vmd_show_plugin_error(ui.native_window_handle(), title.str, location.str, failure.detail.str,
		close.str, source_link && failure.file != '' && failure.line > 0)
}

fn plugin_failure_bar(failure PluginRunFailure, frame ui.Rect, scope string, can_jump bool, theme ui.ComponentTheme) ui.Element {
	name := if failure.file == '' { tr(.plugin_studio_draft) } else { os.file_name(failure.file) }
	summary := '${failure.location(name)} — ${failure.summary}'
	details_x := frame.width - 111
	jump_width := if can_jump { 89.0 } else { 0.0 }
	mut parts := [
		ui.with_tooltip(ui.label('plugin-error-summary', summary,
			ui.rect(12, 0, details_x - jump_width - 20, frame.height),
			ui.TextStyle{ color: theme.danger, size: 12, lines: 1 }), summary),
		semantic_settings_button(scope + 'error-details', tr(.plugin_error_details),
			ui.rect(details_x, 4, 74, frame.height - 8), false, true, theme),
		ui.with_tooltip(semantic_settings_button(scope + 'error-close', '×',
			ui.rect(frame.width - 34, 4, 28, frame.height - 8), false, true, theme),
			tr(.settings_close)),
	]
	if can_jump {
		parts << semantic_settings_button('plugin-studio:jump', tr(.plugin_studio_jump),
			ui.rect(details_x - jump_width, 4, jump_width - 6, frame.height - 8), false, true, theme)
	}
	return ui.view('plugin-error-bar', frame, ui.BoxStyle{
		bg:           theme.muted
		border_top:   1
		border_color: theme.border
	}, parts)
}
