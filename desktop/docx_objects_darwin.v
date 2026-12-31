module main

import os
import crypto.sha256
import voffice
import vmarkdown
import ui

fn C.mdx_object_thumb(&u8, int) &char

fn object_thumb(bytes []u8) string {
	return unsafe { cstring_to_vstring(C.mdx_object_thumb(bytes.data, bytes.len)) }
}

struct WordObject {
	bookmark string
	codes    []string
	pattern  string
	text     string
	image    string
}

fn (o WordObject) caption() ?string {
	if o.codes.len != 1 || !o.codes[0].trim_space().starts_with('SEQ ') || !o.text.contains('　') || o.text.contains('\x01') {
		return none
	}
	return o.text.all_after_first('　')
}

// Word can flatten SEQ to its displayed result when updating linked
// fields. Only trust a unique original bookmark and the same full prefix.
fn (o WordObject) returned_caption(prior WordObject) ?string {
	if o.codes.len > 0 { return o.caption() }
	if o.bookmark == '' || o.bookmark != prior.bookmark || o.text.contains('\x01') { return none }
	prior.caption() or { return none }
	prefix := prior.text.all_before('　') + '　'
	if !o.text.starts_with(prefix) { return none }
	return o.text[prefix.len..]
}

fn (mut plan ReturnPlan) object_edit(point DecisionPoint, start int, end int, replacement string, item ReturnItem) ! {
	for entry in point.entries {
		if entry.state != .pending { continue }
		if entry.anchor.start < end && entry.anchor.start + entry.anchor.exact.len >= start {
			plan.skipped++
			return
		}
	}
	anchor := make_review_anchor(point.text, ui.TextViewRange{ start: start, end: end })!
	edit := ReviewEntry{ id: 'object-${start}', kind: .replacement, author: 'Word', anchor: anchor, replacement: replacement }
	plan.items << ReturnItem{ ...item, object: true, line: point.text[..start].count('\n') + 1, entry: edit }
}

fn (mut plan ReturnPlan) returned_picture(point DecisionPoint, obj LocalObject, path string, report WordImport, previous string, incoming string, original_thumb string, label string) ! {
	name := incoming.trim_string_left('assets/')
	if previous == incoming || previous == '' || incoming == '' || name !in report.assets { return }
	mut w := WordDocument{ path: path }
	pic := w.embed(obj) or {
		plan.skipped++
		return
	}
	digest := sha256.sum(w.images[pic.resource]).hex()
	if name.starts_with(digest + '.') { return }
	current := local_image_path(obj.url, path) or { return }
	raw := point.text[obj.start..obj.end]
	changed := LocalObject{ ...obj, start: 0, end: raw.len }.replace_in(raw, ObjectChange{ body: obj.body, width: obj.width, height: obj.height, center: obj.center, wrap: obj.wrap, ratio_free: obj.ratio_free, url: incoming })!
	plan.object_edit(point, obj.start, obj.end, changed, ReturnItem{
		pictures:   [original_thumb, object_thumb(w.images[pic.resource]),
			object_thumb(report.assets[name])]
		label:      label
		asset:      name
		local_file: current
		local_hash: digest
		base:       '  ' + os.base(previous).limit(12)
		local:      '  ' + os.base(obj.url).limit(30) + ' · ' + digest[..12]
		remote:     '  ' + name[..12] + os.file_ext(name)
		conflict:   !os.base(previous).starts_with(digest + '.')
	})!
}

fn (plan ReturnPlan) publish_images(report WordImport, choices []int, path string) ! {
	root := os.real_path(os.dir(path))
	dir := os.join_path(root, 'assets')
	for i, item in plan.items {
		if item.asset == '' || choices[i] != 1 { continue }
		name := item.asset
		bytes := report.assets[name] or { return error('Missing Word image') }
		ext := voffice.image_extension(bytes) or { return error('Invalid Word image') }
		if name != sha256.sum(bytes).hex() + '.' + ext || bytes.len > 16 * 1024 * 1024 {
			return error('无效或过大的图片 / Invalid or oversized image')
		}
		if !os.real_path(item.local_file).starts_with(root + '/') || os.file_size(item.local_file) > 16 * 1024 * 1024 || sha256.sum(os.read_bytes(item.local_file)!).hex() != item.local_hash {
			return error(tr(.review_changed))
		}
		if !os.exists(dir) { os.mkdir(dir)! }
		if os.is_link(dir) || !os.is_dir(dir) || os.real_path(dir) != dir {
			return error('无效的图片目录 / Invalid assets directory')
		}
		dest := os.join_path(dir, name)
		if !os.exists(dest) && !os.is_link(dest) {
			create_new_desktop_document(dest, bytes.bytestr())!
		}
		if os.is_link(dest) || !os.is_file(dest) || os.file_size(dest) != u64(bytes.len) || os.read_bytes(dest)! != bytes {
			return error('图片文件冲突 / Image file conflict')
		}
	}
}

// A standalone picture has no Word bookmark. Require the same unique
// nonempty alternative text in each version; never infer identity by order.
fn unique_return_images(text string) !map[string]LocalObject {
	mut found := map[string]LocalObject{}
	for obj in local_objects(text)! {
		if obj.kind != 'image' || obj.body.trim_space() == '' { continue }
		found[obj.body] = if obj.body in found { LocalObject{} } else { obj }
	}
	return found
}

fn (mut plan ReturnPlan) standalone_images(base ReturnBase, point DecisionPoint, report WordImport, path string, zh bool, mut managed map[string]bool) ! {
	if path == '' || report.assets.len == 0 || !base.word.contains('<img ') { return }
	before := unique_return_images(base.source)!
	old := unique_return_images(base.word)!
	current := unique_return_images(point.text)!
	incoming := unique_return_images(report.source)!
	for alt, pic in old {
		source := before[alt] or { continue }
		local := current[alt] or { continue }
		remote := incoming[alt] or { continue }
		if pic.kind == '' || source.kind == '' || local.kind == '' || remote.kind == '' || pic.url == remote.url {
			continue
		}
		if image_caption(base.source, source.end) != none || image_caption(point.text, local.end) != none {
			continue
		}
		managed[base.word[pic.start..pic.end]] = true
		managed[report.source[remote.start..remote.end]] = true
		plan.returned_picture(point, local, path, report, pic.url, remote.url, base.thumbs[os.base(pic.url)], if zh {
			'换图 · ' + alt
		} else {
			'Image · ' + alt
		})!
	}
}

fn (mut plan ReturnPlan) compare_objects(base ReturnBase, point DecisionPoint, report WordImport, path string, zh bool) !map[string]bool {
	mut managed := map[string]bool{}
	plan.standalone_images(base, point, report, path, zh, mut managed)!
	if base.objects.len == 0 { return managed }
	for group in [base.objects, report.objects] {
		for o in group {
			if o.codes.len == 0 { continue }
			managed[o.text] = true
			if o.image != '' { managed[o.image] = true }
		}
	}
	for input in [base.word, report.source] {
		for row in return_lines(input) {
			if img := editable_image(row.text, 0) {
				if img.url in managed { managed[row.text] = true }
			}
		}
	}
	source, _ := refresh_fields(base.source, 0, '', zh)!
	exported := doc_index(source, doc_ast(source)!)!
	local := doc_index(point.text, doc_ast(point.text)!)!
	mut targets := map[string]DocTarget{}
	mut images := map[string]LocalObject{}
	for t in local.targets { if t.id != '' { targets[t.id] = t } }
	for obj in local_objects(point.text)! {
		if obj.kind != 'image' { continue }
		if cap := image_caption(point.text, obj.end) { images[cap.marker.id] = obj }
	}
	mut bookmarks := map[string]WordObject{}
	for o in report.objects {
		if o.bookmark == '' { continue }
		bookmarks[o.bookmark] = if o.bookmark in bookmarks { WordObject{} } else { o }
	}
	mut ids := map[string]string{}
	for i, t in exported.targets {
		if t.id == '' { continue }
		key := 'MDX${i + 1}'
		if bookmarks[key].bookmark == '' { continue }
		ids[key] = t.id
	}
	for prior in base.objects {
		title := prior.caption() or { continue }
		id := ids[prior.bookmark] or {
			plan.skipped++
			continue
		}
		t := targets[id] or {
			plan.skipped++
			continue
		}
		if t.kind !in ['fig', 'table', 'eq'] { continue }
		obj := bookmarks[prior.bookmark] or { continue }
		next := obj.returned_caption(prior) or {
			plan.skipped++
			continue
		}
		managed[obj.text] = true
		prefix := doc_prefix(t.kind, t.number)
		if prior.image != '' && prior.image != obj.image {
			if id in images && obj.image != '' {
				plan.returned_picture(point, images[id], path, report, prior.image, obj.image, base.thumbs[os.base(prior.image)], if zh {
					'换图 · ' + prefix + t.title
				} else {
					'Image · ' + t.title
				})!
			} else {
				plan.skipped++
			}
		}
		if next == title { continue }
		start := t.line + prefix.len
		end := visual_table_line_end(point.text, t.line)
		current := point.text[start..end]
		if current == next { continue }
		if next.trim_space() == '' || !return_plain(next) {
			plan.skipped++
			continue
		}
		plan.object_edit(point, start, end, next, ReturnItem{
			label:    if zh { '题注 · ' + prefix } else { 'Caption · ' + prefix }
			base:     title
			local:    current
			remote:   next
			conflict: current != title
		})!
	}
	plan.compare_references(base, point, report, ids, targets, zh)!
	return managed
}

struct ReturnLink {
	start int
	end   int
	id    string
	page  bool
}

fn return_link_rows(text string) !map[string][]ReturnLink {
	mut rows := map[int][]ReturnLink{}
	ast := doc_ast(text)!
	for v in ast.find_all(.link) {
		link := v.node as vmarkdown.LinkNode
		page := link.url.starts_with(page_link)
		if !v.span.is_valid() || (!page && !link.url.starts_with(field_link)) { continue }
		start := v.span.start - 1
		if start < 0 || text[start] != `[` { continue }
		close := '](' + link.url + ')'
		if !text[v.span.end..].starts_with(close) { continue }
		id := link.url[(if page { page_link.len } else { field_link.len })..]
		rows[markdown_line_start(text, start)] << ReturnLink{start, v.span.end + close.len, id, page}
	}
	mut out := map[string][]ReturnLink{}
	for line, links in rows {
		mut at := line
		mut pattern := ''
		end := visual_table_line_end(text, line)
		if links.last().end > end { continue }
		for l in links {
			pattern += text[at..l.start] + '\ufffc'
			at = l.end
		}
		pattern += text[at..end]
		pattern = pattern.fields().join('')
		if pattern in out { out[pattern] = []ReturnLink{} } else { out[pattern] = links.clone() }
	}
	return out
}

fn (mut plan ReturnPlan) compare_references(base ReturnBase, point DecisionPoint, report WordImport, ids map[string]string, targets map[string]DocTarget, zh bool) ! {
	if !base.source.contains(field_link) && !base.source.contains(page_link) { return }
	local := return_link_rows(point.text)!
	mut counts := map[string]int{}
	mut incoming := map[string]WordObject{}
	for o in base.objects { counts[o.pattern]++ }
	for o in report.objects {
		incoming[o.pattern] = if o.pattern in incoming { WordObject{} } else { o }
	}
	for old in base.objects {
		if old.codes.len == 0 || !old.codes.any(it.contains('REF MDX')) { continue }
		obj := incoming[old.pattern]
		if obj.codes.len == 0 || counts[old.pattern] != 1 {
			plan.skipped++
			continue
		}
		if obj.codes.len != old.codes.len || obj.text.contains('\x01') {
			plan.skipped++
			continue
		}
		for i, code in obj.codes {
			a, b := old.codes[i].fields(), code.fields()
			if a == b { continue }
			if a.len < 2 || b.len < 2 || a[0] != b[0] || a[0] !in ['REF', 'PAGEREF'] || a[2..] != b[2..] || local[old.pattern].len != obj.codes.len {
				plan.skipped++
				continue
			}
			from := ids[a[1]] or {
				plan.skipped++
				continue
			}
			dest := ids[b[1]] or {
				plan.skipped++
				continue
			}
			link := local[old.pattern][i]
			if from == dest || link.id == dest { continue }
			if link.page != (b[0] == 'PAGEREF') || dest !in targets || from !in targets || link.id !in targets {
				plan.skipped++
				continue
			}
			t := targets[dest]
			label := if t.level > 0 {
				doc_prefix(t.kind, t.number) + t.title
			} else {
				doc_prefix(t.kind, t.number).trim_right('　')
			}
			value := if link.page {
				'[PAGE](' + page_link + dest + ')'
			} else {
				doc_link(label, dest)
			}
			plan.object_edit(point, link.start, link.end, value, ReturnItem{
				label:    if link.page {
					if zh { '页码引用' } else { 'Page reference' }
				} else {
					if zh { '交叉引用' } else { 'Reference' }
				}
				base:     targets[from].title
				local:    targets[link.id].title
				remote:   t.title
				conflict: link.id != from
			})!
		}
	}
}

// Regenerate only the automatic directory. Other manual text and review
// anchors outside it must survive the refresh.
fn refresh_return_objects(point DecisionPoint, zh bool) !DecisionPoint {
	idx := doc_index(point.text, doc_ast(point.text)!)!
	toc := idx.toc or { return point }
	stop := idx.markers.filter(it.kind == 'stop' && it.id == 'toc')[0] or { return error('Missing directory end') }
	fresh, _ := refresh_fields(point.text, 0, '', zh)!
	next := doc_index(fresh, doc_ast(fresh)!)!
	begin := next.toc or { return error('Missing directory') }
	last := next.markers.filter(it.kind == 'stop' && it.id == 'toc')[0] or { return error('Missing directory end') }
	value := fresh[begin.start..last.end]
	if value == point.text[toc.start..stop.end] { return point }
	anchor := make_review_anchor(point.text, ui.TextViewRange{ start: toc.start, end: stop.end })!
	change := ReviewEntry{ id: 'word-directory', kind: .replacement, anchor: anchor, replacement: value }
	mut entries := point.entries.clone()
	entries << change
	result := DecisionPoint{ text: point.text, entries: entries }.decide([change.id], true)!
	return DecisionPoint{ text: result.text, entries: result.entries[..point.entries.len].clone() }
}
