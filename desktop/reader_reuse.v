module main

import math
import strings
import ui

// Resolved HTML captures cross-block dependencies. A changed reference
// definition produces different hrefs at its sites, even on distant pages.
fn reader_block_keys(doc ui.TextViewDocument) []string {
	mut keys := []string{cap: doc.root.children.len}
	for node in doc.root.children {
		keys << if node.source_start >= 0 && node.source_start < node.source_end
			&& node.source_end <= doc.source.len && reusable_reader_node(node) {
			reader_block_html(doc.source[node.source_start..node.source_end])
		} else {
			''
		}
	}
	return keys
}

// Task-action offsets belong to the source map. They are wired from the
// current preview when a page is mounted and don't affect its geometry.
fn reader_block_html(html string) string {
	prefix := task_offset_attribute
	if !html.contains(prefix) {
		return html
	}
	mut result := strings.new_builder(html.len)
	mut from := 0
	for {
		start := html.index_after(prefix, from) or { break }
		value := start + prefix.len
		end := html.index_after('"', value) or { return html }
		result.write_string(html[from..value])
		from = end
	}
	result.write_string(html[from..])
	return result.str()
}

fn reusable_reader_node(node ui.TextViewNode) bool {
	// These blocks use layout resources or projected source positions in
	// addition to their HTML. They are laid out again on demand.
	if node.kind in [.image, .code_block, .table, .frontmatter] || node.text == empty_edit_marker {
		return false
	}
	return node.children.all(reusable_reader_node(it))
}

fn reader_page_match(before []string, after []string, old_doc ui.TextViewDocument, new_doc ui.TextViewDocument, old ReaderPage, start int) bool {
	count := old.end - old.first
	if start + count > after.len {
		return false
	}
	offset := new_doc.root.children[start + count - 1].rendered_end -
		old_doc.root.children[old.end - 1].rendered_end
	for local in 0 .. count {
		key := before[old.first + local]
		if key == '' || key != after[start + local]
			|| !reader_nodes_match(old_doc.root.children[old.first + local],
				new_doc.root.children[start + local], offset) {
			return false
		}
	}
	return true
}

fn reader_nodes_match(old ui.TextViewNode, next ui.TextViewNode, offset int) bool {
	// Projections such as block citations can change formatting while the
	// renderer's HTML stays the same. Compare that layout input as well.
	if old.kind != next.kind || old.text != next.text || old.level != next.level
		|| old.ordered != next.ordered || old.start != next.start || old.tight != next.tight
		|| old.task != next.task || old.url != next.url || old.children.len != next.children.len {
		return false
	}
	if old.kind in [.text, .code_span, .soft_break, .hard_break]
		&& (old.rendered_start + offset != next.rendered_start
			|| old.rendered_end + offset != next.rendered_end) {
		return false
	}
	for i, child in old.children {
		if !reader_nodes_match(child, next.children[i], offset) {
			return false
		}
	}
	return true
}

// Realign the previous page boundaries with surviving groups of blocks. New
// blocks get their own pages, so inserting one paragraph doesn't cause every
// following page to be measured again.
fn reuse_reader_pages(previous ReaderPages, doc ui.TextViewDocument, anchor ReaderAnchor) (ReaderPages, ReaderAnchor) {
	if previous.cache.len == 0 || doc.root.children.len == 0 {
		return new_reader_pages(doc, previous.width, previous.exact), anchor
	}
	before := reader_block_keys(previous.doc)
	after := reader_block_keys(doc)
	mut positions := map[string][]int{}
	for i, key in after {
		if key != '' {
			positions[key] << i
		}
	}
	mut ends := []int{}
	mut retained := map[int]int{}
	mut first := 0
	mut displacement := 0
	for old_index, old in previous.pages {
		// Small pages were gaps between retained groups. Regroup them so
		// repeated insertions at a boundary don't create one page per block.
		if old_index !in previous.cache
			|| (old.end - old.first < reader_page_blocks && old_index != previous.pages.len - 1) {
			continue
		}
		key := before[old.first]
		preferred := old.first + displacement
		mut match_at := -1
		if preferred >= first && reader_page_match(before, after, previous.doc, doc, old, preferred) {
			match_at = preferred
		} else {
			mut distance := max_int
			for start in positions[key] {
				if start < first {
					continue
				}
				delta := math.abs(start - preferred)
				if delta < distance && reader_page_match(before, after, previous.doc, doc, old, start) {
					match_at = start
					distance = delta
				}
			}
		}
		if match_at < 0 {
			continue
		}
		for first < match_at {
			first = math.min(first + reader_page_blocks, match_at)
			ends << first
		}
		displacement = first - old.first
		retained[ends.len] = old_index
		first += old.end - old.first
		ends << first
	}
	for first < after.len {
		first = math.min(first + reader_page_blocks, after.len)
		ends << first
	}
	mut book := reader_pages_with_ends(doc, previous.width, previous.exact, ends)
	book.clock = previous.clock
	mut next_anchor := ReaderAnchor{ page: math.min(anchor.page, book.pages.len - 1), inner: anchor.inner }
	mut restored_anchor := false
	for current, old_index in retained {
		old := previous.pages[old_index]
		entry := previous.cache[old_index]
		page := book.pages[current]
		offset := page.text_end - old.text_end
		book.pages[current].height = old.height
		book.cache[current] = ReaderPageLayout{
			...entry
			offset_shift: entry.offset_shift + offset
			link_shift:   entry.link_shift + page.first_link - old.first_link
		}
		book.weight += entry.weight
		if anchor.page == old_index {
			restored_anchor = true
			next_anchor = ReaderAnchor{
				...anchor
				page: current
				text: rebase_paragraph_offset(anchor.text, 0, offset)
			}
		}
	}
	if !restored_anchor && anchor.text >= 0 && anchor.page < previous.pages.len {
		old := previous.pages[anchor.page]
		preferred := book.pages[next_anchor.page].first
		mut nearest := max_int
		for i in old.first .. old.end {
			node := previous.doc.root.children[i]
			if node.rendered_start > anchor.text || anchor.text >= node.rendered_end {
				continue
			}
			for target in positions[before[i]] {
				distance := math.abs(target - preferred - i + old.first)
				new_node := doc.root.children[target]
				offset := new_node.rendered_end - node.rendered_end
				if distance >= nearest || !reader_nodes_match(node, new_node, offset) {
					continue
				}
				for current, page in book.pages {
					if page.first <= target && target < page.end {
						next_anchor = ReaderAnchor{ ...anchor, page: current, text: anchor.text + offset }
						nearest = distance
						break
					}
				}
			}
		}
	}
	return book, next_anchor
}
