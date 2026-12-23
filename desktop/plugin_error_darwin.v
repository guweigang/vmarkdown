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

fn plugin_failure_bar(failure PluginRunFailure, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	name := if failure.file == '' { tr(.plugin_studio_draft) } else { os.file_name(failure.file) }
	summary := '${failure.location(name)} — ${failure.summary}'
	details_x := frame.width - 111
	parts := [
		ui.with_tooltip(ui.label('plugin-error-summary', summary,
			ui.rect(12, 0, details_x - 20, frame.height),
			ui.TextStyle{ color: theme.danger, size: 12, lines: 1 }), summary),
		semantic_settings_button('plugin:error-details', tr(.plugin_error_details),
			ui.rect(details_x, 4, 74, frame.height - 8), false, true, theme),
		ui.with_tooltip(semantic_settings_button('plugin:error-close', '×',
			ui.rect(frame.width - 34, 4, 28, frame.height - 8), false, true, theme),
			tr(.settings_close)),
	]
	return ui.view('plugin-error-bar', frame, ui.BoxStyle{
		bg:           theme.muted
		border_top:   1
		border_color: theme.border
	}, parts)
}

fn append_plugin_runtime_error(mut children []ui.Element, failure PluginRunFailure, top f64, width f64, theme ui.ComponentTheme) f64 {
	children << ui.label('studio-runtime-heading', tr(.plugin_run_failed), ui.rect(12, top, width, 23),
		ui.TextStyle{ size: 13, bold: true, color: theme.foreground })
	name := if failure.file == '' { tr(.plugin_studio_draft) } else { os.file_name(failure.file) }
	mut y := 8.0
	mut content := [
		ui.label('', failure.location(name), ui.rect(12, y, width - 24, 18),
			ui.TextStyle{ size: 11, bold: true, color: theme.danger }),
	]
	y = append_plugin_message_lines(mut content, failure.summary, ui.rect(12, y + 23, width - 24, 0),
		ui.TextStyle{ size: 12, color: theme.foreground }, 17) + 8
	stack := failure.detail.all_after('\n').trim_space()
	if stack != '' {
		mut frames := []ui.Element{}
		end := append_plugin_message_lines(mut frames, stack, ui.rect(9, 7, width - 42, 0),
			ui.TextStyle{ font_family: 'Menlo', size: 11, color: theme.foreground }, 16)
		content << ui.view('studio-runtime-stack', ui.rect(12, y, width - 24, end + 7),
			ui.BoxStyle{ bg: theme.muted, radius: 5 }, frames)
		y += end + 16
	}
	if failure.line > 0 {
		content << semantic_settings_button('plugin-studio:jump', tr(.plugin_studio_jump),
			ui.rect(12, y, width - 24, 28), false, true, theme)
		y += 32
	}
	details_width := (width - 30) / 2
	content << semantic_settings_button('plugin-studio:error-details', tr(.plugin_error_details),
		ui.rect(12, y, details_width, 28), false, true, theme)
	content << semantic_settings_button('plugin-studio:error-close', tr(.settings_close),
		ui.rect(18 + details_width, y, details_width, 28), false, true, theme)
	children << ui.view('studio-runtime-error', ui.rect(12, top + 26, width, y + 38),
		plugin_studio_card(theme), content)
	return top + 26 + y + 50
}
