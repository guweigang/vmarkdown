module main

struct MacroTemplate {
	key      string
	name     string
	purpose  string
	before   string
	after    string
	headings bool
	steps    []MacroStep
}

fn (item MacroTemplate) draft(message string) !string {
	return new_visual_macro(item.name, MacroPlan{
		version: visual_plan_version(item.steps)
		message: message
		steps:   item.steps
	})
}

fn macro_templates(zh bool) []MacroTemplate {
	client := if zh { '客户' } else { 'Client' }
	channel := if zh { '渠道' } else { 'Channel' }
	external := if zh { '外部' } else { 'External' }
	acme := if zh { '星河' } else { 'Acme' }
	label := if zh { '标记' } else { 'Label' }
	internal := if zh { '内部' } else { 'Internal' }
	status := if zh { '状态' } else { 'Status' }
	draft := if zh { '待审核' } else { 'Pending review' }
	find := if zh { '原用语' } else { 'Find' }
	replacement := if zh { '新用语' } else { 'Replace with' }
	sample := 'Project   notes'
	return [
		MacroTemplate{
			key:     'builtin.client'
			name:    if zh { '客户与渠道' } else { 'Client and channel' }
			purpose: if zh {
				'外部材料加客户名称，内部材料加内部标记。两种结果都加粗。'
			} else {
				'Label external copy by client or mark it internal. Bold both results.'
			}
			before:  sample
			after:   '**[${acme}] PROJECT   NOTES**'
			steps:   [
				MacroStep{ action: 'input', first: client, second: acme },
				MacroStep{ action: 'input', first: channel, second: external },
				MacroStep{ action: 'constant', first: label, second: internal },
				MacroStep{ action: 'branch', first: channel, condition: 'equals', operand: external },
				MacroStep{ action: 'upper' },
				MacroStep{ action: 'wrap', first: '[{{${client}}}] ' },
				MacroStep{ action: 'otherwise' },
				MacroStep{ action: 'trim' },
				MacroStep{ action: 'wrap', first: '[{{${label}}}] ' },
				MacroStep{ action: 'end' },
				MacroStep{ action: 'bold' },
			]
		},
		MacroTemplate{
			key:     'builtin.status'
			name:    if zh { '标记审核状态' } else { 'Review status' }
			purpose: if zh {
				'在选中文字前加状态。已有相同前缀时跳过。'
			} else {
				'Prefix selected text with a status. Skip an existing matching prefix.'
			}
			before:  sample
			after:   '[${draft}] ${sample}'
			steps:   [
				MacroStep{ action: 'input', first: status, second: draft },
				MacroStep{ action: 'branch', condition: 'starts', operand: '[{{${status}}}] ' },
				MacroStep{ action: 'otherwise' },
				MacroStep{ action: 'wrap', first: '[{{${status}}}] ' },
				MacroStep{ action: 'end' },
			]
		},
		MacroTemplate{
			key:     'builtin.terms'
			name:    if zh { '统一业务术语' } else { 'Standardize terminology' }
			purpose: if zh {
				'批量替换选区内的指定用语，区分大小写。'
			} else {
				'Replace all exact, case-sensitive matches inside the selection.'
			}
			before:  sample
			after:   'Product   notes'
			steps:   [
				MacroStep{ action: 'input', first: find, second: 'Project' },
				MacroStep{ action: 'input', first: replacement, second: 'Product' },
				MacroStep{ action: 'replace', first: '{{${find}}}', second: '{{${replacement}}}' },
			]
		},
		MacroTemplate{
			key:     'builtin.spaces'
			name:    if zh { '清理多余空格' } else { 'Clean up spaces' }
			purpose: if zh {
				'合并连续空格，最多三轮，再清理两端空白。'
			} else {
				'Collapse repeated spaces in up to three passes, then trim both ends.'
			}
			before:  sample
			after:   'Project notes'
			steps:   [
				MacroStep{ action: 'replace', first: '  ', second: ' ', condition: 'contains', operand: '  ', times: 3 },
				MacroStep{ action: 'trim' },
			]
		},
		MacroTemplate{
			key:     'builtin.product'
			name:    if zh { '产品名排版' } else { 'Format a product name' }
			purpose: if zh {
				'去掉首尾空白，统一转为大写并加粗。'
			} else {
				'Trim, capitalize and bold a selected product name.'
			}
			before:  sample
			after:   '**PROJECT   NOTES**'
			steps:   [
				MacroStep{ action: 'trim' },
				MacroStep{ action: 'upper' },
				MacroStep{ action: 'bold' },
			]
		},
		MacroTemplate{
			key:      'builtin.demote'
			name:     if zh { '合并章节时标题降级' } else { 'Demote imported headings' }
			purpose:  if zh {
				'全文井号标题降一级，保留六级标题，跳过代码块。'
			} else {
				'Demote all ATX headings by one level. Keep H6 and skip code blocks.'
			}
			before:   '# Links'
			after:    '## Links'
			headings: true
			steps:    [MacroStep{ action: 'demote' }]
		},
	]
}
