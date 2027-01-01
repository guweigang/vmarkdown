module main

import vmarkdown
import json2

const object_registry = $embed_file('agent/object-kinds.json')
const object_labels = json2.decode[map[string]string](object_registry.to_string()) or { panic(err) }

fn valid_object_kinds(kinds []string) bool {
	if kinds.len == 0 || kinds.len >= object_labels.len { return false }
	for i, k in kinds {
		if k == 'all' || k !in object_labels || kinds.index(k) != i { return false }
	}
	return true
}

struct DocumentInventory {
	version int = 1
	items   []DocumentObject
}

struct DocumentObject {
	id         string
	kind       string
	start      int
	line       int
	label      string
	level      int      @[omitempty]
	table      int      @[omitempty]
	address    string   @[omitempty]
	value      string   @[omitempty]
	formula    string   @[omitempty]
	rows       int      @[omitempty]
	columns    int      @[omitempty]
	language   string   @[omitempty]
	chart_type string   @[omitempty]
	table_name string   @[omitempty]
	category   string   @[omitempty]
	series     []string @[omitempty]
	theme      string   @[omitempty]
	style_name string   @[omitempty]
	font       string   @[omitempty]
}

fn object_resource_label(label string, url string) string {
	name := if url.starts_with('data:') {
		'内嵌资源'
	} else {
		url.all_before('?').all_before('#').trim_right('/').all_after_last('/').all_after_last('\\')
	}
	return [label.trim_space(), name].filter(it != '').join(' · ')
}

fn html_object_records(raw string, at int) []DocumentObject {
	mut result := []DocumentObject{}
	mut i := 0
	for i < raw.len {
		start := raw.index_after('<', i) or { break }
		if raw[start..].starts_with('<!--') {
			end := raw.index_after('-->', start + 4) or { break }
			i = end + 3
			continue
		}
		tag := vmarkdown.read_preview_html_tag(raw, start) or {
			i = start + 1
			continue
		}
		i = tag.end
		if tag.closing { continue }
		if tag.name in ['script', 'style', 'template', 'textarea', 'iframe', 'svg'] && !tag.single {
			close := raw.to_lower().index_after('</' + tag.name, i) or { break }
			i = close
			continue
		}
		if tag.name == 'img' {
			result << DocumentObject{ start: at + start, kind: 'image', label: object_resource_label(tag.attributes['alt'], tag.attributes['src']) }
		} else if tag.name == 'a' && 'href' in tag.attributes {
			result << DocumentObject{ start: at + start, kind: 'link', label: object_resource_label('', tag.attributes['href']) }
		}
	}
	return result
}

fn (host MarkdownHost) inventory(source string, kinds []string) !DocumentInventory {
	if !valid_object_kinds(kinds) { return error('Unknown or duplicated document object kind') }
	mut items := []DocumentObject{}
	if 'heading' in kinds {
		for h in headings_from_ast(host.parse(source)!) {
			if h.source_offset < 0 || h.source_offset > source.len { continue }
			items << DocumentObject{ kind: 'heading', start: h.source_offset, label: h.label, level: h.level }
		}
	}
	if 'cell' in kinds || 'formula' in kinds {
		items << host.grid_objects(source, kinds)!
	}
	if kinds.any(it !in ['heading', 'cell', 'formula']) {
		doc := host.objects(source)!
		mut records := []DocumentObject{}
		empty := macro_empty_images(source, doc)

		mut output := &records
		doc.walk(fn [source, empty, mut output] (visit vmarkdown.AstVisit) bool {
			n := visit.node
			start := if visit.span.is_valid() {
				visit.span.start
			} else {
				empty[visit.path] or { return true }
			}
			if start < 0 || start > source.len || visit.span.end > source.len { return true }
			match n {
				vmarkdown.ImageNode {
					label := vmarkdown.Document{ children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{ children: n.alt })] }.to_text()
					output << DocumentObject{ start: start, kind: 'image', label: object_resource_label(label, n.url) }
				}
				vmarkdown.LinkNode {
					label := vmarkdown.Document{ children: [vmarkdown.BlockNode(vmarkdown.ParagraphNode{ children: n.text })] }.to_text()
					output << DocumentObject{ start: start, kind: 'link', label: object_resource_label(label, n.url) }
				}
				vmarkdown.WikiLinkNode {
					output << DocumentObject{ start: start, kind: 'link', label: n.target }
				}
				vmarkdown.RawHtmlInlineNode { output << html_object_records(n.html, start) }
				vmarkdown.RawHtmlBlockNode {
					if design := parse_design(n.html.trim_space()) {
						output << DocumentObject{ start: start, kind: 'style', style_name: design.name, font: design.family, label: [
							design.name,
							design.family,
						].filter(it != '').join(' · ') }
					} else {
						output << html_object_records(n.html, start)
					}
				}
				vmarkdown.TableNode {
					output << DocumentObject{ start: start, kind: 'table', rows: n.body.len, columns: n.columns, label: '${n.body.len} × ${n.columns}' }
				}
				vmarkdown.CodeBlockNode {
					if n.lang == 'mdx-chart' {
						lines := n.content.trim_space().split_into_lines()
						if lines.len == 2 && lines[0].starts_with('@table ') {
							spec := json2.decode[TableChartSpec](lines[1], strict: true) or { return true }
							name := lines[0].all_after(' ')
							if binding_name(name) && spec.kind in table_charts && spec.theme in table_palettes && spec.series.len == 2 && spec.series[0] != spec.series[1] && spec.x !in spec.series && spec.series.all(it.trim_space() != '' && it.runes().len <= 16) && spec.x.trim_space() != '' && spec.x.runes().len <= 16 {
								output << DocumentObject{ start: start, kind: 'chart', chart_type: spec.kind, table_name: name, category: spec.x, series: spec.series, theme: spec.theme, label: spec.kind + ' · ' + name + ' · ' + spec.x + ' → ' + spec.series.join(' / ') + ' · ' + spec.theme }
							}
						}
						return true
					}
					output << DocumentObject{ start: start, kind: 'code_block', language: n.lang, label: n.lang + ' ' + n.content.all_before('\n') }
				}
				vmarkdown.LatexMathNode {
					output << DocumentObject{ start: start, kind: 'math', label: n.content }
				}
				vmarkdown.FootnoteDefinitionNode {
					output << DocumentObject{ start: start, kind: 'footnote', label: n.label }
				}
				vmarkdown.ListItemNode {
					if n.is_task {
						output << DocumentObject{
							start: start
							kind:  'task'
							label: if n.checked {
								'☑ '
							} else {
								'☐ '
							} + source[start..visit.span.end]
						}
					}
				}
				vmarkdown.ListNode {
					output << DocumentObject{ start: start, kind: 'list', label: '${n.items.len} 项' }
				}
				vmarkdown.BlockquoteNode {
					output << DocumentObject{ start: start, kind: 'quote', label: source[start..visit.span.end] }
				}
				vmarkdown.ParagraphNode {
					output << DocumentObject{ start: start, kind: 'paragraph', label: vmarkdown.Document{ children: [vmarkdown.BlockNode(n)] }.to_text() }
				}
				else {}
			}
			return true
		})

		for r in records {
			if r.kind !in kinds { continue }
			text := r.label.fields().join(' ')
			label := if text.len > 200 && text.runes().len > 200 {
				text.runes()[..200].string()
			} else {
				text
			}
			items << DocumentObject{ ...r, label: label }
		}
	}
	items.sort(a.start < b.start)
	mut offset := 0
	mut line := 1
	for i, item in items {
		if item.start < offset || item.start > source.len {
			return error('Invalid source location')
		}
		line += source[offset..item.start].count('\n')
		offset = item.start
		items[i] = DocumentObject{ ...item, id: item.kind + ':' + offset.str(), line: line }
	}
	return DocumentInventory{ items: items }
}

// Read existing values only. Running a document function requires a different grant.
fn (host MarkdownHost) grid_objects(source string, kinds []string) ![]DocumentObject {
	mut out := []DocumentObject{}
	mut index := 0
	doc := host.structure(source)!
	for node in doc.children {
		if node is vmarkdown.TableNode {
			index++
			if !node.span.is_valid() || node.head.len != 1 { return error('Invalid table') }
			mut rows := node.head.clone()
			rows << node.body
			cell := VisualTableCell{ rows: rows, columns: node.columns }
			grid := read_grid(source, node.span.start, cell)!
			lines := table_source_lines(source, node.span.start, cell) or { return error('Missing table source') }
			for r, cells in grid.cells {
				line := lines[table_line_index(r)]
				spans := table_cell_spans(line.text)
				for c, value in cells {
					address := grid_address(r, c)
					formula := grid.spec.formulas[address]
					span := spans[c] or { return error('Missing cell location') }
					at := line.start + line.prefix.len + span.start
					label := 'T' + index.str() + ' · ' + address + ' ' + grid.cells[0][c] + ' ' + value + if formula != '' {
						' (' + formula + ')'
					} else {
						''
					}
					for kind in kinds {
						if (kind == 'cell' && r > 0) || (kind == 'formula' && formula != '') {
							out << DocumentObject{ start: at, kind: kind, table: index, address: address, value: value, formula: formula, label: label }
						}
					}
				}
			}
		}
	}
	return out
}
