module main

import math
import ui

const reader_page_blocks = 8
const reader_cache_budget = 4 * 1024 * 1024

struct ReaderPage {
	first       int
	end         int
	text_end    int
	first_image int
	first_link  int
	first_task  int
	task_end    int
	gap         f64
mut:
	height f64
}

struct ReaderPageCounts {
mut:
	images int
	links  int
	tasks  int
}

struct ReaderPageLayout {
	layout ui.TextViewLayout
	weight int
mut:
	last_used    u64
	offset_shift int
	link_shift   int
}

struct ReaderPages {
mut:
	width  f64
	exact  bool
	stale  bool
	assets int
	dark   bool
	doc    ui.TextViewDocument
	pages  []ReaderPage
	cache  map[int]ReaderPageLayout
	weight int
	clock  u64
}

struct ReaderAnchor {
	page        int
	inner       f64
	text        int = -1
	line_offset f64
}

fn (app &Desktop) uses_reader_pages() bool {
	return !app.paged && app.reading_surface()
		&& app.preview.doc.root.children.len > reader_page_blocks
		&& !app.preview.doc.source.contains(format_prefix)
		&& !app.preview.doc.source.contains(grid_prefix)
		&& !app.preview.doc.source.contains(book_prefix)
}

fn (mut app Desktop) prepare_reader_pages(width f64) {
	content_width := math.max(100.0, width - 2 * reader_inset(width))
	exact := ui.text_measurement_exact()
	window := unsafe { desktop }
	assets := window.remote_images.revision + window.mermaid_renderer.revision
	dark := app.preview.mermaid.len > 0 && desktop_is_dark()
	if app.reader_pages.width == content_width && app.reader_pages.exact == exact
		&& !app.reader_pages.stale && app.reader_pages.pages.len > 0
		&& app.reader_pages.assets == assets && app.reader_pages.dark == dark {
		return
	}
	app.resolve_images()
	app.resolve_mermaid()
	$if macos { app.resolve_block_views() }
	had_pages := app.reader_pages.pages.len > 0
	mut anchor := app.reader_pages.anchor(app.preview_y)
	doc := app.reader_page_document()
	if app.reader_pages.width == content_width && app.reader_pages.exact == exact {
		app.reader_pages, anchor = reuse_reader_pages(app.reader_pages, doc, anchor)
	} else if had_pages && app.reader_pages.doc.source == doc.source
		&& app.reader_pages.doc.root.children.len == doc.root.children.len {
		// Keep anchored page boundaries across a resize. Only the measured
		// geometry is invalid at the new width.
		ends := app.reader_pages.pages.map(it.end)
		app.reader_pages = reader_pages_with_ends(doc, content_width, exact, ends)
	} else {
		app.reader_pages = new_reader_pages(doc, content_width, exact)
		if anchor.text >= 0 {
			anchor = ReaderAnchor{ ...anchor, page: app.reader_pages.page_for_text(anchor.text) }
		} else {
			anchor = ReaderAnchor{ ...anchor, page: math.max(0, math.min(anchor.page, app.reader_pages.pages.len - 1)) }
		}
	}
	app.reader_pages.assets = assets
	app.reader_pages.dark = dark
	resuming := app.suspended_read_position != none
	if suspended := app.suspended_read_position {
		page := if suspended.text >= 0 {
			app.reader_pages.page_for_text(suspended.text)
		} else {
			math.max(0, math.min(suspended.page, app.reader_pages.pages.len - 1))
		}
		anchor = ReaderAnchor{ ...suspended, page: page }
		app.suspended_read_position = none
	}
	if (had_pages || resuming) && app.preview_y > 0 {
		app.measure_reader_page(anchor.page)
		app.adjust_reader_position(app.reader_pages.anchor_offset(anchor))
	}
}

fn new_reader_pages(doc ui.TextViewDocument, width f64, exact bool) ReaderPages {
	mut ends := []int{}
	for first := 0; first < doc.root.children.len; first += reader_page_blocks {
		ends << math.min(first + reader_page_blocks, doc.root.children.len)
	}
	return reader_pages_with_ends(doc, width, exact, ends)
}

fn reader_pages_with_ends(doc ui.TextViewDocument, width f64, exact bool, ends []int) ReaderPages {
	nodes := doc.root.children
	mut pages := []ReaderPage{cap: ends.len}
	mut counts := ReaderPageCounts{}
	mut first := 0
	for end in ends {
		first_link := counts.links
		first_image := counts.images
		first_task := counts.tasks
		mut height := 0.0
		mut text_end := if pages.len > 0 { pages.last().text_end } else { 0 }
		for i in first .. end {
			node := nodes[i]
			reader_page_counts(node, mut counts)
			height += estimated_reader_block(node, width)
			text_end = math.max(text_end, node.rendered_end)
			if i > first {
				height += reader_block_gap(node)
			}
		}
		pages << ReaderPage{
			first:       first
			end:         end
			text_end:    text_end
			first_image: first_image
			first_link:  first_link
			first_task:  first_task
			task_end:    counts.tasks
			gap:         if first > 0 { reader_block_gap(nodes[first]) } else { 0.0 }
			height:      height
		}
		first = end
	}
	return ReaderPages{ width: width, exact: exact, doc: doc, pages: pages }
}

fn reader_page_counts(node ui.TextViewNode, mut counts ReaderPageCounts) {
	if node.kind == .image {
		counts.images++
	} else if node.kind == .link {
		counts.links++
	} else if node.kind == .list_item && node.task != .plain {
		counts.tasks++
	}
	for child in node.children {
		reader_page_counts(child, mut counts)
	}
}

fn reader_em() f64 {
	return $if windows || linux { 16.0 * 4 / 3 } $else { 16.0 }
}

fn reader_block_gap(node ui.TextViewNode) f64 {
	scale := if node.kind != .heading {
		1.0
	} else if node.level <= 2 {
		1.7
	} else {
		1.35
	}
	return math.round(reader_em() * 1.18 * scale)
}

fn estimated_reader_block(node ui.TextViewNode, width f64) f64 {
	line := math.ceil(reader_em() * 1.73)
	columns := math.max(12.0, (width - 2 * reader_padding) / (reader_em() * 0.6))
	if node.kind in [.list, .list_item, .blockquote, .table, .table_row] && node.children.len > 0 {
		mut height := 0.0
		for child in node.children {
			height += estimated_reader_block(child, math.max(100, width - reader_em()))
		}
		return height
	}
	if node.kind == .code_block {
		mut height := line
		for child in node.children {
			height += math.max(1, math.ceil(f64(child.text.len) / columns)) * line
		}
		return height
	}
	if node.kind == .paragraph && node.children.len == 1 && node.children[0].kind == .image {
		image := node.children[0]
		return if image.height > 0 && image.width > 0 {
			image.height * math.min(1, (width - 2 * reader_padding) / image.width)
		} else {
			200.0
		}
	}
	if node.kind == .heading {
		heading := if node.level <= 2 { 2.0 } else { 1.2 }
		return math.max(1, math.ceil(f64(node.rendered_end - node.rendered_start) * heading / columns)) * line * heading
	}
	return math.max(1, math.ceil(f64(node.rendered_end - node.rendered_start) / columns)) * line
}

fn (book &ReaderPages) tops() []f64 {
	mut tops := []f64{cap: book.pages.len + 1}
	mut y := reader_padding
	for page in book.pages {
		y += page.gap
		tops << y
		y += page.height
	}
	tops << y + reader_padding
	return tops
}

fn reader_page_at(tops []f64, y f64) int {
	mut low := 1
	mut high := tops.len - 1
	for low < high {
		mid := low + (high - low) / 2
		if tops[mid] <= y {
			low = mid + 1
		} else {
			high = mid
		}
	}
	return low - 1
}

fn (book &ReaderPages) anchor(offset f64) ReaderAnchor {
	if book.pages.len == 0 {
		return ReaderAnchor{}
	}
	tops := book.tops()
	page := reader_page_at(tops, offset)
	inner := offset - tops[page]
	if entry := book.cache[page] {
		for line in entry.layout.lines {
			if line.container == -1 && line.rendered_start >= 0
				&& line.frame.y - reader_padding + line.frame.height > inner {
				return ReaderAnchor{
					page:        page
					inner:       inner
					text:        line.rendered_start + entry.offset_shift
					line_offset: inner - line.frame.y + reader_padding
				}
			}
		}
	}
	return ReaderAnchor{ page: page, inner: inner }
}

fn (book &ReaderPages) anchor_offset(anchor ReaderAnchor) f64 {
	page := book.pages[anchor.page] or { return 0 }
	top := book.tops()[anchor.page]
	if anchor.text >= 0 {
		if entry := book.cache[anchor.page] {
			for line in entry.layout.lines {
				if line.container == -1 && line.rendered_start >= 0
					&& (line.rendered_end + entry.offset_shift > anchor.text
						|| line.rendered_start + entry.offset_shift >= anchor.text) {
					return math.max(0, top + line.frame.y - reader_padding + anchor.line_offset)
				}
			}
		}
	}
	return math.max(0, top + math.min(anchor.inner, math.max(0, page.height - 1)))
}

fn (mut app Desktop) measure_reader_page(index int) {
	page := app.reader_pages.pages[index] or { return }
	app.reader_pages.clock++
	if mut cached := app.reader_pages.cache[index] {
		cached.last_used = app.reader_pages.clock
		app.reader_pages.cache[index] = cached
		return
	}
	doc := app.reader_pages.doc
	fragment := ui.TextViewDocument{
		...doc
		root: ui.TextViewNode{ ...doc.root, children: doc.root.children[page.first..page.end] }
	}
	layout := ui.text_view_layout(fragment, app.reader_layout_config(app.reader_pages.width))
	restored := app.preview.empty_items.restore(app.preview.code_layout.restore(layout, app.preview.doc))
	centered := app.preview.center_images.filter(it >= page.first_image).map(it - page.first_image)
	placed := center_block_images(restored, centered)
	mut bytes := placed.lines.len * int(sizeof(ui.TextViewLine)) + placed.items.len * int(sizeof(ui.TextViewItem))
	for item in placed.items {
		bytes += item.text.len + item.path.len + item.alt.len
	}
	app.reader_pages.pages[index].height = math.max(0, placed.height - 2 * reader_padding)
	app.reader_pages.cache[index] = ReaderPageLayout{
		layout:    ui.TextViewLayout{ ...placed, document: ui.TextViewDocument{} }
		weight:    bytes
		last_used: app.reader_pages.clock
	}
	app.reader_pages.weight += bytes
}

fn (mut book ReaderPages) evict(first int, last int, budget int) {
	for book.weight > budget {
		mut oldest := book.clock + 1
		mut victim := -1
		for index, entry in book.cache {
			if (index < first || index > last) && entry.last_used < oldest {
				oldest = entry.last_used
				victim = index
			}
		}
		if victim < 0 {
			break
		}
		book.weight -= book.cache[victim].weight
		book.cache.delete(victim)
	}
}

fn (mut app Desktop) adjust_reader_position(offset f64) {
	$if windows {
		// While the thumb owns the scrollbar, page-height estimates may
		// change the range but must not move the user's current position.
		if ui.windows_scroll_has_capture(ui.text_view_scroll_id(preview_id)) {
			return
		}
	}
	if math.abs(app.preview_y - offset) > 0.5 {
		app.preview_y = offset
		if app.id != '' && app.reader_scroll == none {
			id := app.id
			ui.after(0, fn [id] () { apply_pending_reader_scroll(id) })
		}
		app.reader_scroll = offset
	}
}

fn apply_pending_reader_scroll(id string) {
	mut app := (unsafe { desktop }).current()
	if app.id != id {
		return
	}
	offset := app.reader_scroll or { return }
	app.reader_scroll = none
	if app.uses_reader_pages() {
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), offset)
	}
}

fn (mut app Desktop) reader_display_layout(frame ui.Rect) ui.TextViewLayout {
	if !app.uses_reader_pages() {
		return app.preview_layout(frame.width)
	}
	app.prepare_reader_pages(frame.width)
	anchor := app.reader_pages.anchor(app.preview_y)
	top := app.reader_pages.tops()[anchor.page]
	last_page := app.reader_pages.pages.len - 1
	mut first := anchor.page
	mut last := anchor.page
	app.measure_reader_page(anchor.page)
	mut remaining := math.max(1, frame.height) + math.max(0, anchor.inner)
	for last < last_page && app.reader_pages.pages[last].height < remaining {
		remaining -= app.reader_pages.pages[last].height
		last++
		app.measure_reader_page(last)
	}
	// Keep one page behind and prefetch one past the visible pages.
	if last < last_page {
		last++
		app.measure_reader_page(last)
	}
	if first > 0 {
		first--
		app.measure_reader_page(first)
	}
	if app.preview_y > 0 {
		next_top := app.reader_pages.tops()[anchor.page]
		changed := math.abs(next_top - top) > 0.5
			|| anchor.inner >= app.reader_pages.pages[anchor.page].height
		if changed {
			app.adjust_reader_position(app.reader_pages.anchor_offset(anchor))
		}
	}
	layout := app.join_reader_pages(first, last)
	$if windows {
		tops := app.reader_pages.tops()
		app.reader_mount_top = if first == 0 { 0.0 } else { tops[first] }
		app.reader_mount_bottom = if last == last_page { math.inf(1) } else { tops[last + 1] }
	}
	app.reader_pages.evict(first, last, reader_cache_budget)
	return layout
}

fn (app &Desktop) join_reader_pages(first int, last int) ui.TextViewLayout {
	tops := app.reader_pages.tops()
	mut items := []ui.TextViewItem{}
	mut lines := []ui.TextViewLine{}
	for index in first .. last + 1 {
		page := app.reader_pages.pages[index]
		entry := app.reader_pages.cache[index] or { continue }
		end := math.min(page.task_end, app.preview.task_marks.len)
		start := math.min(page.first_task, end)
		layout := app.preview_task_slice(entry.layout, app.preview.task_marks[start..end])
		y := tops[index] - reader_padding
		item_start := items.len
		line_start := lines.len
		for item in layout.items {
			items << ui.TextViewItem{
				...item
				alt:            rebase_edit_target(item.alt, 0, entry.offset_shift)
				frame:          paragraph_rect_at(item.frame, y)
				container:      rebase_paragraph_offset(item.container, 0, item_start)
				line:           rebase_paragraph_offset(item.line, 0, line_start)
				link:           rebase_paragraph_offset(item.link, 0, entry.link_shift)
				rendered_start: rebase_paragraph_offset(item.rendered_start, 0, entry.offset_shift)
				rendered_end:   rebase_paragraph_offset(item.rendered_end, 0, entry.offset_shift)
			}
		}
		for line in layout.lines {
			lines << paragraph_layout_line(line, y, entry.offset_shift, 0, item_start, 0)
		}
	}
	return ui.TextViewLayout{
		document: app.preview.doc
		style:    app.reader_pages.cache[first].layout.style
		width:    app.reader_pages.width
		height:   tops.last()
		items:    items
		lines:    lines
	}
}

fn (mut app Desktop) reader_layout_for_range(frame ui.Rect, range ui.TextViewRange) ui.TextViewLayout {
	if !app.uses_reader_pages() {
		return app.preview_layout(frame.width)
	}
	app.prepare_reader_pages(frame.width)
	index := app.reader_pages.page_for_text(range.start)
	app.measure_reader_page(index)
	return app.join_reader_pages(index, index)
}

fn (book &ReaderPages) page_for_text(offset int) int {
	mut low := 0
	mut high := book.pages.len - 1
	for low < high {
		mid := low + (high - low) / 2
		if book.pages[mid].text_end <= offset {
			low = mid + 1
		} else {
			high = mid
		}
	}
	return low
}

fn (app &Desktop) reader_page_document() ui.TextViewDocument {
	mut doc := if app.mermaid_images.len > 0 {
		app.mermaid_doc
	} else {
		ui.TextViewDocument{ ...app.preview.doc, root: app.preview.empty_items.root }
	}
	if app.cards.len > 0 { doc = ui.TextViewDocument{ ...doc, root: card_root(doc.root, app.cards) } }
	if app.images.len > 0 {
		doc = ui.TextViewDocument{ ...doc, root: size_preview_images(doc.root, app.images) }
	}
	return doc
}

// A proven local edit keeps the page boundaries. Drop the layout for the
// affected page and translate the cached rendered offsets of later pages.
fn (mut app Desktop) update_reader_pages(update ParagraphUpdate, range ui.TextViewRange) {
	mut book := &app.reader_pages
	if book.stale || book.pages.len == 0 {
		return
	}
	doc := app.reader_page_document()
	if doc.root.children.len != book.doc.root.children.len {
		book.stale = true
		return
	}
	mut dirty := 0
	for dirty + 1 < book.pages.len && update.root_index >= book.pages[dirty].end {
		dirty++
	}
	book.doc = doc
	for i := dirty; i < book.pages.len; i++ {
		page := book.pages[i]
		book.pages[i] = ReaderPage{
			...page
			text_end: rebase_paragraph_offset(page.text_end, range.end, update.delta)
		}
		if entry := book.cache[i] {
			if i == dirty {
				book.weight -= entry.weight
				book.cache.delete(i)
				continue
			}
			book.cache[i] = ReaderPageLayout{
				...entry
				offset_shift: entry.offset_shift + update.delta
			}
		}
	}
}
