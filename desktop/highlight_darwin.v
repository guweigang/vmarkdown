module main

import json2
import macos
import os

#flag darwin -framework JavaScriptCore

fn highlight_js_tokens(source string, language string) []ExternalCodeToken {
	mut window := unsafe { desktop }
	if !window.highlight_loaded {
		window.highlight_loaded = true
		resources := os.join_path(os.dir(os.dir(os.executable())), 'Resources', 'highlight')
		engine := os.read_file(os.join_path(resources, 'highlight.min.js')) or { return [] }
		adapter := os.read_file(os.join_path(resources, 'tokens.js')) or { return [] }
		context := macos.msg_id(macos.alloc('JSContext'), 'init')
		macos.msg_id1(context, 'evaluateScript:', macos.nsstring(engine))
		macos.msg_id1(context, 'evaluateScript:', macos.nsstring(adapter))
		window.highlight_context = context
	}
	context := macos.Id(window.highlight_context)
	if context == unsafe { nil } {
		return []
	}
	function := macos.msg_id1(context, 'objectForKeyedSubscript:', macos.nsstring('vmdHighlight'))
	args := macos.msg_id(macos.get_class('NSMutableArray'), 'array')
	macos.msg_void1(args, 'addObject:', macos.nsstring(source))
	macos.msg_void1(args, 'addObject:', macos.nsstring(language.to_lower()))
	result := macos.msg_id1(function, 'callWithArguments:', args)
	value := macos.utf8_string(macos.msg_id(result, 'toString'))
	return json2.decode[[]ExternalCodeToken](value) or { [] }
}
