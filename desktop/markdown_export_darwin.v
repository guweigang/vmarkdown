module main

import compress.szip
import os
import json2
import vmarkdown

struct MarkdownCopy {
mut:
	text     string
	assets   map[string][]u8
	markers  int
	formulas int
	merges   int
}

// Remove only parsed product comments. Never strip examples inside code.
fn (mut copy MarkdownCopy) standardize() ! {
	ast := doc_ast(copy.text)!
	mut changes := []VisualChange{}
	for kind in [vmarkdown.AstNodeKind.raw_html_block, vmarkdown.AstNodeKind.raw_html_inline] {
		for v in ast.find_all(kind) {
			if !v.span.is_valid() { continue }
			at := v.span.start
			raw := copy.text[at..v.span.end].trim_right(' \t\r\n')
			if !raw.starts_with('<!-- vmd-') && raw != page_break_marker { continue }
			close := raw.index('-->') or { continue }
			tag := raw[..close + 3]
			if tag.starts_with(grid_prefix) {
				value := layout_payload(tag, grid_prefix) or { return error('表格属性损坏') }
				spec := json2.decode[GridSpec](value, strict: true)!
				copy.formulas += spec.formulas.len
				copy.merges += spec.spans.len
			}
			changes << VisualChange{at, at + tag.len, ''}
		}
	}
	copy.markers = changes.len
	copy.text, _ = structure_edits(copy.text, 0, changes)!
}

fn markdown_copy(book NativeBook, proposed bool, enhanced bool) !MarkdownCopy {
	mut copy := MarkdownCopy{ text: book.text }
	if proposed {
		mut edits := []VisualChange{}
		for e in book.entries {
			if e.kind != .replacement || e.state != .pending { continue }
			r := e.anchor.locate(book.text) or { return error(tr(.review_unlocated)) }
			if edits.any(it.start == r.start) { return error(tr(.review_conflict)) }
			edits << VisualChange{r.start, r.end, e.replacement}
		}
		copy.text, _ = structure_edits(book.text, 0, edits)!
	}
	if !enhanced { copy.standardize()! }
	for url in build_preview(copy.text)!.image_urls {
		data := book.assets[url] or { return error('缺少图片 / Missing image: ' + url) }
		if native_asset(data)! != url { return error('图片校验失败') }
		copy.assets[url] = data
	}
	return copy
}

fn (copy MarkdownCopy) write_new(dest string, archive bool) ! {
	if os.exists(dest) || os.is_link(dest) { return error(tr(.review_conflict)) }
	if archive {
		mut zip := szip.create_bytes(.best_speed)!
		defer { zip.close() }
		zip.open_entry('document.md')!
		zip.write_entry(copy.text.bytes())!
		zip.close_entry()
		for name, data in copy.assets {
			zip.open_entry(name)!
			zip.write_entry(data)!
			zip.close_entry()
		}
		create_new_desktop_document(dest, zip.to_bytes()!.bytestr())!
		return
	}
	// A Markdown file automatically loads reviews by basename on open.
	sidecar := dest + review_sidecar_suffix
	if os.exists(sidecar) || os.is_link(sidecar) {
		return error('目标位置已有同名审阅记录，请为副本选择新名称。 / Existing review records found. Choose another name for the copy.')
	}
	if copy.assets.len == 0 {
		create_new_desktop_document(dest, copy.text)!
		return
	}
	folder := 'assets-' + review_digest(os.file_name(dest))[..12]
	dir := os.join_path(os.dir(dest), folder)
	mut urls := map[string]string{}
	for name, _ in copy.assets { urls[name] = folder + '/' + name[7..] }
	body, _ := structure_edits(copy.text, 0, native_image_edits(copy.text, urls)!)!
	if os.exists(dir) || os.is_link(dir) {
		return error('图片目录已存在，请换一个文件名 / Image directory already exists')
	}
	os.mkdir(dir, mode: 0o700)!
	mut written := []string{}
	mut complete := false
	defer {
		if !complete {
			for file in written { os.rm(file) or {} }
			os.rmdir(dir) or {}
		}
	}
	for name, data in copy.assets {
		file := os.join_path(dir, name[7..])
		vmarkdown.create_file_exclusive(file, data)!
		written << file
	}
	create_new_desktop_document(dest, body)!
	complete = true
}

fn C.mdx_export_choice(&char, &char, bool, bool) &char
fn C.mdx_hint_disabled() bool
fn C.mdx_hide_hint()

struct MarkdownChoice {
	path     string
	mode     int
	proposed bool
}

fn (mut window DesktopWindow) export_markdown() ! {
	mut app := window.current()
	if !native_path(app.path) || app.review.tracking || app.review.draft != none || visual_has_marked_text() {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	if app.visual.pending_lines > 0 { return error(tr(.review_save_first)) }
	path, id, src := app.path, app.id, app.source
	raw, mut book := native_read(path)!
	if book.text != app.original.text || book.entries.any(it.state == .applying) {
		return error(tr(.review_changed))
	}
	book.text = src
	book.collect_assets(path)!
	base := markdown_copy(book, false, false)!
	pending := book.entries.filter(it.kind == .replacement && it.state == .pending).len
	comments := book.entries.filter(it.kind == .comment).len
	zh := window.preferences.chinese()
	images := if base.assets.len == 0 { '' } else if zh {
		'移动 .md 时请一并携带同目录的 assets-… 图片文件夹，或选择 ZIP。'
	} else {
		'Move the assets-… folder with the .md file or choose ZIP. '
	}
	info := if zh {
		'当前稿含 ${base.assets.len} 张图片、${comments} 条批注、${pending} 条待处理修订、${book.macros.len} 个宏。\n\n${images}页面设置、批注、修订记录和宏不导出。标准版与 ZIP 移除 ${base.markers} 处排版或域标记，${base.formulas} 个公式只留显示值，${base.merges} 组合并单元格失去合并效果。增强版保留扩展标记。原文稿不变。'
	} else {
		'Current draft: ${base.assets.len} images, ${comments} comments, ${pending} pending changes, ${book.macros.len} macros.\n\n${images}Page settings, comments, review history and macros omitted. Standard and ZIP remove ${base.markers} layout or field markers, flatten ${base.formulas} formulas and lose ${base.merges} merges. Enhanced retains extension markers. Original unchanged.'
	}
	choice := C.mdx_export_choice(app.title().all_before_last('.').str, info.str, pending > 0, zh)
	if isnil(choice) { return }
	answer := json2.decode[MarkdownChoice](unsafe { cstring_to_vstring(choice) })!
	if window.current().id != id || app.source != src || app.path != path || os.read_bytes(path)! != raw {
		return error(tr(.review_changed))
	}
	ext := if answer.mode == 2 { '.zip' } else { '.md' }
	dest := if answer.path.to_lower().ends_with(ext) { answer.path } else { answer.path + ext }
	if os.exists(dest) || os.is_link(dest) || window.documents.any(it.path == dest) {
        return error(if zh {'目标文件已存在。未覆盖任何文件，请为副本选择新名称。'}else{'File already exists. Nothing was overwritten. Choose a new name for the copy.'})
    }
	copy := if answer.proposed || answer.mode == 1 {
		markdown_copy(book, answer.proposed, answer.mode == 1)!
	} else {
		base
	}
	copy.write_new(dest, answer.mode == 2)!
}
