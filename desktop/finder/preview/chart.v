module main

import json2
import vmarkdown
import strings

struct ChartFields {
	x      string
	series []string
	kind   string
	theme  string
}

fn label(s string, limit int) string {
	mut r := s.runes()
	if r.len > limit {
		r = r[..limit].clone()
		r << `…`
	}
	return r.filter(it >= 32).string().replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
}

fn plain(node vmarkdown.BlockNode) string {
	return vmarkdown.Document{ children: [node] }.to_text()
}

fn named_tables(doc &vmarkdown.Document) map[string][][]string {
	mut tables := map[string][][]string{}
	mut seen := map[string]int{}
	mut name := ''
	for node in doc.children {
		if node is vmarkdown.RawHtmlBlockNode {
			raw := node.html.trim_space()
			if raw.starts_with('<!-- vmd-grid1:') { continue }
			name = ''
			if raw.starts_with('<!-- vmd-table:') && raw.ends_with('-->') {
				name = raw.all_after('vmd-table:').all_before('-->').trim_space()
				seen[name]++
			}
			continue
		}
		if name != '' && node is vmarkdown.TableNode {
			if node.columns > 0 && (node.body.len + 1) * node.columns <= 8192 {
				tables[name] = plain(node).split_into_lines().map(it.split('\t'))
			}
		}
		name = ''
	}
	for key, count in seen { if count > 1 { tables.delete(key) } }
	return tables
}

fn chart_svg(code string, tables map[string][][]string) ?string {
	lines := code.trim_space().split_into_lines()
	if lines.len != 2 || !lines[0].starts_with('@table ') { return none }
	rows := tables[lines[0][7..].trim_space()] or { return none }
	header := rows[0] or { return none }
	spec := json2.decode[ChartFields](lines[1]) or { return none }
	if spec.series.len != 2 || spec.kind !in ['grouped', 'lines', 'combo', 'dual', 'percent'] {
		return none
	}
	mut cols := []int{}
	for key in [spec.x, spec.series[0], spec.series[1]] {
		i := header.index(key)
		if i < 0 || i in cols || header.filter(it == key).len != 1 { return none }
		cols << i
	}
	mut data := [][]string{}
	mut top := [0.0, 0.0]
	for row in rows[1..] {
		if row.len != header.len { continue }
		x, a, b := row[cols[0]], row[cols[1]], row[cols[2]]
		if x.trim_space() == '' || x.runes().len > 16 || !vmarkdown.chart_quantity(a) || !vmarkdown.chart_quantity(b) {
			continue
		}
		data << [x, a, b]
		if data.len > vmarkdown.chart_category_limit { return none }
		if a.f64() > top[0] { top[0] = a.f64() }
		if b.f64() > top[1] { top[1] = b.f64() }
	}
	if data.len == 0 { return none }
	if spec.kind != 'dual' {
		top[0] = if top[0] > top[1] { top[0] } else { top[1] }
		top[1] = top[0]
	}
	colors := match spec.theme {
		'sun' { ['#d96c2b', '#9152ae'] }
		'forest' { ['#299454', '#be8025'] }
		else { ['#108780', '#4777e5'] }
	}
	mut out := strings.new_builder(2048)
	out.write_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 260" width="600" height="260" font-family="sans-serif" font-size="13" fill="#263443"><rect width="600" height="260" fill="white"/>')
	for j in 0 .. 2 {
		out.write_string('<rect x="${18 + j * 286}" y="10" width="11" height="11" rx="2" fill="${colors[j]}"/><text x="${35 + j * 286}" y="21">${label(spec.series[j], 16)}</text>')
	}
	for y in [44, 80, 116, 152, 188] {
		out.write_string('<path d="M12 ${y}H588" stroke="#e1e5ed"/>')
	}
	w := 576.0 / data.len
	stride := (data.len + 5) / 6
	for j in 0 .. 2 {
		mut prev := ''
		line := spec.kind == 'lines' || (j == 1 && spec.kind in ['dual', 'combo'])
		for i, row in data {
			x := 12 + (i + 0.5) * w
			v := row[j + 1].f64()
			total := row[1].f64() + row[2].f64()
			denom := if spec.kind == 'percent' { total } else { top[j] }
			h := if denom > 0 { 140 * v / denom } else { 0.0 }
			y := if spec.kind == 'percent' && j == 1 && total > 0 { 48.0 } else { 188 - h }
			color := colors[j]
			if line {
				if prev != '' {
					out.write_string('<path d="M${prev}L${x} ${y}" stroke="${color}" stroke-width="2"/>')
				}
				prev = '${x} ${y}'
				if data.len <= 48 {
					out.write_string('<circle cx="${x}" cy="${y}" r="3" fill="${color}"/>')
				}
			} else {
				bw := w * if spec.kind == 'grouped' { 0.36 } else { 0.62 }
				left := if spec.kind == 'grouped' { x + (j - 1) * bw } else { x - bw / 2 }
				out.write_string('<rect x="${left}" y="${y}" width="${bw}" height="${h}" fill="${color}"/>')
			}
			if i % stride == 0 && (i == 0 || data.len - i >= stride) {
				if j == 0 {
					out.write_string('<text x="${x}" y="207" text-anchor="middle">${label(row[0], 6)}</text>')
				}
				out.write_string('<text x="${x}" y="${226 + 18 * j}" text-anchor="middle" fill="${color}">${row[j + 1]}</text>')
			}
		}
	}
	out.write_string('</svg>')
	return out.str()
}
