module main

import strings
import vmarkdown

fn thumbnail_page(path string) !string {
	source := document_text(path)!
	doc := vmarkdown.parse(source)!
	tables := named_tables(doc)
	mut out := strings.new_builder(4096)
	out.write_string('<svg xmlns="http://www.w3.org/2000/svg" width="700" height="980" font-family="sans-serif" fill="#202124"><rect width="700" height="980" fill="white"/>')
	mut y := 68
	for node in doc.children {
		if y > 940 { break }
		if node is vmarkdown.RawHtmlBlockNode || node is vmarkdown.MetaNode { continue }
		if node is vmarkdown.CodeBlockNode && node.lang == 'mdx-chart' {
			if chart := chart_svg(node.content, tables) {
				out.write_string('<g transform="translate(50 ${y - 18})">' + chart.all_after('fill="#263443">').all_before_last('</svg>') + '</g>')
				y += 266
			}
			continue
		}
		if node is vmarkdown.TableNode {
			for row in plain(node).split_into_lines() {
				if y > 940 { break }
				cells := row.split('\t')
				width := 600 / cells.len
				for j, cell in cells {
					if j >= 12 { break }
					out.write_string('<rect x="${50 + j * width}" y="${y - 20}" width="${width}" height="34" fill="white" stroke="#bbc2ca"/><text x="${56 + j * width}" y="${y + 3}" font-size="18">${label(cell, width / 19)}</text>')
				}
				y += 34
			}
			y += 17
			continue
		}
		heading := node is vmarkdown.HeadingNode
		size := if heading { 32 } else { 20 }
		if heading { y += 14 }
		for line in plain(node).split_into_lines() {
			if y > 940 { break }
			runes := line.runes()
			step := 600 / size
			for i := 0; i < runes.len && y <= 940; i += step {
				end := if i + step > runes.len { runes.len } else { i + step }
				weight := if heading { 'bold' } else { 'normal' }
				out.write_string('<text x="50" y="${y}" font-size="${size}" font-weight="${weight}">${label(runes[i..end].string(), step)}</text>')
				y += size + 9
			}
		}
		y += 12
	}
	out.write_string('</svg>')
	return out.str()
}

fn replace_charts(source string, html string) string {
	marker := '<pre><code class="language-mdx-chart">'
	if !html.contains(marker) { return html }
	doc := vmarkdown.parse(source) or { return html }
	tables := named_tables(doc)
	mut charts := []string{}
	for node in doc.children {
		if node is vmarkdown.CodeBlockNode && node.lang == 'mdx-chart' {
			chart := chart_svg(node.content, tables) or { '<p>图表数据不完整 · Check chart data</p>' }
			charts << chart
		}
	}
	parts := html.split(marker)
	if parts.len != charts.len + 1 { return html }
	mut out := strings.new_builder(html.len)
	out.write_string(parts[0])
	for i, part in parts[1..] {
		out.write_string(charts[i])
		out.write_string(part.all_after('</code></pre>'))
	}
	return out.str()
}
