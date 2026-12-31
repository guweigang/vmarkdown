module main

import os
import ui
import rand
import voffice

fn (window &DesktopWindow) export_word_copy(app &Desktop) ! {
	zh := window.preferences.chinese()
	mut settings := app.paper_options
	if settings == '' {
		raw := C.vmd_main_paper(app.sheet_key().str, settings.str, 0, zh)
		if !isnil(raw) { settings = unsafe { cstring_to_vstring(raw) } }
	}
	mut w := WordDocument{ path: app.path, zh: zh, settings: settings, allow_orphans: app.allow_orphans, title: app.title() }
	entries := app.review.entries.filter(it.kind == .comment || (it.kind == .replacement && it.state == .pending))
	review := if entries.len > 0 {word_review_choice(entries,zh) or {return}} else {false}
	mut source := app.source
	if projection := app.review.projection {
		if projection.source != source {return word_anchor_error()}
		source = app.original.text
	}
	clean := w.render(source)!
	doc := if review {w.reviewed(clean,source,entries)!} else {clean}
	title := if zh { '导出 Word 文档' } else { 'Export Word Document' }
	mut info := if zh {
		'生成可编辑的 .docx 副本，Markdown 原稿保持不变。直接导出按打印版预填页码，可能与 Word 分页不同。在 Word 增删正文后，请全选并更新所有域，单独更新目录不会刷新正文页码引用。自定义样式和宏不随副本导出。'
	} else {
		'Create an editable .docx copy. Direct export uses print page numbers, which can differ in Word. After edits, select all and update fields to refresh both contents and references. Custom styles and macros are omitted.'
	}
	if w.warnings.len > 0 { info += '\n\n• ' + w.warnings.join('\n• ') }
	needs_pages := doc.blocks.any(it.kind == .directory) || source.contains(page_link)
	mut check := false
	if !review {
		check = word_export_choice(title, info, needs_pages, zh) or {return}
	} else if w.warnings.len > 0 && !confirm_destructive(title,info,if zh {'继续导出…'} else {'Continue…'}) {return}
	name := if app.path != '' {
		app.title().trim_string_right(os.file_ext(app.path))
	} else {
		app.title()
	}
	paths := ui.save_file_dialog(
		title:    title
		filename: name + if review {if zh {'-审阅.docx'} else {'-review.docx'}} else {'.docx'}
		filters:  [ui.FileDialogFilter{ name: 'Word', extensions: ['docx'] }]
	)
	path := paths[0] or { return }
	token := if app.path != '' {rand.uuid_v4()} else {''}
	resources := voffice.Resources{...w.resources(),return_id:token}
	data := if check {
		word_calibrated(doc, resources, zh) or {
			word_fallback(doc, resources, title, err.msg(), zh, confirm_destructive)!
		}
	} else {
		voffice.export_docx(doc, resources)!
	}
	if data.len == 0 { return }
	save_word_copy(path, data, window.documents.map(it.path))!
	if token != '' {
		save_return_base(app.path, source, path, token, if review {entries} else {[]ReviewEntry{}}, zh) or {
			ui.alert(title, if zh {'Word 文件已导出，但未能保存本机比较基准。'} else {'Exported without a local comparison baseline.'})
		}
	}
}

fn save_word_copy(path string, data []u8, originals []string) ! {
	if os.file_ext(path).to_lower() != '.docx' || os.is_link(path) || originals.any(it != '' && os.real_path(it).to_lower() == os.real_path(path).to_lower()) {
		return error('Please choose a separate .docx file / 请选择独立的 .docx 文件')
	}
	tmp := os.join_path(os.dir(path), '.markdocx-' + rand.uuid_v4() + '.tmp')
	defer { os.rm(tmp) or {} }
	os.write_file_array(tmp, data)!
	if os.file_size(tmp) != u64(data.len) { return error('Incomplete DOCX / 写入不完整') }
	os.rename(tmp, path)!
}

fn word_failure_message(reason string, zh bool) string {
	detail := match reason {
		'denied' {
			if zh { '没有控制 Word 的权限。可在「系统设置 → 隐私与安全性 → 自动化」中允许。' } else { 'Word access denied. Check System Settings → Privacy & Security → Automation.' }
		}
		'timeout' {
			if zh { 'Word 校准超时，请检查 Word 是否有待处理的对话框。' } else { 'Word timed out. Check for open dialogs in Word.' }
		}
		'cancelled' {
			if zh { '已停止校准。' } else { 'Page check stopped.' }
		}
		else {
			if zh { '未能确认 Word 分页。' } else { 'Could not verify Word pagination.' }
		}
	}
	cleanup := if reason in ['timeout', 'cancelled'] {
		if zh { '\n后台将尝试关闭临时副本。若 Word 仍无响应，下次启动或校准时会重试。' } else { '\nCleanup runs in the background and resumes at next launch or page check if Word stays busy.' }
	} else {
		''
	}
	return detail + cleanup + if zh { '\n尚未写入目标文件。直接导出将使用打印版页码，可能与 Word 不同。' } else { '\nThe destination is unchanged. Direct export uses print page numbers, which may differ from Word.' }
}

fn word_fallback(doc voffice.Document, resources voffice.Resources, title string, reason string, zh bool, confirm fn (string, string, string) bool) ![]u8 {
	if !confirm(title, word_failure_message(reason, zh), if zh { '直接导出' } else { 'Export Directly' }) {
		return []u8{}
	}
	return voffice.export_docx(doc, resources)!
}
