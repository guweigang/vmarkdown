module main

import encoding.base64
import json2
import math
import ui
import strings

const format_prefix = '<!-- vmd-p1:'
const section_prefix = '<!-- vmd-s1:'

const paragraph_fonts = ['', 'PingFang SC','Songti SC','Kaiti SC','Helvetica Neue','Georgia','Menlo']

struct ParagraphDesign {
mut:
	family string @[omitempty]
	ink u32 @[omitempty]
	placement string @[omitempty]
	name    string
	left    f64
	right   f64
	first   f64
	before  f64
	after   f64
	leading f64
	size    f64
	tabs    []f64
}

struct SectionDesign {
mut:
	publication PublicationOptions
	header      string
	footer      string
	own_header  bool
	own_footer  bool
}

struct FormatNote {
	start  int
	end    int
	design ParagraphDesign
}

struct SectionNote {
	start   int
	end     int
	ordinal int
	design  SectionDesign
}

fn (d ParagraphDesign) valid() bool {
	if d.family.len > 256 || d.family.bytes().any(it < 32) || d.ink > 0xffffff || d.placement !in ['', 'center', 'right'] || d.name.len > 120 || d.tabs.len > 32 || d.name.contains_any('\n\r\x00') { return false }
	for n in [d.left, d.right, d.first, d.before, d.after, d.leading, d.size] {
		if math.is_nan(n) || math.is_inf(n, 0) { return false }
	}
	if d.left < 0 || d.right < 0 || d.left > 1000 || d.right > 1000 || d.first < -d.left || d.first > 1000 || d.before < 0 || d.after < 0 || d.before > 360 || d.after > 360 || (d.leading != 0 && (d.leading < 1 || d.leading > 4)) || (d.size != 0 && (d.size < 6 || d.size > 72)) {
		return false
	}
	mut last := 0.0
	for t in d.tabs {
		if math.is_nan(t) || t <= last || t > 1200 { return false }
		last = t
	}
	return true
}

fn layout_payload(raw string, prefix string) ?string {
	if raw.len <= prefix.len + 4 || raw.len > 16384 || !raw.starts_with(prefix) || !raw.ends_with(' -->') {
		return none
	}
	value := raw[prefix.len..raw.len - 4]
	if value.len % 4 != 0 { return none }
	for c in value {
		if !c.is_alnum() && c !in [`+`, `/`, `=`] { return none }
	}
	decoded := base64.decode_str(value)
	if !decoded.starts_with('{') || base64.encode_str(decoded) != value { return none }
	return decoded
}

fn (d ParagraphDesign) comment() string {
	return format_prefix + base64.encode_str(json2.encode(d)) + ' -->'
}

fn (d SectionDesign) comment() string {
	return section_prefix + base64.encode_str(json2.encode(d)) + ' -->'
}

fn parse_design(raw string) ?ParagraphDesign {
	d := json2.decode[ParagraphDesign](layout_payload(raw, format_prefix)?, strict: true) or { return none }
	if !d.valid() { return none }
	return d
}

fn parse_section(raw string) ?SectionDesign {
	d := json2.decode[SectionDesign](layout_payload(raw, section_prefix)?, strict: true) or { return none }
	if !d.publication.valid() || d.header.len > 3000 || d.footer.len > 3000 || d.header.contains_any('\r\n\x00') || d.footer.contains_any('\r\n\x00') {
		return none
	}
	return d
}

fn format_notes(source string) []FormatNote {
	mut notes := []FormatNote{}
	if !source.contains(format_prefix) { return notes }
	for fragment in preview_html_fragments(source) {
		pos := fragment.span.start
		if !fragment.block || markdown_line_start(source, pos) != pos { continue }
		raw := source[pos..fragment.span.end].trim_right(' \t\r\n')
		if design := parse_design(raw) {
			notes << FormatNote{pos, pos + raw.len, design}
		}
	}
	return notes
}

fn section_notes(source string) []SectionNote {
	mut notes := []SectionNote{}
	if !source.contains(section_prefix) && !source.contains(first_section_prefix) { return notes }
	mut ordinal := 0
	for fragment in preview_html_fragments(source) {
		pos := fragment.span.start
		if !fragment.block || markdown_line_start(source, pos) != pos { continue }
		raw := source[pos..fragment.span.end].trim_right(' \t\r\n')
		if design := first_section(raw) {
			notes << SectionNote{pos, pos + raw.len, 0, design}
			continue
		}
		if raw == page_break_marker {
			ordinal++
			continue
		}
		if design := parse_section(raw) {
			ordinal++
			notes << SectionNote{pos, pos + raw.len, ordinal, design}
		}
	}
	return notes
}

fn (d ParagraphDesign) style() ui.TextViewParagraphStyle {
	base := ui.TextViewParagraphStyle{ left: d.left, right: d.right, first: d.first, before: d.before, after: d.after, leading: d.leading, size: d.size, tabs: d.tabs }
	$if macos {return ui.TextViewParagraphStyle{...base,family:d.family, ink:d.ink,placement:match d.placement {'center'{ui.TextViewAlign.center} 'right'{ui.TextViewAlign.right} else{ui.TextViewAlign.left}}}}
	return base
}

fn gap_design(gap string) ?ParagraphDesign {
	i := gap.last_index(format_prefix) or {return none}
	tail := gap[i..]
	n := tail.index(' -->') or {return none}
	return parse_design(tail[..n+4])
}

// The HTML view stores paragraph positions in HTML bytes. Only a complete
// metadata comment between sibling blocks can format the following paragraph.
fn paragraph_styles(doc ui.TextViewDocument) map[int]ui.TextViewParagraphStyle {
	mut styles := map[int]ui.TextViewParagraphStyle{}
	book := rendered_book(doc.source) or { StyleBook{} }
	if !doc.source.contains(format_prefix) && !doc.source.contains(book_prefix) { return styles }
	roles := book.by_role()
	foot := doc.source.index('<section class="footnotes">') or { -1 }
	mut cover := false
	mut end := 0
	for node in doc.root.children {
		at := node.source_start
		if at >= end && at <= doc.source.len {
			gap := doc.source[end..at]
			if gap.contains(cover_prefix) { cover = true }
			if gap.contains(cover_end) { cover = false }
			if node.kind == .list {
				nested_styles(node, roles, foot, mut styles)
				// A paragraph converted to a list keeps its direct formatting.
				if first:=node.children[0] {
					if body:=first.children[0] {
						if body.kind==.paragraph {
							if note:=gap_design(gap) {styles[body.source_start]=note.style()}
						}
					}
				}
			}
			if node.kind == .heading {
				d := roles['h' + node.level.str()] or { ParagraphDesign{} }
				styles[at] = ui.TextViewParagraphStyle{ ...d.style(), accent: !book.neutral && doc.source.contains(book_prefix) }
			}
			if node.kind != .paragraph {
				end = node.source_end
				continue
			}
			caption := gap.contains(field_prefix + 'fig:') || gap.contains(field_prefix + 'table:') || gap.contains(field_prefix + 'eq:')
			if d := roles[if caption { 'caption' } else { 'body' }] { styles[at] = d.style() }
			if design := gap_design(gap) {
				styles[at] = ui.TextViewParagraphStyle{ ...design.style(), accent: cover && design.size >= 24 }
			}
		}
		end = node.source_end
	}
	return styles
}

fn (app &Desktop) format_positions() []int {
	mut targets := []int{}
	selected := app.visual.selection.range()
	for i, block in app.preview.visual_blocks {
		if block.kind != .paragraph || block.html_text || block.spans.len == 0 { continue }
		if r := selected {
			if block.range.end <= r.start || block.range.start >= r.end { continue }
		} else if i != app.visual.active {
			continue
		}
		pos := block.spans.first().source_start
		idx := app.preview.structure.at(pos) or { continue }
		node := app.preview.structure.nodes[idx]
		if node.parent >= 0 || node.kind != .paragraph { continue }
		targets << markdown_line_start(app.source, node.span.start)
	}
	return targets
}

fn design_at(source string, notes []FormatNote, at int) ?FormatNote {
	for i := notes.len - 1; i >= 0; i-- {
		n := notes[i]
		if n.end <= at {
			if source[n.end..at].trim_space() == '' { return n }
			break
		}
	}
	return none
}

// Only read the line immediately preceding a known editable paragraph.
// The ruler is redrawn during scrolling, so keep the full AST scan off this path.
fn preceding_design(source string, pos int) ?ParagraphDesign {
	if pos <= 0 || pos > source.len { return none }
	mut end := pos
	for end > 0 && source[end - 1] in [`\r`, `\n`, ` `, `\t`] { end-- }
	start := markdown_line_start(source, end)
	return parse_design(source[start..end])
}

fn (app &Desktop) active_design() ParagraphDesign {
	if app.visual.selection.range() == none {
		block := app.preview.visual_blocks[app.visual.active] or { return ParagraphDesign{} }
		if block.kind != .paragraph || block.html_text || block.spans.len == 0 {
			return ParagraphDesign{}
		}
		at := markdown_line_start(app.source, block.spans[0].source_start)
		return preceding_design(app.source, at) or { ParagraphDesign{} }
	}
	at := app.format_positions()[0] or { return ParagraphDesign{} }
	return preceding_design(app.source, at) or { ParagraphDesign{} }
}

fn (app &Desktop) format_change(d ParagraphDesign, operation string, original string) ?(string, int) {
	if !d.valid() { return none }
	notes := format_notes(app.source)
	positions := app.format_positions()
	mut fallback:=ParagraphDesign{}
	if operation.starts_with('ruler:') || operation.starts_with('panel:') {
		if book:=rendered_book(app.preview.doc.source) {fallback=book.by_role()['body']}
	}
	mut edits := []VisualChange{}
	if operation in ['update', 'unlink'] {
		if original == '' { return none }
		for note in notes {
			if note.design.name != original { continue }
			new := if operation == 'unlink' {
				ParagraphDesign{ ...note.design, name: '' }
			} else {
				d
			}
			edits << VisualChange{note.start, note.end, new.comment()}
		}
	} else {
		for pos in positions {
			nl := markdown_newline(app.source, pos)
			mut target := d
			if operation.starts_with('ruler:') || operation.starts_with('panel:') {
				prev := design_at(app.source, notes, pos) or { FormatNote{design:fallback} }
				target = ParagraphDesign{ ...prev.design, name: '' }
				match operation {
					'panel:family' { target.family = d.family }
					'panel:size' { target.size = d.size }
					'panel:align' { target.placement = d.placement }
					'panel:ink' { target.ink = d.ink }
					'panel:leading' { target.leading = d.leading }
					'panel:before' { target.before = d.before }
					'panel:after' { target.after = d.after }
					'panel:left' { target.left = d.left
						if target.first < -target.left { target.first = -target.left }
					}
					'panel:right' { target.right = d.right }
					'panel:first' { target.first = d.first }
					'ruler:left' { target.left = d.left }
					'ruler:right' { target.right = d.right }
					'ruler:first' { target.first = d.first }
					else { target.tabs = d.tabs.clone() }
				}
				w := sheet_layout(app.paper_options, 0).print_width
				if !target.valid() || target.left + target.right + math.max(0, target.first) > w - 24 || target.tabs.any(it >= w - target.left - target.right) {
					return none
				}
			}
			if old := design_at(app.source, notes, pos) {
				if operation == 'clear' {
					edits << VisualChange{old.start, pos, ''}
				} else {
					edits << VisualChange{old.start, old.end, target.comment()}
				}
			} else if operation != 'clear' {
				edits << VisualChange{pos, pos, target.comment() + nl + nl}
			}
		}
	}
	if edits.len == 0 { return none }
	mut result := strings.new_builder(app.source.len)
	initial := app.source_caret()
	mut caret := initial
	mut cursor := 0
	for edit in edits {
		if edit.start < cursor || edit.end > app.source.len { return none }
		result.write_string(app.source[cursor..edit.start])
		result.write_string(edit.text)
		cursor = edit.end
		if initial >= edit.end { caret += edit.text.len - (edit.end - edit.start) }
		if result.len > desktop_document_bytes { return none }
	}
	result.write_string(app.source[cursor..])
	return result.str(), caret
}

fn page_sections(pages []PaperPage, notes []SectionNote) map[int]SectionNote {
	mut result := map[int]SectionNote{}
	mut ordinal := 0
	mut next := 0
	if notes.len > 0 && notes[0].ordinal == 0 {
		result[0] = notes[0]
		next++
	}
	for i in 1 .. pages.len {
		if next >= notes.len { break }
		if pages[i].start > pages[i - 1].end {
			ordinal++
			if ordinal == notes[next].ordinal {
				result[i] = notes[next]
				next++
			}
		}
	}
	return result
}

fn (s SheetLayout) page_fields(page int) (string, string) {
	mut header, mut footer := s.options.header, s.options.footer
	mut options := PublicationOptions{}
	for i, note in s.sections {
		if i > page { continue }
		options = note.design.publication
		if note.design.own_header { header = note.design.header }
		if note.design.own_footer { footer = note.design.footer }
	}
	if options.facing && page % 2 == 1 { return options.even_header, options.even_footer }
	return header, footer
}

// Preserve literal paragraph tabs through HTML whitespace collapsing. The
// entity decodes to one character while Markdown offsets remain untouched.
fn preserve_design_tabs(html string) string {
	if !html.contains(format_prefix) || !html.contains('\t') { return html }
	mut out := strings.new_builder(html.len)
	mut from := 0
	for {
		at := html.index_after(format_prefix, from) or { break }
		first := html.index_after('<p>', at) or { break }
		last := html.index_after('</p>', first) or { break }
		out.write_string(html[from..first])
		part := html[first..last].replace('\t', '&#9;')
		out.write_string(part)
		from = last
	}
	out.write_string(html[from..])
	return out.str()
}

const ruler_height = 32.0

struct RulerDrag {
	action   string
	source   string
	x        f64
	original ParagraphDesign
	design   ParagraphDesign
}

fn (app &Desktop) ruler_visible() bool {
	return app.show_ruler && app.paged && app.mode == .edit
}
