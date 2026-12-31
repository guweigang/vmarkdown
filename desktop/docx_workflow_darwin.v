module main

import crypto.sha256
import os

// Fail closed for new edit kinds. Comparing the displayed base is an
// additional guard even when disjoint local edits are not conflicts.
fn (item ReturnItem) batch_safe() bool {
	if item.conflict || item.dismiss || item.existing != '' || item.structure.order.len > 0 || item.base != item.local || item.remote.trim_space() == '' {
		return false
	}
	if item.table >= 0 { return item.grid.kind == .value }
	if item.structure.level > 0 || item.structure.paragraph != '' { return true }
	return item.entry.kind == .replacement && item.entry.replacement.trim_space() != ''
}

fn (item ReturnItem) preview() ReturnPreview {
	return ReturnPreview{item.pictures, item.line, item.label, item.base, item.local, item.remote, item.conflict, item.batch_safe()}
}

fn (mut plan ReturnPlan) checkpoint(zh string, en string) {
	n := plan.skipped - plan.accounted
	plan.accounted = plan.skipped
	if n > 0 {
		plan.warnings << if plan.zh { '${zh} · 跳过 ${n} 项' } else { '${en} · ${n} skipped' }
	}
}

fn (plan ReturnPlan) checks(report WordImport) string {
	safe := plan.items.filter(it.batch_safe()).len
	conflicts := plan.items.filter(it.conflict).len
	mut lines := [if plan.zh {
		'已匹配导出版本。可批量采用 ${safe} 项，冲突 ${conflicts} 项。'
	} else {
		'Export matched. ${safe} eligible for bulk use, ${conflicts} conflicts.'
	}]
	lines << plan.warnings
	if report.complex_count > 0 {
		lines << if plan.zh {
			'检测到 ${report.complex_count} 处嵌入对象、文本框、图表或注释引用等内容。请在 Word 中核对，复杂对象不参与合并。'
		} else {
			'${report.complex_count} embedded objects, text boxes, charts or note references excluded. Verify in Word.'
		}
	}
	if report.margin_count > 0 {
		lines << if plan.zh {
			'含页眉或页脚，保留本地设置。'
		} else {
			'Headers or footers detected. Local settings retained.'
		}
	}
	lines << if plan.zh {
		'仅合并清单中采用的变更。章节移动、删除和冲突等需逐项确认。'
	} else {
		'Only selected changes are merged. Review moves, deletions and conflicts individually.'
	}
	return lines.join('\n\n')
}

fn (plan ReturnPlan) decisions(choices []int) string {
	labels := if plan.zh {
		['暂缓', '采用回传', '保留本地']
	} else {
		['Deferred', 'Use Word', 'Keep local']
	}
	mut lines := []string{}
	for i, item in plan.items {
		mark := if item.conflict {
			if plan.zh { '⚠ 冲突 · ' } else { '⚠ Conflict · ' }
		} else {
			''
		}
		lines << '${mark}${labels[choices[i]]}   ·   L${item.line}   ${item.label}'
		if choices[i] == 1 { lines << '    ${item.local.limit(180)} → ${item.remote.limit(180)}' }
	}
	return lines.join('\n\n')
}

fn return_fingerprint(path string) !string {
	if !os.is_file(path) || os.file_size(path) > 32 * 1024 * 1024 {
		return error(tr(.review_changed))
	}
	return sha256.sum(os.read_bytes(path)!).hex()
}
