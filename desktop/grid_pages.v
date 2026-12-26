module main

import ui

// Identify the original header in unscaled geometry. The duplicate carries no
// text offsets, so selection, editing, references and formulas see one header.
fn grid_continuation(headers []ui.TextViewItem, start f64, height f64) ?ui.TextViewItem {
	for head in headers {
		y := head.frame.y - 1
		if start >= y + head.frame.height && start < y + head.grid_height - 1 && head.frame.height < height * 0.45 {
			return head
		}
	}
	return none
}

fn copy_grid_header(lay ui.TextViewLayout, head ui.TextViewItem, top f64, mut rows []ui.TextViewLine, mut extras []ui.TextViewItem) {
	y := head.frame.y - 1
	dy := top - y
	h := head.frame.height
	extras << ui.TextViewItem{ ...head, frame: ui.rect(head.frame.x, top + 1, head.frame.width, h - 1), grid_repeat: false, grid_height: 0, container: -1 }
	for item in lay.items {
		r := item.frame
		if r.y < y || r.y >= y + h || item.container != head.container || r.x < head.frame.x - 1 || r.x > head.frame.x + head.frame.width + 1 {
			continue
		}
		if item.kind == .fill && item.role == .border {
			extras << ui.TextViewItem{
				...item
				frame:     ui.rect(r.x, r.y + dy, r.width, if r.height > h {
					h
				} else {
					r.height
				})
				grid_row:  -1
				grid_col:  -1
				container: -1
			}
		} else if item.kind == .text && item.line >= 0 {
			line := lay.lines[item.line]
			f := line.frame
			rows << ui.TextViewLine{ ...line, frame: ui.rect(f.x, f.y + dy, f.width, f.height), baseline: line.baseline + dy, rendered_start: -1, rendered_end: -1, container: -1 }
			extras << ui.TextViewItem{ ...item, frame: ui.rect(r.x, r.y + dy, r.width, r.height), line: rows.len - 1, rendered_start: -1, rendered_end: -1, link: -1, alt: '', container: -1 }
		}
	}
}
