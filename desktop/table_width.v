module main

import math
import ui

// Width hints use only GFM delimiter characters. Preserve alignment and spacing.
fn column_delimiter(source string, header int) ?TableSourceLine {
	start := (source.index_after('\n', header) or { return none }) + 1
	end := visual_table_line_end(source, start)
	line := source[start..end]
	if line.len == 0 || line.trim_left(' \t') != line { return none }
	return TableSourceLine{ start: start, end: end, text: line }
}

fn hinted_table_widths(source string, markdown ui.TextViewNode, root ui.TextViewNode) ui.TextViewNode {
	if !source.contains('--------') && !source.contains(grid_prefix) { return root }
	tables := markdown.children.filter(it.kind == .table)
	if tables.len == 0 || tables.len != root.children.filter(it.kind == .table).len { return root }
	mut children := root.children.clone()
	mut index := 0
	for i, node in root.children {
		if node.kind != .table { continue }
		start := tables[index].source_start
		index++
		if start < 0 || start >= source.len || node.children.len == 0 { continue }
		line := column_delimiter(source, start) or { continue }
		fields := line.cells()
		mut rows := node.children.clone()
		mut cells := rows[0].children.clone()
		if cells.len != fields.len { continue }
		for c, field in fields {
			dashes := field.trim(':')
			if dashes.len >= 8 && dashes.trim('-') == '' {
				cells[c] = ui.TextViewNode{ ...cells[c], width: math.min(1024.0, f64(dashes.len * 8)) }
			}
		}
		rows[0] = ui.TextViewNode{ ...rows[0], children: cells }
		mut table := ui.TextViewNode{ ...node, children: rows }
		_, spec := grid_metadata(source, start) or {
			children[i] = table
			continue
		}
		if spec.rows == rows.len && spec.cols == cells.len && rows.all(it.children.len == spec.cols) {
			for r, row in rows {
				mut parts := row.children.clone()
				for m in spec.spans {
					if r < m.r || r >= m.r + m.down { continue }
					for col in m.c .. m.c + m.across {
						parts[col] = ui.TextViewNode{ ...parts[col], grid_across: m.c + m.across - col, grid_down: m.r + m.down - r, grid_covered: r != m.r || col != m.c }
					}
				}
				h := spec.heights[r] or { 0 }
				rows[r] = ui.TextViewNode{ ...row, children: parts, height: f64(h) }
			}
			table = ui.TextViewNode{ ...node, children: rows, grid_repeat: spec.repeat_head, grid_shade: spec.shade, grid_border: spec.border }
		}
		children[i] = table
	}
	return ui.TextViewNode{ ...root, children: children }
}

fn resize_column(source string, position int, column int, width int) ?string {
	cell := visual_table_cell(source, position)?
	lines := table_source_lines(source, position, cell)?
	if lines[0].prefix != '' || lines[1].prefix != '' { return none }
	line := lines[1]
	spans := table_cell_spans(line.text)
	if spans.len != cell.columns || width < 64 || width > 1024 { return none }
	span := spans[column] or { return none }
	raw := line.text[span.start..span.end]
	field := raw.trim_space().trim(':')
	if field == '' || field.trim('-') != '' { return none }
	start := line.start + span.start + (raw.index('-') or { return none })
	return source[..start] + '-'.repeat((width + 4) / 8) + source[start + field.len..]
}

struct ObjectDrag {
	action string
	source string
	path   string
	x      f64
	width  int
	target int
}
