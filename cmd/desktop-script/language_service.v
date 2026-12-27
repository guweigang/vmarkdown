module main

import json2
import os
import vjsx

const plugin_language_source = $embed_file('language_service.js')

struct LanguageRequest {
	script string
	caret  int = -1
}

fn plugin_type_libraries() !string {
	directory := os.join_path(os.dir(os.dir(os.executable())), 'Resources', 'plugin-types')
	mut libraries := map[string]string{}
	for name in os.ls(directory)! {
		if name == 'markdocx.d.ts' || (name.starts_with('lib.') && name.ends_with('.d.ts')) {
			libraries['/' + name] = os.read_file(os.join_path(directory, name))!
		}
	}
	if '/markdocx.d.ts' !in libraries || '/lib.esnext.d.ts' !in libraries {
		return error('The TypeScript declaration libraries are missing from the application bundle.')
	}
	return json2.encode(libraries)
}

fn run_language_service() ! {
	libraries := plugin_type_libraries()!
	mut session := vjsx.new_runtime_session()
	defer { session.close() }
	session.configure_engine_limits(
		memory_limit_bytes:      192 * 1024 * 1024
		max_stack_size_bytes:    4 * 1024 * 1024
		default_turn_timeout_ms: 5000
	)
	initialize := fn [libraries] (ctx &vjsx.Context) !vjsx.Value {
		compiler := ctx.eval_runtime_file('thirdparty/typescript/lib/typescript.js')!
		compiler.free()
		global := ctx.js_global()
		defer { global.free() }
		global.set('__vmd_type_libraries', libraries)
		return ctx.js_eval(plugin_language_source.to_string(), 'markdocx-language.js', vjsx.type_global)
	}
	// Cold start loads the bundled compiler and builds its first type graph.
	// Keep steady-state requests and actual plugin execution on their own budgets.
	initial := session.run_turn(vjsx.RuntimeSessionTurnOptions{ kind: 'language-init', timeout_ms: 15000 }, initialize)!
	initial.free()
	mut cold := true
	for {
		line := os.get_raw_line()
		if line == '' { break }
		timeout := if cold { u64(15000) } else { u64(0) }
		cold = false
		reply := handle_language_request(mut session, line, timeout) or {
			println(json2.encode(ScriptResponse{ error: err.msg().limit(1000) }))
			continue
		}
		println(json2.encode(ScriptResponse{ result: reply }))
	}
}

fn handle_language_request(mut session vjsx.RuntimeSession, line string, timeout u64) !string {
	request := json2.decode[LanguageRequest](line)!
	if request.script.len > 128 * 1024 {
		return error('Plugin source exceeds 128 KiB.')
	}
	evaluate := fn [line] (ctx &vjsx.Context) !vjsx.Value {
		global := ctx.js_global()
		defer { global.free() }
		global.set('__vmd_language_input', line)
		return ctx.eval('__vmd_language_request(JSON.parse(__vmd_language_input))')
	}
	result := session.run_turn(vjsx.RuntimeSessionTurnOptions{ kind: 'language-request', timeout_ms: timeout }, evaluate)!
	defer { result.free() }
	return result.to_string()
}
