module main

fn test_macro_inputs_and_branches() ! {
	rows := [
		MacroStep{ action: 'input', first: '渠道', second: '外部' },
		MacroStep{ action: 'constant', first: '标签', second: '"\n{{渠道}}' },
		MacroStep{ action: 'branch', first: '渠道', condition: 'equals', operand: '外部' },
		MacroStep{ action: 'upper' },
		MacroStep{ action: 'wrap', first: '[{{标签}}] ' },
		MacroStep{ action: 'otherwise' },
		MacroStep{ action: 'trim' },
		MacroStep{ action: 'end' },
		MacroStep{ action: 'bold' },
	]
	plan := MacroPlan{ version: 2, steps: rows }
	code := new_visual_macro('test', plan)!
	assert editable_plan(code)! == plan
	assert code.contains('const value0 = ctx.inputs["渠道"]')
	assert code.contains('if (value0 === "外部") {\n    text = text.toUpperCase();')
	assert code.contains('text = "[" + value1 + "] " + text')
	assert code.contains('} else {\n    text = text.trim();\n  }\n  text = "**"')
	for bad in [
		[rows[0], rows[0], rows[3]],
		[rows[0], rows[4]],
		[rows[0], rows[2], rows[3]],
		[rows[0], rows[2], rows[2], rows[3], rows[5], rows[7]],
		[rows[0], rows[2], rows[5], rows[7]],
		[rows[0], rows[7]],
		[rows[0], MacroStep{ action: 'wrap', first: '{{渠道}}'.repeat(9) }],
	] {
		if _ := new_visual_macro('bad', MacroPlan{ version: 2, steps: bad }) {
			assert false
		}
	}
}

fn test_parameter_limits_and_heading_scope() ! {
	mut prompts := []MacroStep{}
	for i in 0 .. 5 {
		prompts << MacroStep{ action: 'input', first: 'field${i}' }
	}
	prompts << MacroStep{ action: 'trim' }
	if _ := new_visual_macro('bad', MacroPlan{ version: 2, steps: prompts }) {
		assert false
	}
	heading := new_visual_macro('标题', MacroPlan{
		version: 2
		steps:   [
			MacroStep{ action: 'input', first: '章节' },
			MacroStep{ action: 'branch', condition: 'starts', operand: '{{章节}}' },
			MacroStep{ action: 'promote' },
			MacroStep{ action: 'otherwise' },
			MacroStep{ action: 'end' },
		]
	})!
	assert heading.contains('heading.label.startsWith(value0)')
	assert desktop_plugin_manifest(heading)!.commands[0].reads == ['document.text']
	assert editable_plan(heading)!.steps[0].first == '章节'
}
