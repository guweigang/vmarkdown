module voffice

fn (p Page) body_width() int {
	return p.width - p.left - p.right
}

fn (p Page) valid() bool {
	for n in [p.width, p.height, p.top, p.bottom, p.left, p.right] {
		if n < 0 || n > 31680 { return false }
	}
	return p.body_width() > 0 && p.height > p.top + p.bottom
}

fn (p Page) expand(template string) string {
	mut result := ''
	mut rest := template
	for {
		at := rest.index('{') or { break }
		result += word_run(Run{ text: rest[..at] }, false)
		rest = rest[at + 1..]
		if rest.starts_with('page}') {
			result += field('PAGE', '1')
			rest = rest[5..]
		} else if rest.starts_with('pages}') {
			result += field('NUMPAGES', '1')
			rest = rest[6..]
		} else if rest.starts_with('title}') {
			result += word_run(Run{ text: p.title }, false)
			rest = rest[6..]
		} else {
			result += word_run(Run{ text: '{' }, false)
		}
	}
	return result + word_run(Run{ text: rest }, false)
}

fn (mut w WordDocument) margin_part(header bool, kind string, template string) string {
	name := if header { 'header' } else { 'footer' }
	tag := if header { 'hdr' } else { 'ftr' }
	w.headers++
	file := '${name}${w.headers}.xml'
	id := w.relation(name, file)
	mut content := w.page.expand(template)
	mut props := ''
	if !header && kind != 'first' && w.page.numbers in [1, 2] && !template.contains('{page}') {
		center := w.page.numbers == 1
		align := if center { 'center' } else { 'right' }
		pos := if center { w.page.body_width() / 2 } else { w.page.body_width() }
		props = '<w:tabs><w:tab w:val="${align}" w:pos="${pos}"/></w:tabs>'
		content += '<w:r><w:tab/></w:r>' + field('PAGE', '1')
	}
	props += '<w:spacing w:after="0" w:line="240" w:lineRule="auto"/>'
	w.parts['word/' + file] = (word_xml + '<w:${tag} xmlns:w="${word_ns}">' + word_paragraph(props, content) + '</w:${tag}>').bytes()
	w.overrides += '<Override PartName="/word/${file}" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.${name}+xml"/>'
	return '<w:${name}Reference w:type="${kind}" r:id="${id}"/>'
}

fn (mut w WordDocument) section(section Section, first bool) !string {
	p := w.page
	if section.restart < 0 || section.restart > 99999 { return error('Invalid starting page') }
	mut xml := '<w:sectPr>'
	for header in [true, false] {
		normal := if header { section.header } else { section.footer }
		xml += w.margin_part(header, 'default', normal)
		if w.facing {
			even := if !section.facing {
				normal
			} else if header {
				section.even_header
			} else {
				section.even_footer
			}
			xml += w.margin_part(header, 'even', even)
		}
		if first && p.hide_first { xml += w.margin_part(header, 'first', '') }
	}
	orientation := if p.width > p.height { ' w:orient="landscape"' } else { '' }
	xml += '<w:type w:val="nextPage"/><w:pgSz w:w="${p.width}" w:h="${p.height}"${orientation}/><w:pgMar w:top="${p.top}" w:right="${p.right}" w:bottom="${p.bottom}" w:left="${p.left}" w:header="${p.top / 2}" w:footer="${p.bottom / 2}" w:gutter="0"/>'
	fmt := match section.roman {
		2 { 'lowerRoman' }
		3 { 'upperRoman' }
		else { 'decimal' }
	}
	start := if section.restart > 0 { ' w:start="${section.restart}"' } else { '' }
	xml += '<w:pgNumType w:fmt="${fmt}"${start}/>'
	if first && p.hide_first { xml += '<w:titlePg/>' }
	return xml + '</w:sectPr>'
}
