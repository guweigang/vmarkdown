module main

import compress.szip
import crypto.sha256
import json2
import os
import rand
import ui
import vmarkdown

const native_max = 96 * 1024 * 1024
const native_cache_root = os.join_path(os.temp_dir(), 'mdocx-' + rand.uuid_v4())

struct NativeManifest {
	history_id string @[omitempty]
	round_id string @[omitempty]
	format  string            @[required]
	version int               @[required]
	hashes  map[string]string @[required]
}

struct NativeLayout {
	paper string
	paged bool
}

struct NativeBook {
mut:
	history_id string
	round_id string
	text    string
	layout  NativeLayout
	assets  map[string][]u8
	entries []ReviewEntry
	macros  []PersonalMacro
}

fn native_path(path string) bool {
	return path.to_lower().ends_with('.mdocx')
}

fn native_ext(b []u8) ?string {
	if b.len < 12 { return none }
	if b[..8] == [u8(137), 80, 78, 71, 13, 10, 26, 10] { return 'png' }
	if b[..3] == [u8(255), 216, 255] { return 'jpg' }
	if b[..6].bytestr() in ['GIF87a', 'GIF89a'] { return 'gif' }
	if b[..4].bytestr() == 'RIFF' && b[8..12].bytestr() == 'WEBP' { return 'webp' }
	if b[..2].bytestr() == 'BM' { return 'bmp' }
	if b[..4] == [u8(73), 73, 42, 0] || b[..4] == [u8(77), 77, 0, 42] { return 'tiff' }
	return none
}

fn native_asset(data []u8) !string {
	ext := native_ext(data) or { return error('无法识别图片格式') }
	return 'assets/' + sha256.sum(data).hex() + '.' + ext
}

fn native_resource(name string) bool {
	if !name.starts_with('assets/') || name.len < 75 || name[71] != 46 { return false }
	return name[7..71].bytes().all(it.is_digit() || (it >= 97 && it <= 102)) && name[72..] in [
		'png',
		'jpg',
		'gif',
		'webp',
		'bmp',
		'tiff',
	]
}

fn native_cache(path string, url string) ?string {
	if !native_resource(url) { return none }
	return os.join_path(native_cache_root, review_digest(path), url[7..])
}

fn cache_native_asset(path string, name string, data []u8) ! {
	location := native_cache(path, name) or { return error('Invalid asset') }
	if os.is_file(location) && os.read_bytes(location)! == data { return }
	os.mkdir_all(os.dir(location), mode: 0o700)!
	vmarkdown.create_file_exclusive(location, data)!
}

fn native_asset_bytes(path string) ![]u8 {
	if !os.is_file(path) || os.file_size(path) > max_remote_image_bytes {
		return error('图片不存在或超过 24 MB：' + os.file_name(path))
	}
	b := os.read_bytes(path)!
	native_asset(b)!
	return b
}

fn (book NativeBook) encode() ![]u8 {
	mut parts := book.assets.clone()
	parts['document.md'] = book.text.bytes()
	parts['reviews.json'] = json2.encode(PrototypeReviewFile{ version: review_prototype_version, entries: book.entries }).bytes()
	parts['layout.json'] = json2.encode(book.layout).bytes()
	parts['macros.json'] = json2.encode(book.macros).bytes()
	mut hashes := map[string]string{}
	mut size := 0
	for name, data in parts {
		size += data.len
		if data.len > max_remote_image_bytes || size > native_max || parts.len > 516 {
			return error('原生文档超出大小或资源数量限制')
		}
		hashes[name] = sha256.sum(data).hex()
	}
	parts['manifest.json'] = json2.encode(NativeManifest{book.history_id,book.round_id, 'MarkDocX', 1, hashes}).bytes()
	mut zip := szip.create_bytes(.best_speed)!
	defer { zip.close() }
	for name, data in parts {
		zip.open_entry(name)!
		zip.write_entry(data)!
		zip.close_entry()
	}
	bytes := zip.to_bytes()!
	if bytes.len > native_max { return error('原生文档超过 96 MB') }
	return bytes
}

fn native_decode(bytes []u8) !NativeBook {
	if bytes.len > native_max { return error('原生文档超过 96 MB') }
	mut z := szip.open_bytes_with_limits(bytes,
		max_entries:    517
		max_total_size: native_max + 131072
		max_entry_size: max_remote_image_bytes
		max_ratio:      1050
		max_name_size:  128
	)!
	defer { z.close() }
	mut parts := map[string][]u8{}
	for i in 0 .. z.total()! {
		z.open_entry_by_index(i)!
		name := z.name()
		if name in parts || (name !in ['manifest.json', 'reviews.json', 'document.md', 'layout.json',
			'macros.json'] && !native_resource(name)) {
			return error('原生文档成员无效或重复')
		}
		parts[name] = z.read_entry_bytes()!
		z.close_entry()
	}
	manifest := json2.decode[NativeManifest](parts['manifest.json'].bytestr(), strict: true)!
	if manifest.version != 1 || manifest.format != 'MarkDocX' || manifest.hashes.len + 1 != parts.len {
		return error('不支持的原生文档版本或清单')
	}
	mut book := NativeBook{history_id:manifest.history_id,round_id:manifest.round_id}
	for name, data in parts {
		if name == 'manifest.json' { continue }
		if sha256.sum(data).hex() != manifest.hashes[name] {
			return error('文件校验失败：' + name)
		}
		if native_resource(name) {
			if native_asset(data)! != name { return error('图片校验失败') }
			book.assets[name] = data
		}
	}
	if 'document.md' !in parts || parts['document.md'].len > desktop_document_bytes {
		return error('正文缺失或过大')
	}
	book.text = vmarkdown.decode_markdown_bytes(parts['document.md'], 'utf-8')!.text
	book.layout = json2.decode[NativeLayout](parts['layout.json'].bytestr(), strict: true)!
	if book.layout.paper != '' { json2.decode[SheetOptions](book.layout.paper)! }
	reviews := json2.decode[PrototypeReviewFile](parts['reviews.json'].bytestr(), strict: true)!
	if reviews.version != review_prototype_version || reviews.entries.any(it.state == .applying) {
		return error(tr(.review_conflict))
	}
	book.entries = reviews.entries
	book.macros = json2.decode[[]PersonalMacro](parts['macros.json'].bytestr(), strict: true)!
	if book.macros.len > 128 { return error('宏数量超限') }
	for item in book.macros {
		if item.name.trim_space() == '' || item.name.len > 512 { return error('无效宏名称') }
		item.plan.body()!
	}
	return book
}

fn native_read(path string) !([]u8, NativeBook) {
	if os.file_size(path) > native_max { return error('原生文档超过 96 MB') }
	raw := os.read_bytes(path)!
	return raw, native_decode(raw)!
}

fn (book NativeBook) snapshot() ReviewSnapshot {
	return ReviewSnapshot{ token: review_digest(json2.encode(book.entries)), entries: book.entries }
}

fn (book NativeBook) publish(path string, raw []u8) ! {
	bytes := book.encode()!
	native_decode(bytes)!
	vmarkdown.replace_file_bytes_if_unchanged(path, raw, bytes)!
}

fn native_review_write(path string, snapshot ReviewSnapshot, entries []ReviewEntry) ! {
	raw, mut book := native_read(path)!
	if book.snapshot().token != snapshot.token { return error(tr(.review_changed)) }
	book.entries = entries
	book.publish(path, raw)!
}

fn native_store_text(path string, original string, text string, layout ?NativeLayout, review ?ReviewSnapshot, baseline ...NativeLayout) ! {
	raw, mut book := native_read(path)!
	if book.text != original { return error(tr(.review_changed)) }
	if state := review {
		if book.snapshot().token != state.token { return error(tr(.review_changed)) }
		book.entries = state.entries
	}
	if settings := layout {
		if baseline.len > 0 && baseline[0] != book.layout { return error(tr(.review_changed)) }
		book.layout = settings
	}
	book.text = text
	book.collect_assets(path)!
	book.publish(path, raw)!
}

fn (mut book NativeBook) collect_assets(path string) ! {
	preview := build_preview(book.text)!
	for url in preview.image_urls {
		if url in book.assets { continue }
		file := native_cache(path, url) or { return error('请使用插入图片或拖放加入本地图片：' + url) }
		data := native_asset_bytes(file)!
		if native_asset(data)! != url { return error('图片校验失败') }
		book.assets[url] = data
	}
}

fn (mut app Desktop) native_load() ! {
	_, book := native_read(app.path)!
	if book.text != app.original.text { return error(tr(.review_changed)) }
	for name, data in book.assets { cache_native_asset(app.path, name, data)! }
	for url in app.preview.image_urls {
		if url !in book.assets && app.source == app.original.text {
			return error('原生文档缺少图片：' + url)
		}
	}
	app.history_key = book.history_id
	app.native_round = book.round_id
	app.paper_options = book.layout.paper
	app.paged = book.layout.paged
	app.native_layout = book.layout
	app.native_macros = book.macros
}

fn (app &Desktop) package_layout() NativeLayout {
	return NativeLayout{app.paper_options, app.paged}
}

fn (mut app Desktop) store_native_layout() ! {
	if !native_path(app.path) || app.read_only || app.package_layout() == app.native_layout {
		return
	}
	raw, mut book := native_read(app.path)!
	if book.text != app.original.text || book.layout != app.native_layout {
		return error(tr(.review_changed))
	}
	book.layout = app.package_layout()
	book.publish(app.path, raw)!
	app.native_layout = book.layout
}

fn native_image_edits(src string, urls map[string]string) ![]VisualChange {
	mut edits := []VisualChange{}
	doc := doc_ast(src)!
	empty := macro_empty_images(src, doc)
	for visit in doc.find_all(.image) {
		url := (visit.node as vmarkdown.ImageNode).url
		name := urls[url] or { return error('无法打包图片：' + url) }
		end := if visit.span.is_valid() {
			visit.span.end
		} else {
			(empty[visit.path] or { return error('无法定位图片') }) + 2
		}
		if end >= src.len || !src[end..].starts_with('](') {
			return error('请将引用式图片改为行内图片后再打包')
		}
		start := end + 2 + src[end + 2..].len - src[end + 2..].trim_left(' \t<').len
		if !src[start..].starts_with(url) { return error('请检查图片路径：' + url) }
		edits << VisualChange{start, start + url.len, name}
	}
	for obj in local_objects(src)! {
		if obj.kind != 'image' || obj.marker == '![' { continue }
		name := urls[obj.url] or { return error('无法打包图片：' + obj.url) }
		line := src[obj.start..obj.end]
		raw := image_attr(obj.url)
		mut at := -1
		for quote in ['"', "'"] {
			key := 'src=' + quote
			if i := line.index(key + raw + quote) {
				at = obj.start + i + key.len
				break
			}
		}
		if at < 0 { return error('无法定位图片地址') }
		edits << VisualChange{at, at + raw.len, name}
	}
	return edits
}

fn package_native(src string, path string, layout NativeLayout, entries []ReviewEntry, macros []PersonalMacro) !NativeBook {
	mut book := NativeBook{ text: src, layout: layout, entries: entries.clone(), macros: macros }
	mut urls := map[string]string{}
	mut total := 0
	for url in build_preview(src)!.image_urls {
		if remote_image_url(url) { return error('请先将远程图片保存到本地再打包') }
		file := local_image_path(url, path) or { return error('无法定位图片：' + url) }
		data := native_asset_bytes(file)!
		name := native_asset(data)!
		if name !in book.assets { total += data.len }
		if total > native_max || book.assets.len >= 512 { return error('图片总量超限') }
		book.assets[name] = data
		urls[url] = name
	}
	if urls.len > 0 && !native_path(path) {
		edits := native_image_edits(src, urls)!
		updated, _ := structure_edits(src, 0, edits)!
		book.text = updated
		for mut entry in book.entries {
			r := entry.anchor.locate(src) or {
				if entry.state == .pending { return error(tr(.review_unlocated)) }
				continue
			}
			mut shift := 0
			for edit in edits {
				if edit.end <= r.start {
					shift += edit.text.len - (edit.end - edit.start)
				} else if edit.start < r.end {
					return error('请先处理与图片地址重叠的审阅项')
				}
			}
			entry = ReviewEntry{ ...entry, anchor: make_review_anchor(updated, ui.TextViewRange{ start: r.start + shift, end: r.end + shift })! }
		}
	}
	for url in build_preview(book.text)!.image_urls {
		if url !in book.assets { return error('图片未能转换为包内路径：' + url) }
	}
	return book
}
