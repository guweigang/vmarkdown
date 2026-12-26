module main

import encoding.base64
import json2

struct CoverSpec {
	kind     int
	layout   int
	theme    int
	title    string
	subtitle string
	author   string
	date     string
}

struct CoverRange {
	start int = -1
	end   int
	spec  CoverSpec
}

fn (c CoverSpec) valid() bool {
	if c.kind !in 0 .. 4 || c.layout !in 0 .. 3 || c.theme !in 0 .. 5 || c.title.trim_space() == '' {
		return false
	}
	for value in [c.title, c.subtitle, c.author, c.date] {
		if value.len > 300 || value.contains_any('\r\n\x00') { return false }
	}
	return true
}

fn cover_spec(raw string) ?CoverSpec {
	c := json2.decode[CoverSpec](layout_payload(raw, cover_prefix)?, strict: true) or { return none }
	if !c.valid() { return none }
	return c
}

fn (c CoverSpec) markdown(nl string) !string {
	if !c.valid() {
		return error('请填写封面标题并检查各项长度 / Check cover title and field lengths')
	}
	mut lines := [cover_prefix + base64.encode_str(json2.encode(c)) + ' -->']
	for i, value in [c.title, c.subtitle, c.author, c.date] {
		if value.trim_space() == '' { continue }
		before := [[120.0, 14, 120, 4], [64.0, 6, 56, 2], [176.0, 18, 80, 6]][c.layout][i]
		size := [[32.0, 17, 14, 12], [26.0, 15, 12, 11], [36.0, 20, 13, 12]][c.layout][i]
		lines << ParagraphDesign{
			before:  before
			size:    size
			leading: 1.25
			left:    if c.layout == 2 {
				24.0
			} else {
				0.0
			}
		}.comment()
		text := visual_literal(value.trim_space())
		lines << if i == 0 { '**' + text + '**' } else { text }
	}
	lines << page_break_marker
	lines << cover_end
	return lines.join(nl + nl) + nl + nl
}

fn cover_range(source string) !CoverRange {
	if !source.contains(cover_prefix) && !source.contains(cover_end) { return CoverRange{} }
	mut result := CoverRange{}
	for f in preview_html_fragments(source) {
		if !f.block { continue }
		start := f.span.start
		raw := source[start..f.span.end].trim_right(' \t\r\n')
		if raw == cover_end && (result.start < 0 || start >= result.end) {
			return error('封面标记不完整 / Incomplete cover')
		}
		if !raw.starts_with(cover_prefix) { continue }
		if result.start >= 0 { return error('封面重复 / Multiple covers') }
		spec := cover_spec(raw) or { return error('封面参数错误 / Invalid cover') }
		expected := spec.markdown(markdown_newline(source, start))!
		if !source[start..].starts_with(expected) {
			return error('封面已手工修改，请先检查源码 / Cover manually edited')
		}
		result = CoverRange{start, start + expected.len, spec}
	}
	return result
}

fn update_cover(source string, caret int, spec ?CoverSpec) !(string, int) {
	old := cover_range(source)!
	book := book_range(source)!
	at := if old.start >= 0 {
		old.start
	} else if book.start == 0 {
		book.end
	} else {
		0
	}
	mut add := ''
	if c := spec {
		nl := markdown_newline(source, at)
		add = if old.start < 0 && at > 0 { nl + nl } else { '' }
		add += c.markdown(nl)!
	} else if old.start < 0 {
		return source, caret
	}
	return structure_edits(source, caret, [VisualChange{at, if old.start < 0 { at } else { old.end }, add}])
}

fn template_source(c CoverSpec) !string {
	if !c.valid() { return error('无效模板 / Invalid template') }
	titles := [
		['一、工作背景', '二、主要事项', '三、执行要求'],
		['合同主体', '服务范围与交付', '费用及付款方式', '违约责任', '签署'],
		['摘要', '引言', '研究方法', '结果与讨论', '结论', '参考文献'],
		['概述', '需求与约束', '技术方案', '测试与验证', '结论与建议'],
	][c.kind]
	prompts := [
		['请说明发文依据和目的。', '请列明需要办理的事项。',
			'请明确责任单位和完成时限。'],
		['甲方：待填写\n\n乙方：待填写', '请说明交付内容、期限和验收条件。',
			'请列明金额、支付节点和结算方式。', '请填写双方约定。',
			'甲方签字：\n\n乙方签字：'],
		['请概述研究目的、方法和主要发现。', '请介绍研究背景与问题。',
			'请说明数据来源和研究方法。', '请展示主要结果并讨论局限。',
			'请总结研究贡献。', '请列出引用的文献。'],
		['请说明报告目标和关键结论。', '请记录使用场景和约束。',
			'请描述系统架构和关键决策。', '请记录测试环境、方法与结果。',
			'请列明后续行动与负责人。'],
	][c.kind]
	mut sections := []string{}
	for i, title in titles { sections << '# ' + title + '\n\n' + prompts[i] }
	return template_book(c.kind, c.theme).comment()! + '\n\n' + c.markdown('\n')! + sections.join('\n\n') + '\n'
}
