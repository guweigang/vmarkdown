module main

import json2
import os
import vjsx

#include "@VMODROOT/cmd/desktop-script/runtime.h"

fn C.vmd_disable_script_imports(voidptr)

struct ScriptRequest {
	input      string
	script     string
	command    string
	typescript bool
}

struct ScriptResponse {
	result string
	error  string
}

fn main() {
	if os.args.len == 2 && os.args[1] == 'language' {
		run_language_service() or {
			println(json2.encode(ScriptResponse{ error: err.msg().limit(1000) }))
		}
		return
	}
	result := run() or {
		println(json2.encode(ScriptResponse{ error: err.msg().limit(16384) }))
		return
	}
	println(json2.encode(ScriptResponse{ result: result }))
}

fn run() !string {
	if os.args.len != 2 || os.args[1] !in ['plugin', 'web'] {
		return error('Expected a plugin or web import request.')
	}
	request := json2.decode[ScriptRequest](os.get_raw_line())!
	is_web := os.args[1] == 'web'
	mut session := vjsx.new_runtime_session()
	defer { session.close() }
	session.configure_engine_limits(
		memory_limit_bytes:      96 * 1024 * 1024
		max_stack_size_bytes:    2 * 1024 * 1024
		default_turn_timeout_ms: if is_web { u64(8000) } else { u64(2000) }
	)
	if is_web {
		session.context().try_install_url_globals()!
	}
	C.vmd_disable_script_imports(session.context().ref_ptr())
	compiled := if !is_web && request.typescript {
		compile_plugin_typescript(request.script)!
	} else {
		CompiledPlugin{}
	}
	entry := if is_web {
		web_script()!
	} else if request.typescript {
		compiled.code
	} else {
		request.script
	}
	filename := if is_web { 'vmarkdown-script.js' } else { 'vmarkdown-plugin.js' }
	evaluate := fn [entry, filename, request, is_web] (ctx &vjsx.Context) !vjsx.Value {
		global := ctx.js_global()
		defer { global.free() }
		global.set('__vmd_input', request.input)
		global.set('__vmd_command', request.command)
		loaded := ctx.js_eval(entry, filename, vjsx.type_global)!
		loaded.free()
		call := if is_web { 'run()' } else { 'run(__vmd_command, JSON.parse(__vmd_input))' }
		return ctx.eval('(() => {
			const result = ' + call + ';
			if (!result || typeof result !== "object" || typeof result.then === "function" || Array.isArray(result)) {
				throw new Error("Expected a synchronous JSON object.");
			}
			return JSON.stringify(result);
		})()')
	}
	value := session.run_turn(vjsx.RuntimeSessionTurnOptions{ kind: 'desktop-script' }, evaluate) or {
		return plugin_runtime_error(err.msg(), compiled)
	}
	defer { value.free() }
	result := value.to_string()
	if result.len > 8 * 1024 * 1024 {
		return error('Script output exceeds the size limit.')
	}
	return result
}

fn web_script() !string {
	resources := os.join_path(os.dir(os.dir(os.executable())), 'Resources', 'web-import')
	return os.read_file(os.join_path(resources, 'linkedom.js'))! + '\n' +
		os.read_file(os.join_path(resources, 'import.js'))! + '\n' +
		os.read_file(os.join_path(resources, 'defuddle.js'))!
}
