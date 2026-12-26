module main

import math
import ui

fn test_reader_lays_out_viewport_and_prefetches_without_measuring_the_whole_document() {
	mut source := ''
	for i in 0 .. 240 {
		source += '## 标题 ${i}\n\nStandalone paragraph with a search needle ${i}.\n\n'
	}
	mut app := Desktop{ mode: .edit, source: source }
	app.update_preview()!
	assert !app.uses_reader_pages()
	app.read_only = true
	assert app.uses_reader_pages()
	frame := ui.rect(0, 0, 740, 620)
	initial := app.reader_display_layout(frame)
	assert app.reader_layout == none
	assert app.reader_pages.cache.len >= 2
	assert app.reader_pages.cache.len < app.reader_pages.pages.len / 4
	assert initial.height > frame.height * 20
	assert initial.items.any(it.text.contains('标题'))
	assert !initial.items.any(it.rendered_start >= app.preview.headings.last().range.start)

	range := app.preview.headings.last().range
	target := app.reader_layout_for_range(frame, range)
	line := target.range_rect(range.start, range.end)?
	app.preview_y = line.y
	visible := app.reader_display_layout(frame)
	assert visible.range_rect(range.start, range.end) != none
	assert app.reader_layout == none
	assert app.reader_pages.cache.len < app.reader_pages.pages.len / 4
	assert math.abs(app.preview_y - (visible.range_rect(range.start, range.end)?).y) < 2
}

fn test_reader_paging_preserves_global_order_and_checkbox_actions_after_eviction() {
	mut source := ''
	for i in 0 .. 32 {
		source += '## Part ${i}\n\n- [ ] task ${i}\n\n'
	}
	mut app := Desktop{ mode: .preview, source: source }
	app.update_preview()!
	app.prepare_reader_pages(740)
	last := app.reader_pages.pages.len - 1
	for index in 0 .. last + 1 {
		app.measure_reader_page(index)
	}
	layout := app.join_reader_pages(0, last)
	full := app.preview_task_layout(app.preview_layout(740))
	assert layout.items.filter(it.kind == .check).map(it.alt) == full.items.filter(it.kind == .check).map(it.alt)
	assert math.abs(layout.height - full.height) < f64(last + 2)
	app.measure_reader_page(0)
	original := app.reader_pages.cache[0].weight + app.reader_pages.cache[last].weight
	app.reader_pages.evict(last, last, original)
	assert app.reader_pages.cache.len == 2
	assert 0 in app.reader_pages.cache
	assert last in app.reader_pages.cache
	assert 1 !in app.reader_pages.cache
	assert app.reader_pages.weight <= original
}

fn test_reader_keeps_later_pages_after_inserting_a_block_and_rebases_link_actions() {
	mut source := ''
	for i in 0 .. 32 {
		source += 'Paragraph ${i} [local](note-${i}.md).\n\n'
	}
	mut app := Desktop{ source: source, mode: .preview }
	app.update_preview()!
	app.prepare_reader_pages(700)
	for i in 0 .. app.reader_pages.pages.len {
		app.measure_reader_page(i)
	}
	old_page := app.reader_pages.cache[2]
	old_link := old_page.layout.items.filter(it.link >= 0)[0]
	app.preview_y = app.reader_pages.tops()[2] + 5
	old_anchor := app.reader_pages.anchor(app.preview_y)
	prefix := '新段落 with a [new link](new.md).\n\n'
	app.source = prefix + source
	app.update_preview()!
	app.prepare_reader_pages(700)
	assert app.reader_pages.pages[0].end == 1
	assert 0 !in app.reader_pages.cache
	assert app.reader_pages.cache[3].last_used >= old_page.last_used
	assert app.reader_pages.cache[3].layout.items == old_page.layout.items
	assert app.reader_pages.anchor(app.preview_y).text == old_anchor.text + app.preview.doc.text.all_before('Paragraph 0').len
	layout := app.join_reader_pages(3, 3)
	link := layout.items.filter(it.link >= 0)[0]
	assert link.link == old_link.link + 1
	assert layout.document.links[link.link] == 'note-16.md'
	assert layout.document.text[link.rendered_start..link.rendered_end] == 'local'

	resize_anchor := app.reader_pages.anchor(app.preview_y)
	app.prepare_reader_pages(560)
	assert app.reader_pages.pages[0].end == 1
	assert app.reader_pages.anchor(app.preview_y).text == resize_anchor.text
}

fn test_reader_invalidates_distant_reference_uses_and_preserves_between_pages() {
	mut source := ''
	for i in 0 .. 40 {
		source += match i {
			1, 25 { 'Paragraph ${i} [shared][target].\n\n' }
			9 { 'Paragraph ${i} [other](other.md).\n\n' }
			else { 'Paragraph ${i}.\n\n' }
		}
	}
	source += '[target]: old.md\n'
	mut app := Desktop{ source: source, mode: .preview }
	app.update_preview()!
	app.prepare_reader_pages(720)
	for i in 0 .. app.reader_pages.pages.len {
		app.measure_reader_page(i)
	}
	entry := app.reader_pages.cache[1]
	app.source = source.replace('old.md', 'longer/new.md')
	app.update_preview()!
	app.prepare_reader_pages(720)
	assert 0 !in app.reader_pages.cache
	assert 3 !in app.reader_pages.cache
	assert app.reader_pages.cache[1] == entry
	assert 2 in app.reader_pages.cache
	assert 4 in app.reader_pages.cache
	app.measure_reader_page(3)
	layout := app.join_reader_pages(3, 3)
	hit := layout.items.filter(it.link >= 0)[0]
	assert layout.document.links[hit.link] == 'longer/new.md'
}

fn test_reader_reloads_footnote_links_when_numbering_changes() {
	mut source := ''
	for i in 0 .. 36 {
		source += match i {
			1 { 'Paragraph ${i} with a footnote[^first].\n\n' }
			24 { 'Paragraph ${i} with another footnote[^second].\n\n' }
			else { 'Paragraph ${i}.\n\n' }
		}
	}
	source += '[^first]: First footnote.\n\n[^second]: Second footnote.\n\n[^new]: New footnote.\n'
	mut app := Desktop{ source: source, mode: .preview }
	app.update_preview()!
	app.prepare_reader_pages(720)
	for i in 0 .. app.reader_pages.pages.len {
		app.measure_reader_page(i)
	}
	app.source = source.replace('Paragraph 0.', 'Paragraph 0 with a new footnote[^new].')
	app.update_preview()!
	app.prepare_reader_pages(720)
	assert 0 !in app.reader_pages.cache
	assert 1 in app.reader_pages.cache
	assert 2 in app.reader_pages.cache
	assert 3 !in app.reader_pages.cache
	app.measure_reader_page(3)
	layout := app.join_reader_pages(3, 3)
	hit := layout.items.filter(it.link >= 0)[0]
	assert layout.document.links[hit.link] == '#fn-3'
	assert layout.document.text[hit.rendered_start..hit.rendered_end].contains('3')
}

fn test_reader_preserves_unrelated_pages_after_enter_adds_a_list_item() {
	mut source := '- Parent\n\n'
	for i in 0 .. 32 {
		source += 'Paragraph ${i}.\n\n'
	}
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	app.prepare_reader_pages(720)
	for i in 0 .. app.reader_pages.pages.len {
		app.measure_reader_page(i)
	}
	previous := app.reader_pages.cache[2]
	app.set_source_caret('- Parent'.len)
	app.visual.active = 0
	assert app.apply_visual_enter('Parent', 6)
	app.type_in_visual_blank(app.current_blank()?, 'New item', 8)
	assert app.source.starts_with('- Parent\n- New item\n\n')
	app.mode = .preview
	app.prepare_reader_pages(720)
	assert 0 !in app.reader_pages.cache
	assert app.reader_pages.cache[2].layout.items == previous.layout.items
	assert app.reader_pages.cache[2].last_used == previous.last_used
}

fn test_reader_reuses_task_geometry_with_new_source_offsets() {
	mut source := ''
	for i in 0 .. 20 {
		source += 'Paragraph ${i}.\n\n- [ ] Task ${i}\n\n'
	}
	mut app := Desktop{ source: source, mode: .preview }
	app.update_preview()!
	app.prepare_reader_pages(700)
	for i in 0 .. app.reader_pages.pages.len {
		app.measure_reader_page(i)
	}
	previous := app.reader_pages.cache[2]
	app.source = source.replace('Paragraph 0.', 'Changed first paragraph with a longer title.')
	app.update_preview()!
	app.prepare_reader_pages(700)
	assert app.reader_pages.cache[2].layout.items == previous.layout.items
	layout := app.join_reader_pages(2, 2)
	tasks := layout.items.filter(it.kind == .check)
	assert tasks.len == 4
	for i, task in tasks {
		mark := (app.source.index('[ ] Task ${8 + i}') or { panic('missing task') }) + 1
		assert task.alt == preview_task_action + mark.str()
	}
}
