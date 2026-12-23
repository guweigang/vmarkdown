module main

import encoding.html
import ui
import vmarkdown

struct LocalObject {
	kind    string
	start   int
	end     int
	body    string
	title   string
	url     string
	path    string
	width   int
	center  bool
	marker  string
	newline string
}

struct ObjectChange {
	index  int
	body   string
	width  int
	center bool
}

fn editable_image(line string, start int) ?LocalObject {
	center := line.starts_with('<center>') && line.ends_with('</center>')
	raw := if center { line[8..line.len - 9] } else { line }
	tag := read_preview_html_tag(raw, 0)?
	if tag.name != 'img' || tag.end != raw.len || tag.attributes.keys().any(it !in [
		'src',
		'alt',
		'title',
		'width',
	]) {
		return none
	}
	url := html.unescape(tag.attributes['src'], all: true)
	if !allow_preview_html_url(url) { return none }
	width := tag.attributes['width']
	if width != '' && (!width.bytes().all(it.is_digit()) || !allow_preview_html_attribute('width', width)) {
		return none
	}
	return LocalObject{
		kind:   'image'
		start:  start
		end:    start + line.len
		body:   html.unescape(tag.attributes['alt'],
			all: true
		)
		title: html.unescape(tag.attributes['title'], all: true)
		url:    url
		width:  width.int()
		center: center
	}
}

fn local_objects(source string) ![]LocalObject {
	mut objects := []LocalObject{}
	doc := ui.text_view_parse_markdown(source, html: false)
	for block in doc.root.children {
		start := block.source_start
		end := block.source_end
		if !ui.text_view_valid_range(source, start, end) { continue }
		if block.kind == .code_block && block.fenced && visual_closed_fence(source, block) >= 0 {
			open := source.index_after('\n', start) or { continue }
			close := markdown_line_start(source, end)
			if close <= open || markdown_line_start(source, start) != start { continue }
			marker := visual_fence_marker(source[start..open].trim_space()) or { continue }
			newline := if open > 0 && source[open - 1] == 13 { '\r\n' } else { '\n' }
			content := source[open + 1..close]
			body := if content.ends_with(newline) {
				content[..content.len - newline.len]
			} else {
				content
			}
			objects << LocalObject{ kind: 'code', title: source[start + marker.len..open].trim_space(), start: open + 1, end: close, body: body.replace('\r\n', '\n'), marker: marker, newline: newline }
		}
		if block.kind == .paragraph && block.children.len == 1 && block.children[0].kind == .image {
			img := block.children[0]
			line := source[start..end]
			if !line.starts_with('![') || !line.ends_with(')') || markdown_image_label_end(line) == none || !allow_preview_html_url(img.url) || markdown_line_start(source, start) != start || visual_table_line_end(source, start) != end {
				continue
			}
			objects << LocalObject{ kind: 'image', start: start, end: end, body: img.text, title: img.title, url: img.url, marker: '![' }
		}
	}
	if source.contains('<img') {
		mut seen := map[int]bool{}
		for part in preview_html_fragments(source) {
			start := markdown_line_start(source, part.span.start)
			if seen[start] { continue }
			seen[start] = true
			end := visual_table_line_end(source, start)
			if obj := editable_image(source[start..end], start) { objects << obj }
		}
	}
	if source.contains('$') {
		ast := vmarkdown.parse_with_limits(source, vmarkdown.ParseOptions{ ...desktop_parse_options, latex_math: true, no_html_blocks: false, no_html_spans: false }, desktop_preview_limits)!
		for visit in ast.find_all(.latex_math) {
			n := visit.node as vmarkdown.LatexMathNode
			marker := if n.display { '$$' } else { '$' }
			a := visit.span.start
			b := visit.span.end
			if a < marker.len || b < a || b + marker.len > source.len || source[a - marker.len..a] != marker || source[b..b + marker.len] != marker {
				continue
			}
			objects << LocalObject{ kind: 'formula', body: source[a..b], start: a, end: b, marker: marker }
		}
	}
	objects.sort(a.start < b.start)
	return objects
}

fn image_attr(value string) string {
	return html.escape(value, quote: false).replace('"', '&quot;')
}

fn markdown_image_label_end(line string) ?int {
	mut depth := 1
	mut i := 2
	for i < line.len {
		match line[i] {
			`\\` { i++ }
			`[` { depth++ }
			`]` {
				depth--
				if depth == 0 {
					if i + 1 < line.len && line[i + 1] == `(` { return i }
					return none
				}
			}
			else {}
		}
		i++
	}
	return none
}

fn (obj LocalObject) replace_in(source string, change ObjectChange) !string {
	if !ui.text_view_valid_range(source, obj.start, obj.end) || change.body.contains('\x00') {
		return error(tr(.visual_edit_source))
	}
	mut body := change.body.replace('\r\n', '\n').replace('\r', '\n')
	match obj.kind {
		'code' {
			for line in body.split('\n') {
				s := line.trim_space()
				if s.starts_with(obj.marker) && s.trim(obj.marker[..1]) == '' {
					return error(tr(.object_boundary))
				}
			}
			if body != '' { body = body.replace('\n', obj.newline) + obj.newline }
		}
		'formula' {
			if body.trim_space() == '' { return error(tr(.object_boundary)) }
		}
		'image' {
			if change.width < 0 || change.width > 99999 || body.contains('\n') {
				return error(tr(.object_boundary))
			}
			if body == obj.body && change.width == obj.width && change.center == obj.center {
				return source
			}
			if obj.marker == '![' && change.width == 0 && !change.center {
				raw := source[obj.start..obj.end]
				close := markdown_image_label_end(raw) or { return error(tr(.object_boundary)) }
				body = '![' + escape_visual_literal(body, false) + raw[close..]
			} else {
				width := if change.width > 0 { ' width="' + change.width.str() + '"' } else { '' }
				title := if obj.title != '' { ' title="' + image_attr(obj.title) + '"' } else { '' }
				body = '<img src="' + image_attr(obj.url) + '" alt="' + image_attr(body) + '"' + title + width + '>'
				if change.center { body = '<center>' + body + '</center>' }
			}
		}
		else { return error(tr(.visual_edit_source)) }
	}
	result := source[..obj.start] + body + source[obj.end..]
	if obj.kind == 'formula' && !local_objects(result)!.any(it.kind == 'formula' && it.start == obj.start && it.end == obj.start + body.len && it.marker == obj.marker) {
		return error(tr(.object_boundary))
	}
	return result
}
