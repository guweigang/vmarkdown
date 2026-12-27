module voffice

import compress.szip
import json2

fn xml_part(data []u8, name string) !string {
	mut z := szip.open_bytes(data)!
	defer { z.close() }
	z.open_entry('word/' + name + '.xml')!
	return z.read_entry_bytes()!.bytestr()
}

fn test_hook() ! {
	doc := Document{
		blocks: [
			Block{ kind: .heading, level: 1, runs: [Run{ text: '采购报告' }] },
			Block{ kind: .table, rows: [Row{ header: true, cells: [Cell{ runs: [Run{ text: '单价' }] }] }] },
		]
	}
	resources := Resources{ images: ['private-image'.bytes()] }
	original := export_docx(doc, resources)!
	changed := export_with_hook(doc, resources, fn (request string) !string {
		assert !request.contains('private-image')
		parsed := json2.decode[ExportRequest](request)!
		assert parsed.version == 1 && parsed.format == 'docx'
		assert parsed.document.blocks[0].runs[0].text == '采购报告'
		return '{"version":1,"heading_color":"1253AC","table_headers":"omit"}'
	})!
	assert xml_part(original, 'document')!.contains('<w:tblHeader/>')
	assert !xml_part(changed, 'document')!.contains('<w:tblHeader/>')
	assert xml_part(changed, 'styles')!.contains('1253AC')
	assert xml_part(export_docx(doc, resources)!, 'styles')! == xml_part(original, 'styles')!
}

fn test_validation() ! {
	for response in ['{}', '{"version":2}', '{"version":1,"heading_color":"<bad/>"}',
		'{"version":1,"table_headers":"oops"}', '{"version":1,"path":"output.docx"}', '{"version":"1"}',
		'x'.repeat(4097)] {
		mut refused := false
		export_with_hook(Document{}, Resources{}, fn [response] (request string) !string {
			return response
		}) or { refused = true }
		assert refused, response
	}
	for r in [Run{ kind: .image, width: 10, height: 10 },
		Run{ text: 'unsafe', link: 'file:///private' }] {
		mut refused := false
		export_docx(Document{ blocks: [Block{ runs: [r] }] }, Resources{}) or { refused = true }
		assert refused
	}
	assert word_escape('a\x01&b') == 'a&amp;b'
}

fn test_merge_protects_data_and_rejects_overlap() ! {
	empty := Cell{}
	for rows in [
		[Row{ cells: [Cell{ across: 2 }, Cell{ runs: [Run{ text: '保留' }] }] }],
		[Row{ cells: [Cell{ down: 2 }, empty] }],
		[Row{ cells: [empty, Cell{ down: 2 }] }, Row{ cells: [Cell{ across: 2 }, empty] }],
		[Row{ header: true, cells: [Cell{ down: 2 }] }, Row{ cells: [empty] }],
	] {
		mut failed := false
		export_docx(Document{ blocks: [Block{ kind: .table, rows: rows }] }, Resources{}) or { failed = true }
		assert failed
	}
	rows := [Row{ cells: [Cell{ across: 2, down: 2 }, empty] }, Row{ cells: [empty, empty] }]
	data := export_docx(Document{ blocks: [Block{ kind: .table, rows: rows }] }, Resources{})!
	xml := xml_part(data, 'document')!
	assert xml.count('<w:gridSpan w:val="2"/>') == 2
	assert xml.count('<w:tc>') == 2
	assert xml.contains('w:vMerge w:val="restart"') && xml.contains('w:vMerge w:val="continue"')
}

fn test_native_drawing_and_sections() ! {
	pic := Run{ kind: .image, width: 96, height: 48, wrap: .right }
	data := export_docx(Document{
		page:   Page{ hide_first: true, initial: Section{ header: 'A & B', facing: true, even_header: '偶数页', roman: 2 } }
		blocks: [Block{ runs: [pic] },
			Block{ kind: .section, layout: Section{ restart: 3, footer: '{page} / {pages}' } }]
	}, Resources{ images: [[u8(137), 80, 78, 71, 13, 10, 26, 10]] })!
	xml := xml_part(data, 'document')!
	assert xml.contains('wp:anchor') && xml.contains('wp:wrapSquare')
	assert xml.contains('<wp:align>right</wp:align>')
	assert xml.contains('w:titlePg') && xml.contains('lowerRoman') && xml.contains('w:start="3"')
	assert xml_part(data, 'header2')!.contains('偶数页')
	assert xml_part(data, 'settings')!.contains('w:evenAndOddHeaders')
}

fn test_directory_page_cache_and_fallback() ! {
	for label in ['iv', ''] {
		doc := Document{
			blocks: [
				Block{ kind: .directory },
				Block{ kind: .heading, level: 1, bookmark: 1, page_label: label, runs: [Run{ text: 'Introduction' }] },
				Block{ runs: [Run{ kind: .page_reference, target: 1 }] },
			]
		}
		data := export_docx(doc, Resources{})!
		body := xml_part(data, 'document')!
		settings := xml_part(data, 'settings')!
		assert body.count('PAGEREF ') == 2
		assert settings.contains('w:updateFields') == (label == '')
		assert body.contains('w:dirty="true"') == (label == '')
		value := if label == '' { '…' } else { label }
		assert body.count('>' + value + '</w:t>') == 2
	}
}
