module vmarkdown

pub struct PreviewHtmlTag {
pub:
	name       string
	attributes map[string]string
	end        int
	closing    bool
	single     bool
}

fn preview_html_space(c u8) bool {
	return c in [` `, `\t`, `\r`, `\n`, `\x0c`]
}

pub fn read_preview_html_tag(text string, start int) ?PreviewHtmlTag {
	if start < 0 || start >= text.len || text[start] != `<` {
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
			return PreviewHtmlTag{
				name:       name
				attributes: attributes
				end:        pos + 1
				closing:    closing
				single:     name in [
					'br',
					'hr',
					'img',
				]
			}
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
