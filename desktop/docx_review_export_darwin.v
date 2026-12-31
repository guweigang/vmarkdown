module main

import strings
import voffice

struct WordBoundary {
	at   int
	mark rune
}

struct WordAnchors {
	entries []ReviewEntry
mut:
	found map[int]bool
}

fn word_anchor_error() IError {
	return error('审阅定位失败。请检查冲突、跨段或跨格式选区后重试。 / Check unresolved or cross-format review ranges.')
}

// Render a separate probe with unique boundaries. Never serialize its runs,
// fields, links or images. Only copy verified byte offsets into the clean DOM.
fn (mut anchors WordAnchors) runs(clean []voffice.Run, probe []voffice.Run) ![]voffice.Run {
	if clean.len != probe.len { return word_anchor_error() }
	mut runs := clean.clone()
	for i, r in clean {
		if r.text == probe[i].text { continue }
		if r.kind != .text || probe[i].kind != .text { return word_anchor_error() }
		mut starts := map[int]int{}
		mut reviews := []voffice.Review{}
		mut plain := strings.new_builder(r.text.len)
		for ch in probe[i].text.runes() {
			id := int(ch) - 0xe000
			if id < 0 || id >= anchors.entries.len {
				plain.write_rune(ch)
				continue
			}
			if id in anchors.found { return word_anchor_error() }
			if from := starts[id] {
				e := anchors.entries[id]
				change := e.kind == .replacement
				if change && (plain.len > r.text.len || e.anchor.exact != r.text[from..plain.len] || e.replacement.contains_any('\r\n')) {
					return word_anchor_error()
				}
				reviews << voffice.Review{ start: from, end: plain.len, author: e.author, change: change, text: if change {
					e.replacement
				} else {
					e.message
				}, resolved: e.resolved_by != '', replies: e.replies.map(voffice.Comment{ author: it.author, text: it.text }) }
				anchors.found[id] = true
				starts.delete(id)
			} else {
				starts[id] = plain.len
			}
		}
		if starts.len != 0 || plain.str() != r.text { return word_anchor_error() }
		runs[i] = voffice.Run{ ...r, reviews: reviews }
	}
	return runs
}

fn (w &WordDocument) reviewed(doc voffice.Document, source string, entries []ReviewEntry) !voffice.Document {
	if entries.len > 2000 { return error('审阅记录过多 / Too many review records') }
	mut anchors := WordAnchors{ entries: entries }
	mut points := []WordBoundary{}
	for i, e in entries {
		span := e.anchor.locate(source) or { return word_anchor_error() }
		mark := rune(0xe000 + i)
		if source.contains(mark.str()) { return word_anchor_error() }
		points << WordBoundary{span.start, mark}
		points << WordBoundary{span.end, mark}
	}
	points.sort(a.at < b.at)
	mut tagged := strings.new_builder(source.len + points.len * 3)
	mut cursor := 0
	for p in points {
		tagged.write_string(source[cursor..p.at])
		tagged.write_rune(p.mark)
		cursor = p.at
	}
	tagged.write_string(source[cursor..])
	mut probe := WordDocument{ path: w.path, zh: w.zh, settings: w.settings, allow_orphans: w.allow_orphans, title: w.title }
	check := probe.render(tagged.str())!
	if check.blocks.len != doc.blocks.len { return word_anchor_error() }
	mut blocks := doc.blocks.clone()
	for i, b in doc.blocks {
		p := check.blocks[i]
		if p.kind != b.kind || p.rows.len != b.rows.len { return word_anchor_error() }
		mut rows := b.rows.clone()
		for y, row in b.rows {
			if p.rows[y].cells.len != row.cells.len { return word_anchor_error() }
			mut cells := row.cells.clone()
			for x, c in row.cells {
				cells[x] = voffice.Cell{ ...c, runs: anchors.runs(c.runs, p.rows[y].cells[x].runs)! }
			}
			rows[y] = voffice.Row{ ...row, cells: cells }
		}
		blocks[i] = voffice.Block{ ...b, rows: rows, runs: anchors.runs(b.runs, p.runs)! }
	}
	if anchors.found.len != entries.len { return word_anchor_error() }
	return voffice.Document{ ...doc, blocks: blocks }
}
