module main

import math

struct StyleIssue {
	at        int
	message   string
	automatic bool
}

struct StyleReport {
	issues []StyleIssue
	source string
	caret  int
}

fn check_style_source(source string, caret int, width f64, zh bool) !StyleReport {
	book := book_range(source)!.book
	cover := cover_range(source)!
	mut issues := []StyleIssue{}
	mut edits := []VisualChange{}
	for n in format_notes(source) {
		if n.start >= cover.start && n.start < cover.end { continue }
		mut d := n.design
		if d.name != '' && book.rule(d.name) != none {
			actual := book.resolve(d.name)!
			if actual != d {
				d = actual
				issues << StyleIssue{n.start, if zh {
					'样式与定义不一致 · ' + d.name
				} else {
					'Outdated style · ' + d.name
				}, true}
			}
		}
		if !fits_style(d, width) {
			if d.name != '' && book.rule(d.name) != none {
				issues << StyleIssue{n.start, if zh {
					'请调整超出纸张的样式 · ' + d.name
				} else {
					'Adjust style for page width · ' + d.name
				}, false}
			} else {
				d.left = math.min(d.left, math.max(0, width - 24))
				d.first = math.max(-d.left, math.min(d.first, width - d.left - 24))
				d.right = math.min(d.right, math.max(0, width - d.left - 24 - math.max(0, d.first)))
				d.tabs = d.tabs.filter(it < width - d.left - d.right)
				issues << StyleIssue{n.start, if zh {
					'缩进或制表位超出正文宽度'
				} else {
					'Indent or tab outside text area'
				}, true}
			}
		}
		if d != n.design && d.valid() { edits << VisualChange{n.start, n.end, d.comment()} }
	}
	idx := doc_index(source, doc_ast(source)!)!
	mut last := 0
	mut ids := map[string]bool{}
	for t in idx.targets {
		if t.id != '' { ids[t.id] = true }
		if t.level == 0 { continue }
		if t.level > last + 1 {
			issues << StyleIssue{t.body, if zh {
				'标题跳级 · ' + t.title
			} else {
				'Skipped level · ' + t.title
			}, false}
		}
		last = t.level
	}
	mut missing := false
	for f in managed_fields(source, zh)! {
		if f.id != '' && f.id !in ids {
			missing = true
			issues << StyleIssue{f.start, f.label, false}
		}
	}
	updated, pos := structure_edits(source, caret, edits)!
	if missing { return StyleReport{issues, updated, pos} }
	fixed, final_pos := refresh_fields(updated, pos, '', zh) or {
		issues << StyleIssue{0, err.msg(), false}
		return StyleReport{issues, updated, pos}
	}
	if updated != fixed {
		issues << StyleIssue{0, if zh {
			'目录、编号或引用需要更新'
		} else {
			'Refresh numbering and references'
		}, true}
	}
	return StyleReport{issues, fixed, final_pos}
}
