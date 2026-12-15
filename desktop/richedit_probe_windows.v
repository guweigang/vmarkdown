module main

$if desktop_richedit_probe ? {
	import os
	import strings
	import ui

	#flag windows -ldwmapi
	#include "@VMODROOT/desktop/tests/richedit-probe-windows.h"

	fn C.vmd_rich_open() int
	fn C.vmd_rich_close()
	fn C.vmd_rich_mode(int)
	fn C.vmd_rich_source_text(&u16)
	fn C.vmd_rich_load(&char) int
	fn C.vmd_rich_find(int, &u16) int
	fn C.vmd_rich_select(int, int, int)
	fn C.vmd_rich_caret(int) int
	fn C.vmd_rich_range(int, int, &u16)
	fn C.vmd_rich_replace(&u16)
	fn C.vmd_rich_undo(int)
	fn C.vmd_rich_char(int, int)
	fn C.vmd_rich_format(int, int, int)
	fn C.vmd_rich_strike_color(int) int
	fn C.vmd_rich_in_table() int
	fn C.vmd_rich_scroll(int) int
	fn C.vmd_rich_drag_scrollbar(int) int
	fn C.vmd_rich_timed_character(int, u16) f64

	fn rich_probe_units(value string) int {
		mut units := 0
		for character in value.runes() {
			units += if character > 0xffff { 2 } else { 1 }
		}
		return units
	}

	fn rich_probe_text(mut rtf strings.Builder, value string) {
		for character in value.runes() {
			match character {
				`\\`, `{`, `}` {
					rtf.write_u8(`\\`)
					rtf.write_u8(u8(character))
				}
				`\r` {}
				`\n` { rtf.write_string(r'\line ') }
				`\t` { rtf.write_string(r'\tab ') }
				else {
					if character <= 0x7f {
						rtf.write_u8(u8(character))
					} else if character <= 0xffff {
						rtf.write_string('\\u${i16(character)}?')
					} else {
						offset := int(character) - 0x10000
						rtf.write_string('\\u${i16(0xd800 + (offset >> 10))}?\\u${i16(0xdc00 + (offset & 0x3ff))}?')
					}
				}
			}
		}
	}

	// This experiment formats the existing DesktopPreview tree. It deliberately
	// supports only the nodes needed for the fixture and scrolling comparison.
	fn rich_probe_node(mut rtf strings.Builder, node ui.TextViewNode) {
		match node.kind {
			.table_row {
				rtf.write_string(r'\trowd\trgaph90')
				for i, _ in node.children {
					rtf.write_string('\\cellx${(i + 1) * 2200}')
				}
				rtf.write_u8(` `)
				for cell in node.children {
					rtf.write_string(r'\pard\intbl ')
					for child in cell.children {
						rich_probe_node(mut rtf, child)
					}
					rtf.write_string(r'\cell ')
				}
				rtf.write_string(r'\row\pard ')
			}
			.heading, .paragraph, .list_item, .code_block {
				rtf.write_u8(`{`)
				match node.kind {
					.heading { rtf.write_string(r'\b\fs34 ') }
					.code_block { rtf.write_string(r'\f1 ') }
					.list_item { rtf.write_string(r'\bullet\tab ') }
					else {}
				}
				if node.children.len == 0 {
					rich_probe_text(mut rtf, node.text)
				} else {
					for child in node.children {
						rich_probe_node(mut rtf, child)
					}
				}
				rtf.write_string(r'}\par ')
			}
			.strong, .emphasis, .strikethrough, .code_span, .link {
				rtf.write_u8(`{`)
				rtf.write_string(match node.kind {
					.strong { r'\b ' }
					.emphasis { r'\i ' }
					.strikethrough { r'\strike ' }
					.code_span { r'\f1\highlight2 ' }
					else { r'\ul\cf1 ' }
				})
				if node.children.len == 0 {
					rich_probe_text(mut rtf, node.text)
				} else {
					for child in node.children {
						rich_probe_node(mut rtf, child)
					}
				}
				rtf.write_u8(`}`)
			}
			.text, .image { rich_probe_text(mut rtf, node.text) }
			.soft_break, .hard_break { rtf.write_string(r'\line ') }
			else {
				for child in node.children {
					rich_probe_node(mut rtf, child)
				}
			}
		}
	}

	fn rich_probe_load_preview(preview DesktopPreview) ! {
		mut rtf := strings.new_builder(preview.doc.text.len * 2)
		rtf.write_string(r'{\rtf1\ansi\uc1\deff0{\fonttbl{\f0 Segoe UI;}{\f1 Consolas;}}{\colortbl;\red24\green85\blue165;\red236\green237\blue241;}\f0\fs24 ')
		rich_probe_node(mut rtf, preview.doc.root)
		rtf.write_u8(`}`)
		if C.vmd_rich_load(rtf.str().str) == 0 {
			return error('System RichEdit did not load the preview projection')
		}
	}

	fn rich_probe_find(source int, text string) !int {
		position := C.vmd_rich_find(source, text.to_wide())
		if position < 0 {
			return error('RichEdit could not locate "${text}" in view ${source}')
		}
		return position
	}

	fn rich_probe_fixture() ! {
		source := '# 中文🙂 heading\n\nText with `code` and remove me.\n\n| Left | Right |\n| --- | --- |\n| row | 中文🙂cell |\n'
		mut app := Desktop{ source: source, preview: build_preview(source)! }
		rich_probe_load_preview(app.preview)!
		C.vmd_rich_source_text(source.to_wide())
		C.vmd_rich_mode(2)
		marker := rich_probe_find(1, '#')!
		C.vmd_rich_select(1, marker, marker + 1)
		C.vmd_rich_format(1, 0x1855a5, 0)
		C.vmd_rich_mode(1)
		heading := rich_probe_find(0, '中文🙂 heading')!
		C.vmd_rich_select(0, heading, heading)
		C.vmd_rich_char(0, int(`X`))
		assert C.vmd_rich_find(0, 'X'.to_wide()) < 0, 'Read mode must reject typing'
		C.vmd_rich_mode(0)

		cell_text := '中文🙂cell'
		cell_start := rich_probe_find(0, cell_text)!
		C.vmd_rich_select(0, cell_start, cell_start)
		assert C.vmd_rich_in_table() != 0, 'The cell must be inside an actual RichEdit table'
		source_start := source.index(cell_text) or { return error('Fixture is missing the table cell') }
		assert visual_table_cell(source, source_start) != none
		app.set_source_caret(source_start)
		index := app.block_for_source() or { return error('No editor block at the fixture cell') }
		block := app.preview.visual_blocks[index]
		assert block.kind == .table_cell && block.spans[0].source_start == source_start
		app.visual.active = index
		native_end := cell_start + rich_probe_units(cell_text)
		C.vmd_rich_select(0, cell_start, native_end)
		C.vmd_rich_replace('稿🙂 revised'.to_wide())
		native_caret := C.vmd_rich_caret(0)
		mut buffer := []u16{len: native_caret - cell_start + 1}
		C.vmd_rich_range(cell_start, native_caret, buffer.data)
		after := unsafe { string_from_wide(buffer.data) }
		assert after == '稿🙂 revised'
		change := visual_change(cell_text, after, after.runes().len)
		patch := block.source_change(change, source_start) or {
			return error('The existing visual source mapper rejected the RichEdit cell edit')
		}
		app.apply_visual_change(patch, change, block.range, .table_cell, after.runes().len, true)
		assert app.source == source.replace(cell_text, after)
		assert app.source_caret() == source_start + after.len
		C.vmd_rich_undo(0)
		assert rich_probe_find(0, cell_text)! == cell_start

		accepted := app.source
		deletion_start := accepted.index('remove me') or { return error('Fixture is missing the deleted words') }
		entry := ReviewEntry{
			id:     'native-probe-delete'
			kind:   .replacement
			author: 'Alice'
			anchor: make_review_anchor(accepted, ui.TextViewRange{ start: deletion_start, end: deletion_start + 'remove me'.len })!
		}
		projection := project_review_edits(accepted, [entry], 'Alice', true)
		assert projection.patches.len == 1 && projection.patches[0].retained
		app.review.entries = [entry]
		app.preview = build_preview(projection.source)!
		rich_probe_load_preview(app.preview)!
		decorations := app.review_decorations()
		assert decorations.len == 1 && decorations[0].deletion
		item := decorations[0]
		deleted := app.preview.doc.text[item.range.start..item.range.end]
		assert deleted == 'remove me'
		deleted_start := rich_probe_find(0, deleted)!
		C.vmd_rich_select(0, deleted_start, deleted_start + rich_probe_units(deleted))
		color := int(review_deletion_accent(false))
		C.vmd_rich_format(0, color, 1)
		assert C.vmd_rich_strike_color(color) != 0

		C.vmd_rich_source_text(accepted.to_wide())
		C.vmd_rich_mode(2)
		mapped := rich_probe_find(1, after)! + rich_probe_units(after)
		C.vmd_rich_select(1, mapped, mapped)
		assert C.vmd_rich_caret(1) == rich_probe_units(accepted[..app.source_caret()].replace('\r\n', '\n'))
		assert C.vmd_rich_find(1, 'remove me'.to_wide()) >= 0
		println('PASS: RichEdit Source, read-only Read and editable Edit. Native table edit mapped back to Markdown, Unicode caret synchronized, native undo restored the cell, and pending deletion appeared as red strikeout while Source kept accepted text.')
	}

	fn rich_probe_performance(path string) ! {
		original := os.read_file(path)!
		content := original + '\n\nRichEdit native input benchmark.\n\n'
		preview := build_preview(content)!
		C.vmd_rich_source_text(content.to_wide())
		rich_probe_load_preview(preview)!
		for mode in [1, 0, 2] {
			C.vmd_rich_mode(mode)
			source := if mode == 2 { 1 } else { 0 }
			view := if mode == 2 {
				'Source'
			} else if mode == 1 {
				'Read'
			} else {
				'Edit'
			}
			advanced := C.vmd_rich_drag_scrollbar(source)
			assert advanced > 0, 'Dragging the RichEdit native thumb must scroll in ${view}'
			println('PASS: RichEdit ${view} native scrollbar drag advanced ${advanced} visual lines.')
		}
		for round in 0 .. 3 {
			for mode in [2, 0] {
				source := if mode == 2 { 1 } else { 0 }
				C.vmd_rich_mode(mode)
				C.vmd_rich_source_text(content.to_wide())
				rich_probe_load_preview(preview)!
				assert C.vmd_rich_scroll(source) > 0, 'Native Page Down scroll must move the viewport'
				C.vmd_rich_select(source, 0x7fffffff, 0x7fffffff)
				mut timings := []f64{cap: 90}
				for i in 0 .. 90 {
					timings << C.vmd_rich_timed_character(source, u16(int(`a`) + i % 26))
				}
				assert rich_probe_find(source, 'abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz')! >= 0
				timings.sort()
				label := if source == 1 { 'Source' } else { 'Edit' }
				println('RichEdit ${label} round ${round + 1} (${original.len} Markdown bytes): 90 WM_CHAR → repaint/compositor wait P95 ${timings[85]:.2f} ms')
			}
		}
	}

	fn run_windows_richedit_probe() ! {
		defer { C.vmd_rich_close() }
		if C.vmd_rich_open() == 0 {
			return error('Could not open the system RichEdit host')
		}
		rich_probe_fixture()!
		if path := os.args[1] {
			rich_probe_performance(path)!
		}
	}
}
