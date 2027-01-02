module main

import json2
import net.urllib
import os
import rand
import ui

#include "@VMODROOT/desktop/web_import_dialog_darwin.m"

fn C.vmd_prompt_web_import_url(voidptr, &char, &char, &char, &char, fn (&char))

fn web_import_prompt(completion fn (&char)) {
	title := tr(.import_web)
	hint := tr(.import_web_url)
	action := tr(.import_web_action)
	cancel := tr(.cancel)
	C.vmd_prompt_web_import_url(ui.native_window_handle(), title.str, hint.str, action.str,
		cancel.str, completion)
}

fn prompt_desktop_web_import(_ voidptr) {
	window := unsafe { desktop }
	if !window.script_busy {
		web_import_prompt(import_desktop_web_url)
	}
}

fn import_desktop_web_url(raw &char) {
	if raw != unsafe { nil } {
		mut window := unsafe { desktop }
		window.begin_web_import(unsafe { cstring_to_vstring(raw) })
	}
}

fn (window &DesktopWindow) web_import_menu_items() []ui.MenuItem {
	mut items := [ui.MenuItem{ id: 'import-web', title: tr(.import_web), enabled: !window.script_busy }]
	if window.web_verification_url != '' {
		items << ui.MenuItem{ id: 'import-web-browser', title: tr(.import_web_browser) }
	}
	return items
}

const desktop_script_limit = 2 * 1024 * 1024
const web_import_html_limit = 5 * 1024 * 1024

struct DesktopScriptRequest {
	automation bool
	input      string
	script     string
	command    string
	typescript bool
	parameters []string
}

struct DesktopScriptResponse {
	output string
	result string
	error  string
}

struct DesktopScriptResult {
	slide_images SlideImages
	batch []MacroBatchItem
	debug_source string
	debug_tab int
	trace MacroTrace
	logs []string
	origin         string
	before         string
	path           string
	plugin         bool
	plugin_file    string
	plugin_command string
	studio         bool
	web            WebArticle
	web_url        string
	outcome        DesktopPluginOutcome
	error          string
}

struct DesktopScriptDelivery {
	completed chan DesktopScriptResult = chan DesktopScriptResult{cap: 1}
}

const desktop_script_delivery = &DesktopScriptDelivery{}

struct WebImportInput {
	html string
	url  string
}

struct WebArticle {
	title                 string
	markdown              string
	verification_required bool
}

fn desktop_plugin_directory() string {
	$if desktop_ui_test ? {
		if path := os.getenv_opt('VMD_TEST_PLUGINS') {
			return path
		}
	}
	return os.join_path(os.home_dir(), 'Library', 'Application Support', app_name, 'Plugins')
}

fn desktop_plugin_files() []InstalledDesktopPlugin {
	root := desktop_plugin_directory()
	mut entries := os.ls(root) or { return [] }
	entries.sort()
	mut plugins := []InstalledDesktopPlugin{}
	mut ids := map[string]bool{}
	for entry in entries {
		path := os.join_path(root, entry)
		if !is_desktop_plugin(path) {
			continue
		}
		script := os.read_file(path) or { continue }
		manifest := desktop_plugin_manifest(script) or { continue }
		if ids[manifest.id] {
			continue
		}
		ids[manifest.id] = true
		plugins << InstalledDesktopPlugin{ path: path, manifest: manifest }
		if plugins.len == 32 {
			break
		}
	}
	return plugins
}

fn is_desktop_plugin(path string) bool {
	return os.file_ext(path) in ['.js', '.ts'] && os.is_file(path) && os.file_size(path) <= 128 * 1024
}

fn install_desktop_plugin(path string) ! {
	if !is_desktop_plugin(path) {
		return error(tr(.plugin_invalid))
	}
	install_desktop_plugin_code(os.read_file(path)!, os.file_ext(path))!
}

fn install_desktop_plugin_code(code string, extension string) ! {
	if extension !in ['.js', '.ts'] || code.len > 128 * 1024 { return error(tr(.plugin_invalid)) }
	manifest := desktop_plugin_manifest(code)!
	root := desktop_plugin_directory()
	os.mkdir_all(root, mode: 0o700)!
	destination := os.join_path(root, manifest.id + extension)
	installed := desktop_plugin_files()
	if os.exists(destination) || os.is_link(destination) || installed.len >= 32
		|| installed.any(it.manifest.id == manifest.id) {
		return error(tr(.plugin_install_conflict))
	}
	check_macro_shortcuts(manifest, installed)!
	check_formula_conflict(manifest, installed)!
	if manifest.blocks.len > 0 && installed.any(it.manifest.blocks == manifest.blocks) {
		return error(tr(.plugin_install_conflict))
	}
	mut file := os.open_file(destination, 'wx', 0o600)!
	defer { file.close() }
	file.write_string(code) or {
		os.rm(destination) or {}
		return err
	}
}

fn (window &DesktopWindow) plugin_menu_items() []ui.MenuItem {
	mut items := [ui.MenuItem{
		id:      'plugin:studio'
		title:   tr(.plugin_studio)
		enabled: !window.script_busy
	}, ui.MenuItem{
		id: 'plugin:formula'
		title: tr(.studio_formula)
		enabled: !window.script_busy
	}, ui.MenuItem{
		id:      'plugin:workbench'
		title:   tr(.macro_workbench)
		enabled: !window.script_busy
	}, ui.MenuItem{
		id:      'plugin-studio:templates'
		title:   tr(.macro_templates)
		enabled: !window.script_busy
	}, ui.MenuItem{
		id:      'plugin-studio:record'
		title:   tr(.macro_record)
		enabled: window.can_run_desktop_plugin()
	}, ui.MenuItem{
		id:      'plugin:install'
		title:   tr(.plugin_install)
		enabled: !window.script_busy
	}]
	for plugin in window.local_plugins {
		if plugin.manifest.blocks.len > 0 { continue }
		mut commands := []ui.MenuItem{cap: plugin.manifest.commands.len}
		for command in plugin.manifest.commands {
			commands << ui.MenuItem{
				id:      'plugin:run:' + plugin.manifest.id + ':' + command.id
				title:   command.name
				shortcut: command.shortcut
				enabled: window.can_run_desktop_plugin()
					&& (!window.current().review.tracking || command.writes.len == 0)
			}
		}
		items << ui.MenuItem{
			title:   plugin.manifest.name
			items:   commands
			enabled: commands.any(it.enabled)
		}
	}
	return items
}

fn (window &DesktopWindow) can_run_desktop_plugin() bool {
	app := window.current()
	return !window.script_busy && !studio_is_key() && !window.settings_open && !window.about_open && app.id != '' && !app.read_only
}

fn (mut window DesktopWindow) handle_desktop_script_action(action string) bool {
	match action {
		'plugin:error-details' {
			if failure := window.current().plugin_failure {
				if show_plugin_failure(failure, !window.script_busy) {
					window.open_installed_plugin_error(failure)
				}
			}
		}
		'plugin:error-close' {
			mut app := window.current()
			app.plugin_failure = none
			ui.refresh()
		}
		'plugin:install' {
			if window.script_busy { return true }
			paths := ui.open_file_dialog(
				title:     tr(.plugin_install)
				directory: os.join_path(os.dir(os.dir(os.executable())), 'Resources', 'plugins')
				filters:   [ui.FileDialogFilter{
					name:       'TypeScript / JavaScript'
					extensions: [
						'js',
						'ts',
					]
				}]
			)
			if path := paths[0] {
				mut app := window.current()
				install_desktop_plugin(path) or {
					app.set_status(.desktop_script_failed, err.msg())
					ui.refresh()
					return true
				}
				window.reload_block_plugins()
				app.set_status(.plugin_installed, os.file_name(path))
				window.install_menus()
				ui.refresh()
			}
		}
		'import-web-browser' {
			if window.web_verification_url != '' && !ui.open_url(window.web_verification_url) {
				mut app := window.current()
				app.set_status(.desktop_script_failed, tr(.import_web_browser_failed))
				ui.refresh()
			}
		}
		'import-web' {
			if window.script_busy { return true }
			// Leave menu tracking before presenting the modal input.
			C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, prompt_desktop_web_import)
		}
		else {
			if !action.starts_with('plugin:run:') { return false }
			ids := action.all_after('plugin:run:').split(':')
			if ids.len == 2 {
				for plugin in window.local_plugins {
					if plugin.manifest.id != ids[0] {
						continue
					}
					for command in plugin.manifest.commands {
						if command.id == ids[1] {
							window.begin_desktop_plugin(plugin, command)
							return true
						}
					}
				}
			}
		}
	}
	return true
}

fn (mut window DesktopWindow) begin_desktop_plugin(plugin InstalledDesktopPlugin, command DesktopPluginCommand) {
	mut app := window.current()
	if !window.can_run_desktop_plugin() || (app.review.tracking && command.writes.len > 0)
		|| app.visual.pending_lines > 0 || visual_has_marked_text() {
		return
	}
	if app.source.len > desktop_script_limit {
		app.set_status(.desktop_script_failed, tr(.plugin_document_too_large))
		ui.refresh()
		return
	}
	app.capture_view()
	if 'document.presentation' in command.reads {
		app.prepare_block_output(window.preferences.chinese()) or {
			app.set_status(.desktop_script_failed, err.msg())
			ui.refresh()
			return
		}
	}
	selection := desktop_plugin_selection(app)
	app.plugin_failure = none
	before := app.source
	script := installed_macro_source(plugin, command) or {
		app.plugin_failure = plugin_run_failure(plugin.path, command.name, err.msg())
		ui.refresh()
		return
	}
	answers := window.macro_answers(script,command) or { ui.refresh() return }
	if app.id != window.current().id || app.source != before || window.script_busy { return }
	window.start_desktop_script(.plugin_running)
	spawn desktop_plugin_job(plugin, command, app.id, app.path, before, selection, script, answers)
}

fn (mut window DesktopWindow) begin_web_import(raw string) {
	if window.script_busy { return }
	url := raw.trim_space()
	check_web_import_url(url) or {
		mut app := window.current()
		app.set_status(.desktop_script_failed, tr(.import_web_url))
		ui.refresh()
		return
	}
	origin := window.current().id
	window.web_verification_url = ''
	window.start_desktop_script(.import_web_running)
	spawn web_import_job(url, origin)
}

fn (mut window DesktopWindow) start_desktop_script(status UiText) {
	window.script_busy = true
	mut app := window.current()
	app.set_status(status, '')
	window.install_menus()
	ui.refresh()
}

fn post_desktop_script(result DesktopScriptResult) {
	desktop_script_delivery.completed <- result
	C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, receive_desktop_script)
}

fn receive_desktop_script(_ voidptr) {
	result := <-desktop_script_delivery.completed
	mut window := unsafe { desktop }
	window.finish_desktop_script(result)
}

fn (mut window DesktopWindow) finish_desktop_script(result DesktopScriptResult) {
	window.script_busy = false
	mut active := window.current()
	for mut document in window.documents {
		if document.id == result.origin && document.status in [.import_web_running, .plugin_running] {
			document.set_status(.none, '')
		}
	}
	if result.batch.len > 0 {
		window.finish_macro_batch(result.batch)
		window.install_menus()
		ui.refresh()
		return
	}
	if result.studio {
		window.finish_plugin_studio_run(result)
		return
	}
	if window.empty.status == .import_web_running {
		window.empty.set_status(.none, '')
	}
	defer {
		window.install_menus()
		ui.refresh()
	}
	if result.error != '' {
		if result.plugin {
			for mut document in window.documents {
				if document.id == result.origin {
					document.plugin_failure = plugin_run_failure(result.plugin_file, result.plugin_command, result.error)
					break
				}
			}
		} else {
			active.set_status(.desktop_script_failed, result.error)
		}
		return
	}
	if result.plugin {
		if active.id != result.origin || active.path != result.path || active.source != result.before
			|| !window.can_run_desktop_plugin() || active.visual.pending_lines > 0 || visual_has_marked_text() {
			active.set_status(.desktop_script_failed, tr(.plugin_document_changed))
			return
		}
		if result.outcome.data_request!='' {
			message:=window.request_data(review_digest(result.before),result.outcome.data_request,agent_text('插件或宏','Plugin or macro')) or {
				active.set_status(.desktop_script_failed,err.msg())
				return
			}
			active.set_status(.plugin_message,message)
			return
		}
		if result.outcome.slides.len > 0 {
			show_presentation(active.source, active.block_views, result.outcome.slides, result.outcome.render, result.slide_images, window.preferences.chinese()) or {
				active.set_status(.desktop_script_failed, err.msg())
			}
			return
		}
		if result.outcome.edits.len > 0 || result.outcome.reviews.len > 0 {
			window.apply_plugin_outcome(mut active,result.outcome) or {
				active.set_status(.desktop_script_failed, err.msg())
				return
			}
			active.sync_visual_editor_text()
			ui.refresh()
			active.restore_visual_selection()
		}
		if result.outcome.message != '' {
			active.set_status(.plugin_message, result.outcome.message.limit(240))
		}
		return
	}
	if result.web.verification_required {
		window.web_verification_url = result.web_url
		active.set_status(.import_web_verification, '')
		return
	}
	markdown := result.web.markdown.trim_space() + '\n'
	preview := build_preview(markdown) or {
		active.set_status(.desktop_script_failed, err.msg())
		return
	}
	active.capture_view()
	window.new_tab()
	mut imported := window.current()
	imported.imported_title = result.web.title.replace_each(['/', '-', ':', '-', '\n', ' ', '\r',
		' ']).trim_space().limit(120)
	imported.install_visual_source(markdown, preview, 0)
	window.restore_active()
}

fn desktop_plugin_job(plugin InstalledDesktopPlugin, command DesktopPluginCommand, tab_id string, document_path string, before string, selection ?DesktopPluginSelection, script string, answers map[string]string) {
	result := DesktopScriptResult{
		plugin:         true
		plugin_file:    plugin.path
		plugin_command: command.name
		origin:         tab_id
		before:         before
		path:           document_path
	}
	mut logs := []string{}
	outcome := evaluate_desktop_plugin(script, os.file_ext(plugin.path) == '.ts', plugin.manifest,
		command.id, before, selection, answers, mut logs) or {
		post_desktop_script(DesktopScriptResult{ ...result, error: err.msg() })
		return
	}
	post_plugin_result(DesktopScriptResult{ ...result, outcome: outcome })
}

// Use exactly the bytes that defined the form when running the command.
fn installed_macro_source(plugin InstalledDesktopPlugin, command DesktopPluginCommand) !string {
	if !is_desktop_plugin(plugin.path) { return error(tr(.plugin_invalid)) }
	script := os.read_file(plugin.path)!
	manifest := desktop_plugin_manifest(script)!
	if manifest.id != plugin.manifest.id || !manifest.commands.any(it == command) {
		return error('Plugin command changed. Reload the installed plugins.')
	}
	return script
}

fn evaluate_desktop_plugin(script string, typescript bool, manifest DesktopPluginManifest, command_id string, source string, selection ?DesktopPluginSelection, answers map[string]string, mut logs []string) !DesktopPluginOutcome {
	for command in manifest.commands {
		if command.id != command_id {
			continue
		}
		snapshot := rand.uuid_v4()
		data := desktop_plugin_context(command, source, selection, snapshot, answers)!
		reply := desktop_script_reply('plugin', DesktopScriptRequest{
			automation: command.automation
			input:      data
			script:     script
			command:    command_id
			typescript: typescript
		})!
		logs << reply.output.split_into_lines()
		if reply.error != '' { return error(reply.error) }
		outcome := desktop_plugin_outcome(command, reply.result, snapshot)!
		validate_macro_reviews(source,outcome.reviews)!
		return outcome
	}
	return error('Plugin command no longer exists.')
}

fn web_import_job(url string, id string) {
	web := import_web_article(url) or {
		post_desktop_script(DesktopScriptResult{ origin: id, error: err.msg() })
		return
	}
	post_desktop_script(DesktopScriptResult{ origin: id, web: web, web_url: url })
}

fn check_web_import_url(raw string) ! {
	url := urllib.parse(raw)!
	if url.scheme !in ['http', 'https'] || url.host == '' || raw.len > 8192
		|| raw.contains_any('\r\n\x00') {
		return error('Expected an HTTP or HTTPS URL.')
	}
	if user := url.user {
		if user.username != '' || user.password_set {
			return error('Web import does not accept credentials in the URL.')
		}
	}
}

fn import_web_article(url string) !WebArticle {
	check_web_import_url(url)!
	mut fetch := os.new_process('/usr/bin/curl')
	fetch.set_args(['--disable', '--silent', '--show-error', '--fail', '--location', '--globoff',
		'--max-redirs', '5', '--proto', '=http,https', '--proto-redir', '=http,https',
		'--connect-timeout', '8', '--max-time', '20', '--max-filesize', web_import_html_limit.str(),
		'--user-agent', desktop_http_user_agent, '--header', 'Accept: ' + desktop_http_html_accept,
		'--write-out', '\n%{content_type}\n%{url_effective}', '--', url])
	fetch.set_redirect_stdio()
	fetch.run()
	defer { fetch.close() }
	response := fetch.stdout_slurp()
	fetch.wait()
	if fetch.code != 0 {
		return error(fetch.stderr_slurp().trim_space().limit(240))
	}
	last := response.last_index('\n') or { return error('Missing HTTP response metadata.') }
	body_end := response[..last].last_index('\n') or { return error('Missing HTTP content type.') }
	content := response[body_end + 1..last].split(';')[0].trim_space().to_lower()
	if content !in ['text/html', 'application/xhtml+xml'] || body_end > web_import_html_limit {
		return error('Expected an HTML page no larger than 5 MiB.')
	}
	data := json2.encode(WebImportInput{ html: response[..body_end], url: response[last + 1..] })
	reply := desktop_script_reply('web', DesktopScriptRequest{ input: data })!
	if reply.error != '' { return error(reply.error) }
	result := reply.result
	return json2.decode[WebArticle](result)
}

fn desktop_script_reply(kind string, request DesktopScriptRequest) !DesktopScriptResponse {
	helper := os.join_path(os.dir(os.executable()), 'markdocx-script')
	return desktop_script_reply_at(helper, kind, request)
}

fn desktop_script_reply_at(helper string, kind string, request DesktopScriptRequest) !DesktopScriptResponse {
	if !os.is_file(helper) {
		return error('The vjsx helper is missing from the application bundle.')
	}
	mut process := os.new_process(helper)
	process.set_args([kind])
	process.set_redirect_stdio()
	process.run()
	defer { process.close() }
	// An early helper exit must turn into an I/O error, not SIGPIPE in Desktop.
	if C.fcntl(process.stdio_fd[0], C.F_SETNOSIGPIPE, 1) == -1 {
		if process.pid > 0 {
			process.signal_kill()
			process.wait()
		}
		return error('Could not open the vjsx helper input pipe.')
	}
	process.stdin_write(json2.encode(request) + '\n')
	response := process.stdout_slurp()
	process.wait()
	if process.code != 0 {
		return error('The vjsx helper exited with status ' + process.code.str() + '.')
	}
	return json2.decode[DesktopScriptResponse](response)
}
