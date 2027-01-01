module vmarkdown

// Bound the payload independently of the number of visible axis labels.
pub const chart_category_limit = 256

pub struct ChartDatum {
pub:
	label string
	value string
}

pub struct ComponentNode {
pub:
	kind    string
	count   int
	label   string
	value   string
	points  []ChartDatum
	sources []string
	xs      []string
	series  []string
	theme   string
}

fn component_string(s string, limit int) bool {
	return s.trim_space() != '' && s.runes().len <= limit && !s.bytes().any(it < 32)
}

pub fn chart_quantity(s string) bool {
	parts := s.split('.')
	return parts.len <= 2 && parts[0].len <= 10 && (parts.len == 1 || parts[1].len <= 4)
		&& parts.all(it.len > 0 && it.bytes().all(it.is_digit()))
}

// Validate a complete preorder traversal, including off-screen and folded children.
fn check_component(nodes []ComponentNode, index int, depth int) !(int, int) {
	if depth > 4 { return error('depth') }
	n := nodes[index] or { return error('missing') }
	if n.sources.len > 0 && ((n.kind == 'metric' && n.sources.len != 1)
		|| (n.kind in ['bars', 'columns', 'chart'] && n.sources.len != n.points.len)
		|| n.kind !in ['metric', 'bars', 'columns', 'chart'] || n.sources.any(it.len > 64)) {
		return error('invalid source mapping')
	}
	if n.xs.len > 0 && (n.kind != 'chart' || n.value != 'scatter' || n.xs.len != n.points.len || !n.xs.all(chart_quantity(it))) {
		return error('x coordinates')
	}
	if n.series.len > 0 || n.theme != '' {
		if n.kind != 'chart' || n.series.len != 2 || n.series[0] == n.series[1] || !n.series.all(component_string(it, 16))
			|| n.theme !in ['ocean', 'sun', 'forest'] || n.value !in ['dual', 'grouped', 'combo',
			'lines', 'percent']
			|| n.points.len < 2 || n.points.len > 2 * chart_category_limit || n.points.len % 2 != 0 || n.sources.len != n.points.len
			|| !component_string(n.label, 32) || n.count != 0 {
			return error('chart series')
		}
		for i, pt in n.points {
			if !component_string(pt.label, 16) || !chart_quantity(pt.value) || n.points[i % (n.points.len / 2)].label != pt.label {
				return error('chart data')
			}
		}
		return index + 1, if n.points.len > 12 { 20 } else { n.points.len / 2 + 6 }
	}
	mut at := index + 1
	mut cost := 1
	if n.kind in ['row', 'stack'] {
		if n.count < 1 || n.count > 8 || (n.kind == 'row' && n.count > 3) || n.label != '' || n.value != '' || n.points.len != 0 {
			return error('container')
		}
		for _ in 0 .. n.count {
			next, weight := check_component(nodes, at, depth + 1)!
			at = next
			// A horizontal row reserves its tallest child. The layout pass
			// measures the real wrapped height after narrow rows collapse.
			if n.kind == 'row' {
				if weight + 1 > cost { cost = weight + 1 }
			} else {
				cost += weight
			}
		}
		return at, cost
	}
	if n.count != 0 || !component_string(n.label, if n.kind == 'text' { 100 } else { 32 }) {
		return error('label')
	}
	if n.kind in ['bars', 'columns', 'chart'] {
		if n.kind == 'chart' {
			if n.value !in ['column', 'bar', 'line', 'area', 'pie', 'donut', 'scatter'] {
				return error('chart type')
			}
		} else if n.value != '' {
			return error('unexpected series value')
		}
		limit := if n.kind == 'chart' { chart_category_limit } else { 6 }
		if n.points.len < 1 || n.points.len > limit || !n.points.all(component_string(it.label, 16) && chart_quantity(it.value)) {
			return error('series')
		}
		cost += if n.points.len > 6 { 18 } else { n.points.len + 3 }
	} else if n.kind == 'metric' {
		if !component_string(n.value, 20) || n.points.len > 0 { return error('metric') }
		cost += 2
	} else if n.kind !in ['text', 'title'] || n.value != '' || n.points.len > 0 {
		return error('leaf')
	}
	return at, cost
}

fn valid_components(nodes []ComponentNode) bool {
	if nodes.len == 0 || nodes.len > 20 { return false }
	end, weight := check_component(nodes, 0, 1) or { return false }
	return end == nodes.len && weight <= 27
}

pub fn (v BlockView) summary() string {
	if v.typ != 'composition' { return v.heading() + '\n' + v.text }
	mut lines := []string{}
	for n in v.nodes {
		if n.label != '' {
			lines << if n.value != '' && n.kind != 'chart' {
				n.label + '  ' + n.value
			} else {
				n.label
			}
		}
		for point in n.points { lines << point.label + '  ' + point.value }
	}
	return lines.join('\n')
}
