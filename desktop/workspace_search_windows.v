module main

import os

#include "@VMODROOT/desktop/workspace_search_windows.h"

fn C.vmd_read_search_pipe(voidptr, &u8, u32) int
fn C.vmd_close_search_pipes(voidptr, voidptr, voidptr)

fn read_windows_process_pipe(pipe voidptr) string {
	mut buffer := [8192]u8{}
	read := C.vmd_read_search_pipe(pipe, &buffer[0], u32(buffer.len))
	return buffer[..read].bytestr()
}

fn windows_rg_stdout(process &os.Process) string {
	data := unsafe { &os.WProcess(process.wdata) }
	return read_windows_process_pipe(data.child_stdout_read)
}

fn close_windows_process_pipes(process &os.Process) {
	if process.wdata != unsafe { nil } {
		data := unsafe { &os.WProcess(process.wdata) }
		// The pinned V closes the child's pipe ends in wait(), but leaves
		// these three parent-side handles with the caller.
		C.vmd_close_search_pipes(data.child_stdin_write, data.child_stdout_read, data.child_stderr_read)
	}
}
