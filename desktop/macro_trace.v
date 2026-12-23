module main

const trace_prelude = $embed_file('macro_trace.ts.inc')

struct MacroTraceFrame {
	row      int @[required]
	turn     int
	changed  bool
	status   string @[required]
	before   string
	after    string
	subject  string
	argument string
}

struct MacroTrace {
	frames    []MacroTraceFrame
	truncated bool
	failure   string
}

// Instrument the same expressions and statements used by normal macros.
// A branch decision is held until its End row even if its actions change text.
fn (plan MacroPlan) debug_operations(vars MacroBindings, headings bool) ![]string {
	state := if headings { '"#".repeat(level) + " " + heading.label' } else { 'text' }
	mut lines := ['  let active = true;']
	for i, step in plan.steps {
		if step.declaration() { continue }
		lines << '  current = ${i}; prior = ${state};'
		if step.action == 'otherwise' {
			lines << '  active = !active;'
			lines << '  record(current, active ? "yes" : "no", prior, prior);'
			continue
		}
		if step.action == 'end' {
			lines << '  active = true; record(current, "end", prior, prior);'
			continue
		}
		guard := step.predicate(vars, headings)!
		subject := if step.action == 'branch' && step.first != '' {
			vars.names[step.first]
		} else if headings {
			'heading.label'
		} else {
			'text'
		}
		arg := vars.expression(step.operand)!
		if step.action == 'branch' {
			lines << '  active = ${guard};'
			lines << '  record(current, active ? "yes" : "no", prior, prior, 0, ${subject}, ${arg});'
			continue
		}
		statement := step.statement(vars)!
		lines << '  if (!active) record(current, "skip", prior, prior);'
		lines << '  else for (let turn = 1; turn <= ${step.times}; turn++) {'
		lines << '    prior = ${state};'
		if guard != '' {
			lines << '    const checked = ${subject};'
			lines << '    if (!(${guard})) { record(current, "stop", prior, prior, turn, checked, ${arg}); break; }'
		}
		lines << '    ${statement}'
		extra := if guard == '' { '' } else { ', checked, ' + arg }
		lines << '    record(current, "run", prior, ${state}, turn${extra});'
		lines << '  }'
	}
	return lines
}
