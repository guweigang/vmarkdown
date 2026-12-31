module main

import math
import ui

fn C.vmd_mini_next() u64
fn C.vmd_mini_ready(&char) bool
fn C.vmd_mini_open(f64, f64) voidptr
fn C.vmd_mini_clip(voidptr, f64, f64, f64)
fn C.vmd_mini_finish(voidptr, &char)

fn (app &Desktop) page_image(i int, theme ui.ComponentTheme) string {
	s := app.sheets
	page := s.mini_flow.pages[i] or { return '' }
	dark := desktop_is_dark()
	key := 'mdx-page:${s.mini_id}-${i}-${theme.background}-${theme.foreground}'
	if C.vmd_mini_ready(key.str) { return key }
	w, h := s.width / s.scale, s.height / s.scale
	left, top := (s.left - s.x) / s.scale, s.top / s.scale
	writer := C.vmd_mini_open(w, h)
	if isnil(writer) { return '' }
	if i != 0 || s.options.first == 0 {
		header, footer := s.page_fields(i)
		foot := (h + top + s.print_height) / 2 + 3
		C.vmd_paper_draw(writer, 0, int(theme.muted_foreground), s.expand(header, app.title(), i).str, left, top / 2 + 3, s.print_width, 0, 9, 0)
		C.vmd_paper_draw(writer, 0, int(theme.muted_foreground), s.expand(footer, app.title(), i).str, left, foot, s.print_width, 0, 9, 0)
		if !footer.contains('{page}') && s.options.numbers != 0 {
			x := if s.options.numbers == 1 {
				left + s.print_width / 2 - 3
			} else {
				left + s.print_width - 10
			}
			C.vmd_paper_draw(writer, 0, int(theme.muted_foreground), s.page_label(i).str, x, foot, 30, 0, 9, 0)
		}
	}
	C.vmd_mini_clip(writer, top, w, s.print_height)
	lay := s.mini_flow.layout
	for idx in s.miniatures[i] {
		it := lay.items[idx]
		r := it.frame
		x, y := left + r.x, top + r.y - page.start
		match it.kind {
			.text {
				line := lay.lines[it.line] or { continue }
				flags := C.vmd_family_index(it.family.str) * 256 + int(it.bold) + 2 * int(it.mono) + 4 * int(it.italic) + 8 * int(it.underline) + 16 * int(it.strike)
				color := if it.ink != 0 && !it.mono {
					int(it.ink)
				} else if it.role == .link {
					int(theme.primary)
				} else if it.role == .muted {
					int(theme.muted_foreground)
				} else {
					int(theme.foreground)
				}
				C.vmd_paper_draw(writer, 0, color, it.text.str, left + it.text_x, top + line.baseline - page.start, math.max(it.advance, 0.1), 0, it.size, flags)
			}
			.fill {
				if it.grid_hidden { continue }
				color := if it.grid_color != 0 {
					int(if dark { dark_grid_fill(it.grid_color) } else { it.grid_color })
				} else {
					match it.role {
						.table_header { int(theme.border) }
						.code_background, .table_stripe, .code { int(theme.muted) }
						.background { int(theme.background) }
						.border, .code_border { int(theme.border) }
						.quote_bar { int(theme.muted_foreground) }
						else { int(theme.foreground) }
					}
				}
				C.vmd_paper_draw(writer, 1, color, c'', x, y, r.width, r.height, 0, 0)
			}
			.image { C.vmd_paper_draw(writer, 2, 0, it.path.str, x, y, r.width, r.height, 0, 0) }
			.check { C.vmd_paper_draw(writer, 3, 0, c'', x, y, r.width, r.height, 0, int(it.checked)) }
			else {}
		}
	}
	C.vmd_mini_finish(writer, key.str)
	return key
}
