module voffice

import math
import strings

pub fn image_extension(data []u8) ?string {
	if data.len < 8 { return none }
	if data[..8] == [u8(137), 80, 78, 71, 13, 10, 26, 10] { return 'png' }
	if data[..3] == [u8(255), 216, 255] { return 'jpg' }
	return none
}

fn (mut w WordDocument) picture(obj Run, resources Resources) !string {
	width, height := obj.width, obj.height
	if !(width > 0 && height > 0 && width <= 1000000 && height <= 1000000) {
		return error('Invalid image dimensions')
	}
	mut rid := w.media[obj.resource]
	if rid == '' {
		data := resources.images[obj.resource] or { return error('Missing image resource') }
		ext := image_extension(data) or { return error('Invalid picture') }
		target := 'media/image${w.media.len + 1}.${ext}'
		rid = w.relation('image', target)
		w.parts['word/' + target] = data
		w.media[obj.resource] = rid
	}
	scale := math.min(1.0, math.min(w.page.body_width() / 15.0 / width, (w.page.height - w.page.top - w.page.bottom) / 15.0 / height))
	cx := math.max(1, int(math.round(width * scale * 9525)))
	cy := math.max(1, int(math.round(height * scale * 9525)))
	w.drawing++
	id := w.drawing
	alt := word_escape(obj.text)
	mut start := '<wp:inline>'
	mut finish := '</wp:inline>'
	mut wrap := ''
	if obj.wrap != .inline_image {
		side := if obj.wrap == .left { 'left' } else { 'right' }
		start = '<wp:anchor distT="0" distB="63500" distL="114300" distR="114300" simplePos="0" relativeHeight="${id}" behindDoc="0" locked="0" layoutInCell="1" allowOverlap="0"><wp:simplePos x="0" y="0"/><wp:positionH relativeFrom="column"><wp:align>${side}</wp:align></wp:positionH><wp:positionV relativeFrom="paragraph"><wp:posOffset>0</wp:posOffset></wp:positionV>'
		finish = '</wp:anchor>'
		wrap = '<wp:wrapSquare wrapText="largest"/>'
	}
	return '<w:r><w:drawing>${start}<wp:extent cx="${cx}" cy="${cy}"/>${wrap}<wp:docPr id="${id}" name="Image ${id}" descr="${alt}"/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="${id}" name="Image ${id}"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="${rid}"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="${cx}" cy="${cy}"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic>${finish}</w:drawing></w:r>'
}

fn word_run(run Run, header bool) string {
	text := run.text
	if text == '' { return '' }
	mut props := ''
	if run.size_half_points >= 12 && run.size_half_points <= 144 {
		props += '<w:sz w:val="${run.size_half_points}"/>'
	}
	flags := [run.code, run.bold || header, run.italic, run.strike, run.link != '', run.highlight,
		run.underline || run.link != '', run.superscript, run.subscript]
	for index, tag in [
		'<w:rFonts w:ascii="Menlo" w:hAnsi="Menlo"/>',
		'<w:b/>',
		'<w:i/>',
		'<w:strike/>',
		'<w:color w:val="1267BA"/>',
		'<w:highlight w:val="yellow"/>',
		'<w:u w:val="single"/>',
		'<w:vertAlign w:val="superscript"/>',
		'<w:vertAlign w:val="subscript"/>',
	] {
		if flags[index] { props += tag }
	}
	value := word_escape(text.replace('\r\n', '\n')).replace('\n', '</w:t><w:br/><w:t xml:space="preserve">').replace('\t', '</w:t><w:tab/><w:t xml:space="preserve">')
	return '<w:r><w:rPr>' + props + '</w:rPr><w:t xml:space="preserve">' + value + '</w:t></w:r>'
}

fn word_paragraph(props string, body string) string {
	return '<w:p><w:pPr>' + props + '</w:pPr>' + body + '</w:p>'
}

fn (mut w WordDocument) runs(runs []Run, resources Resources, header bool) !string {
	mut out := strings.new_builder(128)
	for run in runs {
		value := match run.kind {
			.reference, .page_reference {
				if run.target !in w.bookmarks { return error('Unknown Word reference') }
				command := if run.kind == .reference { 'REF' } else { 'PAGEREF' }
				label := w.bookmarks[run.target]
				cache := if run.kind == .reference {
					run.text
				} else if label != '' {
					label
				} else {
					'…'
				}
				field(command + ' MDX${run.target} \\h', cache)
			}
			.text { w.reviewed_run(run, header)! }
			.image { w.picture(run, resources)! }
			.line_break { '<w:r><w:br/></w:r>' }
			.page_break { '<w:r><w:br w:type="page"/></w:r>' }
		}
		if run.link == '' {
			out.write_string(value)
			continue
		}
		if !valid_link(run.link) { return error('Unsupported URL') }
		rid := w.relation('hyperlink', run.link)
		out.write_string('<w:hyperlink r:id="${rid}">' + value + '</w:hyperlink>')
	}
	return out.str()
}

pub fn valid_link(url string) bool {
	return (url.starts_with('https://') || url.starts_with('http://') || url.starts_with('mailto:')) && !url.bytes().any(it <= 32)
}

fn (mut w WordDocument) table(rows []Row, resources Resources) !string {
	if rows.len == 0 || rows[0].cells.len == 0 || rows[0].cells.len > 63 {
		return error('Invalid Word table width')
	}
	columns := rows[0].cells.len
	mut out := strings.new_builder(512)
	out.write_string('<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>')
	for side in ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'] {
		out.write_string('<w:${side} w:val="single" w:sz="4" w:color="B9C7D7"/>')
	}
	out.write_string('</w:tblBorders></w:tblPr><w:tblGrid>')
	for _ in 0 .. columns {
		out.write_string('<w:gridCol w:w="${w.page.body_width() / columns}"/>')
	}
	out.write_string('</w:tblGrid>')

	spans := merge_map(rows, columns)!
	for y, row in rows {
		out.write_string('<w:tr>')
		if row.header && w.options.table_headers != 'omit' && (!row.no_repeat || w.options.table_headers == 'repeat') {
			out.write_string('<w:trPr><w:tblHeader/></w:trPr>')
		}
		for x, cell in row.cells {
			pos := y * columns + x
			owner := spans[pos]
			if owner % columns != x { continue }
			top := rows[owner / columns].cells[x]
			out.write_string('<w:tc><w:tcPr>')
			if top.across > 1 { out.write_string('<w:gridSpan w:val="${top.across}"/>') }
			if top.down > 1 {
				state := if owner == pos { 'restart' } else { 'continue' }
				out.write_string('<w:vMerge w:val="${state}"/>')
			}
			if row.header { out.write_string('<w:shd w:val="clear" w:fill="EAF1FA"/>') }
			out.write_string('</w:tcPr>')
			align := match cell.alignment {
				.right { 'right' }
				.center { 'center' }
				else { 'left' }
			}

			out.write_string(word_paragraph('<w:jc w:val="${align}"/>', w.runs(cell.runs, resources, row.header)!))
			out.write_string('</w:tc>')
		}
		out.write_string('</w:tr>')
	}
	out.write_string('</w:tbl>')
	return out.str()
}

fn (mut w WordDocument) define_list(n List) ! {
	if n.depth < 0 || n.depth > 96 || n.start < 0 { return error('Invalid list') }
	id := w.lists.len + 1
	fmt := if n.ordered { 'decimal' } else { 'bullet' }
	mark := if n.ordered { '%1.' } else { '•' }
	start := if n.ordered { n.start } else { 1 }
	w.abstract_lists << '<w:abstractNum w:abstractNumId="${id}"><w:multiLevelType w:val="singleLevel"/><w:lvl w:ilvl="0"><w:start w:val="${start}"/><w:numFmt w:val="${fmt}"/><w:lvlText w:val="${mark}"/><w:pPr><w:ind w:left="${(n.depth + 1) * 420}" w:hanging="320"/></w:pPr></w:lvl></w:abstractNum>'
	w.lists << '<w:num w:numId="${id}"><w:abstractNumId w:val="${id}"/></w:num>'
}
