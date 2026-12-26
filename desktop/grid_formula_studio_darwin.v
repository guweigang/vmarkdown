module main

import ui

fn run_studio_formula(job DesktopScriptResult, script string, typescript bool, decl DesktopFormulaDeclaration, input string) {
	reply := run_table_function(script, typescript, decl, input) or {
		post_desktop_script(DesktopScriptResult{ ...job, error: err.msg() })
		return
	}
	post_desktop_script(DesktopScriptResult{
		...job
		outcome: DesktopPluginOutcome{ message: reply.result }
		logs:    reply.output.split_into_lines()
	})
}

fn run_table_function(script string, typescript bool, decl DesktopFormulaDeclaration, input string) !DesktopScriptResponse {
	reply := desktop_script_reply('formula', DesktopScriptRequest{
		script:     script
		typescript: typescript
		input:      input
		parameters: decl.parameters
	})!
	if reply.error != '' { return error(reply.error) }
	return reply
}

fn (mut window DesktopWindow) install_studio_formula() {
	window.capture_plugin_draft()
	studio := window.plugin_studio
	extension := if studio.path.ends_with('.js') { '.js' } else { '.ts' }
	install_desktop_plugin_code(studio.text, extension) or {
		ui.alert(tr(.studio_formula), err.msg())
		return
	}
	window.local_plugins = desktop_plugin_files()
	window.plugin_studio.pane = 'scripts'
	window.install_menus()
	ui.refresh()
}

fn (window &DesktopWindow) studio_formula_panel(frame ui.Rect, decl DesktopFormulaDeclaration, theme ui.ComponentTheme) ui.Element {
	studio := window.plugin_studio
	width := frame.width - 24
	style := ui.TextStyle{ size: 13, color: theme.foreground }
	mut content := [
		ui.label('', decl.name + '(' + decl.parameters.join(', ') + ')', ui.rect(12, 12, width, 26), style),
		ui.label('', tr(.studio_formula_arguments), ui.rect(12, 44, width, 22), style),
		ui.text_field('plugin-studio:formula-input', '', studio.formula_input, ui.rect(12, 68, width, 30),
			ui.BoxStyle{ bg: theme.background, radius: 6 }, style, 0),
		semantic_settings_button('plugin-studio:run', if window.script_busy {
			tr(.plugin_running)
		} else {
			tr(.plugin_studio_run)
		},
			ui.rect(12, 108, 110, 30), true, !window.script_busy, theme),
		semantic_settings_button('plugin-studio:formula-install', tr(.studio_install),
			ui.rect(12, 148, width, 30), false, !window.script_busy, theme),
	]
	if failure := studio.failure {
		append_plugin_runtime_error(mut content, failure, 190, width, theme)
	} else if studio.error != '' {
		append_plugin_message_lines(mut content, studio.error, ui.rect(12, 190, width, 0),
			ui.TextStyle{ ...style, color: theme.danger }, 18)
	} else if result := studio.test {
		content << ui.label('studio-result', tr(.plugin_studio_result) + '  ' + result.outcome.message,
			ui.rect(12, 190, width, 32), style)
	}
	return ui.scroll('studio-formula-panel', frame, theme.muted, content)
}
