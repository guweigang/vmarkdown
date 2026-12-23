module main

fn recorded_macro(name string, steps []string, empty_message string) !string {
	return new_visual_macro(name, MacroPlan{ version: 1, message: empty_message, steps: steps.map(MacroStep{ action: it }) })
}

fn test_recording_combines_steps_and_limits_access() ! {
	name := '导出 "A"\n}; //'
	code := recorded_macro(name, ['trim', 'upper', 'bold', 'italic'], '请选择文字')!
	manifest := desktop_plugin_manifest(code)!
	assert manifest.name == name
	assert manifest.commands[0].reads == ['document.selection']
	assert manifest.commands[0].writes == ['document.edit']
	assert code.count('selection.text = ') == 1
	assert code.contains('text = text.trim();\n  text = text.toUpperCase();')
	assert code.contains('text = "**" + text + "**";\n  text = "*" + text + "*";')
	heading := recorded_macro('标题', ['demote', 'promote'], '')!
	doc := desktop_plugin_manifest(heading)!
	assert doc.id != manifest.id
	assert doc.commands[0].reads == ['document.text']
	assert heading.count('heading.level = ') == 1
	assert !heading.contains('ctx.selection')
	for steps in [[]string{}, ['demote', 'bold'], ['upper', 'promote'], ['anything()'],
		[]string{len: 17, init: 'trim'}] {
		if _ := recorded_macro('test', steps, '') {
			assert false
		}
	}
}

fn test_macro_shortcuts_are_reserved_combinations() ! {
	original := recorded_macro('Test', ['lower'], '')!
	for key in ['cmd+ctrl+alt+1', 'cmd+ctrl+alt+9'] {
		code := original.replace('"macro":true', '"macro":true,"shortcut":"${key}"')
		manifest := desktop_plugin_manifest(code)!
		assert manifest.commands[0].shortcut == key
	}
	for key in ['cmd+s', 'cmd+ctrl+alt+0', 'cmd+ctrl+alt+12', 'cmd+alt+1', 'cmd+ctrl+alt+a'] {
		assert !valid_macro_shortcut(key)
	}
}

fn test_visual_step_round_trip_and_code_guard() ! {
	plan := MacroPlan{
		version: 1
		message: '请选择'
		steps:   [
			MacroStep{ action: 'replace', first: '  ', second: ' ', condition: 'contains', operand: '  ', times: 3 },
			MacroStep{ action: 'wrap', first: '中文"\n', second: r'$&' },
		]
	}
	code := new_visual_macro('示例', plan)!
	assert editable_plan(code)! == plan
	assert code.contains('i < 3') && code.contains('if (!(text.includes("  "))) break;')
	assert code.contains('parts.join(replacement)')
	assert code.count('selection.text = ') == 1
	assert code.contains(macro_literal('中文"\n'))
	if _ := editable_plan(code + '// custom') {
		assert false
	}
	for bad in [
		MacroStep{ action: 'level', first: '7' },
		MacroStep{ action: 'wrap' },
		MacroStep{ action: 'replace' },
		MacroStep{ action: 'bold', condition: 'starts' },
		MacroStep{ action: 'bold', condition: 'noop', operand: 'x' },
		MacroStep{ action: 'bold', times: 11 },
		MacroStep{ action: 'bold', times: 0 },
	] {
		if _ := new_visual_macro('Bad', MacroPlan{ version: 1, steps: [bad] }) {
			assert false
		}
	}
	headings := new_visual_macro('附录', MacroPlan{
		version: 1
		steps:   [
			MacroStep{ action: 'demote', condition: 'starts', operand: '附录', times: 2 },
			MacroStep{ action: 'level', first: '4', condition: 'ends', operand: '参考' },
		]
	})!
	assert headings.contains('heading.label.startsWith("附录")')
	assert headings.contains('if (heading.label.endsWith("参考")) level = 4;')
	assert headings.count('heading.level = ') == 1
}
