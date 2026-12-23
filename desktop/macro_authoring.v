module main

import json2
import rand

fn valid_macro_shortcut(key string) bool {
	return key.len == 'cmd+ctrl+alt+1'.len && key.starts_with('cmd+ctrl+alt+') && key[key.len - 1] >= `1` && key[key.len - 1] <= `9`
}

fn check_macro_shortcuts(manifest DesktopPluginManifest, installed []InstalledDesktopPlugin) ! {
	for command in manifest.commands {
		if command.shortcut == '' { continue }
		for plugin in installed {
			if plugin.manifest.id != manifest.id && plugin.manifest.commands.any(it.shortcut == command.shortcut) {
				return error(tr(.macro_conflict) + ' ' + plugin.manifest.name)
			}
		}
	}
}

struct MacroStep {
	action    string @[required]
	first     string
	second    string
	condition string
	operand   string
	times     int = 1
}

struct MacroPlan {
	version int @[required]
	message string
	steps   []MacroStep @[required]
}

const macro_plan_prefix = '// vmarkdown-steps: '

fn (step MacroStep) heading() bool {
	return step.action in ['promote', 'demote', 'level']
}

fn macro_literal(value string) string {
	return json2.encode(value).replace('\u2028', r'\u2028').replace('\u2029', r'\u2029')
}

fn (step MacroStep) statement(vars MacroBindings) !string {
	a := vars.expression(step.first)!
	b := vars.expression(step.second)!
	return match step.action {
		'promote' { 'level = Math.max(1, level - 1);' }
		'demote' { 'level = Math.min(6, level + 1);' }
		'level' {
			if step.first !in ['1', '2', '3', '4', '5', '6'] {
				return error('Invalid heading level')
			}
			'level = ${step.first};'
		}
		'upper' { 'text = text.toUpperCase();' }
		'lower' { 'text = text.toLowerCase();' }
		'trim' { 'text = text.trim();' }
		'bold' { 'text = "**" + text + "**";' }
		'italic' { 'text = "*" + text + "*";' }
		'underline' { 'text = "<u>" + text + "</u>";' }
		'strike' { 'text = "~~" + text + "~~";' }
		'wrap' {
			if step.first == '' && step.second == '' { return error('Empty prefix and suffix') }
			'text = ${a} + text + ${b};'
		}
		'replace' {
			if step.first == '' { return error('Empty search text') }
			'text = substitute(text, ${a}, ${b});'
		}
		else { return error('Unknown macro step') }
	}
}

fn (step MacroStep) predicate(vars MacroBindings, headings bool) !string {
	if step.condition == '' { return '' }
	if step.operand == '' { return error('Missing condition value') }
	value := if step.action == 'branch' && step.first != '' {
		vars.names[step.first] or { return error('Unknown variable: ' + step.first) }
	} else if headings {
		'heading.label'
	} else {
		'text'
	}
	arg := vars.expression(step.operand)!
	return match step.condition {
		'equals' { '${value} === ${arg}' }
		'contains' { '${value}.includes(${arg})' }
		'excludes' { '!${value}.includes(${arg})' }
		'starts' { '${value}.startsWith(${arg})' }
		'ends' { '${value}.endsWith(${arg})' }
		else { return error('Unknown condition') }
	}
}

fn (plan MacroPlan) body() !string {
	return plan.compile_body(false)
}

fn (plan MacroPlan) compile_body(tracing bool) !string {
	if plan.version != visual_plan_version(plan.steps) || plan.steps.len == 0 || plan.steps.len > 16 {
		return error('Invalid step list')
	}
	headings := macro_headings(plan.steps)
	meta := json2.encode(plan).replace('\u2028', r'\u2028').replace('\u2029', r'\u2029')
	mut lines := [macro_plan_prefix + meta, '', 'function main(ctx: VMarkdown.Macro) {']
	vars := plan.bindings()!
	if tracing { lines << trace_prelude.to_string() }
	lines << vars.lines
	if tracing {
		for i, step in plan.steps {
			if step.declaration() {
				lines << '  record(${i}, "variable", "", ' + vars.names[step.first] + ');'
			}
		}
	}
	if headings {
		lines << '  for (const heading of ctx.document.headings) {'
		lines << '    if (!heading.canSetLevel) continue;'
		lines << '    let level = heading.level;'
	} else {
		lines << '  const selection = ctx.selection;'
		if tracing {
			lines << '  if (!selection?.text) return result("selection");'
		} else {
			lines << '  if (!selection?.text) return ' + macro_literal(plan.message) + ';'
		}
		lines << '  let text = selection.text;'
		if plan.steps.any(it.action == 'replace') {
			lines << '  function substitute(input: string, find: string, replacement: string) {'
			lines << '    const parts = input.split(find);'
			lines << '    const size = input.length + (parts.length - 1) * (replacement.length - find.length);'
			lines << '    if (size > 262144) throw new Error("Replacement exceeds 256 Ki characters");'
			lines << '    return parts.join(replacement);'
			lines << '  }'
		}
	}
	operations := plan.operations(vars, headings)!
	if tracing { lines << plan.debug_operations(vars, headings)! } else { lines << operations }
	if headings {
		lines << '    if (level !== heading.level) heading.level = level;'
		lines << '  }'
	} else {
		lines << '  if (text !== selection.text) selection.text = text;'
	}
	if tracing {
		lines << '  return result();'
		lines << '  } catch (err) {'
		lines << '    if (frames.length >= 200) { frames.pop(); truncated = true; }'
		lines << '    record(current, "error", prior, prior);'
		lines << '    return result(String(err));'
		lines << '  }'
	}
	lines << '}'
	lines << ''
	return lines.join('\n')
}

fn editable_plan(code string) !MacroPlan {
	manifest := desktop_plugin_manifest(code)!
	body := code.all_after_first('\n')
	if manifest.commands.len != 1 || !manifest.commands[0].automation || !body.starts_with(macro_plan_prefix) {
		return error('Missing visual steps')
	}
	plan := json2.decode[MacroPlan](body.all_before('\n')[macro_plan_prefix.len..], strict: true)!
	expected := plan.body()!
	if expected != body { return error('Edited source') }
	return plan
}

fn new_visual_macro(name string, plan MacroPlan) !string {
	if name.trim_space() == '' { return error('Invalid macro name') }
	body := plan.body()!
	read := if macro_headings(plan.steps) { 'document.text' } else { 'document.selection' }
	title := macro_literal(name.trim_space())
	id := rand.uuid_v4()
	header := desktop_plugin_manifest_prefix + ' {"apiVersion":3,"id":"local.macro.${id}","name":${title},"commands":[{"id":"play","name":${title},"macro":true,"reads":["${read}"],"writes":["document.edit"]}]}'
	code := header + '\n' + body
	desktop_plugin_manifest(code)!
	return code
}
