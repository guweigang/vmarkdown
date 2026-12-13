module main

import math
import ui

fn test_mixed_code_indent_uses_the_next_tab_stop() {
	display, offsets := projected_code_line('  \tx')
	assert display == '0000x'
	assert offsets == [0, 1, 2, 2, 3, 4]
}

fn test_wrapped_code_preserves_original_indent_and_rendered_offsets() {
	doc := ui.text_view_html('<pre><code class="language-php">root();\n    return foo();\n\tbar();\n        next(arg, another, something_really_long);\n</code></pre>')
	projection := project_code_layout(doc)
	projected := ui.TextViewDocument{ ...doc, root: projection.root }
	layout := projection.restore(ui.text_view_layout(projected,
		width: 220
		style: ui.TextViewStyle{
			wrap_code: true
		}
	), doc)
	items := layout.items.filter(it.kind == .text && it.role == .code_block)
	base := items[0].text_x
	space := code_layout_space_width(items[0].size, layout.style.code_family)
	indented := items.filter(it.text.starts_with('    return'))[0]
	assert math.abs(indented.frame.x - items[0].frame.x - 4 * space) < 0.01
	tabbed := items.filter(it.text.contains('bar();'))[0]
	assert math.abs(tabbed.text_x - base) < 0.01
	assert tabbed.text.starts_with('\t') || tabbed.text.starts_with('    ')
	assert layout.lines.len > 4
	for item in items {
		assert item.text == doc.text[item.rendered_start..item.rendered_end]
	}
	for line in layout.lines {
		assert line.rendered_start >= 0
		assert line.rendered_end <= doc.text.len
	}
	assert layout.document.code_blocks[0].code == doc.code_blocks[0].code
}

fn test_edit_field_keeps_the_same_indent_as_code_in_preview() {
	source := '```v\nfn main() {\n    println("hello")\n}\n```'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	lay := app.preview_layout(800)
	block := app.preview.visual_blocks[0]
	theme := desktop_theme()
	field := app.visual_field(block, lay, 0, ui.text_view_colors(theme), [])?
	assert field.text.contains('\n    println')
	assert field.text_runs.map(it.text).join('') == field.text
	assert app.visual.metrics.indent == 0
	assert app.visual.metrics.tab_interval > 0
	assert lay.items.any(it.kind == .text && it.text.starts_with('    println'))
}
