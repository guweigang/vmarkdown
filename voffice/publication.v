module voffice

import strings
import math

// Keep rectangular input and reject hidden data before omitting covered cells.
fn merge_map(rows []Row, columns int) ![]int {
	mut owners := []int{len: rows.len * columns, init: index}
	for y, row in rows {
		if row.cells.len != columns { return error('Inconsistent table width') }
		for x, cell in row.cells {
			offset := y * columns + x
			if cell.across < 1 || cell.down < 1 || cell.across > columns - x || cell.down > rows.len - y {
				return error('Merge outside table')
			}
			if owners[offset] != offset {
				if cell.runs.any(it.kind != .text || it.text != '') || cell.across != 1 || cell.down != 1 {
					return error('Merge would hide cell content')
				}
				continue
			}
			if cell.across == 1 && cell.down == 1 { continue }
			for r in y .. y + cell.down {
				if rows[r].header != row.header { return error('Merge crosses header') }
				for c in x .. x + cell.across {
					i := r * columns + c
					if owners[i] != i { return error('Overlapping table merges') }
					owners[i] = offset
				}
			}
		}
	}
	return owners
}

const field_end = '<w:r><w:fldChar w:fldCharType="end"/></w:r>'

fn field_start(instruction string, dirty bool) string {
	// Word can rebuild a dirty TOC before it has paginated the document.
	flag := if dirty { ' w:dirty="true"' } else { '' }
	return '<w:r><w:fldChar w:fldCharType="begin"${flag}/></w:r><w:r><w:instrText xml:space="preserve"> ' + word_escape(instruction) + ' </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r>'
}

fn field(instruction string, cache string) string {
	return field_start(instruction, instruction.starts_with('PAGEREF ') && cache == '…') + word_run(Run{ text: cache }, false) + field_end
}

fn marked(id int, xml string) string {
	if id == 0 { return xml }
	return '<w:bookmarkStart w:id="${id * 2}" w:name="MDX${id}"/>' + xml + '<w:bookmarkEnd w:id="${id * 2}"/>'
}

// Word discards the bookmarks used by the cached TOC when rebuilding it.
// Keep its ranges separate from the permanent REF and PAGEREF targets.
fn toc_marked(enabled bool, id int, xml string) string {
	if !enabled || id == 0 { return xml }
	key := id * 2 - 1
	return '<w:bookmarkStart w:id="${key}" w:name="_Toc7${id}"/>' + xml + '<w:bookmarkEnd w:id="${key}"/>'
}

fn (s Sequence) label() string {
	return match s {
		.figure { '图' }
		.table { '表' }
		.equation { '公式' }
		.headings { '' }
	}
}

fn (p Page) directory(doc Document, seq Sequence) string {
	code := if seq == .headings {
		'TOC \\o "1-6" \\h \\z \\u'
	} else {
		'TOC \\c "${seq.label()}" \\h \\z'
	}
	mut entries := []string{}
	mut missing := false
	for block in doc.blocks {
		if seq == .headings && block.kind != .heading { continue }
		if seq != .headings && (block.kind != .caption || block.sequence != seq) { continue }
		mut text := block.runs.map(it.text).join('')
		if seq != .headings { text = '${seq.label()} ${block.number}　' + text }
		mut entry := word_run(Run{ text: text }, false)
		if block.bookmark == 0 || block.page_label == '' { missing = true }
		if block.bookmark > 0 {
			label := if block.page_label == '' { '…' } else { block.page_label }
			entry = '<w:hyperlink w:anchor="_Toc7${block.bookmark}">' + entry + '</w:hyperlink><w:r><w:tab/></w:r>' + field('PAGEREF _Toc7${block.bookmark} \\h', label)
		}
		entries << entry
	}
	props := '<w:tabs><w:tab w:val="right" w:leader="dot" w:pos="${p.body_width()}"/></w:tabs>'
	return word_paragraph(props, field_start(code, missing || entries.len == 0) + entries.join('</w:p><w:p><w:pPr>' + props + '</w:pPr>') + field_end)
}

fn picture_frame(run Run) string {
	return '<w:framePr w:w="${int(math.round(run.width * 15))}" w:hSpace="180" w:vSpace="80" w:wrap="around" w:hAnchor="text" w:vAnchor="text" w:xAlign="${run.wrap}" w:y="0"/>'
}

fn write_docx(doc Document, resources Resources, options Options) ![]u8 {
	if !doc.page.valid() { return error('Invalid page geometry') }
	mut current := doc.page.initial
	mut first := true
	mut w := WordDocument{ options: options, page: doc.page, facing: current.facing || doc.blocks.any(it.kind == .section && it.layout.facing) }
	for item in doc.lists { w.define_list(item)! }
	for b in doc.blocks {
		if b.bookmark == 0 { continue }
		if b.bookmark < 0 || b.bookmark > 1000000 || b.bookmark in w.bookmarks || b.kind !in [
			.heading,
			.caption,
			.paragraph,
		] {
			return error('Invalid or duplicate bookmark')
		}
		w.bookmarks[b.bookmark] = b.page_label
	}
	mut out := strings.new_builder(1024)
	directories := doc.blocks.filter(it.kind == .directory).map(it.sequence)
	mut frame := ''
	for i, b in doc.blocks {
		match b.kind {
			.table {
				out.write_string(w.table(b.rows, resources)!)
				continue
			}
			.section {
				out.write_string(word_paragraph(w.section(current, first)!, ''))
				current = b.layout
				first = false
				continue
			}
			.directory {
				out.write_string(doc.page.directory(doc, b.sequence))
				continue
			}
			.caption {
				if b.sequence == .headings || b.number < 1 { return error('Invalid caption') }
				label := b.sequence.label()
				prefix := word_run(Run{ text: label + ' ' }, false) + field('SEQ ' + label + ' \\* ARABIC', b.number.str())
				text := marked(b.bookmark, prefix) + word_run(Run{ text: '　' }, false) + w.runs(b.runs, resources, false)!
				out.write_string(word_paragraph('<w:pStyle w:val="Caption"/>' + frame + '<w:jc w:val="center"/>', toc_marked(b.sequence in directories, b.bookmark, text)))
				frame = ''
				continue
			}
			else {}
		}
		if b.kind == .paragraph && b.runs.len == 1 && b.runs[0].kind == .image && i + 1 < doc.blocks.len && doc.blocks[i + 1].kind == .caption {
			pic := b.runs[0]
			if pic.wrap != .inline_image { frame = picture_frame(pic) }
			out.write_string(word_paragraph('<w:keepNext/>' + frame + '<w:jc w:val="center"/>', w.picture(Run{ ...pic, wrap: .inline_image }, resources)!))
			continue
		}
		props := match b.kind {
			.heading {
				if b.level < 1 || b.level > 6 { return error('Invalid heading level') }
				'<w:pStyle w:val="Heading${b.level}"/>'
			}
			.list_item {
				if b.list_id < 1 || b.list_id > doc.lists.len { return error('Unknown list') }
				'<w:numPr><w:ilvl w:val="0"/><w:numId w:val="${b.list_id}"/></w:numPr>'
			}
			.rule { '<w:pBdr><w:bottom w:val="single" w:sz="6" w:color="999999"/></w:pBdr>' }
			.paragraph { b.paragraph.properties()! }
			else { '' }
		}
		mut content := w.runs(b.runs, resources, false)!
		// Word deletes an exact-range bookmark when replacing the full title.
		// Hidden word joiners keep both boundaries outside the visible text.
		if b.kind == .heading && b.bookmark != 0 {
			edge := '<w:r><w:rPr><w:vanish/></w:rPr><w:t>\u2060</w:t></w:r>'
			content = edge + content + edge
		}
		out.write_string(word_paragraph(props, toc_marked(b.kind == .heading && Sequence.headings in directories, b.bookmark, marked(b.bookmark, content))))
	}
	if doc.blocks.len == 0 || doc.blocks.last().kind == .table { out.write_string('<w:p/>') }
	out.write_string(w.section(current, first)!)
	return w.package(out.str(), resources.return_id)
}

fn (p ParagraphLayout) properties() !string {
	if p == ParagraphLayout{} { return '' }
	if p.left < 0 || p.left > 20000 || p.right < 0 || p.right > 20000 || p.first < -p.left || p.first > 20000 || p.before < 0 || p.before > 7200 || p.after < 0 || p.after > 7200 || (p.line != 0 && (p.line < 240 || p.line > 960)) {
		return error('Invalid paragraph layout')
	}
	line := if p.line > 0 { ' w:line="${p.line}" w:lineRule="auto"' } else { '' }
	first := if p.first < 0 { 'w:hanging="${-p.first}"' } else { 'w:firstLine="${p.first}"' }
	return '<w:spacing w:before="${p.before}" w:after="${p.after}"${line}/><w:ind w:left="${p.left}" w:right="${p.right}" ${first}/>'
}
