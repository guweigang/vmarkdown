module main

import ui

struct SlashEntry {
	name    Translation
	pattern string
}

struct SlashGroup {
	name    Translation
	entries []SlashEntry
}

const slash_groups = [
	SlashGroup{Translation{'Headings', '标题'}, [
		SlashEntry{Translation{'Heading 1', '一级标题'}, '# {heading}'},
		SlashEntry{Translation{'Heading 2', '二级标题'}, '## {heading}'},
		SlashEntry{Translation{'Heading 3', '三级标题'}, '### {heading}'},
		SlashEntry{Translation{'Heading 4', '四级标题'}, '#### {heading}'},
		SlashEntry{Translation{'Heading 5', '五级标题'}, '##### {heading}'},
		SlashEntry{Translation{'Heading 6', '六级标题'}, '###### {heading}'},
	]},
	SlashGroup{Translation{'Lists', '列表'}, [
		SlashEntry{Translation{'Bulleted list', '无序列表'}, '- {item}'},
		SlashEntry{Translation{'Numbered list', '有序列表'}, '1. {item}'},
		SlashEntry{Translation{'Task list', '任务列表'}, '- [ ] {item}'},
	]},
	SlashGroup{Translation{'Inline elements', '行内元素'}, [
		SlashEntry{Translation{'Bold', '粗体'}, '**{text}**'},
		SlashEntry{Translation{'Italic', '斜体'}, '*{text}*'},
		SlashEntry{Translation{'Strikethrough', '删除线'}, '~~{text}~~'},
		SlashEntry{Translation{'Inline code', '行内代码'}, '`{code}`'},
		SlashEntry{Translation{'Link', '链接'}, '[{text}]({url})'},
		SlashEntry{Translation{'Image', '图片'}, '![{alt}]({image})'},
	]},
	SlashGroup{Translation{'Blocks', '区块'}, [
		SlashEntry{Translation{'Quote', '引用'}, '> {text}'},
		SlashEntry{Translation{'Code block', '代码块'}, '```\n{code}\n```'},
		SlashEntry{Translation{'GitHub note', 'GitHub 提示块'}, '> [!NOTE]\n> {text}'},
		SlashEntry{Translation{'Divider', '分隔线'}, '---'},
		SlashEntry{Translation{'Table', '表格'}, '| {column1} | {column2} |\n| --- | --- |\n| {cell1} | {cell2} |'},
	]},
]

fn (label Translation) slash_text(chinese bool) string {
	return if chinese { label.zh } else { label.en }
}

fn slash_matches(query string) []SlashEntry {
	needle := query.to_lower()
	terms := needle.fields()
	mut ranked := [][]SlashEntry{len: 3}
	for group in slash_groups {
		for entry in group.entries {
			en := entry.name.en.to_lower()
			zh := entry.name.zh
			labels := en + ' ' + zh
			if terms.all(labels.contains(it)) {
				rank := if needle == en || needle == zh {
					0
				} else if en.starts_with(needle) || zh.starts_with(needle) {
					1
				} else {
					2
				}
				ranked[rank] << entry
			}
		}
	}
	mut matches := []SlashEntry{}
	for entries in ranked {
		matches << entries
	}
	return matches
}

fn slash_placeholder(name string, chinese bool) string {
	return match name {
		'heading' { Translation{'Heading', '标题'} }
		'item' { Translation{'Item', '列表项'} }
		'code' { Translation{'code', '代码'} }
		'url' { Translation{'https://example.com', 'https://example.com'} }
		'image' { Translation{'image.png', 'image.png'} }
		'alt' { Translation{'Image description', '图片描述'} }
		'column1' { Translation{'Column 1', '列一'} }
		'column2' { Translation{'Column 2', '列二'} }
		'cell1' { Translation{'Cell 1', '单元格一'} }
		'cell2' { Translation{'Cell 2', '单元格二'} }
		else { Translation{'Text', '正文'} }
	}.slash_text(chinese)
}

struct MarkdownSnippet {
mut:
	fields []ui.TextViewRange
	active int
}

fn expand_slash_template(pattern string, start int, line_break string, chinese bool) (string, MarkdownSnippet) {
	mut snippet := MarkdownSnippet{}
	mut text := ''
	mut at := 0
	for {
		open := pattern.index_after('{', at) or { break }
		close := pattern.index_after('}', open + 1) or { break }
		text += pattern[at..open].replace('\n', line_break)
		begin := start + text.len
		text += slash_placeholder(pattern[open + 1..close], chinese)
		snippet.fields << ui.TextViewRange{ start: begin, end: start + text.len }
		at = close + 1
	}
	text += pattern[at..].replace('\n', line_break)
	return text, snippet
}

// Earlier fields stay fixed. Later fields move with the edited placeholder.
fn (mut snippet MarkdownSnippet) rebase(before string, after string) bool {
	if before == after {
		return true
	}
	field := snippet.fields[snippet.active] or { return false }
	delta := after.len - before.len
	end := field.end + delta
	if end < field.start || end > after.len || before[..field.start] != after[..field.start]
		|| before[field.end..] != after[end..] {
		return false
	}
	snippet.fields[snippet.active] = ui.TextViewRange{ start: field.start, end: end }
	for i in snippet.active + 1 .. snippet.fields.len {
		next := snippet.fields[i]
		snippet.fields[i] = ui.TextViewRange{ start: next.start + delta, end: next.end + delta }
	}
	return true
}
