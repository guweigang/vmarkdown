module vmarkdown

import term
import strings
import encoding.utf8.east_asian

pub struct TerminalRenderOptions {
pub:
	parser                     ParseOptions
	width                      int
	color                      bool = true
	sanitize_control_sequences bool = true
	reveal_spoilers            bool
}

struct TerminalStyle {
	name string
}

struct TerminalSpan {
	plain  string
	styled string
}

pub fn render_terminal(markdown string) !string {
	return render_terminal_with_options(markdown, TerminalRenderOptions{})
}

pub fn render_terminal_with_options(markdown string, options TerminalRenderOptions) !string {
	return render_terminal_with_limits(markdown, options, ParseLimits{})
}

pub fn render_terminal_with_limits(markdown string, options TerminalRenderOptions, limits ParseLimits) !string {
	return parse_with_limits(markdown, options.parser, limits)!.to_terminal_with_options(options)
}

@[inline]
pub fn (doc Document) to_terminal() string {
	return doc.to_terminal_with_options(TerminalRenderOptions{})
}

// to_terminal_checked validates an application-assembled AST before rendering.
pub fn (doc Document) to_terminal_checked() !string {
	return doc.to_terminal_checked_with_limits(TerminalRenderOptions{}, AstValidationLimits{})
}

// to_terminal_checked_with_options validates an application-assembled AST
// before rendering it with caller-selected terminal behavior.
pub fn (doc Document) to_terminal_checked_with_options(options TerminalRenderOptions) !string {
	return doc.to_terminal_checked_with_limits(options, AstValidationLimits{})
}

// to_terminal_checked_with_limits validates with caller-selected traversal
// limits before rendering with caller-selected terminal behavior.
pub fn (doc Document) to_terminal_checked_with_limits(options TerminalRenderOptions, limits AstValidationLimits) !string {
	doc.validate_with_limits(limits)!
	return doc.to_terminal_with_options(options)
}

pub fn (doc Document) to_terminal_with_options(options TerminalRenderOptions) string {
	return new_terminal_renderer(doc, options).render_document(doc)
}

fn new_terminal_renderer(doc Document, options TerminalRenderOptions) TerminalRenderer {
	return TerminalRenderer{
		width:                      terminal_width(options)
		color:                      options.color && term.can_show_color_on_stdout()
		sanitize_control_sequences: options.sanitize_control_sequences
		reveal_spoilers:            options.reveal_spoilers
		preserve_blank_lines:       doc.preserve_blank_lines
	}
}

struct TerminalRenderer {
	width                      int
	color                      bool
	sanitize_control_sequences bool
	reveal_spoilers            bool
	preserve_blank_lines       bool
	mark_footnotes             bool
}

fn terminal_width(options TerminalRenderOptions) int {
	if options.width > 0 {
		return options.width
	}
	cols, _ := term.get_terminal_size()
	return if cols > 20 { cols } else { 80 }
}

fn (r TerminalRenderer) render_document(doc Document) string {
	mut cache := PreviewCache[string]{}
	return r.render_document_cached(doc, mut cache)
}

fn (r TerminalRenderer) render_document_cached(doc Document, mut cache PreviewCache[string]) string {
	mut blocks := []string{}
	mut footnote_heading := false
	preserve := r.preserve_blank_lines || has_explicit_blank_lines(doc.children)
	for child in doc.children {
		if child is BlankLinesNode {
			blocks << []string{len: child.line_count}
			continue
		}
		if child is FootnoteDefinitionNode && !footnote_heading {
			blocks << r.style_line('Footnotes', TerminalStyle{'heading'})
			footnote_heading = true
		}
		rendered := r.render_preview_block(child, mut cache)
		if rendered.len > 0 {
			blocks << rendered
		}
	}
	return if preserve { join_preserved_lines(blocks) } else { blocks.join('\n\n') }
}

fn (r TerminalRenderer) render_preview_block(node BlockNode, mut cache PreviewCache[string]) string {
	if cache.budget > 0 && node is ParagraphNode && node.children.len == 1 {
		child := node.children[0]
		if child is TextNode {
			// The parsed text is sufficient for a plain paragraph. Rich blocks
			// can carry resolved links, numbering, or other document context.
			if entry := cache.entries[child.text] {
				return entry.value
			}
			rendered := r.render_block(node, '', 0)
			cache.add(child.text, rendered, rendered.len)
			return rendered
		}
	}
	return r.render_block(node, '', 0)
}

fn (r TerminalRenderer) render_block(node BlockNode, prefix string, depth int) string {
	match node {
		BlankLinesNode { return '' }
		HeadingNode {
			text := r.render_inline_plain(node.children)
			return r.render_heading(text, node.level)
		}
		ParagraphNode {
			return r.render_wrapped_inline(node.children, prefix)
		}
		FootnoteDefinitionNode {
			marker := r.footnote_marker(node.number, true)
			styled := r.style_line(marker, TerminalStyle{'link'})
			lines := r.wrap_spans(r.inline_spans(node.children), max_int(r.width - marker.len - 1, 20))
			if lines.len == 0 {
				return styled
			}
			return styled + ' ' + lines.join('\n' + ' '.repeat(marker.len + 1))
		}
		AdmonitionNode {
			style := TerminalStyle{'admonition_${node.kind}'}
			title := r.style_line('▎ ${node.kind.str().to_upper()}', style)
			return r.render_quoted_blocks(node.children, depth, style, [title])
		}
		BlockquoteNode {
			return r.render_quoted_blocks(node.children, depth, TerminalStyle{'quote_bar'}, [])
		}
		ListNode {
			mut lines := []string{}
			for i, item in node.items {
				base_marker := if node.is_ordered { '${node.start + i}.' } else { '•' }
				task_marker := if item.is_task {
					if item.checked { '[x] ' } else { '[ ] ' }
				} else {
					''
				}
				marker := if item.is_task {
					base_marker + ' ' + task_marker.trim_right(' ')
				} else {
					base_marker
				}
				item_prefix := prefix + r.style_line(marker, TerminalStyle{'bullet'}) + ' '
				body_prefix := prefix + '  '
				item_lines := r.render_list_item(item, depth + 1)
				if item_lines.len == 0 {
					lines << item_prefix
					continue
				}
				for line_index, line in item_lines {
					if line_index == 0 {
						lines << item_prefix + line
					} else {
						lines << body_prefix + line
					}
				}
			}
			return lines.join('\n')
		}
		CodeBlockNode {
			if code_block_primary_lang(node.lang) == 'mermaid' {
				if rendered := r.render_mermaid_block(node) {
					return rendered
				}
			}
			if is_json_diagram_info(node.lang) {
				if rendered := r.render_json_diagram_block(node) {
					return rendered
				}
			}
			return r.render_code_block(node)
		}
		RawHtmlBlockNode {
			return r.safe_text(node.html).trim_right('\n')
		}
		HorizontalRuleNode {
			return r.style_line('─'.repeat(min_int(r.width, 48)), TerminalStyle{'rule'})
		}
		MetaNode {
			mut keys := node.data.keys()
			keys.sort()
			mut lines := []string{}
			for key in keys {
				lines << r.style_line(r.safe_text(key) + ':', TerminalStyle{'meta_key'}) + ' ' + r.safe_text(node.data[key])
			}
			return lines.join('\n')
		}
		TableNode {
			return r.render_table(node)
		}
	}
}

fn (r TerminalRenderer) render_table(node TableNode) string {
	mut rows := [][]string{}
	mut table_rows := node.head.clone()
	table_rows << node.body
	for row in table_rows {
		rows << row.cells.map(r.render_inline_plain(it.children))
	}
	if rows.len == 0 {
		return ''
	}
	mut widths := []int{len: node.columns, init: 3}
	for row in rows {
		for i, cell in row {
			if i < widths.len {
				widths[i] = min_int(max_int(widths[i], display_width(cell)), 32)
			}
		}
	}
	mut lines := []string{}
	for row_index, row in rows {
		mut cells := []string{}
		for i in 0 .. widths.len {
			value := if i < row.len { truncate_display_width(row[i], widths[i]) } else { '' }
			cells << value + ' '.repeat(max_int(widths[i] - display_width(value), 0))
		}
		lines << '│ ' + cells.join(' │ ') + ' │'
		if row_index + 1 == node.head.len {
			lines << '├─' + widths.map('─'.repeat(it)).join('─┼─') + '─┤'
		}
	}
	return lines.join('\n')
}

fn (r TerminalRenderer) render_heading(text string, level int) string {
	match level {
		1 {
			title := r.style_line(text, TerminalStyle{'heading1'})
			rule :=
				r.style_line('━'.repeat(min_int(max_int(text.len, 12), min_int(r.width, 40))), TerminalStyle{'heading1_rule'})
			return '${title}\n${rule}'
		}
		2 {
			title := r.style_line(text, TerminalStyle{'heading2'})
			rule :=
				r.style_line('─'.repeat(min_int(max_int(text.len, 10), min_int(r.width, 32))), TerminalStyle{'heading2_rule'})
			return '${title}\n${rule}'
		}
		else {
			mut lines := r.wrap_plain(text, r.width)
			for i, line in lines {
				lines[i] = r.style_line(line, TerminalStyle{'heading'})
			}
			return lines.join('\n')
		}
	}
}

fn (r TerminalRenderer) render_list_item(item ListItemNode, depth int) []string {
	mut out := []string{}
	preserve := r.preserve_blank_lines || has_explicit_blank_lines(item.children)
	for child_index, child in item.children {
		if child is BlankLinesNode {
			out << []string{len: child.line_count}
			continue
		}
		rendered := r.render_block(child, '', depth)
		if rendered.len == 0 {
			continue
		}
		if !preserve && child_index > 0 && out.len > 0 {
			out << ''
		}
		for line in rendered.split_into_lines() {
			out << line
		}
	}
	return out
}

fn (r TerminalRenderer) render_code_block(node CodeBlockNode) string {
	code_lines := r.safe_text(normalize_code(node.content)).trim_right('\n').split_into_lines()
	mut max_content_width := 0
	for line in code_lines {
		max_content_width = max_int(max_content_width, display_width(line))
	}
	content_width := min_int(max_int(max_content_width, 18), max_int(r.width - 6, 18))
	frame_width := content_width + 2
	label := if node.lang.len > 0 { ' ${r.safe_text(node.lang)} ' } else { '' }
	top_fill := '─'.repeat(max_int(frame_width - display_width(label), 0))
	mut lines := [
		r.style_line('╭' + label + top_fill + '╮', TerminalStyle{'code_border'}),
	]
	for line in code_lines {
		content := truncate_display_width(line, content_width)
		padding := ' '.repeat(max_int(content_width - display_width(content), 0))
		lines << r.style_line('│ ', TerminalStyle{'code_border'}) + r.style_line(content, TerminalStyle{'code'}) + padding + r.style_line(' │', TerminalStyle{'code_border'})
	}
	lines << r.style_line('╰' + '─'.repeat(frame_width) + '╯', TerminalStyle{'code_border'})
	return lines.join('\n')
}

fn (r TerminalRenderer) render_mermaid_block(node CodeBlockNode) ?string {
	diagram := parse_mermaid(node.content) or { return none }
	content_width := max_int(r.width - 4, 24)
	body := diagram.render_ascii(content_width)
	mut lines := []string{}
	title_text := if diagram.kind == .flowchart {
		'◈ mermaid ${diagram.kind.str()} ${diagram.direction.str()}'
	} else {
		'◈ mermaid ${diagram.kind.str()}'
	}
	title := r.style_line(title_text, TerminalStyle{'mermaid_title'})
	lines << title
	for line in body.split_into_lines() {
		lines << r.style_line(r.safe_text(line), TerminalStyle{'mermaid'})
	}
	return lines.join('\n')
}

fn (r TerminalRenderer) render_json_diagram_block(node CodeBlockNode) ?string {
	payload := decode_diagram_document(node.content) or { return none }
	body := render_diagram_payload(payload, max_int(r.width - 4, 24))
	mut lines := []string{}
	lines << r.style_line('◈ json diagram', TerminalStyle{'mermaid_title'})
	for line in body.split_into_lines() {
		lines << r.style_line(r.safe_text(line), TerminalStyle{'mermaid'})
	}
	return lines.join('\n')
}

fn is_json_diagram_info(info string) bool {
	tokens := code_block_info_tokens(info)
	if tokens.len < 2 {
		return false
	}
	return tokens[0].to_lower() == 'json' && tokens[1..].map(it.to_lower()).contains('diagram')
}

fn code_block_info_tokens(info string) []string {
	return info.split(' ').map(it.trim_space()).filter(it.len > 0)
}

fn code_block_primary_lang(info string) string {
	tokens := code_block_info_tokens(info)
	if tokens.len == 0 {
		return ''
	}
	return tokens[0].to_lower()
}

fn (r TerminalRenderer) render_wrapped_inline(nodes []InlineNode, prefix string) string {
	spans := r.inline_spans(nodes)
	lines := r.wrap_spans(spans, max_int(r.width - prefix.len, 20))
	mut rendered := []string{}
	for line in lines {
		rendered << prefix + line
	}
	return rendered.join('\n')
}

fn (r TerminalRenderer) render_inline_plain(nodes []InlineNode) string {
	mut sb := strings.new_builder(64)
	for span in r.inline_spans(nodes) {
		sb.write_string(span.plain)
	}
	return sb.str()
}

fn (r TerminalRenderer) inline_spans(nodes []InlineNode) []TerminalSpan {
	mut spans := []TerminalSpan{}
	for node in nodes {
		match node {
			TextNode {
				for token in split_text_tokens(r.safe_text(node.text)) {
					spans << TerminalSpan{
						plain:  token
						styled: token
					}
				}
			}
			EmphasisNode {
				for span in r.inline_spans(node.children) {
					spans << TerminalSpan{
						plain:  span.plain
						styled: r.style_line(span.styled, TerminalStyle{'emphasis'})
					}
				}
			}
			StrongNode {
				for span in r.inline_spans(node.children) {
					spans << TerminalSpan{
						plain:  span.plain
						styled: r.style_line(span.styled, TerminalStyle{'strong'})
					}
				}
			}
			StrikethroughNode {
				for span in r.inline_spans(node.children) {
					spans << TerminalSpan{
						plain:  span.plain
						styled: r.style_line(span.styled, TerminalStyle{'strikethrough'})
					}
				}
			}
			InlineStyleNode {
				if node.kind == .spoiler && !r.reveal_spoilers {
					spans << TerminalSpan{
						plain:  '[spoiler]'
						styled: r.style_line('[spoiler]', TerminalStyle{'spoiler'})
					}
				} else if node.kind in [.superscript, .subscript] {
					content := r.render_inline_plain(node.children)
					display := terminal_script(content, node.kind)
					spans << TerminalSpan{
						plain:  display
						styled: r.style_line(display, TerminalStyle{'script'})
					}
				} else {
					for span in r.inline_spans(node.children) {
						spans << TerminalSpan{
							plain:  span.plain
							styled: r.style_line(span.styled, TerminalStyle{node.kind.str()})
						}
					}
				}
			}
			UnderlineNode {
				for span in r.inline_spans(node.children) {
					spans << TerminalSpan{
						plain:  span.plain
						styled: r.style_line(span.styled, TerminalStyle{'underline'})
					}
				}
			}
			CodeSpanNode {
				text := r.safe_text(node.text)
				spans << TerminalSpan{
					plain:  text
					styled: r.style_line(' ${text} ', TerminalStyle{'codespan'})
				}
			}
			LatexMathNode {
				text := r.safe_text(node.content)
				spans << TerminalSpan{
					plain:  text
					styled: r.style_line(text, TerminalStyle{'math'})
				}
			}
			LinkNode {
				label := r.render_inline_plain(node.text)
				url := r.safe_text(node.url)
				display := if url.len > 0 { '${label} ↗ ${url}' } else { label }
				spans << TerminalSpan{
					plain:  display
					styled: r.style_line(display, TerminalStyle{'link'})
				}
			}
			FootnoteReferenceNode {
				marker := r.footnote_marker(node.number, false)
				spans << TerminalSpan{
					plain:  marker
					styled: r.style_line(marker, TerminalStyle{'link'})
				}
			}
			WikiLinkNode {
				label := r.render_inline_plain(node.text)
				target := r.safe_text(node.target)
				display := if target.len > 0 { '${label} ↗ ${target}' } else { label }
				spans << TerminalSpan{
					plain:  display
					styled: r.style_line(display, TerminalStyle{'link'})
				}
			}
			ImageNode {
				alt := r.render_inline_plain(node.alt)
				display := if alt.len > 0 {
					'▣ image: ${alt}'
				} else {
					'▣ image'
				}
				spans << TerminalSpan{
					plain:  display
					styled: r.style_line(display, TerminalStyle{'image'})
				}
			}
			SoftBreakNode, HardBreakNode {
				spans << TerminalSpan{ plain: '\n', styled: '\n' }
			}
			RawHtmlInlineNode {
				html := r.safe_text(node.html)
				spans << TerminalSpan{ plain: html, styled: html }
			}
		}
	}
	return merge_terminal_spaces(spans)
}

fn merge_terminal_spaces(spans []TerminalSpan) []TerminalSpan {
	mut merged := []TerminalSpan{}
	for span in spans {
		if span.plain.len == 0 {
			continue
		}
		if merged.len > 0 && is_space_only(merged[merged.len - 1].plain)
			&& is_space_only(span.plain) {
			continue
		}
		merged << span
	}
	return merged
}

fn split_text_tokens(input string) []string {
	mut tokens := []string{}
	mut current := strings.new_builder(input.len)
	mut in_space := false
	for ch in input {
		space := ch == ` ` || ch == `\n` || ch == `\t` || ch == `\r`
		if current.len == 0 {
			in_space = space
			current.write_u8(ch)
			continue
		}
		if space == in_space {
			current.write_u8(ch)
		} else {
			tokens << current.str()
			current = strings.new_builder(input.len)
			current.write_u8(ch)
			in_space = space
		}
	}
	if current.len > 0 {
		tokens << current.str()
	}
	return tokens
}

fn (r TerminalRenderer) wrap_plain(input string, width int) []string {
	if width <= 0 || input.len <= width {
		return [input]
	}
	return wrap_terminal_lines([TerminalSpan{
		plain:  input
		styled: input
	}], width)
}

fn (r TerminalRenderer) wrap_spans(spans []TerminalSpan, width int) []string {
	return wrap_terminal_lines(spans, width)
}

fn wrap_terminal_lines(spans []TerminalSpan, width int) []string {
	mut lines := []string{}
	mut current_plain := 0
	mut current := strings.new_builder(128)
	for span in spans {
		if span.plain == '\n' {
			lines << current.str().trim_right(' ')
			current = strings.new_builder(128)
			current_plain = 0
			continue
		}
		token_plain := span.plain.replace('\n', ' ')
		token_styled := span.styled.replace('\n', ' ')
		if token_plain.len > width && !is_space_only(token_plain) {
			if current_plain > 0 {
				lines << current.str().trim_right(' ')
				current = strings.new_builder(128)
				current_plain = 0
			}
			for chunk in chunk_string(token_plain, width) {
				lines << chunk
			}
			continue
		}
		if current_plain > 0 && current_plain + token_plain.len > width
			&& !is_space_only(token_plain) {
			lines << current.str().trim_right(' ')
			current = strings.new_builder(128)
			current_plain = 0
		}
		if current_plain == 0 && is_space_only(token_plain) {
			continue
		}
		current.write_string(token_styled)
		current_plain += token_plain.len
	}
	if current.len > 0 {
		lines << current.str().trim_right(' ')
	}
	if lines.len == 0 {
		return ['']
	}
	return lines
}

fn chunk_string(input string, width int) []string {
	if width <= 0 || display_width(input) <= width {
		return [input]
	}
	mut chunks := []string{}
	mut rest := input
	for display_width(rest) > width {
		chunk := truncate_display_width(rest, width)
		chunks << chunk
		rest = rest[chunk.len..]
	}
	chunks << rest
	return chunks
}

fn display_width(input string) int {
	return east_asian.display_width(input, 1)
}

fn truncate_display_width(input string, width int) string {
	if width <= 0 {
		return ''
	}
	mut out := []rune{}
	mut used := 0
	for r in input.runes() {
		rw := east_asian.display_width(r.str(), 1)
		if used + rw > width {
			break
		}
		out << r
		used += rw
	}
	return out.string()
}

fn is_space_only(input string) bool {
	return input.trim_space().len == 0
}

fn min_int(a int, b int) int {
	return if a < b { a } else { b }
}

fn max_int(a int, b int) int {
	return if a > b { a } else { b }
}

fn (r TerminalRenderer) style_line(input string, style TerminalStyle) string {
	if !r.color {
		return input
	}
	return match style.name {
		'heading1' { term.bold(term.yellow(input)) }
		'heading1_rule' { term.yellow(input) }
		'heading2' { term.bold(term.cyan(input)) }
		'heading2_rule' { term.cyan(input) }
		'heading' { term.bold(input) }
		'bullet' { term.magenta(input) }
		'quote_bar' { term.cyan(input) }
		'admonition_note' { term.cyan(input) }
		'admonition_tip' { term.green(input) }
		'admonition_important' { term.magenta(input) }
		'admonition_warning' { term.yellow(input) }
		'admonition_caution' { term.red(input) }
		'code_border' { term.bright_black(input) }
		'code' { term.green(input) }
		'codespan' { term.bold(term.yellow(input)) }
		'math' { term.cyan(input) }
		'strong' { term.bold(input) }
		'emphasis' { term.italic(term.magenta(input)) }
		'strikethrough' { term.dim(input) }
		'underline' { term.underline(input) }
		'highlight' { term.underline(term.yellow(input)) }
		'insertion' { term.underline(term.green(input)) }
		'script' { term.blue(input) }
		'spoiler' { term.dim(input) }
		'link' { term.underline(term.cyan(input)) }
		'image' { term.dim(term.yellow(input)) }
		'rule' { term.bright_black(input) }
		'meta_key' { term.bold(term.cyan(input)) }
		'mermaid_title' { term.bold(term.yellow(input)) }
		'mermaid' { term.cyan(input) }
		else { input }
	}
}

fn (r TerminalRenderer) safe_text(input string) string {
	if !r.sanitize_control_sequences {
		return input
	}
	return sanitize_terminal_control_sequences(input)
}

fn sanitize_terminal_control_sequences(input string) string {
	mut out := strings.new_builder(input.len)
	for ch in input.runes() {
		if ch == `\n` {
			out.write_rune(ch)
		} else if ch == `\t` {
			out.write_string('    ')
		} else if ch >= 0 && ch < 0x20 {
			out.write_rune(rune(0x2400 + ch))
		} else if ch == 0x7f {
			out.write_rune(rune(0x2421))
		} else if ch >= 0x80 && ch <= 0x9f {
			out.write_rune(`�`)
		} else {
			out.write_rune(ch)
		}
	}
	return out.str()
}

fn (r TerminalRenderer) render_quoted_blocks(children []BlockNode, depth int, style TerminalStyle, initial_lines []string) string {
	mut lines := initial_lines.clone()
	for child in children {
		if child is BlankLinesNode {
			lines << []string{len: child.line_count, init: r.style_line('▎', style)}
			continue
		}
		rendered := r.render_block(child, '', depth + 1)
		if rendered.len == 0 {
			continue
		}
		for line in rendered.split_into_lines() {
			lines << r.style_line('▎ ', style) + line
		}
	}
	return lines.join('\n')
}

fn terminal_script(text string, kind InlineStyleKind) string {
	characters := '0123456789+-=()'
	glyphs := if kind == .superscript {
		'⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾'.runes()
	} else {
		'₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎'.runes()
	}
	mut out := strings.new_builder(text.len)
	for byte in text.bytes() {
		index := characters.index_u8(byte)
		if index < 0 {
			marker := kind.markdown_delimiter()
			return marker + text + marker
		}
		out.write_rune(glyphs[index])
	}
	return out.str()
}
