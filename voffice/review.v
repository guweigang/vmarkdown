module voffice

import strings

pub struct Comment {
pub:
	author string
	text   string
}

// Locations are UTF-8 byte offsets in the containing text run.
pub struct Review {
pub:
	start    int
	end      int
	author   string
	change   bool
	text     string
	resolved bool
	replies  []Comment
}

fn (mut w WordDocument) add_comment(author string, text string, parent string, done bool) int {
	id := w.comments.len
	pid := (0x10000000 + id).hex()
	mut body := ''
	lines := text.replace('\r\n', '\n').split('\n')
	for i, line in lines {
		attr := if i == lines.len - 1 { ' w14:paraId="${pid}"' } else { '' }
		body += '<w:p${attr}>' + word_run(Run{ text: line }, false) + '</w:p>'
	}
	w.comments << '<w:comment w:id="${id}" w:author="' + word_escape(author) + '">' + body + '</w:comment>'
	link := if parent == '' { '' } else { ' w15:paraIdParent="${parent}"' }
	w.threads << '<w15:commentEx w15:paraId="${pid}"${link} w15:done="' + if done {
		'1"/>'
	} else {
		'0"/>'
	}
	return id
}

fn (mut w WordDocument) package_comments() {
	if w.comments.len == 0 { return }
	w.relation('comments', 'comments.xml')
	w.relationships << '<Relationship Id="rId${w.relationships.len + 1}" Type="http://schemas.microsoft.com/office/2011/relationships/commentsExtended" Target="commentsExtended.xml"/>'
	w.overrides += '<Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/><Override PartName="/word/commentsExtended.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml"/>'
	w.parts['word/comments.xml'] = (word_xml + '<w:comments xmlns:w="${word_ns}" xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml">' + w.comments.join('') + '</w:comments>').bytes()
	w.parts['word/commentsExtended.xml'] = (word_xml + '<w15:commentsEx xmlns:w15="http://schemas.microsoft.com/office/word/2012/wordml">' + w.threads.join('') + '</w15:commentsEx>').bytes()
}

fn (mut w WordDocument) revision(run Run, header bool, author string, deletion bool) string {
	if run.text == '' { return '' }
	w.revision_id++
	tag := if deletion { 'del' } else { 'ins' }
	mut body := word_run(run, header)
	if deletion { body = body.replace('<w:t ', '<w:delText ').replace('</w:t>', '</w:delText>') }
	return '<w:${tag} w:id="${w.revision_id}" w:author="' + word_escape(author) + '">' + body + '</w:${tag}>'
}

struct ReviewEdge {
	at    int
	order int
	xml   string
}

fn (mut w WordDocument) reviewed_run(run Run, header bool) !string {
	if run.reviews.len == 0 { return word_run(run, header) }
	mut edges := []ReviewEdge{}
	mut changes := []Review{}
	for r in run.reviews {
		if r.start < 0 || r.end < r.start || r.end > run.text.len
			|| (r.start < run.text.len && run.text[r.start] & 0xc0 == 0x80)
			|| (r.end < run.text.len && run.text[r.end] & 0xc0 == 0x80) {
			return error('Invalid review boundary')
		}
		if r.change {
			changes << r
			continue
		}
		id := w.add_comment(r.author, r.text, '', r.resolved)
		for reply in r.replies {
			w.add_comment(reply.author, reply.text, (0x10000000 + id).hex(), false)
		}
		// Word drops a reply on save unless it also has a range and reference.
		mut starts := ''
		mut ends := ''
		for cid in id .. w.comments.len {
			starts += '<w:commentRangeStart w:id="${cid}"/>'
			ends += '<w:commentRangeEnd w:id="${cid}"/><w:r><w:commentReference w:id="${cid}"/></w:r>'
		}
		edges << ReviewEdge{r.start, 1, starts}
		edges << ReviewEdge{r.end, if r.start == r.end { 2 } else { 0 }, ends}
	}
	edges.sort_with_compare(fn (a &ReviewEdge, b &ReviewEdge) int {
		if a.at == b.at { return a.order - b.order }
		return a.at - b.at
	})
	changes.sort(a.start < b.start)
	mut out := strings.new_builder(run.text.len)
	mut cursor := 0
	mut index := 0
	for i in 0 .. changes.len + 1 {
		stop := if i == changes.len { run.text.len } else { changes[i].start }
		if stop < cursor { return error('修订范围重叠 / Overlapping changes') }
		for index < edges.len && edges[index].at <= stop {
			e := edges[index]
			if e.at < cursor {
				return error('批注边界位于修订内部 / Comment boundary inside revision')
			}
			out.write_string(word_run(Run{ ...run, text: run.text[cursor..e.at] }, header))
			out.write_string(e.xml)
			cursor = e.at
			index++
		}
		out.write_string(word_run(Run{ ...run, text: run.text[cursor..stop] }, header))
		if i == changes.len { break }
		r := changes[i]
		out.write_string(w.revision(Run{ ...run, text: run.text[stop..r.end] }, header, r.author, true))
		out.write_string(w.revision(Run{ ...run, text: r.text }, header, r.author, false))
		cursor = r.end
	}
	return out.str()
}
