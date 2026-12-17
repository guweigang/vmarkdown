module main

import crypto.sha256
import math
import ui

const max_highlight_bytes = 128 * 1024
const code_highlight_cache_bytes = 2 * 1024 * 1024
const code_highlight_cache_entries = 256

struct ExternalCodeToken {
	start int
	end   int
	scope string
}

struct CodeColorSpan {
	start int
	end   int
	kind  ui.CodeTokenKind
}

struct CodeSyntax {
	start         int
	end           int
	display       string
	source_spans  []CodeColorSpan
	display_spans []CodeColorSpan
}

fn document_code_syntax(doc ui.TextViewDocument) map[int]CodeSyntax {
	mut result := map[int]CodeSyntax{}
	collect_code_syntax(doc.root, doc.text, mut result)
	return result
}

fn collect_code_syntax(node ui.TextViewNode, text string, mut result map[int]CodeSyntax) {
	if node.kind == .code_block && node.lang.len > 0 && node.lang.to_lower() != 'mermaid'
		&& node.rendered_end > node.rendered_start
		&& node.rendered_end - node.rendered_start <= max_highlight_bytes {
		source := text[node.rendered_start..node.rendered_end]
		tokens := code_color_tokens(source, node.lang)
		if tokens.len > 0 {
			mut display_spans := []CodeColorSpan{cap: tokens.len}
			mut expanded := 0
			mut previous := 0
			for token in tokens {
				expanded += 3 * source[previous..token.start].count('\t')
				start := token.start + expanded
				expanded += 3 * source[token.start..token.end].count('\t')
				display_spans << CodeColorSpan{ ...token, start: start, end: token.end + expanded }
				previous = token.end
			}
			result[node.index] = CodeSyntax{
				start:         node.rendered_start
				end:           node.rendered_end
				display:       source.replace('\t', '    ')
				source_spans:  tokens
				display_spans: display_spans
			}
		}
	}
	for child in node.children {
		collect_code_syntax(child, text, mut result)
	}
}

fn code_color_tokens(source string, name string) []CodeColorSpan {
	mut window := unsafe { desktop }
	key := name + ':' + sha256.hexhash(source)
	if cached := window.code_highlights[key] {
		window.code_highlight_budget.touch(key, key.len + cached.len * int(sizeof(CodeColorSpan)),
			code_highlight_cache_entries, code_highlight_cache_bytes)
		return cached
	}
	language := ui.code_language(name)
	spans := if language == .plain {
		external_code_spans(source, highlight_js_tokens(source, name))
	} else {
		mut offsets := [0]
		for r in source.runes() {
			offsets << offsets.last() + r.length_in_bytes()
		}
		ui.code_tokens(source, language).map(CodeColorSpan{
			start: offsets[it.start]
			end:   offsets[it.end]
			kind:  it.kind
		})
	}
	weight := key.len + spans.len * int(sizeof(CodeColorSpan))
	if weight <= code_highlight_cache_bytes {
		for victim in window.code_highlight_budget.touch(key, weight, code_highlight_cache_entries,
			code_highlight_cache_bytes) {
			window.code_highlights.delete(victim)
		}
		window.code_highlights[key] = spans
	}
	return spans
}

fn external_code_spans(source string, tokens []ExternalCodeToken) []CodeColorSpan {
	if tokens.len == 0 {
		return []
	}
	mut offsets := [0]
	mut bytes := 0
	for r in source.runes() {
		if r > 0xffff {
			offsets << -1
		}
		bytes += r.length_in_bytes()
		offsets << bytes
	}
	mut spans := []CodeColorSpan{cap: tokens.len}
	for token in tokens {
		if token.start < 0 || token.end <= token.start || token.end >= offsets.len {
			continue
		}
		start := offsets[token.start]
		end := offsets[token.end]
		if start < 0 || end < 0 {
			continue
		}
		kind := external_code_kind(token.scope)
		if kind != .plain {
			spans << CodeColorSpan{ start: start, end: end, kind: kind }
		}
	}
	return spans
}

fn external_code_kind(scope string) ui.CodeTokenKind {
	return match scope {
		'keyword', 'selector-tag' { .keyword }
		'comment', 'quote' { .comment }
		'string', 'regexp', 'addition' { .string }
		'number' { .number }
		'literal' { .constant }
		'type', 'class', 'built_in' { .type }
		'title', 'function', 'section' { .function }
		'attr', 'attribute', 'property' { .property }
		'variable', 'symbol', 'params' { .variable_special }
		'meta', 'tag', 'name' { .tag }
		'operator' { .operator }
		'punctuation' { .punctuation }
		else { .plain }
	}
}

// Split a range at token boundaries, including the intervening plain text.
fn code_color_slices(tokens []CodeColorSpan, start int, end int) []CodeColorSpan {
	mut lo := 0
	mut hi := tokens.len
	for lo < hi {
		mid := (lo + hi) / 2
		if tokens[mid].end <= start {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	mut cursor := start
	mut slices := []CodeColorSpan{}
	for token in tokens[lo..] {
		if token.start >= end {
			break
		}
		if token.start > cursor {
			slices << CodeColorSpan{ start: cursor, end: token.start }
		}
		stop := if token.end > end { end } else { token.end }
		slices << CodeColorSpan{ start: if token.start > cursor { token.start } else { cursor }, end: stop, kind: token.kind }
		cursor = stop
	}
	if cursor < end {
		slices << CodeColorSpan{ start: cursor, end: end }
	}
	return slices
}

// Keep TextView's geometry, selection highlights, and code controls. Only split
// the visible labels that have colored text, using its existing code font.
fn highlight_code_view(content ui.Element, lay ui.TextViewLayout, syntax map[int]CodeSyntax, offset f64, height f64, theme ui.CodeEditorTheme) ui.Element {
	if syntax.len == 0 {
		return content
	}
	mut paint := map[string][]CodeColorSpan{}
	mut block := CodeSyntax{}
	mut cursor := 0
	for item in lay.items {
		if item.kind == .code_header {
			block = syntax[item.block] or { CodeSyntax{} }
			cursor = 0
			continue
		}
		if item.kind != .text || item.role != .code_block || item.container != -1
			|| block.display.len == 0 {
			continue
		}
		display := item.text.replace('\t', '    ')
		start := block.display.index_after(display, cursor) or { continue }
		cursor = start + display.len
		if item.frame.y >= offset + 2 * height || item.frame.y + item.frame.height <= offset - height {
			continue
		}
		core := item.text.trim(' ').replace('\t', '    ')
		if core == '' {
			continue
		}
		left := start + item.text.len - item.text.trim_left(' ').len
		spans := code_color_slices(block.display_spans, left, left + core.len)
		if spans.any(it.kind != .plain) {
			paint[code_label_key(item.frame, core)] = spans.map(CodeColorSpan{
				...it
				start: it.start - left
				end:   it.end - left
			})
		}
	}
	mut children := []ui.Element{cap: content.children.len}
	for child in content.children {
		if child.kind == .label {
			if spans := paint[code_label_key(child.frame, child.text)] {
				children << colored_code_label(child, spans, theme)
				continue
			}
		}
		children << child
	}
	return ui.Element{ ...content, children: children }
}

fn code_label_key(frame ui.Rect, text string) string {
	$if linux || ui_custom_rendering ? {
		return '${math.round(frame.x)}:${frame.y}:${text}'
	} $else {
		return '${frame.x}:${frame.y}:${text}'
	}
}

fn colored_code_label(label ui.Element, spans []CodeColorSpan, theme ui.CodeEditorTheme) []ui.Element {
	if spans.len == 1 {
		style := label.text_style
		return [ui.Element{ ...label, text_style: ui.TextStyle{ ...style, color: theme.token_style(spans[0].kind, style).color } }]
	}
	mut result := []ui.Element{cap: spans.len}
	style := label.text_style
	reference := ui.measure_text_width('nn', style)
	for piece in spans {
		raw := label.text[piece.start..piece.end]
		text := raw.trim(' ')
		if text == '' {
			continue
		}
		start := piece.start + raw.len - raw.trim_left(' ').len
		prefix := label.text[..start]
		x := ui.measure_text_width('n' + prefix + 'n', style) - reference
		colored := ui.label('', text, ui.rect(label.frame.x + x, label.frame.y,
			ui.measure_text_width(text, style) + 1, label.frame.height), ui.TextStyle{
			...style
			color: theme.token_style(piece.kind, style).color
		})
		id := if label.id.starts_with(visual_reader_ink_prefix) {
			'${label.id}:${piece.start}'
		} else {
			''
		}
		result << ui.Element{
			...colored
			id:                        id
			hidden:                    label.hidden
			native_manages_visibility: label.native_manages_visibility
		}
	}
	return result
}
