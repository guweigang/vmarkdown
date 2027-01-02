module main

import encoding.utf8
import json2

struct FillSource {
	name    string
	headers []string
	rows    [][]string
}

struct FillMapping {
	file FillSource
mut:
	path     string
	remember bool
	fields   []int
	columns  []int
	details  bool
}

fn fill_source(name string, rows [][]string) !FillSource {
	if rows.len < 2 || rows.len > 10001 || rows[0].len == 0 || rows[0].len > 256 || rows.len * rows[0].len > 100000 {
		return error('需要列名和数据，或数据过大 / Check headers and data size')
	}
	mut seen := map[string]bool{}
	mut headers := []string{}
	for h in rows[0] {
		title := h.trim_space()
		k := title.to_lower()
		if title == '' || title.len > 256 || title.contains_any('\r\n\x00') || seen[k] {
			return error('空白或重复列名 / Empty or duplicate header · ' + title)
		}
		seen[k] = true
		headers << title
	}
	for i, r in rows {
		if r.len != headers.len || r.all(it.trim_space() == '') {
			return error('空行或列数不符 / Empty or uneven row · ' + (i + 1).str())
		}
	}
	return FillSource{name, headers, rows[1..]}
}

// Flat objects have one colon per key outside string literals. JSON map
// decoding alone would silently retain only the last occurrence of a key.
fn fill_json_key_count(text string) int {
	mut count := 0
	mut quoted := false
	for i := 0; i < text.len; i++ {
		if quoted && text[i] == 92 {
			i++
			continue
		}
		if text[i] == 34 { quoted = !quoted }
		if !quoted && text[i] == 58 { count++ }
	}
	return count
}

fn fill_json_rows(text string) ![][]string {
	raw := json2.decode[json2.Any](text)!
	mut items := []json2.Any{}
	if raw is []json2.Any { items = raw.clone() } else { items << raw }
	if items.len == 0 || items.len > 10000 {
		return error('需要非空对象数组 / Expected non-empty records')
	}
	mut headers := []string{}
	mut seen := map[string]bool{}
	mut keys := 0
	for item in items {
		if item !is map[string]json2.Any {
			return error('需要 JSON 对象 / Expected a JSON object')
		}
		keys += item.len
		for key, value in item {
			if value is []json2.Any || value is map[string]json2.Any {
				return error('请选择扁平 JSON 数据 / Nested JSON not supported · ' + key)
			}
			if !seen[key] {
				seen[key] = true
				headers << key
				if headers.len > 256 || headers.len * (items.len + 1) > 100000 {
					return error('数据过大 / Too many cells')
				}
			}
		}
	}
	if keys != fill_json_key_count(text) { return error('JSON 键重复 / Duplicate JSON key') }
	mut rows := [headers]
	for item in items {
		record := item as map[string]json2.Any
		mut row := []string{}
		for h in headers {
			v := record[h] or { json2.Any(json2.null) }
			row << if v is json2.Null { '' } else { v.str() }
		}
		rows << row
	}
	return rows
}

fn fill_text_source(name string, raw string) !FillSource {
	if raw.len > 8388608 || raw.contains('\x00') || !utf8.validate_str(raw) {
		return error('需要 UTF-8 文件，最大 8 MiB / UTF-8, up to 8 MiB')
	}
	text := raw.trim_string_left('\ufeff')
	rows := if name.to_lower().ends_with('.json') {
		fill_json_rows(text)!
	} else {
		spreadsheet_rows(text, 44)!
	}
	return fill_source(name, rows)!
}

fn (file &FillSource) matching(names []string) int {
	mut found := -1
	for i, h in file.headers {
		if h.to_lower() in names {
			if found >= 0 { return -1 }
			found = i
		}
	}
	return found
}

fn (f &TemplateForm) mapping(d &DocumentData, file FillSource) FillMapping {
	mut fields := []int{}
	for key in f.fields {
		fields << file.matching([key.to_lower(), d.design.fields[key].title(key).to_lower()])
	}
	mut columns := []int{}
	for col in f.input_cols {
		columns << file.matching([d.design.repeat_row.headers[col].to_lower()])
	}
	return FillMapping{ file: file, fields: fields, columns: columns, details: columns.len > 0 && columns.any(it >= 0) }
}

fn (f &TemplateForm) autofill(d &DocumentData, m FillMapping) !TemplateForm {
	if f.source != d.source || m.fields.len != f.fields.len || m.columns.len != f.input_cols.len {
		return data_conflict()
	}
	mut values := f.values.clone()
	mut rows := f.rows.map(it.clone())
	mut used := false
	for i, key in f.fields {
		col := m.fields[i]
		if col == -1 { continue }
		header := m.file.headers[col] or { return data_conflict() }
		used = true
		mut value := ''
		for j, r in m.file.rows {
			v := r[col].trim_space()
			if v == '' { continue }
			if value != '' && value != v {
				return error('文稿字段不一致 / Conflicting values · ' + header + ' · #' + (j + 1).str())
			}
			value = v
		}
		values[key] = value
	}
	if m.details {
		if f.input_cols.len == 0 || m.file.rows.len > 50 {
			return error('最多导入 50 条明细 / Maximum 50 details')
		}
		mut seen := map[int]bool{}
		for j, col in m.columns {
			h := d.design.repeat_row.headers[f.input_cols[j]]
			if col < 0 || col >= m.file.headers.len || seen[col] {
				return error('请选择唯一来源列 / Map a distinct column · ' + h)
			}
			seen[col] = true
		}
		rows = [][]string{}
		for i, r in m.file.rows {
			mut row := []string{len: d.design.repeat_row.headers.len}
			for j, c in f.input_cols {
				v := r[m.columns[j]].trim_space()
				if v == '' {
					return error('明细不能为空 / Empty detail · #' + (i + 1).str() + ' · ' + m.file.headers[m.columns[j]])
				}
				row[c] = v
			}
			rows << row
		}
		used = true
	}
	if !used { return error('请至少映射一个字段 / Map at least one field') }
	values = d.normalized(values)!
	result := d.filled_preview(values, rows)!
	mut connection := ?DataConnection(none)
	if m.remember {
		connection = DataConnection{ version: 1, file_path: m.path, template_text: f.source, fields: m.names(m.fields)!, columns: if m.details {
			m.names(m.columns)!
		} else {
			[]string{}
		}, defaults: values, manual_rows: if m.details { [][]string{} } else { rows }, bases: [result.text] }
	}
	return TemplateForm{ ...f, connection: connection, epoch: f.epoch + 1, values: values, rows: rows, preview: result, mapped: none }
}
