module main

import encoding.html
import net.urllib
import os
import rand
import strings
import vmarkdown

// Limit raw HTML to formatting the native TextView can display. Markdown
// headings and footnote IDs stay under the Markdown renderer's control.
const preview_html_tags = ['a', 'b', 'blockquote', 'br', 'center', 'cite', 'code', 'del', 'div',
	'em', 'figcaption', 'figure', 'hr', 'i', 'img', 'kbd', 'li', 'ol', 'p', 'pre', 's', 'samp',
	'span', 'strong', 'table', 'tbody', 'td', 'th', 'thead', 'tfoot', 'tr', 'u', 'ul']
const preview_html_attributes = {
	'a':   ['href', 'title']
	'img': ['src', 'alt', 'title', 'width', 'height', 'data-vmd-wrap']
	'ol':  ['start']
	'p':   ['align']
	'td':  ['align']
	'th':  ['align']
}
const preview_html_void_tags = ['br', 'hr', 'img']
const preview_html_opaque_tags = ['iframe', 'math', 'object', 'script', 'style', 'svg', 'template',
	'textarea', 'title', 'xmp']
const centered_html_image = 'vmd-centered-image'

struct PreviewHtmlFragment {
	span    vmarkdown.SourceSpan
	content string
	block   bool
}

struct PreviewHtml {
	html           string
	block_marker   string
	source_blocks  []vmarkdown.SourceSpan
	inline_html    bool
	markdown       string
	citation_spans []vmarkdown.SourceSpan
	translations   []PreviewSourceOffset
}

struct PreviewSourceOffset {
	end   int
	shift int
}

fn (preview PreviewHtml) source_offset(render_input_offset int) int {
	mut shift := 0
	for translation in preview.translations {
		if translation.end > render_input_offset {
			break
		}
		shift = translation.shift
	}
	return render_input_offset + shift
}

struct PreviewHtmlTag {
	name       string
	attributes map[string]string
	end        int
	closing    bool
	single     bool
}

fn preview_html_fragments(source string) []PreviewHtmlFragment {
	ast := vmarkdown.parse_with_limits(source, vmarkdown.ParseOptions{
		...desktop_parse_options
		no_html_blocks: false
		no_html_spans:  false
	}, desktop_preview_limits) or { return [] }
	mut fragments := []PreviewHtmlFragment{}
	for kind in [vmarkdown.AstNodeKind.raw_html_block, .raw_html_inline] {
		for visit in ast.find_all(kind) {
			if !visit.span.is_valid() || visit.span.end > source.len {
				continue
			}
			node := visit.node
			if node is vmarkdown.RawHtmlBlockNode {
				fragments << PreviewHtmlFragment{ span: visit.span, content: node.html, block: true }
			} else if node is vmarkdown.RawHtmlInlineNode {
				fragments << PreviewHtmlFragment{ span: visit.span, content: node.html }
			}
		}
	}
	fragments.sort(a.span.start < b.span.start)
	return fragments
}

fn desktop_preview_html(source string) !PreviewHtml {
	markdown, citations := project_block_citations(source)
	preview := render_desktop_preview_html(markdown)!
	return PreviewHtml{ ...preview, markdown: markdown, citation_spans: citations }
}

fn render_desktop_preview_html(source string) !PreviewHtml {
	fragments := if source.contains('<') {
		preview_html_fragments(source)
	} else {
		[]PreviewHtmlFragment{}
	}
	if fragments.len == 0 {
		return PreviewHtml{
			html: desktop_render_html(source)!
		}
	}
	prefix := 'VMDHTML' + rand.uuid_v4().replace('-', '')
	mut replacements := []string{}
	mut translations := []PreviewSourceOffset{}
	mut source_blocks := []vmarkdown.SourceSpan{}
	mut inline_html := false
	mut markdown := strings.new_builder(source.len)
	mut offset := 0
	mut center := []bool{}
	mut opaque := []string{}
	for fragment in fragments {
		if fragment.span.start < offset {
			continue
		}
		raw := source[fragment.span.start..fragment.span.end]
		if !fragment.block && !allow_preview_html_inline(raw, mut opaque) {
			continue
		}
		if opaque.len > 0 {
			continue
		}
		body := raw.trim_right(' \t\r\n')
		mut next_center := center.clone()
		safe := if fragment.block && markdown_line_start(source,fragment.span.start)==fragment.span.start && (parse_design(body)!=none || parse_doc_marker(body)!=none || first_section(body)!=none || layout_payload(body,grid_prefix)!=none || parse_book(body)!=none || cover_spec(body)!=none || body==cover_end) {
			body
		} else if fragment.block && (body == page_break_marker || parse_section(body)!=none) && markdown_line_start(source, fragment.span.start) == fragment.span.start {
			page_break_marker
		} else {
			sanitize_preview_html(fragment.content.trim_right(' \t\r\n'), mut next_center) or { continue }
		}
		center = next_center.clone()

		// Keep punctuation at the boundaries so adjacent Markdown emphasis
		// has the same delimiter context it had next to the original tag.
		token := '<${prefix}${replacements.len}>'
		escaped := html.escape(token)
		if fragment.block {
			// Comments survive the code-block layout pass and let the visual
			// editor skip raw blocks on both sides of its source mapping.
			opening := '<!--${prefix}${source_blocks.len}:start-->'
			closing := '<!--${prefix}${source_blocks.len}:end-->'
			marked := opening + safe + closing
			replacements << ['<p>${escaped}</p>', marked, escaped, marked]
			source_blocks << fragment.span
		} else {
			replacements << [escaped, safe]
			inline_html = true
		}
		markdown.write_string(source[offset..fragment.span.start])
		markdown.write_string(token)
		markdown.write_string(raw[body.len..])
		offset = fragment.span.end
		translations << PreviewSourceOffset{ end: markdown.len, shift: offset - markdown.len }
	}
	if replacements.len == 0 {
		return PreviewHtml{
			html: desktop_render_html(source)!
		}
	}
	markdown.write_string(source[offset..])
	rendered := desktop_render_html(markdown.str())!
	return PreviewHtml{
		html:          rendered.replace_each(replacements)
		block_marker:  prefix
		source_blocks: source_blocks
		inline_html:   inline_html
		translations:  translations
	}
}

fn desktop_render_html(source string) !string {
	return vmarkdown.render_html_with_limits(source,
		vmarkdown.HtmlRenderOptions{ parser: desktop_parse_options, task_mark_offsets: true },
		vmarkdown.HtmlRenderLimits{ max_input_bytes: desktop_document_bytes + 1024 * 1024, max_output_bytes: 32 * 1024 * 1024 })
}

fn (preview PreviewHtml) rendered_blocks(rendered string) []vmarkdown.SourceSpan {
	mut spans := []vmarkdown.SourceSpan{cap: preview.source_blocks.len}
	mut cursor := 0
	for index in 0 .. preview.source_blocks.len {
		prefix := '<!--${preview.block_marker}${index}:'
		opening := prefix + 'start-->'
		start := rendered.index_after(opening, cursor) or { break }
		end := rendered.index_after(prefix + 'end-->', start + opening.len) or { break }
		cursor = end
		spans << vmarkdown.SourceSpan{ start: start + opening.len, end: end }
	}
	return spans
}

fn allow_preview_html_inline(raw string, mut opaque []string) bool {
	tag := read_preview_html_tag(raw, 0) or { return false }
	if tag.name in preview_html_opaque_tags {
		if tag.closing {
			if opaque.len > 0 && opaque.last() == tag.name {
				opaque.pop()
			}
		} else if !tag.single {
			opaque << tag.name
		}
		return false
	}
	return opaque.len == 0
}

fn sanitize_preview_html(fragment string, mut center []bool) ?string {
	mut out := strings.new_builder(fragment.len)
	mut cursor := 0
	for cursor < fragment.len {
		start := fragment.index_after('<', cursor) or { fragment.len }
		// Retain entities for TextView to decode. Encode the text delimiters so
		// only tags rebuilt below enter the native HTML parser.
		out.write_string(fragment[cursor..start].replace('>', '&gt;'))
		if start == fragment.len {
			break
		}
		if start + 1 < fragment.len && fragment[start + 1] in [`!`, `?`] {
			return none
		}
		tag := read_preview_html_tag(fragment, start) or {
			out.write_string('&lt;')
			cursor = start + 1
			continue
		}
		if tag.name !in preview_html_tags {
			return none
		}
		out.write_string(render_preview_html_tag(tag, mut center))
		cursor = tag.end
	}
	return out.str()
}

fn render_preview_html_tag(tag PreviewHtmlTag, mut center []bool) string {
	if tag.closing {
		if tag.name in ['p', 'center'] && center.len > 0 {
			center.pop()
		}
		return if tag.name in preview_html_void_tags { '' } else { '</${tag.name}>' }
	}
	mut out := strings.new_builder(64)
	out.write_string('<${tag.name}')
	center_image := tag.name == 'img' && center.contains(true)
	for attr in preview_html_attributes[tag.name] {
		if center_image && attr == 'title' {
			continue
		}
		raw := tag.attributes[attr] or { continue }
		value := html.unescape(raw, all: true)
		if allow_preview_html_attribute(attr, value) {
			escaped := html.escape(value, quote: false).replace('"', '&quot;')
			out.write_string(' ${attr}="${escaped}"')
		}
	}
	if tag.name in ['p', 'center'] && !tag.single {
		center << (tag.name == 'center' || html.unescape(tag.attributes['align'], all: true).to_lower() == 'center')
	}
	if center_image {
		out.write_string(' title="${centered_html_image}"')
	}
	out.write_string(if tag.single { ' />' } else { '>' })
	return out.str()
}

fn allow_preview_html_attribute(name string, value string) bool {
	return match name {
		'href' { allow_preview_html_url(value) || relative_file_markdown_path(value) != none }
		'src' { allow_preview_html_url(value) }
		'data-vmd-wrap' { value in ['left', 'right'] }
		'align' { value.to_lower() in ['left', 'center', 'right'] }
		'width', 'height' {
			value.len > 0 && value.bytes().all(it.is_digit() || it == `.`)
				&& value.count('.') <= 1 && value.f64() > 0 && value.f64() < 100000
		}
		'start' {
			value.trim_left('-').len > 0 && value.trim_left('-').bytes().all(it.is_digit())
				&& value.len <= 10 && !value.starts_with('--')
		}
		else { true }
	}
}

fn allow_preview_html_url(value string) bool {
	if value == '' || value.trim_space() != value || value.bytes().any(it < 32 || it == 127)
		|| value.starts_with('//') || value.starts_with('\\\\') {
		return false
	}
	decoded := urllib.path_unescape(value) or { return false }
	if decoded.bytes().any(it < 32 || it == 127) {
		return false
	}
	if os.is_abs_path(value) {
		return true
	}
	url := urllib.parse(value) or { return false }
	return match url.scheme.to_lower() {
		'' { url.host == '' }
		'http', 'https' { url.host != '' }
		'file' {
			(url.host == '' || url.host.to_lower() == 'localhost') && os.is_abs_path(url.path)
		}
		else { false }
	}
}

fn preview_html_space(c u8) bool {
	return c in [` `, `\t`, `\r`, `\n`, `\x0c`]
}

fn read_preview_html_tag(text string, start int) ?PreviewHtmlTag {
	if start >= text.len || text[start] != `<` {
		return none
	}
	mut pos := start + 1
	closing := pos < text.len && text[pos] == `/`
	if closing {
		pos++
	}
	if pos >= text.len || !text[pos].is_letter() {
		return none
	}
	name_start := pos
	for pos < text.len && (text[pos].is_alnum() || text[pos] in [`-`, `:`]) {
		pos++
	}
	name := text[name_start..pos].to_lower()
	mut attributes := map[string]string{}
	for pos < text.len {
		if text[pos] == `>` {
			return PreviewHtmlTag{ name: name, attributes: attributes, end: pos + 1, closing: closing, single: name in preview_html_void_tags }
		}
		if !closing && text[pos] == `/` && pos + 1 < text.len && text[pos + 1] == `>` {
			return PreviewHtmlTag{ name: name, attributes: attributes, end: pos + 2, single: true }
		}
		if preview_html_space(text[pos]) {
			pos++
			continue
		}
		if closing {
			return none
		}
		attr_start := pos
		for pos < text.len && !preview_html_space(text[pos]) && text[pos] !in [`=`, `>`, `/`, `"`,
			`'`, `<`] {
			pos++
		}
		if pos == attr_start {
			return none
		}
		attr := text[attr_start..pos].to_lower()
		for pos < text.len && preview_html_space(text[pos]) {
			pos++
		}
		mut value := ''
		if pos < text.len && text[pos] == `=` {
			pos++
			for pos < text.len && preview_html_space(text[pos]) {
				pos++
			}
			value, pos = read_preview_html_value(text, pos)?
		}
		if attr !in attributes {
			attributes[attr] = value
		}
	}
	return none
}

fn read_preview_html_value(text string, start int) ?(string, int) {
	quote := text[start] or { return none }
	if quote in [`"`, `'`] {
		end := text.index_after([quote].bytestr(), start + 1)?
		return text[start + 1..end], end + 1
	}
	mut end := start
	for end < text.len && !preview_html_space(text[end]) && text[end] != `>` {
		if text[end] in [`"`, `'`, `<`, `=`, `\x60`] {
			return none
		}
		end++
	}
	if end == start {
		return none
	}
	return text[start..end], end
}
