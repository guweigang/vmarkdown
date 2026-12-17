module main

import json2
import os
import strings
import time

#include <fcntl.h>
#include "@VMODROOT/desktop/workspace_semantic_darwin.h"

fn C.fcntl(fd int, cmd int, arg ...int) int
fn C.vmd_semantic_model_stamp(&char, &u64) int

fn workspace_model_stamp_macos(path string) !string {
	mut stamp := [7]u64{}
	if C.vmd_semantic_model_stamp(&char(path.str), &stamp[0]) != 0 {
		return error('model-missing')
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
