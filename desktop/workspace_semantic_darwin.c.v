module main

import json2
import math
import os
import strings
import time
import ui

#include <fcntl.h>
#include "@VMODROOT/desktop/workspace_semantic_darwin.h"

fn C.fcntl(fd int, cmd int, arg ...int) int
fn C.vmd_semantic_file_stamp(&char, &u64) int

fn workspace_file_stamp_macos(path string) !string {
	mut stamp := [7]u64{}
	if C.vmd_semantic_file_stamp(&char(path.str), &stamp[0]) != 0 {
		return error('cannot stat `${path}`')
	}
	return stamp.str()
}

fn (mut session WorkspaceSemanticSession) search(helper string, model string, identity string, request []string) !WorkspaceSemanticResponse {
	if session.process == unsafe { nil } {
		mut process := os.new_process(helper)
		process.set_args(['--desktop-session', model])
		process.set_redirect_stdio()
		process.run()
		session.process = process
		session.identity = identity
		// The child can exit between the liveness check and the pipe write.
		if C.fcntl(process.stdio_fd[0], C.F_SETNOSIGPIPE, 1) == -1 {
			return error('could not configure search helper pipe')
		}
	}
	mut process := session.process
	process.stdin_write(json2.encode(request) + '\n')
	mut response := strings.new_builder(4096)
	mut timer := time.new_stopwatch()
	for timer.elapsed() < 30 * time.second {
		chunk := process.stdout_read()
		if chunk != '' {
			response.write_string(chunk)
			if response.len > 128 * 1024 {
				return error('search helper response is too large')
			}
			if chunk.ends_with('\n') {
				session.last_used = time.ticks()
				return json2.decode[WorkspaceSemanticResponse](response.str())
			}
		}
		process.stderr_read()
		if !process.is_alive() {
			return error('search helper exited before responding')
		}
		time.sleep(5 * time.millisecond)
	}
	process.signal_kill()
	return error('search helper did not respond')
}

fn C.vmd_wait_index_pipe(int, int) int
fn C.vmd_read_index_pipe(int, &u8, int) int

struct WorkspaceProgressNotice {
	job WorkspaceSemanticJob
	progress WorkspaceIndexProgress
}

struct WorkspaceCompletionNotice {
	job WorkspaceSemanticJob
	update WorkspaceSemanticUpdate
}

struct WorkspaceSemanticDelivery {
	progress chan WorkspaceProgressNotice = chan WorkspaceProgressNotice{cap: 1}
	completed chan WorkspaceCompletionNotice = chan WorkspaceCompletionNotice{cap: 1}
}

const workspace_semantic_delivery = &WorkspaceSemanticDelivery{}

fn deliver_workspace_index_progress(job WorkspaceSemanticJob, progress WorkspaceIndexProgress) {
	// Keep the main queue bounded if editing or window tracking delays delivery.
	if workspace_semantic_delivery.progress.try_push(WorkspaceProgressNotice{job, progress}) == .success {
		C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, receive_workspace_index_progress)
	}
}

fn receive_workspace_index_progress(_ voidptr) {
	mut notice := WorkspaceProgressNotice{}
	if workspace_semantic_delivery.progress.try_pop(mut notice) == .success {
		apply_workspace_index_progress(notice.job, notice.progress)
	}
}

fn deliver_workspace_semantic_completion(job WorkspaceSemanticJob, update WorkspaceSemanticUpdate) {
	workspace_semantic_delivery.completed <- WorkspaceCompletionNotice{job, update}
	C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, receive_workspace_semantic_completion)
}

fn receive_workspace_semantic_completion(_ voidptr) {
	notice := <-workspace_semantic_delivery.completed
	finish_workspace_semantic(notice.job, notice.update)
}

fn schedule_workspace_semantic_macos(delay f64, ticket int) {
	C.dispatch_after_f(C.dispatch_time(0, i64(delay * 1_000_000_000)), C.dispatch_get_main_queue(),
		voidptr(u64(ticket)), fn (encoded voidptr) {
		if (unsafe { desktop }).search.semantic_ticket == int(u64(encoded)) {
			poll_workspace_semantic()
		}
	})
}

fn schedule_workspace_index_reveal() {
	C.dispatch_after_f(C.dispatch_time(0, 410_000_000), C.dispatch_get_main_queue(),
		unsafe { nil }, fn (_ voidptr) {
		window := unsafe { desktop }
		if window.search.show_index_activity(window.directory.root) {
			refresh_workspace_index_chrome()
		}
	})
}

fn run_workspace_index_stream(helper string, args []string, job WorkspaceSemanticJob, idle_limit time.Duration) !(WorkspaceSemanticResponse, WorkspaceIndexProgress) {
	mut process := os.new_process(helper)
	mut streamed_args := args.clone()
	streamed_args[0] = '--desktop-events'
	process.set_args(streamed_args)
	process.set_redirect_stdio()
	process.run()
	defer { process.close() }
	if process.pid <= 0 {
		return error(process.err)
	}
	mut stdout_fd := process.stdio_fd[1]
	mut stderr_fd := process.stdio_fd[2]
	mut latest := WorkspaceIndexProgress{}
	mut pending := ''
	mut detail := ''
	mut bytes := []u8{len: 4096}
	// Only valid progress extends the deadline. A helper may close both
	// pipes and still hang before exiting, so poll its liveness as well.
	mut idle := time.new_stopwatch()
	for stdout_fd >= 0 || stderr_fd >= 0 || process.is_alive() {
		mut cancelled := false
		if job.cancel.try_pop(mut cancelled) == .success || idle.elapsed() >= idle_limit {
			process.signal_kill()
			process.wait()
			return error(if cancelled { 'indexing cancelled' } else { 'index helper stopped reporting progress' })
		}
		ready := C.vmd_wait_index_pipe(stdout_fd, stderr_fd)
		if ready < 0 {
			process.signal_kill()
			process.wait()
			return error('could not read index helper pipes')
		}
		if ready & 1 != 0 {
			count := C.vmd_read_index_pipe(stdout_fd, bytes.data, bytes.len)
			if count <= 0 {
				stdout_fd = -1
			} else {
				pending += bytes[..count].bytestr()
			}
			for stop := pending.index_u8(`\n`); stop >= 0; stop = pending.index_u8(`\n`) {
				line := pending[..stop]
				pending = pending[stop + 1..]
				if progress := json2.decode[WorkspaceIndexProgress](line) {
					if progress.phase in ['preparing', 'indexing', 'committing', 'ready'] {
						if progress != latest {
							idle.restart()
						}
						latest = progress
						deliver_workspace_index_progress(job, progress)
					}
				}
			}
			if pending.len > 64 * 1024 {
				process.signal_kill()
				process.wait()
				return error('index helper progress record is too large')
			}
		}
		if ready & 2 != 0 {
			count := C.vmd_read_index_pipe(stderr_fd, bytes.data, bytes.len)
			if count <= 0 {
				stderr_fd = -1
			} else {
				detail += bytes[..count].bytestr()
				if detail.len > 4096 {
					detail = detail[detail.len - 4096..]
				}
			}
		}
	}
	process.wait()
	if process.code != 0 || !os.is_file(job.output) {
		return error(if detail != '' { detail } else { '${os.file_name(helper)} (${process.code})' })
	}
	return json2.decode[WorkspaceSemanticResponse](os.read_file(job.output)!)!, latest
}

fn refresh_workspace_index_chrome() {
	window := unsafe { desktop }
	if window.about_open {
		return
	}
	bounds := ui.bounds()
	theme := desktop_theme()
	if window.settings_open {
		ui.refresh_element('settings-index-card', window.settings_workspace_index_card(bounds, theme))
		return
	}
	app := window.current()
	if app.id == '' {
		left := window.directory_width(bounds.width)
		ui.refresh_element('semantic-empty-activity', window.empty_index_activity(ui.rect(left,
			bounds.height - 42, window.workspace_width(bounds.width), 31), theme))
	} else {
		frame := app.content_frame(bounds)
		y := math.max(header_height + 72.0, bounds.height - footer_height)
		ui.refresh_element('document-footer', app.footer(frame.x, y, frame.width, theme))
	}
	if window.search.visible && window.search.semantic {
		ui.refresh_element('workspace-search-status', window.search.workspace_search_status(
			window.directory.root, workspace_search_width(bounds.width), theme))
	}
}

fn refresh_workspace_semantic_results() {
	mut window := unsafe { desktop }
	ui.refresh_element('workspace-search', window.search.overlay(window.directory.root, ui.bounds(), desktop_theme()))
}
