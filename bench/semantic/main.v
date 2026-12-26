module main

import math
import json2
import os
import time
import vmarkdown

#include "llama_embedding_bridge.h"

fn C.polly_llama_embedding_open(&char, int, int, int, int) voidptr
fn C.polly_llama_embedding_close(voidptr)
fn C.polly_llama_embedding_dimensions(voidptr) int
fn C.polly_llama_embedding_embed(voidptr, &char, int, &f32, int) int
fn C.polly_llama_embedding_last_error() &char

struct Passage {
	heading string
	line    int
	column  int
	start   int
	end     int
	text    string
}

struct RankedPassage {
	index int
	score f64
}

struct Query {
	language string
	text     string
	required string
}

const queries = [
	Query{'zh', '怎么让服务器进程随系统开机启动？', 'Linux: use `systemd`'},
	Query{'zh', '如何在子进程处理一定数量的请求后自动回收它？', '--worker-max-requests'},
	Query{'en', 'Which component establishes outbound persistent connections to Feishu?', 'outbound websocket upstream runtime'},
	Query{'en', 'How can I check whether the control plane is alive?', 'admin plane liveness check'},
	Query{'mixed', 'Feishu 的交互卡片事件从哪里进来？', 'handled through the separate HTTP callback ingress'},
	Query{'mixed', '如何同时启动多个 worker，让它们使用不同的 Unix socket？', '--worker-socket /tmp/vslim_worker.sock'},
]
// Split oversized blocks at UTF-8 character boundaries. The byte budget leaves
// room for headings and the retrieval prompt within the model context.
const passage_bytes = 600

fn passages(source string) ![]Passage {
	document := vmarkdown.parse(source)!
	index := vmarkdown.new_source_index(source)!
	mut result := []Passage{}
	mut heading := ''
	for block in document.children {
		span := block.source_span()
		if !span.is_valid() || span.end > source.len || span.start == span.end {
			continue
		}
		if block is vmarkdown.HeadingNode {
			heading = source[span.start..span.end].trim(' #\r\n\t').limit(100)
		}
		if block is vmarkdown.BlankLinesNode || block is vmarkdown.HorizontalRuleNode
			|| block is vmarkdown.MetaNode {
			continue
		}
		mut start := span.start
		for start < span.end {
			mut end := if span.end - start > passage_bytes {
				start + passage_bytes
			} else {
				span.end
			}
			for end < span.end && source[end] & 0xc0 == 0x80 {
				end--
			}
			body := source[start..end].trim_space()
			if body != '' {
				position := index.position(start)!
				result << Passage{heading, position.line, position.column, start, end, body}
			}
			start = end
		}
	}
	return result
}

fn engine_error() IError {
	return error(unsafe { cstring_to_vstring(C.polly_llama_embedding_last_error()) })
}

fn embed(engine voidptr, dims int, input string) ![]f32 {
	mut data := []f32{len: dims}
	written := unsafe {
		C.polly_llama_embedding_embed(engine, &char(input.str), input.len, &data[0], dims)
	}
	if written < 0 {
		return engine_error()
	}
	mut norm := 0.0
	for value in data {
		norm += f64(value) * value
	}
	if written != dims || math.is_nan(norm) || math.abs(norm - 1) > 0.01 {
		return error('invalid normalized embedding (dimensions=${written}, squared norm=${norm})')
	}
	return data
}

fn rank(vectors [][]f32, query []f32) []RankedPassage {
	mut ranked := []RankedPassage{cap: vectors.len}
	for i, vector in vectors {
		mut score := 0.0
		for j, value in vector {
			score += f64(value) * query[j]
		}
		ranked << RankedPassage{i, score}
	}
	ranked.sort_with_compare(fn (left &RankedPassage, right &RankedPassage) int {
		if left.score == right.score {
			return left.index - right.index
		}
		return if left.score > right.score { -1 } else { 1 }
	})
	return ranked
}

struct DesktopSemanticResponse {
	hits   []SearchHit
	detail string
}

fn open_embedding_model(model string) !(voidptr, int) {
	engine := C.polly_llama_embedding_open(&char(model.str), 1024, 1024, 4, 0)
	if engine == unsafe { nil } {
		return engine_error()
	}
	dims := C.polly_llama_embedding_dimensions(engine)
	if dims <= 0 {
		C.polly_llama_embedding_close(engine)
		return error('model returned invalid dimensions')
	}
	return engine, dims
}

fn desktop_request(args []string, owner_pid int, stream_progress bool) !DesktopSemanticResponse {
	model := args[0]
	root := os.real_path(args[1])
	database := args[2]
	query := args[4]
	progress := if stream_progress { '-' } else { args[3] + '.progress' }
	if args[5] == 'sync' {
		report_index_progress(progress, IndexProgress{ phase: 'preparing' })
	}
	engine, dims := open_embedding_model(model)!
	defer {
		C.polly_llama_embedding_close(engine)
	}
	fingerprint := vmarkdown.semantic_model_fingerprint(model)!
	if args[5] == 'sync' {
		reuse_legacy_index(database, root, fingerprint, dims)
		sync_index(engine, dims, fingerprint, root, database, progress, owner_pid)!
	}
	if query == '' {
		return DesktopSemanticResponse{}
	}
	return DesktopSemanticResponse{ hits: search_index(engine, dims, fingerprint, root, database, query, 5)! }
}

fn main() {
	if os.args.len == 3 && os.args[1] == '--desktop-session' {
		desktop_search_session(os.args[2]) or {
			eprintln(err)
			exit(1)
		}
		return
	}
	if os.args.len == 8 && os.args[1] in ['--desktop', '--desktop-events'] {
		owner_pid := $if windows { 0 } $else { os.getppid() }
		response := desktop_request(os.args[2..], owner_pid, os.args[1] == '--desktop-events') or {
			DesktopSemanticResponse{ detail: err.msg() }
		}
		if index_owner_exited(owner_pid) {
			os.rm(os.args[5] + '.progress') or {}
			return
		}
		os.write_file(os.args[5], json2.encode(response)) or {
			eprintln(err)
			exit(1)
		}
		return
	}
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn desktop_search_session(model string) ! {
	engine, dims := open_embedding_model(model)!
	defer { C.polly_llama_embedding_close(engine) }
	fingerprint := vmarkdown.semantic_model_fingerprint(model)!
	for {
		line := os.get_raw_line()
		if line == '' {
			return
		}
		request := json2.decode[[]string](line)!
		if request.len != 3 {
			return error('expected search workspace, index, and query')
		}
		response := if hits := search_index(engine, dims, fingerprint, os.real_path(request[0]),
			request[1], request[2], 5) {
			DesktopSemanticResponse{ hits: hits }
		} else {
			DesktopSemanticResponse{ detail: err.msg() }
		}
		println(json2.encode(response))
		flush_stdout()
	}
}

fn run() ! {
	probe := os.args.len == 4 && os.args[2] == '--probe'
	sync := os.args.len == 5 && os.args[2] == '--sync'
	search := os.args.len in [6, 7] && os.args[2] == '--search'
	if os.args.len != 3 && !probe && !sync && !search {
		return error('usage: semantic-bench <EmbeddingGemma.gguf> <README.md>\n       semantic-bench <model> --probe <model input>\n       semantic-bench <model> --sync <workspace> <index.sqlite>\n       semantic-bench <model> --search <workspace> <index.sqlite> <query> [limit]')
	}
	limit := if search && os.args.len == 7 { os.args[6].int() } else { 5 }
	if limit < 1 || limit > 100 {
		return error('search limit must be between 1 and 100')
	}
	mut timer := time.new_stopwatch()
	model := os.args[1]
	engine, dims := open_embedding_model(model)!
	defer {
		C.polly_llama_embedding_close(engine)
	}
	if probe {
		println(json2.encode(embed(engine, dims, os.args[3])!,
			escape_unicode: true
			time_as_unix:   true
		))
		return
	}
	if sync || search {
		root := os.real_path(os.args[3])
		if !os.is_dir(root) {
			return error('workspace directory does not exist: ${os.args[3]}')
		}
		fingerprint := vmarkdown.semantic_model_fingerprint(model)!
		if sync {
			println(json2.encode(sync_index(engine, dims, fingerprint, root, os.args[4], '', 0)!))
		} else {
			println(json2.encode(search_index(engine, dims, fingerprint, root, os.args[4],
				os.args[5], limit)!))
		}
		return
	}
	println('load_ms=${timer.elapsed().milliseconds()}')
	source := vmarkdown.read_markdown_file(os.args[2])!.text
	chunks := passages(source)!
	if chunks.len < 5 {
		return error('benchmark corpus must have at least five passages')
	}
	for query in queries {
		if !chunks.any(it.text.contains(query.required)) {
			return error('reference passage is absent for query: ${query.text}')
		}
	}
	timer.restart()
	mut vectors := [][]f32{cap: chunks.len}
	for chunk in chunks {
		vectors << embed(engine, dims, document_prompt(chunk))!
	}
	println('passages=${chunks.len} dimensions=${dims} embed_ms=${timer.elapsed().milliseconds()}')
	println('model_bytes=${os.file_size(model)} raw_vector_bytes=${u64(chunks.len) * u64(dims) * 4}')
	mut hits := 0
	for query in queries {
		timer.restart()
		embedding := embed(engine, dims, 'task: search result | query: ${query.text}')!
		ranked := rank(vectors, embedding)
		mut hit := 0
		mut hit_line := 0
		for i, item in ranked[..5] {
			if chunks[item.index].text.contains(query.required) {
				hit = i + 1
				hit_line = chunks[item.index].line
				hits++
				break
			}
		}
		top := chunks[ranked[0].index]
		println('[${query.language}] rank=${hit} hit_line=${hit_line} top_line=${top.line} top_bytes=${top.start}..${top.end} top_heading=${top.heading} query_ms=${timer.elapsed().milliseconds()} ${query.text}')
	}
	println('hit_at_5=${hits}/${queries.len}')
}
