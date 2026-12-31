module main

import json2
import os
import ui

#include "@VMODROOT/desktop/docx_import_darwin.h"

fn C.mdx_docx_body(&char) &char
fn C.mdx_word_preview(&char, &char, &char, bool, bool) bool

struct WordImportRun {
	event  string
	ref    string
	author string
	width  int
	height int
	wrap   string
	text   string
	style  int
	image  bool
}

struct WordParagraph {
	line     string
	body     string
	bookmark string
	level    int
	list     bool
	design   ParagraphDesign
}

struct WordImportBlock {
	design      ParagraphDesign
	objects     WordObject
	runs        []WordImportRun
	level       int
	num         string
	depth       int
	merges      []WordMerge
	repeat_head bool
	rows        [][][]WordImportRun
}

struct WordImport {
	complex_count int
	margin_count  int
	return_id     string
	origin        string
	media         map[string]string
mut:
	paragraphs  []WordParagraph
	objects     []WordObject
	events      []WordImportRun
	entries     []ReviewEntry
	files       map[string]string
	assets      map[string][]u8
	media_bytes int
	merges      int
	comments    int
	items       int
	skipped     int
	source      string
	headings    int
	tables      int
	images      int
}

fn (mut report WordImport) inline_text(runs []WordImportRun, zh bool) string {
	mut parts := []string{}
	for run in runs {
		if run.event != '' {
			report.events << run
			parts << '\x01'
			continue
		}
		mut text := run.text.replace('\u2060', '').replace('\n', ' ').replace('\r', ' ').replace('\t', ' ')
		if run.image {
			report.images++
			if tag := report.image_tag(run, text) {
				parts << tag
				continue
			}
			report.skipped++
			label := if zh { '图片' } else { 'Image' }
			text = if text == '' { '【${label}】' } else { '【${label} · ${text}】' }
		}
		value := escape_visual_literal(text, true)
		if run.style == 0 || value.trim_space() == '' {
			parts << value
			continue
		}
		mark := '*'.repeat((run.style & 1) * 2 + ((run.style >> 1) & 1))
		strike := if run.style & 4 != 0 { '~~' } else { '' }
		under := (run.style & 8) != 0
		open := if under { '<u>' } else { '' }
		close := if under { '</u>' } else { '' }
		parts << ' '.repeat(value.len - value.trim_left(' ').len) + open + strike + mark + value.trim(' ') + mark + strike + close + ' '.repeat(value.len - value.trim_right(' ').len)
	}
	return parts.join('').trim_space()
}

fn word_import_source(path string, zh bool) !WordImport {
	if os.file_ext(path).to_lower() != '.docx' || !os.is_file(path) || os.file_size(path) > 32 * 1024 * 1024 {
		return error('请选择不超过 32 MiB 的 DOCX 文件 / Choose a DOCX file up to 32 MiB')
	}
	raw := C.mdx_docx_body(os.real_path(path).str)
	if isnil(raw) {
		return error('无法读取 DOCX 正文，请检查文档大小、加密或嵌套表格 / Cannot read DOCX. Check size, encryption or nested tables.')
	}
	data := json2.decode[WordImportParts](unsafe { cstring_to_vstring(raw) })!
	mut report := WordImport{ complex_count: data.complex_count, margin_count: data.margin_count, return_id: data.return_id, origin: os.real_path(path), media: data.media }
	mut lists := WordListState{}
	mut lines := []string{}
	mut listed := false
	mut previous_image := ''
	for block in data.blocks {
		image := previous_image
		previous_image = ''
		if block.rows.len > 0 {
			mut rows := [][]string{}
			mut width := 0
			for row in block.rows {
				mut cells := []string{}
				for cell in row { cells << report.inline_text(cell, zh) }
				if cells.len > width { width = cells.len }
				rows << cells
			}
			if width * rows.len > 100000 { return error('表格过大 / Table too large') }
			for mut row in rows {
				for row.len < width { row << '' }
			}
			grid := paste_grid(rows) or { return error('表格无效 / Invalid table') }
			if lines.len > 0 { lines << '' }
			lines << report.table_prefix(block, rows) + grid.text
			report.tables++
			listed = false
			continue
		}
		text := report.inline_text(block.runs, zh)
		if text == '' { continue }
		if obj := editable_image(text, 0) { previous_image = obj.url }
		if block.objects.bookmark != '' || block.objects.codes.len > 0 {
			report.objects << WordObject{ ...block.objects, pattern: block.objects.pattern.fields().join(''), image: image, text: text }
		}
		is_list := block.num.int() > 0 && block.depth >= 0 && block.depth <= 8
		if !listed { lists.widths.clear() }
		heading := block.level >= 1 && block.level <= 6
		if lines.len > 0 && !(listed && is_list && !heading) { lines << '' }
		if heading {
			lines << '#'.repeat(block.level) + ' ' + text
			report.headings++
		} else if is_list {
			lines << lists.prefix(block, data.numbers) + text
			report.items++
		} else {
			lines << text
		}
		if !text.contains('\x01') && !text.contains('<img ') && block.objects.codes.len == 0 {
			report.paragraphs << WordParagraph{
				line:     lines.last()
				body:     text
				bookmark: block.objects.bookmark
				level:    if heading {
					block.level
				} else {
					0
				}
				list:     is_list
				design:   block.design
			}
		}
		listed = is_list && !heading
	}
	if lines.len == 0 { return error('没有可导入的正文 / No importable content') }
	report.source = lines.join('\n') + '\n'
	if report.source.len > desktop_document_bytes {
		return error('正文过大 / Document too large')
	}
	report.resolve_reviews(data.comments)!
	return report
}

fn (mut window DesktopWindow) import_word() ! {
	if window.documents.len >= desktop_tab_limit { return error(tr(.document_tab_limit)) }
	mut current := window.current()
	if studio_is_key() || window.about_open || window.settings_open || visual_has_marked_text() || current.visual.pending_lines > 0 {
		return
	}
	zh := window.preferences.chinese()
	paths := ui.open_file_dialog(
		title:   if zh { '导入 Word 文档' } else { 'Import Word Document' }
		filters: [ui.FileDialogFilter{ name: 'Word', extensions: ['docx'] }]
	)
	path := paths[0] or { return }
	report := word_import_source(path, zh)!
	project := report.assets.len > 0 || report.entries.len > 0
	revisions := report.entries.len - report.comments
	mut note := if zh {
		'${report.headings} 个标题 · ${report.tables} 张表格 · ${report.merges} 处合并 · ${report.items} 个列表项\n${report.assets.len} 个图片文件 · ${report.comments} 条批注 · ${revisions} 处待处理修订\n目录和引用保留显示文字，页眉页脚和复杂版式不导入。'
	} else {
		'${report.headings} headings · ${report.tables} tables · ${report.merges} merges · ${report.items} list items\n${report.assets.len} image files · ${report.comments} comments · ${revisions} pending changes\nFields keep displayed text. Headers, footers and complex layouts are omitted.'
	}
	if report.skipped > 0 {
		note += if zh {
			'\n${report.skipped} 处图片、合并或批注无法完整还原。'
		} else {
			'\n${report.skipped} images, merges or comments could not be fully restored.'
		}
	}
	if project {
		note += if zh {
			'\n将新建独立文件夹，原 Word 文件保持不变。'
		} else {
			'\nCreates a separate folder and leaves the Word file unchanged.'
		}
	}
	display := report.source.split_into_lines().filter(!it.starts_with(grid_prefix)).join('\n')
	if !C.mdx_word_preview(os.file_name(path).str, note.str, display.str, zh, project) { return }
	preview := build_preview(report.source)!
	if window.documents.len >= desktop_tab_limit { return error(tr(.document_tab_limit)) }
	if window.open_text_bytes() + report.source.len > desktop_open_text_bytes {
		return error(tr(.document_buffer_limit))
	}
	if project {
		location := C.mdx_import_location(zh)
		if isnil(location) { return }
		parent := unsafe { cstring_to_vstring(location) }
		title := os.file_name(path).trim_string_right(os.file_ext(path))
		saved := report.publish(parent, title)!
		if current.id != '' { current.capture_view() }
		window.open_tab(saved)!
		window.restore_active()
		return
	}
	if current.id != '' { current.capture_view() }
	window.new_tab()
	mut draft := window.current()
	draft.source = report.source
	draft.replace_preview(preview)
	draft.set_source_caret(0)
	window.restore_active()
}
