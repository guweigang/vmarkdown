module main

import math
import ui

// One shaped cluster in document coordinates. The two edges are in logical
// order even when the run travels from right to left.
struct VisualGlyph {
	start i32
	end   i32
	row   i32
	left  f64
	right f64
}

fn visual_run_glyphs(item ui.TextViewItem, style ui.TextStyle) []VisualGlyph {
	$if macos && !ui_custom_rendering ? {
		if item.text.len != item.rendered_end - item.rendered_start {
			return []
		}
		spans := ui.text_view_glyph_spans(item.text, style)
		mut glyphs := []VisualGlyph{cap: spans.len}
		mut byte_index := item.rendered_start
		// Copy the UTF-16 cluster boundaries into the document byte space.
		for span in spans {
			start := byte_index
			mut units := int(span.end - span.start)
			for units > 0 {
				length := utf8_char_len(item.text[byte_index - item.rendered_start])
				byte_index += length
				units -= if length == 4 { 2 } else { 1 }
			}
			glyphs << VisualGlyph{
				start: i32(start)
				end:   i32(byte_index)
				row:   i32(item.line)
				left:  item.text_x + span.left
				right: item.text_x + span.right
			}
		}
		return glyphs
	} $else {
		return []
	}
}

fn visual_run_position(glyphs []VisualGlyph, x f64) ?int {
	mut best_distance := math.inf(1)
	mut offset := -1
	for glyph in glyphs {
		left := math.abs(x - glyph.left)
		right := math.abs(x - glyph.right)
		if left < best_distance {
			best_distance = left
			offset = glyph.start
		}
		if right < best_distance {
			best_distance = right
			offset = glyph.end
		}
	}
	return if offset >= 0 { ?int(offset) } else { none }
}

// Project the document geometry into NSTextView's coordinates. Blank rows
// still have a selectable anchor even though they have no glyphs.
fn visual_native_glyphs(items []ui.TextViewItem, colors ui.TextViewColors, text string, start int, first_row int, x_origin f64) []VisualGlyph {
	$if macos && !ui_custom_rendering ? {
		mut projected := []VisualGlyph{}
		mut cursor := 0
		mut utf16 := 0
		for item in items {
			lo := item.rendered_start - start
			hi := item.rendered_end - start
			if lo < cursor || hi > text.len || item.text.len != hi - lo {
				return []
			}
			utf16 += visual_utf16_length(text, cursor, lo)
			cursor = hi
			x := item.text_x - x_origin
			row := i32(item.line - first_row)
			if lo == hi {
				projected << VisualGlyph{ start: i32(utf16), end: i32(utf16), row: row, left: x, right: x }
				continue
			}
			spans := ui.text_view_glyph_spans(item.text, visual_text_style(item, colors))
			if spans.len == 0 {
				return []
			}
			for span in spans {
				projected << VisualGlyph{
					start: i32(utf16) + span.start
					end:   i32(utf16) + span.end
					row:   row
					left:  x + span.left
					right: x + span.right
				}
			}
			utf16 += spans.last().end
		}
		return projected
	} $else {
		return []
	}
}

// UTF-8 continuation bytes do not start a UTF-16 unit. A four-byte scalar
// contributes a surrogate pair.
fn visual_utf16_length(text string, start int, end int) int {
	mut length := 0
	for i in start .. end {
		byte := text[i]
		if byte & 0xc0 != 0x80 {
			length += if byte >= 0xf0 { 2 } else { 1 }
		}
	}
	return length
}

fn visual_run_x_at(item ui.TextViewItem, offset int, style ui.TextStyle) f64 {
	for glyph in visual_run_glyphs(item, style) {
		if offset <= glyph.start {
			return glyph.left
		}
		if offset <= glyph.end {
			return glyph.right
		}
	}
	if offset == item.rendered_start {
		return item.text_x
	}
	if offset == item.rendered_end {
		return item.text_x + item.advance
	}
	// Width measurements include the native label's horizontal inset.
	inset := math.max(0.0, 2 * ui.measure_text_width('n', style) - ui.measure_text_width('nn', style))
	prefix := item.text[..offset - item.rendered_start].replace('\t', '    ')
	return item.text_x + math.max(0.0, ui.measure_text_width(prefix, style) - inset)
}
