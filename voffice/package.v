module voffice

import compress.szip

const word_ns = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
const word_rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
const word_xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
const word_rels = '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'

struct WordDocument {
	options Options
	page    Page
	facing  bool
mut:
	comments []string
	threads []string
	revision_id int
	parts          map[string][]u8
	relationships  []string
	abstract_lists []string
	lists          []string

	drawing   int
	headers   int
	overrides string
	bookmarks map[int]string
	media     map[int]string
}

fn word_escape(s string) string {
	mut clean := []rune{cap: s.len}
	for c in s.runes() {
		if c in [9, 10, 13] || (c >= 32 && c != 65534 && c != 65535) { clean << c }
	}
	return clean.string().replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;', '"', '&quot;'])
}

fn (mut w WordDocument) relation(kind string, target string) string {
	id := 'rId${w.relationships.len + 1}'
	mode := if kind == 'hyperlink' { ' TargetMode="External"' } else { '' }
	w.relationships << '<Relationship Id="${id}" Type="${word_rel}/${kind}" Target="${word_escape(target)}"${mode}/>'
	return id
}

fn word_styles(color string) string {
	heading := if color == '' { '' } else { '<w:color w:val="${color}"/>' }
	mut styles := '<w:styles xmlns:w="${word_ns}"><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:pPr><w:spacing w:after="140" w:line="320" w:lineRule="auto"/></w:pPr><w:rPr><w:sz w:val="22"/></w:rPr></w:style>'
	for i, size in [40, 32, 28, 26, 24, 22] {
		styles += '<w:style w:type="paragraph" w:styleId="Heading${i + 1}"><w:name w:val="heading ${i + 1}"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/><w:outlineLvl w:val="${i}"/></w:pPr><w:rPr><w:b/>${heading}<w:sz w:val="${size}"/></w:rPr></w:style>'
	}
	return styles + '<w:style w:type="paragraph" w:styleId="Caption"><w:name w:val="caption"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:rPr><w:sz w:val="20"/></w:rPr></w:style></w:styles>'
}

fn (mut w WordDocument) package(body string, return_id string) ![]u8 {
	mut types := '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/><Default Extension="jpg" ContentType="image/jpeg"/>'
	for name, kind in {
		'document':  'document.main'
		'styles':    'styles'
		'numbering': 'numbering'
		'settings':  'settings'
	} {
		types += '<Override PartName="/word/${name}.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.${kind}+xml"/>'
	}
	w.relation('styles', 'styles.xml')
	w.relation('settings', 'settings.xml')
	even := if w.facing { '<w:evenAndOddHeaders/>' } else { '' }
	update := if body.contains('w:dirty="true"') { '<w:updateFields w:val="true"/>' } else { '' }
	w.parts['word/settings.xml'] = (word_xml + '<w:settings xmlns:w="${word_ns}">${even}${update}<w:compat><w:compatSetting w:name="compatibilityMode" w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat></w:settings>').bytes()
	w.relation('numbering', 'numbering.xml')
	w.package_comments()
	mut extra := ''
	if return_id != '' {
		extra = '<Relationship Id="rId2" Type="${word_rel}/custom-properties" Target="docProps/custom.xml"/>'
		types += '<Override PartName="/docProps/custom.xml" ContentType="application/vnd.openxmlformats-officedocument.custom-properties+xml"/>'
		w.parts['docProps/custom.xml'] = (word_xml + '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/custom-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><property fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="2" name="MarkDocXReturn"><vt:lpwstr>' + word_escape(return_id) + '</vt:lpwstr></property></Properties>').bytes()
	}
	w.parts['[Content_Types].xml'] = (word_xml + types + w.overrides + '</Types>').bytes()
	w.parts['_rels/.rels'] = (word_xml + word_rels + '<Relationship Id="rId1" Type="${word_rel}/officeDocument" Target="word/document.xml"/>${extra}</Relationships>').bytes()
	w.parts['word/_rels/document.xml.rels'] = (word_xml + word_rels + w.relationships.join('') + '</Relationships>').bytes()
	w.parts['word/styles.xml'] = (word_xml + word_styles(w.options.heading_color)).bytes()
	w.parts['word/numbering.xml'] = (word_xml + '<w:numbering xmlns:w="${word_ns}">' + w.abstract_lists.join('') + w.lists.join('') + '</w:numbering>').bytes()
	w.parts['word/document.xml'] = (word_xml + '<w:document xmlns:w="${word_ns}" xmlns:r="${word_rel}" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>' + body + '</w:body></w:document>').bytes()
	mut zip := szip.create_bytes(.best_speed)!
	defer { zip.close() }
	for name, data in w.parts {
		zip.open_entry(name)!
		zip.write_entry(data)!
		zip.close_entry()
	}
	return zip.to_bytes()!
}
