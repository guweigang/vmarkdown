module main

import strings

fn spreadsheet_rows(raw string, sep u8) ![][]string {
	if raw.len > 8388608 || raw.contains('\x00') { return error('无效数据 / Invalid text') }
	s := raw.trim_string_left('\ufeff').replace('\r\n', '\n').replace('\r', '\n').trim_right('\n') + '\n'
	mut rows := [][]string{}
	mut row := []string{}
	mut field := strings.new_builder(64)
	mut quoted := false
	mut closed := false
	for i := 0; i < s.len; i++ {
		ch := s[i]
		if quoted {
			if ch == `"` {
				if i + 1 < s.len && s[i + 1] == `"` {
					field.write_u8(`"`)
					i++
				} else {
					quoted = false
					closed = true
				}
			} else {
				field.write_u8(if ch == `\n` { u8(32) } else { ch })
			}
			continue
		}
		if ch == sep || ch == `\n` {
			row << field.str()
			field = strings.new_builder(64)
			closed = false
			if row.len > 256 { return error('列数过多 / Too many columns') }
			if ch == `\n` {
				if (rows.len > 0 && row.len != rows[0].len) || rows.len >= 10000 || (rows.len + 1) * row.len > 100000 {
					return error('需要规则的矩形数据 / Invalid spreadsheet dimensions')
				}
				rows << row
				row = []string{}
			}
		} else if closed {
			return error('引号后有多余内容 / Invalid quoting')
		} else if ch == `"` && field.len == 0 {
			quoted = true
		} else {
			field.write_u8(ch)
		}
	}
	if quoted { return error('引号未闭合 / Unclosed quote') }
	return rows
}

fn sparse_grid(cells map[string]string) ![][]string {
	mut h, mut w := 0, 0
	for k, _ in cells {
		r, c := grid_coords(k)!
		if r >= h { h = r + 1 }
		if c >= w { w = c + 1 }
	}
	if h == 0 || h > 10000 || w * h > 100000 {
		return error('工作表为空或过大 / Empty or oversized worksheet')
	}
	mut rows := [][]string{}
	for r in 0 .. h {
		mut row := []string{}
		for c in 0 .. w {
			row << cells[grid_address(r, c)].replace('\r', ' ').replace('\n', ' ').replace('\t', ' ')
		}
		rows << row
	}
	return rows
}
