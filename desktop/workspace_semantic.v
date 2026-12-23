module main

import crypto.sha256
import json2
import os
import rand
import strings
import time
import ui
import vmarkdown

struct WorkspaceSemanticHit {
	path   string
	digest string
	start  int
	end    int
	line   int
	text   string
}

struct WorkspaceSemanticResponse {
	hits   []WorkspaceSemanticHit
	detail string
}

struct WorkspaceIndexProgress {
	phase     string
	completed int
	total     int = -1
	file      string
	segments  int
	embedded  int
}

fn read_workspace_index_progress(path string) ?WorkspaceIndexProgress {
	content := os.read_file(path) or { return none }
	return json2.decode[WorkspaceIndexProgress](content) or { return none }
}

struct WorkspaceSemanticJob {
	cancel chan bool = chan bool{cap: 1}
	root            string
	query           string
	generation      int
	revision        int
	index           WorkspaceSemanticIndex
	config_revision int
	output          string
}

struct WorkspaceSemanticIndex {
	root         string
	database     string
	key          string
	stamp        string
	revision     int
	model_path   string
	model_stamp  string
	model_digest string
}

struct WorkspaceSemanticUpdate {
	index    WorkspaceSemanticIndex
	changed  bool
	progress WorkspaceIndexProgress
	result   WorkspaceSearchResult
}

struct WorkspaceSemanticWork {
	job  WorkspaceSemanticJob
	done chan WorkspaceSemanticUpdate
}

struct WorkspaceSemanticSession {
mut:
	process   &os.Process = unsafe { nil }
	identity  string
	last_used i64
}

const semantic_session_idle_ms = i64(30_000)

fn (mut session WorkspaceSemanticSession) close() {
	if session.process != unsafe { nil } {
		session.process.close()
		session.process.wait()
		session.process = unsafe { nil }
		session.identity = ''
	}
}

fn workspace_semantic_directory() !string {
	if path := os.getenv_opt('VMARKDOWN_SEMANTIC_DIR') {
		return os.real_path(path)
	}
	return os.join_path(os.user_cache_dir()!, 'VMarkdown', 'semantic')
}

fn workspace_semantic_helper(directory string) string {
	if path := os.getenv_opt('VMARKDOWN_SEMANTIC_HELPER') {
		return os.real_path(path)
	}
	name := $if windows { 'vmarkdown-semantic.exe' } $else { 'vmarkdown-semantic' }
	bundled := os.join_path(os.dir(os.executable()), name)
	return if os.is_file(bundled) { bundled } else { os.join_path(directory, name) }
}

fn workspace_semantic_model(directory string) string {
	if path := os.read_file(os.join_path(directory, 'model-path')) {
		return path
	}
	if path := os.getenv_opt('VMARKDOWN_SEMANTIC_MODEL') {
		return os.real_path(path)
	}
	return os.join_path(directory, 'model.gguf')
}

fn workspace_semantic_stamp(root string) !string {
	mut data := strings.new_builder(1024)
	for path in vmarkdown.semantic_workspace_files(root)! {
		stamp := workspace_file_stamp(path)!
		data.write_string('${path.len}:${path}:${stamp}\n')
	}
	return sha256.hexhash(data.str())
}

fn workspace_file_stamp(path string) !string {
	$if macos {
		return workspace_file_stamp_macos(path)
	} $else {
		stat := os.stat(path)!
		return '${stat.dev}:${stat.inode}:${stat.size}:${stat.mtime}:${stat.ctime}'
	}
}

fn run_workspace_semantic(job WorkspaceSemanticJob, mut session WorkspaceSemanticSession) !WorkspaceSemanticUpdate {
	directory := workspace_semantic_directory()!
	helper := workspace_semantic_helper(directory)
	if !os.is_file(helper) {
		return error('helper-missing')
	}
	model := workspace_semantic_model(directory)
	model_stamp := workspace_file_stamp(model) or { return error('model-missing') }
	root := os.real_path(job.root)
	model_digest := if model == job.index.model_path && model_stamp == job.index.model_stamp {
		job.index.model_digest
	} else {
		vmarkdown.semantic_model_fingerprint(model)!
	}
	key := sha256.hexhash('semantic-v1:${root.len}:${root}:${model_digest}')
	database := os.join_path(directory, key + '.sqlite')
	identity := json2.encode([helper, model, model_stamp, database])
	if session.identity != identity {
		session.close()
	}
	stamp := workspace_semantic_stamp(root)!
	index := WorkspaceSemanticIndex{
		root:         job.root
		database:     database
		key:          key
		stamp:        stamp
		revision:     job.revision
		model_path:   model
		model_stamp:  model_stamp
		model_digest: model_digest
	}
	needs_sync := job.index.key != key || job.index.stamp != stamp
		|| job.index.revision != job.revision || !os.is_file(database)
	if !needs_sync && job.generation < 0 {
		return WorkspaceSemanticUpdate{ index: index }
	}
	os.mkdir_all(directory)!
	output := job.output
	progress_path := output + '.progress'
	$if !macos {
		if needs_sync {
			os.write_file(progress_path, json2.encode(WorkspaceIndexProgress{ phase: 'preparing' })) or {}
		}
	}
	defer {
		os.rm(output) or {}
		os.rm(progress_path) or {}
	}
	args := ['--desktop', model, root, database, output, job.query,
		if needs_sync { 'sync' } else { 'search' }]
	mut index_progress := WorkspaceIndexProgress{}
	response := if needs_sync {
		// Run indexing with one model in memory, even when a search session was warm.
		session.close()
		$if macos {
			reply, latest := run_workspace_index_stream(helper, args, job, 2 * time.minute)!
			index_progress = latest
			reply
		} $else {
			run_workspace_semantic_once(helper, args)!
		}
	} else {
		$if macos {
			session.search(helper, model, identity, [root, database, job.query]) or {
				session.close()
				run_workspace_semantic_once(helper, args)!
			}
		} $else {
			run_workspace_semantic_once(helper, args)!
		}
	}
	if response.detail != '' {
		return error(response.detail)
	}
	if (workspace_file_stamp(model) or { '' }) != model_stamp {
		session.close()
		return error('embedding model changed during search')
	}
	prefix := root.trim_right(os.path_separator) + os.path_separator
	mut hits := []WorkspaceHit{cap: response.hits.len}
	for hit in response.hits {
		if !hit.path.starts_with(prefix) {
			continue
		}
		hits << WorkspaceHit{
			path:     hit.path
			label:    hit.path[prefix.len..]
			line:     hit.line
			text:     hit.text.fields().join(' ')
			semantic: hit
		}
	}
	return WorkspaceSemanticUpdate{
		index:    index
		changed:  needs_sync
		progress: if index_progress.phase != '' {
			index_progress
		} else {
			read_workspace_index_progress(progress_path) or {
				WorkspaceIndexProgress{ phase: if needs_sync { 'ready' } else { '' } }
			}
		}
		result:   WorkspaceSearchResult{
			hits: hits
		}
	}
}

fn run_workspace_semantic_once(helper string, args []string) !WorkspaceSemanticResponse {
	mut process := os.new_process(helper)
	process.create_no_window = true
	process.set_args(args)
	process.wait()
	code := process.code
	detail := process.err
	process.close()
	output := args[4]
	if code != 0 || !os.is_file(output) {
		return error(if detail != '' { detail } else { '${os.file_name(helper)} (${code})' })
	}
	return json2.decode[WorkspaceSemanticResponse](os.read_file(output)!)
}

fn workspace_semantic_worker(jobs chan WorkspaceSemanticWork, release chan bool) {
	mut session := WorkspaceSemanticSession{}
	defer { session.close() }
	for {
		mut work := WorkspaceSemanticWork{}
		if session.process == unsafe { nil } {
			work = <-jobs or { return }
		} else {
			remaining := semantic_session_idle_ms - (time.ticks() - session.last_used)
			if remaining <= 0 {
				session.close()
				continue
			}
			if !select {
				request := <-jobs {
					work = request
				}
				_ := <-release {
					session.close()
					continue
				}
				time.Duration(remaining) * time.millisecond {
					session.close()
					continue
				}
			} {
				return
			}
		}
		// A close and reopen can queue both a release and a new search.
		mut requested_release := false
		if release.try_pop(mut requested_release) == .success {
			session.close()
		}
		update := run_workspace_semantic(work.job, mut session) or {
			WorkspaceSemanticUpdate{ index: work.job.index, result: WorkspaceSearchResult{ detail: err.msg() } }
		}
		$if macos {
			deliver_workspace_semantic_completion(work.job, update)
		} $else {
			work.done <- update
		}
	}
}

fn (mut window DesktopWindow) choose_workspace_semantic_model() {
	mut starting_directory := os.dir(window.settings_model)
	$if macos && desktop_ui_test ? {
		if fixture := os.getenv_opt('VMD_TEST_MODEL_PICKER') {
			starting_directory = os.dir(fixture)
		}
	}
	paths := ui.open_file_dialog(
		title:     tr(.workspace_semantic_choose_model)
		directory: starting_directory
		filters:   [ui.FileDialogFilter{ name: 'GGUF', extensions: ['gguf'] }]
	)
	if paths.len == 0 { return }
	window.set_workspace_semantic_model(paths[0]) or {
		window.settings_error = err.msg()
		ui.refresh()
	}
}

fn (mut window DesktopWindow) set_workspace_semantic_model(path string) ! {
	model := os.real_path(path)
	if !os.is_file(model) { return error(tr(.workspace_semantic_model_missing)) }
	directory := workspace_semantic_directory()!
	os.mkdir_all(directory)!
	os.write_file(os.join_path(directory, 'model-path'), model)!
	window.settings_model = model
	window.settings_error = ''
	window.search.semantic_enabled = true
	window.search.cancel_index_sync()
	window.search.semantic_config_revision++
	window.search.semantic_error = ''
	if window.search.visible && window.search.semantic {
		window.schedule_workspace_search()
	} else {
		schedule_semantic_poll(0.01)
		ui.refresh()
	}
}

fn (mut pane WorkspaceSearchPane) cancel_index_sync() {
	$if macos {
		if pane.semantic_busy {
			pane.semantic_cancel.try_push(true)
		}
	}
}

fn schedule_semantic_poll(delay f64) {
	mut window := unsafe { desktop }
	if !window.search.semantic_enabled || window.search.semantic_busy
		|| (window.search.semantic_timer && delay >= 1) {
		return
	}
	window.search.semantic_timer = true
	window.search.semantic_ticket++
	ticket := window.search.semantic_ticket
	$if macos {
		schedule_workspace_semantic_macos(delay, ticket)
	} $else {
		ui.after(delay, fn [ticket] () {
			if (unsafe { desktop }).search.semantic_ticket == ticket {
				poll_workspace_semantic()
			}
		})
	}
}

fn poll_workspace_semantic() {
	mut window := unsafe { desktop }
	mut pane := &window.search
	pane.semantic_timer = false
	root := window.directory.root
	if root == '' {
		// Keep following the workspace if the active folder is temporarily closed.
		schedule_semantic_poll(2.0)
		return
	}
	show := pane.visible && pane.semantic && pane.query.trim_space() != ''
	query := if show { pane.query.trim_space() } else { '' }
	generation := if show && pane.running { pane.generation } else { -1 }
	if pane.semantic_status_root != root {
		pane.semantic_status_root = root
		pane.semantic_progress = WorkspaceIndexProgress{}
		pane.semantic_error = ''
	}
	directory := workspace_semantic_directory() or {
		pane.semantic_error = err.msg()
		pane.running = false
		ui.refresh()
		return
	}
	job := WorkspaceSemanticJob{
		root:            root
		query:           query
		generation:      generation
		revision:        pane.semantic_revision
		index:           pane.semantic_index
		config_revision: pane.semantic_config_revision
		output:          os.join_path(directory, 'response-' + rand.uuid_v4() + '.json')
	}
	pane.semantic_cancel = job.cancel
	pane.semantic_busy = true
	if !pane.semantic_worker_started {
		pane.semantic_worker_started = true
		spawn workspace_semantic_worker(pane.semantic_jobs, pane.semantic_release)
	}
	$if macos {
		pane.semantic_jobs <- WorkspaceSemanticWork{ job: job }
	} $else {
		done := chan WorkspaceSemanticUpdate{cap: 1}
		pane.semantic_jobs <- WorkspaceSemanticWork{job, done}
		collect_workspace_semantic(job, done)
	}
}

fn collect_workspace_semantic(job WorkspaceSemanticJob, done chan WorkspaceSemanticUpdate) {
	mut update := WorkspaceSemanticUpdate{}
	if done.try_pop(mut update) != .success {
		if progress := read_workspace_index_progress(job.output + '.progress') {
			apply_workspace_index_progress(job, progress)
		}
		ui.after(if job.generation >= 0 { 0.02 } else { 0.10 }, fn [job, done] () {
			collect_workspace_semantic(job, done)
		})
		return
	}
	finish_workspace_semantic(job, update)
}

fn apply_workspace_index_progress(job WorkspaceSemanticJob, progress WorkspaceIndexProgress) {
	mut window := unsafe { desktop }
	mut pane := &window.search
	if !pane.semantic_busy || job.root != window.directory.root
		|| job.config_revision != pane.semantic_config_revision || progress == pane.semantic_progress {
		return
	}
	starting := !pane.semantic_indexing && progress.phase != 'ready'
	if starting {
		pane.semantic_started = time.ticks()
	}
	pane.semantic_progress = progress
	pane.semantic_indexing = progress.phase != 'ready'
	pane.semantic_error = ''
	$if macos {
		if starting {
			schedule_workspace_index_reveal()
		}
		refresh_workspace_index_chrome()
	} $else {
		if window.settings_open {
			ui.refresh()
		}
	}
}

fn finish_workspace_semantic(job WorkspaceSemanticJob, update WorkspaceSemanticUpdate) {
	mut window := unsafe { desktop }
	mut pane := &window.search
	current := job.root == window.directory.root && job.config_revision == pane.semantic_config_revision
	pane.semantic_busy = false
	pane.semantic_indexing = false
	previous_error := pane.semantic_error
	mut results_changed := false
	if current && job.revision == pane.semantic_revision {
		pane.semantic_index = update.index
		if update.changed {
			pane.semantic_progress = update.progress
		}
		if update.result.detail != '' {
			pane.semantic_error = update.result.detail
		} else if update.changed || job.generation >= 0 {
			pane.semantic_error = ''
		}
		if pane.visible && pane.semantic && pane.query.trim_space() == job.query
			&& (pane.generation == job.generation
				|| (job.generation < 0 && !pane.running && update.changed)
				|| job.query == '') {
			results_changed = pane.running || update.changed || job.generation >= 0
				|| pane.result.hits.len > 0 || pane.result.detail != update.result.detail
			pane.result = update.result
			pane.running = false
			pane.selected = 0
			pane.scroll_y = 0
			ui.scroll_to_offset(workspace_results_id, 0)
		}
	}
	chrome_changed := pane.semantic_started != 0 || (current
		&& (update.changed || pane.semantic_error != previous_error))
	$if macos {
		if chrome_changed {
			refresh_workspace_index_chrome()
		}
		if results_changed && !window.settings_open {
			refresh_workspace_semantic_results()
		}
	} $else {
		if pane.visible || chrome_changed {
			ui.refresh()
		}
	}
	pane.semantic_started = 0
	pending := pane.visible && pane.semantic && pane.running
	schedule_semantic_poll(if pending || !current || pane.semantic_revision != job.revision {
		0.01
	} else {
		2.0
	})
}
