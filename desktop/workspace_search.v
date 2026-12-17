module main

import json2
import os
import time
import vmarkdown

const workspace_search_limit = 400

struct WorkspaceSearchInput {
	root    string
	query   string
	buffers []SearchBuffer
}

struct SearchBuffer {
	id     string
	path   string
	label  string
	source string
}

struct WorkspaceHit {
	path     string
	tab_id   string
	label    string
	line     int
	column   int // zero-based UTF-8 byte offset within the line
	text     string
	semantic ?WorkspaceSemanticHit
}

struct WorkspaceSearchResult {
mut:
	hits    []WorkspaceHit
	detail  string
	limited bool
}

struct RipgrepText {
	text string
}

struct RipgrepSubmatch {
	start int
}

struct RipgrepMatch {
	path        RipgrepText
	lines       RipgrepText
	line_number int
	submatches  []RipgrepSubmatch
}

struct RipgrepEvent {
	kind string @[json: 'type']
	data RipgrepMatch
}

fn workspace_rg() !string {
	name := $if windows { 'rg.exe' } $else { 'rg' }
	executable := os.join_path(os.dir(os.executable()), name)
	if os.is_file(executable) {
		return executable
	}
	return os.find_abs_path_of_executable(name) or { error('ripgrep (' + name + ')') }
}

fn workspace_rg_args(query string) []string {
	mut args := ['--no-config', '--json', '--fixed-strings', '--case-sensitive']
	for extension in vmarkdown.markdown_file_extensions {
		args << ['--iglob', '*.' + extension]
	}
	args << ['--', query, '.']
	return args
}

fn workspace_buffer_hits(buffer SearchBuffer, query string, limit int) []WorkspaceHit {
	mut hits := []WorkspaceHit{}
	if query == '' {
		return hits
	}
	for i, line in buffer.source.split('\n') {
		mut from := 0
		for from < line.len {
			start := line.index_after(query, from) or { break }
			hits << WorkspaceHit{
				path:   buffer.path
				tab_id: buffer.id
				label:  buffer.label
				line:   i + 1
				column: start
				text:   line.trim_right('\r')
			}
			if hits.len >= limit {
				return hits
			}
			from = start + query.len
		}
	}
	return hits
}

fn workspace_search_job(input WorkspaceSearchInput, cancel chan bool, completed chan WorkspaceSearchResult) {
	completed <- workspace_search_disk_and_buffers(input, cancel)
}

fn workspace_search_disk_and_buffers(input WorkspaceSearchInput, cancel chan bool) WorkspaceSearchResult {
	mut result := WorkspaceSearchResult{}
	mut shadowed := map[string]bool{}
	for buffer in input.buffers {
		if buffer.path != '' {
			shadowed[buffer.path] = true
		}
		result.hits << workspace_buffer_hits(buffer, input.query, workspace_search_limit + 1 - result.hits.len)
		if result.hits.len > workspace_search_limit {
			result.hits.trim(workspace_search_limit)
			result.hits.sort_with_compare(compare_workspace_hits)
			result.limited = true
			return result
		}
	}
	rg := workspace_rg() or {
		result.detail = err.msg()
		return result
	}
	mut process := os.new_process(rg)
	process.create_no_window = true
	process.set_work_folder(input.root)
	process.set_args(workspace_rg_args(input.query))
	process.set_redirect_stdio()
	process.run()
	defer {
		$if windows {
			close_windows_process_pipes(process)
		}
		process.close()
	}
	if process.pid <= 0 {
		result.detail = if process.err != '' { process.err } else { rg }
		return result
	}
	mut pending := ''
	mut diagnostic := ''
	mut paths := map[string]string{}
	mut stopped := false
	for {
		mut canceled := false
		if cancel.try_pop(mut canceled) == .success {
			stopped = true
			break
		}
		chunk := $if windows { windows_rg_stdout(process) } $else { process.stdout_read() }
		if chunk != '' {
			pending += chunk
			mut consumed := 0
			for {
				end := pending.index_after('\n', consumed) or { break }
				row := pending[consumed..end].trim_right('\r')
				consumed = end + 1
				event := json2.decode[RipgrepEvent](row) or { continue }
				if event.kind != 'match' || event.data.path.text == '' {
					continue
				}
				match_ := event.data
				relative := match_.path.text
				path := paths[relative] or {
					absolute := os.real_path(os.join_path(input.root, relative))
					paths[relative] = absolute
					absolute
				}
				if path in shadowed {
					continue
				}
				for item in match_.submatches {
					if result.hits.len == workspace_search_limit {
						result.limited = true
						break
					}
					result.hits << WorkspaceHit{
						path:   path
						label:  relative.trim_string_left('./').trim_string_left('.\\')
						line:   match_.line_number
						column: item.start
						text:   match_.lines.text.trim_right('\r\n')
					}
				}
				if result.limited {
					break
				}
			}
			pending = pending[consumed..]
		}
		stderr := process.stderr_read()
		if stderr != '' && diagnostic == '' {
			diagnostic = stderr.trim_space()
		}
		if result.limited {
			stopped = true
			break
		}
		if chunk == '' {
			if !process.is_alive() && !process.is_pending(.stdout) {
				break
			}
			time.sleep(12 * time.millisecond)
		}
	}
	if stopped {
		process.signal_kill()
	}
	process.wait()
	if !stopped && process.code !in [0, 1] {
		result.detail = if diagnostic != '' {
			diagnostic
		} else {
			'rg exited with code ' + process.code.str()
		}
	}
	result.hits.sort_with_compare(compare_workspace_hits)
	return result
}

fn compare_workspace_hits(a &WorkspaceHit, b &WorkspaceHit) int {
	if a.label != b.label {
		return if a.label < b.label { -1 } else { 1 }
	}
	if a.path != b.path {
		return if a.path < b.path { -1 } else { 1 }
	}
	if a.tab_id != b.tab_id {
		return if a.tab_id < b.tab_id { -1 } else { 1 }
	}
	if a.line != b.line {
		return a.line - b.line
	}
	return a.column - b.column
}

fn workspace_hit_offset(source string, hit WorkspaceHit, query string) ?int {
	mut start := 0
	for _ in 1 .. hit.line {
		end := source.index_after('\n', start) or { return none }
		start = end + 1
	}
	end := source.index_after('\n', start) or { source.len }
	line := source[start..end]
	if hit.column >= 0 && hit.column + query.len <= line.len
		&& line[hit.column..hit.column + query.len] == query {
		return start + hit.column
	}
	// A file may have changed since rg read it. Jump only to a live match.
	column := line.index(query)?
	return start + column
}
