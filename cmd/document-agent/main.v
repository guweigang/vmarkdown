module main

import os
import net.http
import vjsx

// Only run the bundled agent. User input and document text are data.
fn main() {
	root := os.dir(os.executable())
	path := os.join_path(root, '..', 'Resources', 'document-agent.mjs')
	script := os.read_file(path) or { exit(1) }
	mut session := vjsx.new_runtime_session()
	defer { session.close() }
	ctx := session.context()
	ctx.install_node_runtime(
		policy:       vjsx.HostPolicy{ allow_network: true, network_hosts: ['127.0.0.1'] }
		process_args: [path, os.get_raw_lines_joined()]
	)
	// fetch() buffers in this runtime. Deliver complete SSE lines to the bundled
	// Pi adapter from the HTTP body callback in this single-use helper.
	global := ctx.js_global()
	defer { global.free() }
	configured := os.getenv('MARKDOCX_MAGPIE_TOKEN')
	token := if configured.contains_any(' \t\r\n') { '' } else { configured }
	global.set('mdxGatewayToken', ctx.js_string(token))
	global.set('mdxStream', ctx.js_function(fn [ctx, token] (args []vjsx.Value) vjsx.Value {
		if args.len != 4 { return ctx.js_undefined() }
		port := args[0].str().int()
		if port < 1024 || port > 65535 { return ctx.js_undefined() }
		callback := args[2]
		mut header := http.new_header(key: .content_type, value: 'application/json')
		if token != '' && port == 3425 && args[3].str() == 'opencode-zen-free/deepseek-v4.1-flash-free' {
			header.set(.authorization, 'Bearer ${token}')
		}
		mut pending := ''
		resp := http.fetch(
			url:              'http://127.0.0.1:${port}/v1/chat/completions'
			data:             args[1].str()
			method:           .post
			header:           header
			allow_redirect:   false
			max_retries:      1
			on_progress_body: fn [ctx, callback, mut pending] (_ &http.Request, data []u8, total u64, _ u64, status int) ! {
				if total > 1024 * 1024 { return error('Response too large') }
				if status != 200 { return }
				pending += data.bytestr()
				for {
					at := pending.index('\n') or { break }
					line := pending[..at].trim_space()
					pending = pending[at + 1..]
					if line.starts_with('data:') {
						result := ctx.call(callback, line[5..].trim_space())!
						result.free()
						os.flush()
					}
				}
			}
		) or { return ctx.js_undefined() }
		if resp.status_code != 200 { return ctx.js_undefined() }
		return ctx.js_string(resp.body)
	}))
	value := ctx.eval_module(script, path) or {
		eprintln(err)
		exit(1)
	}
	defer { value.free() }
	ctx.end()
}
