module main

$if desktop_scintilla_probe ? {
	import os
	import time
	import ui

	#flag windows -I @VMODROOT/.ci-deps/scintilla/include
	#include "@VMODROOT/desktop/tests/scintilla-probe-windows.h"

	fn C.vmd_sci_open(&u16) int
	fn C.vmd_sci_close()
	fn C.vmd_sci_hide()
	fn C.vmd_comparison_show(int)
	fn C.vmd_sci_text(&char)
	fn C.vmd_sci_replace(&char)
	fn C.vmd_sci_undo()
	fn C.vmd_sci_length() int
	fn C.vmd_sci_get_text(int, &char)
	fn C.vmd_sci_caret_to(int)
	fn C.vmd_sci_caret() int
	fn C.vmd_sci_next() int
	fn C.vmd_comparison_begin_style(int)
	fn C.vmd_comparison_end_style(int)
	fn C.vmd_sci_color(int, int)
	fn C.vmd_sci_style(int, int, int)
	fn C.vmd_sci_style_at(int) int
	fn C.vmd_rich_source_color() int
	fn C.vmd_comparison_freeze(int, int)
	fn C.vmd_comparison_wrap_count(int) int
	fn C.vmd_comparison_char(int, int)
	fn C.vmd_comparison_present(int) int

	fn source_probe_runs(source string) []ui.TextRun {
		theme := ui.code_editor_theme(false)
		return ui.code_highlight_runs(ui.CodeHighlightConfig{
			text:     source
			language: .markdown
			base:     ui.TextStyle{ color: theme.foreground, size: 15 }
			theme:    theme
		})
	}

	fn source_probe_style(scintilla int, runs []ui.TextRun, mut colors map[u32]int, start int, caret int) {
		C.vmd_comparison_begin_style(scintilla)
		defer { C.vmd_comparison_end_style(scintilla) }
		mut offset := start
		for run in runs {
			if scintilla == 1 {
				color := run.style.color
				style := if id := colors[color] {
					id
				} else {
					id := colors.len + 40
					C.vmd_sci_color(id, int(color))
					colors[color] = id
					id
				}
				C.vmd_sci_style(offset, run.text.len, style)
				offset += run.text.len
			} else {
				length := rich_probe_units(run.text)
				C.vmd_rich_select(1, offset, offset + length)
				C.vmd_rich_format(1, int(run.style.color), 0)
				offset += length
			}
		}
		if scintilla == 0 {
			C.vmd_rich_select(1, caret, caret)
		}
	}

	fn source_probe_scintilla_text() string {
		mut buffer := []u8{len: C.vmd_sci_length() + 1}
		C.vmd_sci_get_text(buffer.len, &char(buffer.data))
		return unsafe { cstring_to_vstring(&char(buffer.data)) }
	}

	fn source_probe_fixture() ! {
		line := 'Long paragraph 中文🙂 '.repeat(64)
		content := '# Heading 中文🙂\r\n\r\n**Exact** source 中文🙂 position.\r\n\r\n'
		needle := '中文🙂 position'
		position := content.index(needle) or { return error('Missing Unicode fixture text') }
		preview := build_preview(content)!
		mut app := Desktop{ source: content, preview: preview }
		C.vmd_comparison_show(1)
		C.vmd_sci_text(content.str)
		rich_probe_check(source_probe_scintilla_text() == content, 'Scintilla did not preserve the original bytes and CRLF')!
		C.vmd_sci_caret_to(position)
		rich_probe_check(C.vmd_sci_caret() == position, 'Scintilla did not return the Markdown byte offset')!
		rich_probe_check(C.vmd_sci_next() == position + '中'.len, 'Scintilla split a UTF-8 character')!
		C.vmd_sci_caret_to(position + '中文'.len)
		before_emoji := C.vmd_sci_caret()
		rich_probe_check(C.vmd_sci_next() == before_emoji + '🙂'.len, 'Scintilla split the emoji')!
		C.vmd_sci_replace(c'稿')
		rich_probe_check(source_probe_scintilla_text() == content[..before_emoji] + '稿' + content[before_emoji..],
			'Scintilla did not commit Unicode text at the byte offset')!
		C.vmd_sci_undo()
		rich_probe_check(source_probe_scintilla_text() == content, 'Scintilla undo did not restore the exact source bytes')!

		C.vmd_sci_caret_to(before_emoji)
		app.set_source_caret(C.vmd_sci_caret())
		index := app.block_for_source() or { return error('No rendered block at the Scintilla caret') }
		block := app.preview.visual_blocks[index]
		target := block.rendered_position(app.source_caret())
		rich_probe_check(block.source_position(target) == before_emoji, 'VMarkdown did not round-trip the Scintilla caret through rendered text')!
		C.vmd_sci_hide()
		C.vmd_rich_mode(0)
		rich_probe_load_preview(preview)!
		rendered := preview.doc.text[block.range.start..block.range.end]
		native_start := rich_probe_find(0, rendered)!
		native_target := native_start + rich_probe_units(preview.doc.text[block.range.start..target])
		C.vmd_rich_select(0, native_target, native_target)
		rich_probe_check(C.vmd_rich_caret(0) == native_target, 'Rendered RichEdit did not restore the mapped Unicode caret')!
		C.vmd_comparison_show(1)
		rich_probe_check(C.vmd_sci_caret() == before_emoji, 'Scintilla lost the caret after switching back from rendered Edit')!
		for scintilla in [0, 1] {
			C.vmd_comparison_show(scintilla)
			if scintilla == 1 {
				C.vmd_sci_text(line.str)
			} else {
				C.vmd_rich_source_text(line.to_wide())
			}
			rich_probe_check(C.vmd_comparison_wrap_count(scintilla) > 1,
				'The source control did not soft-wrap a long line')!
		}
		println('PASS: Scintilla preserved CRLF and UTF-8 exactly, handled Unicode insertion and undo, synchronized the caret with rendered Edit, and both source controls soft-wrapped.')
	}

	fn source_probe_compare(path string) ! {
		dll := os.getenv('VMD_PROBE_SCINTILLA')
		if dll == '' || C.vmd_sci_open(dll.to_wide()) == 0 {
			return error('Could not open the staged Scintilla DirectWrite control and RichEdit TOM')
		}
		defer { C.vmd_sci_close() }
		source_probe_fixture()!
		source := os.read_file(path)!.replace('\r\n', '\n')
		prefix := source + '\n\n'
		first_line := '## Source highlight input '
		content := prefix + first_line
		runs := source_probe_runs(content)
		rich_probe_check(runs.len > 1, 'Document must exercise multiple Markdown colors')!
		mut colors := map[u32]int{}
		for round in 0 .. 3 {
			for run in 0 .. 2 {
				scintilla := (round + run) % 2
				label := if scintilla == 1 { 'Scintilla' } else { 'RichEdit' }
				C.vmd_comparison_show(scintilla)
				if scintilla == 1 {
					C.vmd_sci_text(content.str)
				} else {
					C.vmd_rich_source_text(content.to_wide())
				}
				start := if scintilla == 1 { prefix.len } else { rich_probe_units(prefix) }
				initial_caret := if scintilla == 1 {
					content.len
				} else {
					rich_probe_units(content)
				}
				started := time.sys_mono_now()
				C.vmd_comparison_freeze(scintilla, 1)
				source_probe_style(scintilla, runs, mut colors, 0, initial_caret)
				C.vmd_comparison_freeze(scintilla, 0)
				initial_ms := f64(time.sys_mono_now() - started) / 1e6
				if scintilla == 1 {
					rich_probe_check(C.vmd_sci_style_at(start) == colors[source_probe_runs(first_line)[0].style.color],
						'Scintilla did not apply the shared Markdown highlighter')!
					C.vmd_sci_caret_to(initial_caret)
				} else {
					C.vmd_rich_select(1, start, start + 1)
					rich_probe_check(C.vmd_rich_source_color() == int(source_probe_runs(first_line)[0].style.color),
						'RichEdit did not apply the shared Markdown highlighter')!
					C.vmd_rich_select(1, initial_caret, initial_caret)
				}
				rich_probe_check(C.vmd_comparison_present(scintilla) != 0, 'Initial compositor synchronization failed')!
				mut timings := []f64{cap: 90}
				mut line := first_line
				for i in 0 .. 90 {
					letter := int(`a`) + i % 26
					after_key := time.sys_mono_now()
					C.vmd_comparison_char(scintilla, letter)
					line += u8(letter).ascii_str()
					source_probe_style(scintilla, source_probe_runs(line), mut colors, start,
						initial_caret + i + 1)
					rich_probe_check(C.vmd_comparison_present(scintilla) != 0, 'Per-edit compositor synchronization failed')!
					timings << f64(time.sys_mono_now() - after_key) / 1e6
				}
				if scintilla == 1 {
					rich_probe_check(source_probe_scintilla_text() == prefix + line, 'Scintilla did not retain the exact input sequence')!
				} else {
					end := rich_probe_find(1, line)!
					rich_probe_check(end == start && C.vmd_rich_caret(1) == start + rich_probe_units(line),
						'RichEdit did not retain the exact input sequence and caret')!
				}
				timings.sort()
				println('Source comparison ${label} round ${round + 1}: ${source.len} Markdown bytes, ${runs.len} shared initial color runs in ${initial_ms:.2f} ms, 90 WM_CHAR + changed-line highlighting + repaint/compositor wait P95 ${timings[85]:.2f} ms.')
			}
		}
	}
}
