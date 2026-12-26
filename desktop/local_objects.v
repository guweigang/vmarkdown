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
	height  int
	ratio_free bool
	wrap string
	caption string
	center  bool
	marker  string
	newline string
}

struct ObjectChange {
	index  int
	body   string
	width  int
	height int
	ratio_free bool
	wrap string
	caption string
	replacement string
	url string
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
		'height',
		'data-vmd-ratio',
		'data-vmd-wrap',
	]) {
		return none
	}
	url := html.unescape(tag.attributes['src'], all: true)
	if !allow_preview_html_url(url) { return none }
	width := tag.attributes['width']
	height := tag.attributes['height']
	for size in [width, height] {
		if size != '' && (!size.bytes().all(it.is_digit()) || !allow_preview_html_attribute('width', size)) {
			return none
		}
	}
	ratio := tag.attributes['data-vmd-ratio']
	if ratio != '' && ratio != 'free' { return none }
	wrap := tag.attributes['data-vmd-wrap']
	if wrap !in ['', 'left', 'right'] { return none }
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
		height: height.int()
		ratio_free: ratio == 'free'
		wrap: wrap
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
			if change.width < 0 || change.width > 99999 || change.height < 0 || change.height > 99999
				|| body.contains('\n') || change.wrap !in ['', 'left', 'right'] {
				return error(tr(.object_boundary))
			}
			url := if change.url == '' { obj.url } else { change.url }
			if body == obj.body && change.width == obj.width && change.height == obj.height
				&& change.center == obj.center && change.ratio_free == obj.ratio_free && change.wrap == obj.wrap && url == obj.url {
				return source
			}
			if obj.marker == '![' && change.width == 0 && change.height == 0 && !change.center
				&& !change.ratio_free && change.wrap == '' && url == obj.url {
				raw := source[obj.start..obj.end]
				close := markdown_image_label_end(raw) or { return error(tr(.object_boundary)) }
				body = '![' + escape_visual_literal(body, false) + raw[close..]
			} else {
				width := if change.width > 0 { ' width="' + change.width.str() + '"' } else { '' }
				height := if change.height > 0 { ' height="' + change.height.str() + '"' } else { '' }
				ratio := if change.ratio_free { ' data-vmd-ratio="free"' } else { '' }
				wrap := if change.wrap != '' { ' data-vmd-wrap="' + change.wrap + '"' } else { '' }
				title := if obj.title != '' { ' title="' + image_attr(obj.title) + '"' } else { '' }
				body = '<img src="' + image_attr(url) + '" alt="' + image_attr(body) + '"' + title + width + height + ratio + wrap + '>'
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

struct ImageCaption {
	marker DocMarker
	start int
	end int
}

fn image_caption(source string, image_end int) ?ImageCaption {
	marker_start := image_end + source[image_end..].len - source[image_end..].trim_left(' \t\r\n').len
	if markdown_line_start(source, marker_start) != marker_start { return none }
	marker_end := visual_table_line_end(source, marker_start)
	marker := parse_doc_marker(source[marker_start..marker_end])?
	if marker.kind != 'fig' { return none }
	line := marker_end + source[marker_end..].len - source[marker_end..].trim_left('\r\n').len
	end := visual_table_line_end(source, line)
	prefix := doc_prefix(marker.kind, marker.number)
	if !source[line..end].starts_with(prefix) { return none }
	return ImageCaption{marker, line + prefix.len, end}
}

fn linked_figure_captions(source string, positions map[string]int) []string {
	mut linked := []string{}
	for key, at in positions {
		if !key.starts_with(field_link) || at <= 0 || at > source.len { continue }
		previous := source[..at].trim_right(' \t\r\n')
		if previous == '' { continue }
		marker_start := markdown_line_start(source, previous.len - 1)
		marker := parse_doc_marker(source[marker_start..previous.len]) or { continue }
		if marker.kind != 'fig' || marker_start == 0 { continue }
		above := source[..marker_start].trim_right('\r\n')
		if above == '' { continue }
		start := markdown_line_start(source, above.len - 1)
		image_line := source[start..above.len]
		if editable_image(image_line, start) != none {
			linked << key
		} else if image_line.starts_with('![') && markdown_image_label_end(image_line) != none {
			doc := ui.text_view_parse_markdown(image_line, html: false)
			if doc.root.children.len == 1 && doc.root.children[0].children.len == 1
				&& doc.root.children[0].children[0].kind == .image {
				linked << key
			}
		}
	}
	return linked
}

fn (obj LocalObject) replace_image_and_caption(source string, change ObjectChange, zh bool) !string {
	updated := obj.replace_in(source, change)!
	caption_end := obj.end + updated.len - source.len
	label := change.caption.trim_space()
	if label == obj.caption || label == '' && obj.caption == '' { return updated }
	if label == '' || label.contains_any('\r\n\x00') { return error(tr(.object_boundary)) }
	if existing := image_caption(updated, caption_end) {
		next := updated[..existing.start] + visual_literal(label) + updated[existing.end..]
		refreshed, _ := refresh_fields(next, obj.start, '', zh)!
		return refreshed
	}
	next, _ := insert_annotation(updated, caption_end, 'fig', label, zh)!
	return next
}
