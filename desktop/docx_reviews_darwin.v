module main

import rand
import strings
import ui

struct WordThread {
	author   string
	text     string
	resolved bool
	replies  []ReviewReply
}

struct WordRange {
	start       int
	end         int
	author      string
	replacement string
}

// XML 1.0 cannot contain SOH. Use it to carry boundaries through Markdown
// escaping, prefix insertion and table padding, then discard it in one pass.
fn (mut report WordImport) resolve_reviews(comments map[string]WordThread) ! {
	if report.events.len == 0 && comments.len == 0 { return }
	mut out := strings.new_builder(report.source.len)
	mut starts := map[string]int{}
	mut ranges := map[string]ui.TextViewRange{}
	mut changes := []WordRange{}
	mut edit := WordImportRun{}
	mut start := 0
	mut addition := ''
	pieces := report.source.split('\x01')
	if pieces.len != report.events.len + 1 {
		return error('审阅边界异常 / Invalid review boundaries')
	}
	out.write_string(pieces[0])
	for i, event in report.events {
		match event.event {
			'commentRangeStart' { starts[event.ref] = out.len }
			'commentRangeEnd' {
				if offset := starts[event.ref] {
					ranges[event.ref] = ui.TextViewRange{ start: offset, end: out.len }
				}
			}
			'commentReference' {
				if event.ref !in ranges {
					ranges[event.ref] = ui.TextViewRange{ start: out.len, end: out.len }
				}
			}
			'insert', 'delete' {
				if edit.event != '' {
					return error('暂不支持嵌套修订 / Nested revisions are unsupported')
				}
				edit = event
				start = out.len
				addition = ''
			}
			'end' {
				if edit.event == '' {
					return error('修订边界异常 / Invalid revision boundary')
				}
				if start != out.len || addition != '' {
					last := changes.len - 1
					if last >= 0 && edit.event == 'insert' && changes[last].end == start && changes[last].author == edit.author {
						changes[last] = WordRange{ ...changes[last], replacement: changes[last].replacement + addition }
					} else {
						changes << WordRange{ start: start, end: out.len, author: edit.author, replacement: addition }
					}
				}
				edit = WordImportRun{}
			}
			else {}
		}
		if edit.event == 'insert' {
			addition += pieces[i + 1]
		} else {
			out.write_string(pieces[i + 1])
		}
	}
	if edit.event != '' { return error('修订未闭合 / Unclosed revision') }
	report.source = out.str()
	if changes.len + comments.len > 2000 {
		return error('审阅记录过多 / Too many review records')
	}
	for id, c in comments {
		span := ranges[id] or {
			report.skipped++
			continue
		}
		if c.text.trim_space() == '' {
			report.skipped++
			continue
		}
		report.entries << ReviewEntry{ id: rand.uuid_v4(), author: c.author, kind: .comment, anchor: make_review_anchor(report.source, span)!, message: c.text, resolved_by: if c.resolved {
			'Word'
		} else {
			''
		}, replies: c.replies.map(ReviewReply{ ...it, id: rand.uuid_v4() }) }
		report.comments++
	}
	for change in changes {
		span := ui.TextViewRange{ start: change.start, end: change.end }
		report.entries << ReviewEntry{ id: rand.uuid_v4(), author: change.author, kind: .replacement, anchor: make_review_anchor(report.source, span)!, replacement: change.replacement }
	}
}
