module main

import json2
import vjsx

const plugin_ts_compiler = $embed_file('typescript.js')

struct CompiledPlugin {
	code  string
	lines []int
}

fn compile_plugin_typescript(source string) !CompiledPlugin {
	// The compiler has its own session. Plugin code is only data in that
	// session, and runs later in the restricted plugin session.
	mut compiler := vjsx.new_runtime_session()
	defer { compiler.close() }
	compiler.configure_engine_limits(
		memory_limit_bytes:      192 * 1024 * 1024
		max_stack_size_bytes:    4 * 1024 * 1024
		default_turn_timeout_ms: 5000
	)
	compile := fn [source] (ctx &vjsx.Context) !vjsx.Value {
		engine := ctx.eval_runtime_file('thirdparty/typescript/lib/typescript.js')!
		engine.free()
		global := ctx.js_global()
		defer { global.free() }
		global.set('__vmd_ts_source', source)
		return ctx.js_eval(plugin_ts_compiler.to_string(), 'vmarkdown-compiler.js', vjsx.type_global)
	}
	result := compiler.run_turn(vjsx.RuntimeSessionTurnOptions{ kind: 'plugin-transpile' }, compile)!
	defer { result.free() }
	return json2.decode[CompiledPlugin](result.to_string())
}

fn plugin_runtime_error(message string, compiled CompiledPlugin) IError {
	for frame in message.all_after('\n').split('\n') {
		stack := frame.trim_space()
		if !stack.starts_with('at ') || !stack.contains('vmarkdown-plugin.js:') { continue }
		position := stack.all_after('vmarkdown-plugin.js:')
		field := position.split_any(':) ')[0] or { continue }
		line := field.int()
		if line > 0 && line <= compiled.lines.len && compiled.lines[line - 1] > 0 {
			return error('plugin.ts:${compiled.lines[line - 1]}: ' + message)
		}
		break
	}
	return error(message)
}
