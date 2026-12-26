module main

import json2
import os
import vjsx

#include "@VMODROOT/cmd/desktop-script/runtime.h"

fn C.vmd_disable_script_imports(voidptr)

struct ScriptRequest {
	automation bool
	input      string
	script     string
	command    string
	typescript bool
	parameters []string
}

const plugin_automation = $embed_file('automation.js')
const plugin_console = $embed_file('console.js')
const formula_setup = $embed_file('formula-setup.js')

struct ScriptResponse {
mut:
	output string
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
	mut reply := ScriptResponse{}
	reply.result = run(mut reply) or {
		reply.error = err.msg().limit(16384)
		''
	}
	println(json2.encode(reply))
}

fn run(mut reply ScriptResponse) !string {
	if os.args.len != 2 || os.args[1] !in ['plugin', 'web', 'formula', 'formula-compile'] {
		return error('Expected a plugin, formula or web import request.')
	}
	request := json2.decode[ScriptRequest](os.get_raw_line())!
	if os.args[1] == 'formula-compile' {
		if request.script.len > 128 * 1024 {
			return error('Formula source exceeds the size limit.')
		}
		return compile_plugin_typescript(request.script)!.code
	}
	is_web := os.args[1] == 'web'
	is_formula := os.args[1] == 'formula'
	if is_formula && (request.input.len > 256 * 1024 || request.script.len > 128 * 1024
		|| request.parameters.len > 8) {
		return error('Formula request exceeds the size limit.')
	}
	mut session := vjsx.new_runtime_session()
	defer { session.close() }
	session.configure_engine_limits(
		memory_limit_bytes:      if is_formula {
			uint(32 * 1024 * 1024)
		} else {
			uint(96 * 1024 * 1024)
		}
		max_stack_size_bytes:    2 * 1024 * 1024
		default_turn_timeout_ms: if is_web {
			u64(8000)
		} else if is_formula {
			u64(100)
		} else {
			u64(2000)
		}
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
	evaluate := fn [entry, filename, request, is_web, is_formula] (ctx &vjsx.Context) !vjsx.Value {
		global := ctx.js_global()
		defer { global.free() }
		global.set('__vmd_input', request.input)
		global.set('__vmd_command', request.command)
		if !is_web {
			setup := ctx.js_eval(plugin_console.to_string(), 'vmarkdown-console.js', vjsx.type_global)!
			setup.free()
			if request.automation && !is_formula {
				sdk := ctx.js_eval(plugin_automation.to_string(), 'vmarkdown-automation.js', vjsx.type_global)!
				sdk.free()
			}
		}
		if is_formula {
			global.set('__vmd_parameters', json2.encode(request.parameters))
			setup := ctx.js_eval(formula_setup.to_string(), 'vmarkdown-formula-setup.js', vjsx.type_global)!
			setup.free()
			loaded := ctx.js_eval(entry, filename, vjsx.type_global)!
			loaded.free()
			return ctx.js_eval('__vmd_formula_call(typeof formula === "function" ? formula : undefined)',
				'vmarkdown-formula.js', vjsx.type_global)!
		}
		loaded := ctx.js_eval(entry, filename, vjsx.type_global)!
		loaded.free()
		call := if is_web {
			'run()'
		} else if request.automation {
			'__vmd_macro(main, __vmd_command, JSON.parse(__vmd_input))'
		} else {
			'run(__vmd_command, JSON.parse(__vmd_input))'
		}
		return ctx.eval('(() => {
			const result = ' + call + ';
			if (!result || typeof result !== "object" || typeof result.then === "function" || Array.isArray(result)) {
				throw new Error("Expected a synchronous JSON object.");
			}
			return JSON.stringify(result);
		})()')
	}
	defer {
		if !is_web {
			global := session.context().js_global()
			output := global.get('__vmd_log')
			reply.output = output.to_string()
			output.free()
			global.free()
		}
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
