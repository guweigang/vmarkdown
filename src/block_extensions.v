module vmarkdown

// Owners are opaque to the parser. Installing and executing code belongs to the host.
pub struct BlockRegistry {
mut:
	owners map[string]string
}

pub fn (mut r BlockRegistry) register(name string, owner string) ! {
	parts := name.split('-')
	if owner == '' || name.len > 64 || parts.len < 2 || parts.any(it.len == 0)
		|| name.starts_with('vmd-') || name.starts_with('markdocx-')
		|| name[0] < `a` || name[0] > `z`
		|| !name.bytes().all((it >= `a` && it <= `z`) || it.is_digit() || it == `-`) {
		return error('Expected a namespaced block name such as acme-risk')
	}
	if name in r.owners { return error('Duplicate block type: ' + name) }
	r.owners[name] = owner
}

pub struct BlockInput {
pub:
	name    string
	content string
}

pub fn block_input(info string, content string) BlockInput {
	return BlockInput{info.fields()[0] or { '' }, content.trim_string_right('\n')}
}

pub fn (b BlockInput) key() string {
	return b.name + '\n' + b.content
}

pub struct BlockMatch {
pub:
	owner string
	input BlockInput
	span  SourceSpan
}

pub fn (r BlockRegistry) resolve(doc Document) []BlockMatch {
	if r.owners.len == 0 { return [] }
	mut results := []BlockMatch{}
	mut out := &results
	owners := r.owners
	doc.walk(fn [owners, mut out] (visit AstVisit) bool {
		n := visit.node
		if n is CodeBlockNode {
			input := block_input(n.lang, n.content)
			if owner := owners[input.name] {
				out << BlockMatch{owner, input, n.span}
			}
		}
		return true
	})
	return results
}

pub struct BlockView {
pub:
	typ     string @[json: 'type']
	version int
	nodes   []ComponentNode
	tone    string
	title   string
	text    string
}

pub fn (v BlockView) valid() bool {
	if v.typ == 'composition' {
		return v.version == 1 && v.title == '' && v.tone == '' && v.text == '' && valid_components(v.nodes)
	}
	return v.nodes.len == 0 && v.typ == 'callout' && v.tone in ['danger', 'warning', 'info']
		&& v.title.trim_space() != '' && v.title.runes().len <= 64
		&& v.text.trim_space() != '' && v.text.runes().len <= 320
		&& !v.title.contains_any('\n\r') && !v.text.contains('\r')
		&& v.text.count('\n') <= 6 && !v.title.bytes().any(it < 32)
		&& !v.text.bytes().any(it < 32 && it != 10)
}

pub fn (v BlockView) heading() string {
	return (match v.tone {
		'danger' { '‼ ' }
		'warning' { '⚠ ' }
		else { 'ⓘ ' }
	}) + v.title
}
