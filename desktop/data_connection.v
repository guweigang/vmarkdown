module main

import json2

struct DataConnection {
	version       int
	file_path     string
	template_text string
	fields        []string
	columns       []string
	defaults      map[string]string
	manual_rows   [][]string
	bases         []string
}

fn (m &FillMapping) names(indices []int) ![]string {
	mut names := []string{}
	for i in indices {
		if i == -1 {
			names << ''
			continue
		}
		name := m.file.headers[i] or { return data_conflict() }
		names << name
	}
	return names
}

fn (file &FillSource) resolve_headers(names []string) ![]int {
	mut indices := []int{}
	for name in names {
		if name == '' {
			indices << -1
			continue
		}
		i := file.matching([name.to_lower()])
		if i < 0 { return error('缺少来源列 / Missing column · ' + name) }
		indices << i
	}
	return indices
}

fn (link &DataConnection) generate(file FillSource) !string {
	if link.version != 1 || link.bases.len == 0 || link.bases.len > 8 { return data_conflict() }
	d := MarkdownHost{}.document_data(link.template_text)!
	mut f := d.template_form('', '', NativeLayout{})!
	f.values = link.defaults.clone()
	f.rows = link.manual_rows.map(it.clone())
	for row in f.rows { if row.len != d.design.repeat_row.headers.len { return data_conflict() } }
	m := FillMapping{
		file:    file
		fields:  file.resolve_headers(link.fields)!
		columns: if link.columns.len == 0 {
			[]int{len: f.input_cols.len, init: -1}
		} else {
			file.resolve_headers(link.columns)!
		}
		details: link.columns.len > 0
	}
	filled := f.autofill(d, m)!
	preview := filled.preview or { return data_conflict() }
	return preview.text
}

fn (link &DataConnection) merged(current string, generated string) !string {
	if current in link.bases { return generated }
	mut matches := []string{}
	for base in link.bases {
		if base == '' || current.count(base) != 1 { continue }
		i := current.index(base) or { continue }
		before := current[..i]
		after := current[i + base.len..]
		if (before == '' || before.ends_with('\n\n')) && (after == '' || after.starts_with('\n\n')) {
			matches << before + generated + after
		}
	}
	if matches.len != 1 {
		return error('生成区域已手动修改，已阻止覆盖。请保留副本或撤销修改 / Local edits protected')
	}
	return matches[0]
}

fn (link &DataConnection) updated(path string, generated string) !string {
	mut bases := [generated]
	for b in link.bases { if b != generated && bases.len < 8 { bases << b } }
	raw := json2.encode(DataConnection{ ...link, file_path: path, bases: bases })
	if raw.len > 16 * 1024 * 1024 { return error(tr(.document_size_limit)) }
	return raw
}

struct DataRefresh {
	key        string
	raw        string
	path       string
	before     string
	after      string
	updated    string
	diff       [][]string
	disconnect bool
	inspect_only bool
}

// Compare visible rows as a multiset so duplicate rows and insertions retain counts.
fn refresh_delta(a string, b string) []string {
	mut counts := map[string]int{}
	for line in b.split('\n') { counts[line]++ }
	mut delta := []string{}
	for line in a.split('\n') {
		if counts[line] > 0 {
			counts[line]--
			continue
		}
		if line.trim_space() == '' || line.starts_with('<!-- vmd-') { continue }
		delta << line
	}
	return delta
}

fn refresh_diff(a string, b string) ![][]string {
	old := MarkdownHost{}.document_data(a)!
	new_doc := MarkdownHost{}.document_data(b)!
	mut rows := [][]string{}
	for key, v in old.index.variables {
		val := new_doc.index.variables[key] or { return data_conflict() }
		if v.text != val.text { rows << [key, v.text + ' → ' + val.text] }
	}
	for line in refresh_delta(a, b) { rows << ['−', line] }
	for line in refresh_delta(b, a) { rows << ['+', line] }
	return rows
}
