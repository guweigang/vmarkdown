module main

import os
import rand
import json2
import ui

fn C.mdx_backup_directory(&char) &char
fn C.mdx_confirm_versions(&char) int

struct ReviewBackup {
	version int
	doc     string
	body    string
	events  string
}

fn transfer_stamp(rows []VersionEvent) string {
	mut keys := rows.map(review_digest(json2.encode(it)))
	keys.sort()
	return review_digest(keys.join(''))
}

fn transfer_copy(src string, dest string, doc string, rows []VersionEvent) ! {
	if doc == '' || rows.len == 0 || os.is_link(src) || rows.len > 10000 {
		return error('审阅历史缺失或无效')
	}
	os.mkdir(dest, mode: 0o700)!
	mut copied := map[string]bool{}
	mut shares := map[string]bool{}
	mut size := u64(0)
	for e in rows {
		if e.kind == '分享' {
			if shares[e.round_id] { return error('存在重复分享轮次') }
			shares[e.round_id] = true
		}
		if !copied[e.digest] {
			file := version_file(src, e.digest)!
			size += os.file_size(file)
			if size > u64(2) * 1024 * 1024 * 1024 || os.file_size(file) > native_max || os.is_link(file) || !os.is_file(file) {
				return error('快照不可用或项目超过 2 GB')
			}
			data := os.read_bytes(file)!
			if version_digest(data) != e.digest { return error('历史快照校验失败') }
			create_new_desktop_document(version_file(dest, e.digest)!, data.bytestr())!
			copied[e.digest] = true
		}
		book := version_read(dest, e)!
		if e.kind in ['分享', '回传'] {
			if e.kind == '回传' && version_key(book) != e.source {
				return error('回传版本与原记录不一致')
			}
		} else if book.history_id != doc {
			return error('历史快照与原稿不匹配')
		}
		create_new_desktop_document(os.join_path(dest, rand.uuid_v4() + '.json'), json2.encode(e))!
	}
	if rows.any(!shares[it.round_id]) {
		return error('缺少分享基线，无法迁移该历史库。')
	}
	if transfer_stamp(version_events(src)!) != transfer_stamp(rows) {
		return error(tr(.review_changed))
	}
}

fn transfer_project(path string, raw []u8, dir string, dest string) ! {
	book := native_decode(raw)!
	rows := version_events(dir)!
	tmp := os.join_path(os.dir(dest), '.mdx-' + rand.uuid_v4())
	os.mkdir(tmp, mode: 0o700)!
	defer { os.rmdir_all(tmp) or {} }
	transfer_copy(dir, os.join_path(tmp, 'History'), book.history_id, rows)!
	create_new_desktop_document(os.join_path(tmp, os.file_name(path)), raw.bytestr())!
	manifest := ReviewBackup{1, book.history_id, version_digest(raw), transfer_stamp(rows)}
	create_new_desktop_document(os.join_path(tmp, 'MarkDocX-project.json'), json2.encode(manifest))!
	if os.file_size(path) > native_max || os.read_bytes(path)! != raw {
		return error(tr(.review_changed))
	}
	if C.vmd_publish_new_document(tmp.str, dest.str) != 0 {
		return error('无法创建备份，请换一个新名称。')
	}
}

fn transfer_attach(src string, dest string, doc string, rows []VersionEvent) ! {
	os.mkdir_all(os.dir(dest), mode: 0o700)!
	tmp := os.join_path(os.dir(dest), '.mdx-' + rand.uuid_v4())
	defer { os.rmdir_all(tmp) or {} }
	transfer_copy(src, tmp, doc, rows)!
	if C.vmd_publish_new_document(tmp.str, dest.str) != 0 {
		return error('此位置已有历史，未覆盖任何记录。')
	}
}

// Resolve only on explicit review actions. Never link histories on ordinary open.
fn find_project_history(path string, doc string) !bool {
	dest := version_home(path, doc)
	if doc == '' || os.exists(dest) { return true }
	root := os.dir(os.dir(dest))
	mut sources := []string{}
	mut labels := []string{}
	mut manifest := ReviewBackup{}
	adjacent := os.join_path(os.dir(path), 'History')
	meta := os.join_path(os.dir(path), 'MarkDocX-project.json')
	if os.is_file(meta) && !os.is_link(meta) && os.file_size(meta) < 4096 {
		manifest = json2.decode[ReviewBackup](os.read_file(meta)!, strict: true)!
		if manifest.doc == doc {
			if manifest.version != 1 || !os.is_dir(adjacent) || os.is_link(adjacent) {
				return error('项目备份不完整')
			}
			sources << adjacent
			labels << '随原稿迁移的备份'
		}
	}
	if os.is_dir(root) {
		for key in os.ls(root)! {
			parent := os.join_path(root, key)
			if key.len != 64 || os.is_link(parent) { continue }
			src := os.join_path(parent, review_digest(doc))
			if os.is_dir(src) && !os.is_link(src) && src != dest {
				sources << src
				labels << '本机历史'
			}
		}
	}
	if sources.len == 0 { return true }
	mut options := []string{}
	mut sets := [][]VersionEvent{}
	for i, src in sources {
		rows := version_events(src)!
		if rows.len == 0 { return error('未找到完整的历史记录') }
		if src == adjacent && transfer_stamp(rows) != manifest.events {
			return error('备份清单与历史不一致，未导入。')
		}
		options << labels[i] + ' · ' + rows.len.str() + ' 条 · ' + version_title(rows[0])
		sets << rows
	}
	idx := C.mdx_confirm_versions(json2.encode(options).str)
	if idx < 0 || idx >= sources.len { return false }
	_, current := native_read(path)!
	if current.history_id != doc { return error(tr(.review_changed)) }
	transfer_attach(sources[idx], dest, doc, sets[idx])!
	return true
}

fn (mut window DesktopWindow) backup_project() ! {
	mut app := window.current()
	if !native_path(app.path) || visual_has_marked_text() || app.review.draft != none || app.review.tracking || app.visual.pending_lines > 0 {
		return error(tr(.review_save_first))
	}
	app.capture_view()
	if app.dirty() { return error(tr(.review_save_first)) }
	path, id := app.path, app.id
	raw, current := native_read(path)!
	if current.text != app.source || current.layout != app.package_layout() || current.entries != app.review.entries {
		return error(tr(.review_changed))
	}
	if !find_project_history(path, current.history_id)! { return }
	dir := version_home(path, current.history_id)
	if current.history_id == '' || !os.exists(dir) {
		return error('还没有分享历史。直接备份当前 .mdocx 文件即可。')
	}
	name := os.file_name(path).all_before_last('.') + '-审阅备份'
	ptr := C.mdx_backup_directory(name.str)
	if isnil(ptr) { return }
	dest := unsafe { cstring_to_vstring(ptr) }
	if window.current().id != id || app.dirty() || app.path != path || app.source != current.text {
		return error(tr(.review_changed))
	}
	transfer_project(path, raw, dir, dest)!
	ui.alert('备份完成', '请将整个文件夹复制到新电脑，打开其中的原稿并选择「文件 → 分享与审阅 → 比较与恢复版本」。\n' + dest)
}
