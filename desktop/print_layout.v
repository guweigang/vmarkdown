module main

import ui
import math
import strings
import vmarkdown

const page_break_marker = '<!-- pagebreak -->'

// Replace only complete HTML comment blocks, never literal code, escaped
// text or inline examples. Keep the whole document for reference resolution.
fn page_break_source(source string, marker string) (string, int) {
	if !source.contains(page_break_marker) && !source.contains(section_prefix) { return source, 0 }
	mut out := strings.new_builder(source.len)
	mut offset := 0
	mut count := 0
	for part in preview_html_fragments(source) {
		start := part.span.start
		if !part.block || start < offset || markdown_line_start(source, start) != start { continue }
		end := visual_table_line_end(source, start)
		raw:=source[start..end].trim_right(' \t')
		if (raw!=page_break_marker && parse_section(raw)==none) || source[start..part.span.end].trim_space()!=raw {
			continue
		}
		out.write_string(source[offset..start])
		// Keep subsequent source offsets identical to the editable Markdown.
		out.write_string('\n\n' + marker + '\n'.repeat(end - start - 2 - marker.len))
		offset = end
		count++
	}
	out.write_string(source[offset..])
	return out.str(), count
}

fn page_break_insertion(source string, at int) ?string {
	if at < 0 || at > source.len || (at < source.len && source[at] & 0xc0 == 0x80) { return none }
	doc := ui.text_view_parse_markdown(source, html: false)
	for node in doc.root.children {
		if at <= node.source_start || at >= node.source_end { continue }
		if node.kind != .paragraph { return none }
		for child in node.children {
			if at > child.source_start && at < child.source_end && child.kind != .text {
				return none
			}
		}
	}
	nl := markdown_newline(source, at)
	left := if at == 0 || source[..at].ends_with(nl + nl) {
		''
	} else if source[..at].ends_with(nl) {
		nl
	} else {
		nl + nl
	}
	add := left + page_break_marker + nl + nl
	result := source[..at] + add + source[at..]
	if result.len > desktop_document_bytes || !preview_html_fragments(result).any(it.block && it.span.start == at + left.len && it.content.trim_space() == page_break_marker) {
		return none
	}
	return add
}

struct PaperBand {
	top    f64
	bottom f64
}

struct PaperPage {
	notes []int
	continued bool
	start f64
	end   f64
mut:
	items []int
}

// Prefer moving an entire row or a heading with the following line. If a
// group exceeds the sheet height, fall back to individual line boundaries.
fn paper_pages(layout ui.TextViewLayout, height f64, marker string) []PaperPage {
	return paginate(layout, height, marker, true, PageChange{})
}

fn paginate(layout ui.TextViewLayout, height f64, marker string, widows bool, change PageChange) []PaperPage {
	return paginate_with_notes(layout,height,marker,widows,change,none)
}

fn paginate_with_notes(layout ui.TextViewLayout,height f64,marker string,widows bool,change PageChange,plan ?NotePlan,figures ...PaperBand) []PaperPage {
	if height <= 0 { return [] }
	mut protected := figures.clone()
	mut forced := []PaperBand{}
	if widows { protect_paragraph_ends(layout.lines, height, mut protected) }
	mut previous_border := -1.0
	for item in layout.items {
		r := item.frame
		if (marker == '' && sheet_marker(item)) || (marker != '' && item.kind == .text && item.text == marker) {
			line := layout.lines[item.line] or { continue }
			forced << PaperBand{line.frame.y, line.frame.y + line.frame.height}
		}
		if item.grid_band && r.height<=height {protected<<PaperBand{r.y,r.y+r.height}}
		$if macos {
			if item.figure_band && r.height <= height { protected << PaperBand{r.y, r.y + r.height} }
		}
		if item.grid_repeat && r.height<height*0.45 {protected<<PaperBand{r.y-1,r.y+r.height+1}}
		if item.kind == .fill && item.role == .border && r.height == 1 && r.width > 1 && item.grid_row>=0 {
			if previous_border >= 0 && r.y > previous_border && r.y - previous_border + 1 <= height {
				protected << PaperBand{previous_border, r.y}
			}
			previous_border = r.y
		} else if item.kind != .fill || item.role != .border {
			previous_border = -1
		}
		if item.kind == .text && item.bold && item.size > layout.style.font_size && item.line >= 0 {
			if next := layout.lines[item.line + 1] {
				top := layout.lines[item.line].frame.y
				if next.frame.y > top && next.frame.y + next.frame.height - top <= height {
					protected << PaperBand{top, next.frame.y + next.frame.height}
				}
			}
		}
	}
	for line in layout.lines {
		if line.frame.height <= height {
			protected << PaperBand{line.frame.y, line.frame.y + line.frame.height}
		}
	}
	protected.sort(a.top < b.top)
	forced.sort(a.top < b.top)
	if notes:=plan {return bottom_note_pages(layout,height,notes,protected,forced)}
	mut pages := []PaperPage{}
	mut start := 0.0
	mut first := 0
	mut next := 0
	// Reconsider the preceding page as text can now fit there. After
	// convergence, subsequent boundaries differ only by the height delta.
	if change.previous.len > 0 {
		resume := math.max(0, sheet_index(change.previous, change.top) - 1)
		pages << change.previous[..resume]
		start = change.previous[resume].start
		for next < forced.len && forced[next].bottom <= start { next++ }
	}
	for {
		if change.previous.len > 0 && start > change.bottom {
			old := sheet_index(change.previous, start - change.delta)
			if change.previous[old].start + change.delta == start {
				for page in change.previous[old..] {
					pages << PaperPage{ start: page.start + change.delta, end: page.end + change.delta }
				}
				break
			}
		}
		stop := forced[next] or { PaperBand{layout.height, layout.height} }
		mut cut := math.min(start + height, stop.top)
		if cut < stop.top {
			for first < protected.len && protected[first].bottom <= start { first++ }
			// Back up across overlapping bands, but never create a zero-height page.
			for {
				mut earlier := cut
				for i in first .. protected.len {
					band := protected[i]
					if band.top >= earlier { break }
					if band.top > start && band.bottom > cut {
						earlier = band.top
						break
					}
				}
				if earlier == cut { break }
				cut = earlier
			}
		}
		pages << PaperPage{ start: start, end: cut }
		if cut >= stop.top {
			if next == forced.len { break }
			next++
			start = stop.bottom
		} else {
			start = cut
		}
	}
	if marker == '' { return pages }
	bucket_paper_items(layout,marker,mut pages)
	return pages
}

fn bucket_paper_items(layout ui.TextViewLayout,marker string,mut pages []PaperPage) {
	// Bucket in paint order. Only tall backgrounds and borders need clipping
	// on more than one sheet. A binary search avoids rescanning the document.
	for i, item in layout.items {
		if item.kind in [.container, .code_header] || (marker != '' && item.kind == .text && item.text == marker) {
			continue
		}
		mut top := item.frame.y
		mut bottom := top + item.frame.height
		if item.kind == .text && item.line >= 0 {
			top = layout.lines[item.line].baseline - 1
			bottom = top + 1
		}
		mut lo := 0
		mut hi := pages.len
		for lo < hi {
			mid := (lo + hi) / 2
			if pages[mid].end <= top { lo = mid + 1 } else { hi = mid }
		}
		for j in lo .. pages.len {
			if pages[j].start >= bottom { break }
			pages[j].items << i
		}
	}
}

struct PaperSnapshot {
	anchors map[string]ui.TextViewRange
	figure_captions []string
	headings []OutlineHeading
	sections []SectionNote
	code      CodeLayoutProjection
	empty     EmptyEditLayout
	diagrams  map[int]ui.TextViewImage
	cards map[int]vmarkdown.BlockView
	blocks    []VisualBlock
	doc       ui.TextViewDocument
	images    map[string]ui.TextViewImage
	center    []int
	underline []ui.TextViewRange
	marker    string
	breaks    int
}

fn (app &Desktop) paper_snapshot() !PaperSnapshot {
	source := if app.review.tracking { app.original.text } else { app.source }
	mut code := 0xe000
	for source.contains(rune(code).str()) && code < 0xf8ff { code++ }
	marker := rune(code).str()
	if source.contains(marker) { return error(tr(.visual_edit_source)) }
	text, count := page_break_source(source, marker)
	preview := build_preview(text)!
	mut images := map[string]ui.TextViewImage{}
	for url in preview.image_urls {
		if cached := app.images[url] {
			images[url] = cached
		} else if path := local_image_path(url, app.path) {
			images[url] = desktop_image(path)
		}
	}
	mut diagrams := map[int]ui.TextViewImage{}
	for entry in preview.mermaid {
		if img := app.mermaid_images[entry.index] {
			if app.preview.mermaid.any(it.index == entry.index && it.code == entry.code) {
				diagrams[entry.index] = img
			}
		}
	}
	if app.blocks_loading { return error('正在渲染扩展块，请稍后重试 / Rendering document blocks. Please retry.') }
	cards := card_index(preview.doc.code_blocks, app.block_views)
	root := size_preview_images(card_root(mermaid_display_node(preview.empty_items.root, diagrams),cards), images)
	return PaperSnapshot{cards:cards,anchors:preview.anchors,figure_captions:preview.figure_captions,headings:preview.headings,sections:section_notes(source), code: preview.code_layout, empty: preview.empty_items, diagrams: diagrams, blocks: preview.visual_blocks, doc: ui.TextViewDocument{ ...preview.doc, root: root }, images: images, center: preview.center_images, underline: preview.underlines, marker: marker, breaks: count }
}

fn paper_fit_images(node ui.TextViewNode, height f64) ui.TextViewNode {
	if node.kind == .image && node.height > height && node.width > 0 {
		return ui.TextViewNode{ ...node, width: node.width * height / node.height, height: height }
	}
	if node.children.len == 0 { return node }
	return ui.TextViewNode{ ...node, children: node.children.map(paper_fit_images(it, height)) }
}

fn (paper &PaperSnapshot) layout(width f64, height f64) ui.TextViewLayout {
	images := paper.images
	doc := ui.TextViewDocument{ ...paper.doc, root: paper_fit_images(paper.doc.root, height - 4) }
	layout := ui.text_view_layout(doc,
		paragraphs:paragraph_styles(doc)
		width:       width
		plugins: document_block_plugins(paper.diagrams, paper.cards, 1)
		code_header: false
		images:      fn [images] (url string, _ string) ui.TextViewImage {
			return ui.TextViewImage{ path: (images[url] or { ui.TextViewImage{} }).path }
		}
		style:       paper_style(height)
	)
	return center_block_images(paper.empty.restore(paper.code.restore(layout, paper.doc)), paper.center)
}

fn paper_style(height f64) ui.TextViewStyle {
	return ui.TextViewStyle{
		font_size: 11.5
		line_height: 1.52
		block_gap: 0.85
		min_table_gap: 46
		wrap_code: true
		image_height: math.min(140.0, height - 4)
	}
}
