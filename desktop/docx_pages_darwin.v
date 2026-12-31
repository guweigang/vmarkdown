module main

import macos
import os
import rand
import voffice

#include "@VMODROOT/desktop/docx_pages_darwin.h"

fn C.vmd_word_available() bool
fn C.vmd_word_cleanup(&char, &char, &char) bool
fn C.vmd_word_now() f64
fn C.vmd_word_pages(&char, &char, &char, bool, f64) &char

fn word_export_choice(title string, info string, can_check bool, zh bool) ?bool {
	direct := if zh { '直接导出…' } else { 'Export Directly…' }
	if !can_check || !C.vmd_word_available() {
		if !confirm_destructive(title, info, direct) { return none }
		return false
	}
	note := if zh {
		'用 Word 校准会在本机只读打开临时副本，按实际分页写入目录和引用。首次使用可能需要允许自动化。'
	} else {
		'Check pages in Word by opening a temporary read-only copy locally. macOS may ask for automation access.'
	}
	alert := confirmation_alert(title, info + '\n\n' + note)
	defer { macos.release(alert) }
	for label in [
		if zh { '用 Word 校准并导出…' } else { 'Check in Word and Export…' },
		direct,
		tr(.cancel),
	] {
		macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(label))
	}
	return match macos.msg_i64(alert, 'runModal') {
		1000 { true }
		1001 { false }
		else { none }
	}
}

fn word_apply_pages(doc voffice.Document, pages []string) !voffice.Document {
	mut blocks := doc.blocks.clone()
	mut style := doc.page.initial.roman
	mut index := 0
	for i, block in blocks {
		if block.kind == .section { style = block.layout.roman }
		if block.bookmark == 0 { continue }
		raw := pages[index] or { return error('Missing Word page') }
		if raw.int() < 1 || raw.int().str() != raw { return error('Invalid Word page') }
		blocks[i] = voffice.Block{ ...block, page_label: page_number_text(raw.int(), style) }
		index++
	}
	if index != pages.len { return error('Unexpected Word page count') }
	return voffice.Document{ ...doc, blocks: blocks }
}

// A pending job contains only an empty lock file. Reconstruct the path from
// the generated directory name, never from a path supplied by a document.
fn word_jobs_root() string {
	// V's macOS os.temp_dir() is shared /tmp. Keep jobs in the per-user
	// location, and canonicalize /var before comparing Word's full name.
	tmp := os.getenv('TMPDIR')
	base := if tmp.starts_with('/') && os.is_dir(tmp) {
		tmp
	} else {
		os.join_path(os.home_dir(), 'Library', 'Caches')
	}
	return os.join_path(os.real_path(base), 'markdocx-word-v1')
}

fn word_private_folder(path string) bool {
	if os.is_link(path) || !os.is_dir(path) { return false }
	st := os.stat(path) or { return false }
	return st.uid == u32(os.getuid()) && st.mode & 0o077 == 0
}

fn word_pending_copy(root string, name string) ?string {
	if name.len != 40 || !name.starts_with('mdx-') { return none }
	id := name[4..]
	for i, ch in id {
		if i in [8, 13, 18, 23] {
			if ch != `-` { return none }
		} else if !ch.is_hex_digit() {
			return none
		}
	}
	folder := os.join_path(root, name)
	if !word_private_folder(folder) { return none }
	marker := os.join_path(folder, 'pending')
	if os.is_link(marker) || !os.is_file(marker) { return none }
	st := os.stat(marker) or { return none }
	if st.uid != u32(os.getuid()) || st.size != 0 || st.nlink != 1 { return none }
	path := os.join_path(folder, id + '.docx')
	// Never act on a replacement file created after handoff.
	if os.exists(path) || os.is_link(path) { return none }
	return path
}

fn word_cleanup_job(path string) {
	cleanup := $embed_file('docx_pages.applescript').to_string()
	worker := $embed_file('docx_cleanup.sh').to_string()
	// lockf serializes startup, retries and any worker that survived app exit.
	C.vmd_word_cleanup(worker.str, cleanup.str, path.str)
}

fn resume_word_cleanup() {
	root := word_jobs_root()
	if !word_private_folder(root) { return }
	names := os.ls(root) or { return }
	for name in names {
		if path := word_pending_copy(root, name) {
			word_cleanup_job(path)
		}
	}
}

fn word_calibrated(doc voffice.Document, resources voffice.Resources, zh bool) ![]u8 {
	return word_calibration_run(doc, resources, zh, $embed_file('docx_pages.applescript').to_string(), 60)
}

fn word_calibration_run(doc voffice.Document, resources voffice.Resources, zh bool, script string, seconds f64) ![]u8 {
	resume_word_cleanup()
	deadline := C.vmd_word_now() + seconds
	targets := doc.blocks.filter(it.bookmark > 0)
	if targets.len == 0 || targets.len > 1000 || targets.any(it.page_label == '') {
		return error('Unsupported Word target count or missing anchor')
	}
	ids := targets.map(it.bookmark.str()).join(',')
	root := word_jobs_root()
	if !os.exists(root) { os.mkdir(root, mode: 0o700)! }
	if !word_private_folder(root) { return error('Invalid Word temporary directory') }
	mut snapshot := doc
	for _ in 0 .. 3 {
		data := voffice.export_docx(snapshot, resources)!
		pages := word_measure_copy(root, data, script, ids, zh, deadline)!
		next := word_apply_pages(snapshot, pages)!
		if next.blocks.map(it.page_label) == snapshot.blocks.map(it.page_label) { return data }
		snapshot = next
	}
	return error('Unstable Word pagination')
}

fn word_measure_copy(root string, data []u8, script string, ids string, zh bool, deadline f64) ![]string {
	id := rand.uuid_v4()
	folder := os.join_path(root, 'mdx-' + id)
	os.mkdir(folder, mode: 0o700)!
	path := os.join_path(folder, id + '.docx')
	defer {
		if os.exists(path) { os.rm(path) or {} }
		os.rmdir(folder) or {}
	}
	os.write_file_array(path, data)!
	os.chmod(path, 0o400)!
	if C.vmd_word_now() >= deadline { return error('timeout') }
	raw := C.vmd_word_pages(script.str, path.str, ids.str, zh, deadline)
	if isnil(raw) { return error('Word unavailable') }
	reply := unsafe { cstring_to_vstring(raw) }.trim_space()
	if reply == 'denied' { return error(reply) }
	if reply in ['timeout', 'cancelled', 'failed'] {
		// A stopped helper may have left its read-only copy open. Delete the
		// contents before publishing the marker, even if launch later fails.
		os.rm(path)!
		os.write_file(os.join_path(folder, 'pending'), '')!
		word_cleanup_job(path)
		return error(reply)
	}
	return reply.split_into_lines()
}

fn word_review_choice(entries []ReviewEntry, zh bool) ?bool {
	comments := entries.filter(it.kind == .comment).len
	changes := entries.len-comments
	replies := entries.filter(it.kind == .comment).map(it.replies.len)
	mut total := 0
	for n in replies {total+=n}
	title := if zh {'导出 Word 文档'} else {'Export Word Document'}
	info := if zh {
		'交付副本仅包含原稿和已接受的修改。\n\n审阅副本将分享 ${comments} 条批注、${total} 条回复、${changes} 处待处理修订及作者姓名。修订说明和本地标记不随文件导出。'
	} else {
		'A clean copy includes accepted edits only.\n\nA review copy shares ${comments} comments, ${total} replies, ${changes} pending changes and authors. Notes on changes and local marks are omitted.'
	}
	alert := confirmation_alert(title,info)
	defer {macos.release(alert)}
	for label in [if zh {'交付副本…'} else {'Clean Copy…'},if zh {'审阅副本…'} else {'Review Copy…'},tr(.cancel)] {
		macos.msg_id1(alert,'addButtonWithTitle:',macos.nsstring(label))
	}
	return match macos.msg_i64(alert,'runModal') {
		1000 {false}
		1001 {true}
		else {none}
	}
}
