module main

fn (s MacroStep) declaration() bool {
	return s.action in ['constant', 'input']
}

fn (s MacroStep) control() bool {
	return s.action in ['branch', 'otherwise', 'end']
}

fn visual_plan_version(steps []MacroStep) int {
	return if steps.any(it.control() || it.declaration()) { 2 } else { 1 }
}

fn macro_headings(steps []MacroStep) bool {
	for step in steps {
		if !step.declaration() && !step.control() { return step.heading() }
	}
	return false
}

struct MacroBindings {
mut:
	names map[string]string
	lines []string
}

fn (plan MacroPlan) bindings() !MacroBindings {
	mut vars := MacroBindings{}
	mut inputs := 0
	for step in plan.steps {
		if step.first.len > 1024 || step.second.len > 1024 || step.operand.len > 1024 || step.times !in 1 .. 11 {
			return error('Invalid parameter length or repeat count')
		}
		if !step.declaration() { continue }
		name := step.first
		if name == '' || name.trim_space() != name || name.contains_any('{}\n\r\t') || name.runes().len > 32 || name in vars.names {
			return error('Invalid or duplicate variable: ' + name)
		}
		id := 'value${vars.names.len}'
		vars.names[name] = id
		if step.action == 'input' {
			inputs++
			vars.lines << '  const ${id} = ctx.inputs[' + macro_literal(name) + '];'
			vars.lines << '  if (!${id}) throw new Error("Missing macro input");'
		} else {
			if step.second == '' { return error('Missing variable value') }
			vars.lines << '  const ${id} = ' + macro_literal(step.second) + ';'
		}
	}
	if inputs > 4 || vars.names.len > 6 { return error('Too many macro variables') }
	return vars
}

// Only authored templates are parsed. Each reference resolves to a generated
// identifier, so neither names nor runtime values can introduce expressions.
fn (vars MacroBindings) expression(value string) !string {
	if vars.names.len == 0 || !value.contains('{{') { return macro_literal(value) }
	mut tail := value
	mut parts := []string{}
	mut count := 0
	for {
		start := tail.index('{{') or { break }
		if start > 0 { parts << macro_literal(tail[..start]) }
		tail = tail[start + 2..]
		end := tail.index('}}') or { return error('Incomplete variable reference') }
		name := tail[..end]
		parts << vars.names[name] or { return error('Unknown variable: ' + name) }
		count++
		if count > 8 { return error('Too many references in one field') }
		tail = tail[end + 2..]
	}
	if tail != '' { parts << macro_literal(tail) }
	return parts.join(' + ')
}

fn (plan MacroPlan) operations(vars MacroBindings, headings bool) ![]string {
	base := if headings { '    ' } else { '  ' }
	mut lines := []string{}
	mut phase := 0
	mut actions := 0
	mut branch_start := 0
	for step in plan.steps {
		if step.declaration() { continue }
		match step.action {
			'branch' {
				if phase != 0 || step.condition == '' { return error('Invalid or nested branch') }
				guard := step.predicate(vars, headings)!
				lines << base + 'if (${guard}) {'
				phase = 1
				branch_start = actions
				continue
			}
			'otherwise' {
				if phase != 1 { return error('Unexpected Else') }
				lines << base + '} else {'
				phase = 2
				continue
			}
			'end' {
				if phase != 2 || actions == branch_start { return error('Invalid or empty branch') }
				lines << base + '}'
				phase = 0
				continue
			}
			else {}
		}
		if step.heading() != headings { return error('Mixed macro scopes') }
		actions++
		indent := if phase == 0 { base } else { base + '  ' }
		guard := step.predicate(vars, headings)!
		statement := step.statement(vars)!
		if step.times > 1 {
			lines << indent + 'for (let i = 0; i < ${step.times}; i++) {'
			if guard != '' { lines << indent + '  if (!(${guard})) break;' }
			lines << indent + '  ' + statement
			lines << indent + '}'
		} else if guard != '' {
			lines << indent + 'if (${guard}) ${statement}'
		} else {
			lines << indent + statement
		}
	}
	if phase != 0 || actions == 0 { return error('Incomplete macro') }
	return lines
}
