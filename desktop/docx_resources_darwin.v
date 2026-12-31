module main

import crypto.sha256
import encoding.base64
import json2
import os
import rand
import voffice

#flag darwin -framework ImageIO

fn C.mdx_media_bytes(&char, &char, &int) &u8
fn C.mdx_import_location(bool) &char

struct WordImportParts {
	complex_count int
	margin_count  int
	return_id     string
	blocks        []WordImportBlock
	comments      map[string]WordThread
	media         map[string]string
	numbers       map[string]WordNum
}

struct WordNum {
	fmt   string
	start int = 1
	depth int
}

struct WordMerge {
	r        int
	c        int
	across   int
	vertical string
}

fn (mut report WordImport) asset(part string) ?string {
	if part == '' { return none }
	if cached := report.files[part] {
		if cached == '' { return none }
		return cached
	}
	if report.files.len >= 128 || report.media_bytes >= 48 * 1024 * 1024 { return none }
	report.files[part] = ''
	mut size := 0
	ptr := C.mdx_media_bytes(report.origin.str, part.str, &size)
	if isnil(ptr) || size <= 0 { return none }
	report.media_bytes += size
	if report.media_bytes > 48 * 1024 * 1024 { return none }
	data := unsafe { ptr.vbytes(size) }
	ext := voffice.image_extension(data)?
	name := sha256.sum(data).hex() + '.' + ext
	if name !in report.assets { report.assets[name] = data.clone() }
	report.files[part] = name
	return name
}

fn (mut report WordImport) image_tag(run WordImportRun, label string) ?string {
	name := report.asset(report.media[run.ref])?
	mut tag := '<img src="assets/${name}" alt="' + image_attr(label).replace('|', '&#124;') + '"'
	if run.width > 0 && run.width <= 4096 { tag += ' width="${run.width}"' }
	if run.height > 0 && run.height <= 4096 { tag += ' height="${run.height}"' }
	if run.wrap in ['left', 'right'] { tag += ' data-vmd-wrap="${run.wrap}"' }
	return tag + '>'
}

// Only rectangle origins carry content. Keep continuation rows empty on split.
fn (mut report WordImport) table_prefix(block WordImportBlock, rows [][]string) string {
	mut spec := GridSpec{ rows: rows.len, cols: rows[0].len, repeat_head: block.repeat_head }
	mut spans := []GridSpan{}
	mut active := map[int]int{}
	for m in block.merges {
		if m.r < 0 || m.r >= rows.len || m.c < 0 || m.across < 1 || m.c + m.across > spec.cols {
			report.skipped++
			continue
		}
		if m.vertical == 'continue' {
			if index := active[m.c] {
				prev := spans[index]
				if prev.across == m.across && prev.r + prev.down == m.r && prev.r > 0 && rows[m.r][m.c] == '' {
					spans[index] = GridSpan{ ...prev, down: prev.down + 1 }
					continue
				}
			}
			report.skipped++
		}
		if m.vertical == 'restart' {
			active[m.c] = spans.len
		} else {
			active.delete(m.c)
		}
		spans << GridSpan{ r: m.r, c: m.c, across: m.across, down: 1 }
	}
	for s in spans {
		if s.down * s.across > 1 {
			spec.spans << GridSpan{ ...s, saved: []string{len: s.down * s.across} }
		}
	}
	if !spec.valid() {
		report.skipped++
		return ''
	}
	meta := grid_prefix + base64.encode_str(json2.encode(spec)) + ' -->'
	if meta.len > 16384 {
		report.skipped++
		return ''
	}
	report.merges += spec.spans.len
	return meta + '\n\n'
}

struct WordListState {
mut:
	next   map[string]int
	widths []int
}

fn (mut state WordListState) prefix(block WordImportBlock, defs map[string]WordNum) string {
	key := block.num + ':' + block.depth.str()
	spec := defs[key] or { WordNum{ fmt: 'bullet', depth: block.depth } }
	mut depth := spec.depth
	if depth < 0 || depth > 8 { depth = 0 }
	if depth > state.widths.len { depth = state.widths.len }
	state.widths.trim(depth)
	mut indent := 0
	for w in state.widths { indent += w }
	for n in block.depth + 1 .. 9 { state.next.delete(block.num + ':' + n.str()) }
	mut marker := '- '
	if spec.fmt !in ['bullet', 'none'] {
		mut value := state.next[key] or { spec.start }
		if value < 0 || value > 999999999 { value = 1 }
		state.next[key] = value + 1
		marker = '${value}. '
	}
	state.widths << marker.len
	return ' '.repeat(indent) + marker
}

fn (report &WordImport) publish(parent string, title string) !string {
	if !os.is_dir(parent) || title == '' || title in ['.', '..'] || title.contains_any('/\\') {
		return error('Invalid import location')
	}
	stage := os.join_path(parent, '.mdx-import-' + rand.uuid_v4())
	os.mkdir(stage, mode: 0o700)!
	mut published := false
	defer { if !published { os.rmdir_all(stage) or {} } }
	if report.assets.len > 0 {
		os.mkdir(os.join_path(stage, 'assets'), mode: 0o700)!
		for file, bytes in report.assets {
			path := os.join_path(stage, 'assets', file)
			os.write_file_array(path, bytes)!
			if os.file_size(path) != u64(bytes.len) {
				return error('图片写入不完整 / Incomplete image')
			}
		}
	}
	name := title + '.md'
	path := os.join_path(stage, name)
	os.write_file(path, report.source)!
	if os.read_file(path)! != report.source {
		return error('正文写入不完整 / Incomplete Markdown')
	}
	if report.entries.len > 0 {
		store := JsonReviewStore{}
		store.save(path, ReviewSnapshot{ entries: report.entries })!
		if store.load(path)!.entries.len != report.entries.len {
			return error('审阅记录写入不完整 / Incomplete review records')
		}
	}
	for i in 1 .. 1000 {
		target := os.join_path(parent, if i == 1 { title } else { '${title} ${i}' })
		if os.exists(target) || os.is_link(target) { continue }
		if C.vmd_publish_new_document(stage.str, target.str) != 0 {
			return error('无法创建导入目录 / Could not publish import')
		}
		published = true
		return os.join_path(target, name)
	}
	return error('请选择其他位置 / Choose another location')
}
