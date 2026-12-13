module main

import ui

fn test_raw_html_uses_native_inline_rendering_and_keeps_markdown() {
	source := '# Heading\n\nRead <cite title="ignored">_The Book_</cite> and <strong>notes</strong>.\n\nNext paragraph.'
	html := desktop_preview_html(source)!.html
	assert html.contains('<cite><em>The Book</em></cite>')
	assert html.contains('<strong>notes</strong>')
	assert !html.contains('title="ignored"')
	preview := build_preview(source)!
	assert preview.headings.map(it.label) == ['Heading']
	assert preview.doc.text.contains('Read The Book and notes.')
	assert preview.doc.text.ends_with('Next paragraph.')
	assert preview.doc.root.children[1].children.any(it.kind == .emphasis)
}

fn test_raw_html_blocks_render_supported_tags_and_preserve_following_source_mapping() {
	source := '<div id="ignored">\n<p><cite>Reference</cite></p>\n<ol start="3"><li>One</li></ol>\n<table><tr><td align="right">Value</td></tr></table>\n</div>\n# Literal inside the HTML block\n\n## Next\n\nEditable text.'
	html := desktop_preview_html(source)!.html
	assert html.contains('<ol start="3">')
	assert html.contains('<td align="right">')
	assert !html.contains('id="ignored"')
	assert !html.contains('<p><div>')
	preview := build_preview(source)!
	assert preview.headings.map(it.label) == ['Next']
	assert preview.headings[0].source_offset == source.index('Next')?
	assert preview.visual_blocks.any(it.kind == .heading)
	assert preview.visual_blocks.any(preview.doc.text[it.range.start..it.range.end] == 'Editable text.')
	assert preview.doc.root.children.any(it.kind == .list && it.start == 3)
	assert preview.doc.root.children.any(it.kind == .table)
}

fn test_raw_html_does_not_render_tags_inside_opaque_html() {
	source := 'Before <script><img src="disabled.png"></script> and <cite>after</cite>.\n\n<div><!-- <img src="also-disabled.png"> --></div>'
	preview := build_preview(source)!
	assert preview.image_urls.len == 0
	assert preview.doc.text.contains('<script>')
	assert preview.doc.root.children[0].children.any(it.kind == .emphasis)
}

fn test_raw_html_allowlist_keeps_literal_examples_and_filters_urls() {
	source := '<cite style="color:red" onclick="ignored">Work</cite>\n\n<a href="./a%20b.md" title="A &amp; B">File</a>\n\n<a href="custom&#58;resource">Blocked</a>\n\n<img src="assets/logo.png?x=1&amp;y=2" alt="A &quot;quote&quot;" width="96" height="invalid" onerror="ignored">\n\n<section><img src="blocked.png"></section>\n\n<!-- <img src="comment.png"> -->\n\n`<cite>literal</cite>`\n\n\\<cite>escaped\\</cite>\n\n```html\n<img src="example.png">\n```'
	html := desktop_preview_html(source)!.html
	for attribute in ['style=', 'onclick=', 'onerror=', 'height="invalid"', 'href="custom'] {
		assert !html.contains(attribute)
	}
	assert html.contains('<a href="./a%20b.md" title="A &amp; B">File</a>')
	assert html.contains('width="96"')
	preview := build_preview(source)!
	assert preview.image_urls == ['assets/logo.png?x=1&y=2']
	assert preview.doc.text.contains('<cite>literal</cite>')
	assert preview.doc.text.contains('<cite>escaped</cite>')
	assert preview.doc.text.contains('<img src="example.png">')
	assert preview.doc.text.contains('<section>')
	assert preview.doc.links.contains('./a%20b.md')
	assert !preview.doc.links.contains('custom:resource')
}

fn test_raw_html_center_keeps_image_layout_and_quoted_attributes() {
	source := '<center>\n<img src="/tmp/image.png" alt="A > B" title="Caption" width="76" height="20">\n</center>\n\n<img src="https://example.com/normal.png" alt="Normal">'
	preview := build_preview(source)!
	assert preview.center_images == [0]
	assert preview.image_urls == ['/tmp/image.png', 'https://example.com/normal.png']
	html := desktop_preview_html(source)!.html
	assert html.contains('alt="A &gt; B"')
	assert html.count(' title=') == 1
	layout := center_block_images(ui.text_view_layout(preview.doc, width: 640), preview.center_images)
	images := layout.items.filter(it.kind == .image)
	assert images.len == 2
	assert images[0].frame.x == (layout.width - images[0].frame.width) / 2
	assert images[1].frame.x == 0
}

fn test_raw_html_block_inside_a_quote_keeps_following_markdown_editable() {
	source := '> <div>\n> <p><cite>Quoted work</cite></p>\n> </div>\n>\n> After the HTML.\n\nOutside the quote.'
	preview := build_preview(source)!
	assert preview.doc.text.contains('Quoted work')
	assert !preview.doc.text.contains('>')
	for body in ['After the HTML.', 'Outside the quote.'] {
		assert preview.visual_blocks.any(preview.doc.text[it.range.start..it.range.end] == body)
	}
}

fn test_edit_replaces_inline_citation_and_keeps_style_and_source_caret() {
	for source in [
		'See <cite>旧书名</cite> today.',
		'<cite>旧书名</cite>',
		'# See <cite>旧书名</cite> today.',
		'<p>See <cite>旧书名</cite> today.</p>',
		'> See <cite>旧书名</cite> today.',
		'Before <unsupported>example</unsupported>.\n\nSee <cite>旧书名</cite> today.',
	] {
		mut app := Desktop{ source: source, mode: .edit }
		app.update_preview()!
		app.visual.active = app.preview.visual_blocks.len - 1
		before := app.visual_text()
		old := '旧书名'
		new_title := '新书🙂'
		start := before.index(old) or { panic('Citation missing from editable text: ${source}') }
		after := before[..start] + new_title + before[start + old.len..]
		caret := before[..start].runes().len + new_title.runes().len
		change := visual_change(before, after, caret)
		block := app.preview.visual_blocks[app.visual.active]
		patch := block.source_change(change)?
		app.apply_visual_change(patch, change, block.range, block.kind, caret, false)
		assert app.source == source.replace(old, new_title)
		assert app.visual_text() == after
		assert app.source_caret() == app.source.index('</cite>')?
		assert app.rendered_caret()? == app.preview.doc.text.index(new_title)? + new_title.len

		layout := app.preview_layout(800)
		colors := ui.text_view_colors(desktop_theme())
		field := app.visual_field(app.preview.visual_blocks[app.visual.active], layout, 0, colors, [])?
		assert field.text_runs.any(it.style.italic && it.text.contains(new_title))
		location, length := ui.code_editor_selection_to_native(app.source, app.editor_selection)
		assert location == app.source[..app.source.index('</cite>')?].runes().len + 1
		assert length == 0
	}
}

fn test_edit_citation_at_the_opening_tag_boundary() {
	mut app := Desktop{ source: 'See <cite>Book</cite>.', mode: .edit }
	app.update_preview()!
	app.visual.active = 0
	app.set_source_caret(app.source.index('Book')?)
	block := app.preview.visual_blocks[0]
	change := VisualChange{ start: 'See '.len, end: 'See '.len, text: 'New' }
	patch := block.source_change(change, app.source_caret())?
	app.apply_visual_change(patch, change, block.range, block.kind, 'See New'.len, false)
	assert app.source == 'See <cite>NewBook</cite>.'
	assert app.source_caret() == app.source.index('Book')?
}

fn test_edit_citation_in_raw_html_escapes_text_and_keeps_the_tags() {
	mut app := Desktop{ source: '<p>See <cite>Book</cite>.</p>', mode: .edit }
	app.update_preview()!
	app.visual.active = 0
	block := app.preview.visual_blocks[0]
	assert block.html_text
	change := visual_change(app.visual_text(), 'See A & B < C.', 'See A & B < C'.len)
	patch := block.source_change(change)?
	app.apply_visual_change(patch, change, block.range, block.kind, 'See A & B < C'.len, false)
	assert app.source == '<p>See <cite>A &amp; B &lt; C</cite>.</p>'
	assert app.visual_text() == 'See A & B < C.'
	assert app.source_caret() == app.source.index('</cite>')?
}

fn test_standalone_citation_parses_markdown_lists_and_preserves_edit_offsets() {
	for newline in ['\n', '\r\n'] {
		source := ['# 并发与扩展优化', '', '<cite>', '**本文引用的文件**',
			'- [README.md](file://README.md)', '- [main.v](file://src/main.v)', '</cite>', '',
			'引用之后'].join(newline)
		preview := build_preview(source)!
		assert preview.headings.map(it.label) == ['并发与扩展优化']
		assert preview.doc.root.children[2].kind == .list
		assert preview.doc.root.children[2].children.len == 2
		assert preview.doc.links == ['file://README.md', 'file://src/main.v']
		assert !preview.doc.text.contains('**') && !preview.doc.text.contains('file://')
		assert preview.doc.text.ends_with('引用之后')
		layout := ui.text_view_layout(preview.doc, width: 680)
		assert layout.items.any(it.text == '本文引用的文件' && it.bold && it.italic)
		assert layout.items.any(it.text == 'README.md' && it.italic && it.link >= 0)
		assert layout.items.any(it.text == '引用之后' && !it.italic)

		mut app := Desktop{ source: source, mode: .edit, preview: preview }
		app.set_source_caret(source.index('main.v')?)
		app.visual.active = app.block_for_source()?
		before := app.visual_text()
		block := preview.visual_blocks[app.visual.active]
		assert before == 'main.v'
		assert block.spans[0].source_start == source.index('main.v')?
		change := visual_change(before, 'server.v', 8)
		patch := block.source_change(change) or { panic('Unable to edit citation link label') }
		app.apply_visual_change(patch, change, block.range, block.kind, 8, true)
		assert app.source == source.replace('[main.v]', '[server.v]')
		assert app.source_caret() == app.source.index('](file://src/main.v')?
	}
}

fn test_block_citations_inside_quotes_leave_literal_html_examples_alone() {
	quoted := '> <cite>\n> **References**\n> - one\n> - two\n> </cite>'
	preview := build_preview(quoted)!
	quote := preview.doc.root.children[0]
	assert quote.kind == .blockquote
	assert quote.children.any(it.kind == .list && it.children.len == 2)

	for source in ['~~~md\n<cite>\n- example\n</cite>\n~~~', '<cite>\n- missing closing tag',
		'<div>\n<cite>\n- raw HTML text\n</cite>\n</div>',
		'<script>\n<cite>\n- raw script text\n</cite>\n</script>'] {
		projected, spans := project_block_citations(source)
		assert projected == source
		assert spans.len == 0
	}
}

fn test_raw_html_link_uses_the_same_relative_file_markdown_paths() {
	source := '<a href="file://docs/Guide%20Notes.md">Guide</a>\n\n<a href="file://example.com/guide.md">Remote</a>'
	preview := build_preview(source)!
	assert preview.doc.links.filter(it != '') == ['file://docs/Guide%20Notes.md']
}
