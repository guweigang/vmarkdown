module main

import time
import math
import ui

fn test_sheet_typing_cost() ! {
	source := 'A multilingual paragraph with 中文 and wrapped lines. '.repeat(3).trim_space()
	mut app := Desktop{ mode: .edit, paged: true, source: (source + '\n\n').repeat(650) }
	app.update_preview()!
	app.visual.active = 325
	app.preview_layout(940)
	mut hits := 0
	timer := time.new_stopwatch()
	for i in 0 .. 8 {
		block := app.preview.visual_blocks[325]
		span := block.spans[0]
		text := source + 'x'.repeat(i + 1)
		next := app.source[..span.source_start] + text + app.source[span.source_end..]
		if app.try_paragraph_update(next, block.range, text, span.source_start + text.len) {
			hits++
		} else {
			preview := app.edit_preview(next)!
			app.source = next
			app.replace_preview(preview)
		}
		app.preview_layout(940)
	}
	assert hits == 8
	println('PAGINATION 650 paragraphs, 8 edits, incremental=${hits}, elapsed=${timer.elapsed().milliseconds()}ms, pages=${app.sheets.count}')
}

fn test_pagination_splice_matches_cold_layout() ! {
	source := ('长段落 mixed text for wrapping. '.repeat(6).trim_space() + '\n\n').repeat(120)
	mut app := Desktop{ mode: .edit, paged: true, source: source }
	app.update_preview()!
	app.preview_layout(880)
	for i, word in ['新增一段'.repeat(150), '短文', 'edited '.repeat(40).trim_space(), '短',
		'长文'.repeat(200)] {
		index := [62, 62, 0, 119, 33][i]
		app.visual.active = index
		block := app.preview.visual_blocks[index]
		span := block.spans.first()
		next := app.source[..span.source_start] + word + app.source[span.source_end..]
		assert app.try_paragraph_update(next, block.range, word, span.source_start + word.len)
		actual := app.preview_layout(880)
		mut cold := Desktop{ mode: .edit, paged: true, source: next }
		cold.update_preview()!
		expected := cold.preview_layout(880)
		assert actual.height == expected.height
		assert actual.lines.len == expected.lines.len
		for n, row in actual.lines {
			assert math.abs(row.baseline - expected.lines[n].baseline) < 0.000001
			assert ui.TextViewLine{ ...row, baseline: expected.lines[n].baseline } == expected.lines[n], 'edit ${i}, line ${n}'
		}
		assert actual.items.len == expected.items.len
		for n, item in actual.items {
			assert math.abs(item.frame.y - expected.items[n].frame.y) < 0.000001
			assert ui.TextViewItem{ ...item, frame: ui.Rect{ ...item.frame, y: expected.items[n].frame.y } } == expected.items[n], 'edit ${i}, item ${n}'
		}
	}
}

fn test_print_boundaries_independent_of_zoom_and_spread() ! {
	section := '# 中文标题\n\n' + ('Text with **bold** and 中文. '.repeat(12) + '\n\n').repeat(12) + '| A | B |\n|---|---|\n| cell | value |\n\n~~~v\nprintln(1)\n~~~\n\n'
	for settings in ['', '{"paper":3,"horizontal":1,"margins":["12.5","13","17","14"]}'] {
		mut app := Desktop{ mode: .preview, paged: true, source: section + page_break_marker + '\n\n' + section, paper_options: settings }
		app.update_preview()!
		paper := app.paper_snapshot()!
		s := sheet_layout(settings, 800)
		printed := paper.layout(s.print_width, s.print_height)
		pages := paper_pages(printed, s.print_height, paper.marker)
		for zoom in [0, 75, 125, 200] {
			app.paper_zoom = zoom
			app.two_pages = zoom != 125
			lay := app.preview_layout(440 + zoom)
			cached := app.reader_layout or { panic('cache') }
			flow := cached.flow or { panic('flow') }
			assert flow.pages.len == pages.len
			for i, page in pages {
				assert page.start == flow.pages[i].start, 'start ${i}'
				assert page.end == flow.pages[i].end, 'end ${i} ${page.end} / ${flow.pages[i].end}'
				mut text := ''
				for idx in page.items {
					if printed.items[idx].kind == .text { text += printed.items[idx].text }
				}
				mut displayed := ''
				for item in lay.items {
					if item.kind != .text { continue }
					r := lay.lines[item.line].frame
					x := app.sheets.x + app.sheets.column(i)
					y := app.sheets.origin(i)
					if r.x >= x && r.x < x + app.sheets.width && r.y >= y && r.y < y + app.sheets.height {
						displayed += item.text
					}
				}
				assert text == displayed, 'page ${i} zoom ${zoom} bytes ${text.len} / ${displayed.len}'
			}
		}
	}
}

fn test_orphans_and_widows() {
	for start in [30, 10] {
		mut lines := []ui.TextViewLine{}
		for i in 0 .. 4 {
			lines << ui.TextViewLine{ frame: ui.rect(0, start + i * 10, 50, 10), rendered_start: i, rendered_end: i + 1 }
		}
		lay := ui.TextViewLayout{ lines: lines, height: start + 40.0 }
		assert paginate(lay, 40, '', false, PageChange{})[0].end == 40
		assert paginate(lay, 40, '', true, PageChange{})[0].end == 30
		assert paginate(lay, 8, '', true, PageChange{}).last().end == lay.height
	}
}
