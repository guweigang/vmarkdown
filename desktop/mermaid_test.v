module main

import ui

fn test_mermaid_graph_replaces_only_a_rendered_fence_and_keeps_source_offsets() {
	source := '```Mermaid\nflowchart LR\nA --> B\n```\n\n```mermaid\nbroken\n```\n\n```v\nprintln(1)\n```\n\n# Following heading\n'
	preview := build_preview(source)!
	assert preview.mermaid.map(it.index) == [0, 1]
	assert preview.mermaid[0].code.contains('A --> B')
	images := {
		0: ui.TextViewImage{ path: '/tmp/diagram.png', width: 400, height: 200 }
	}
	doc := ui.TextViewDocument{
		...preview.doc
		root: mermaid_display_node(preview.doc.root, images)
	}
	layout := ui.text_view_layout(doc, width: 300, plugins: [mermaid_plugin(images)])
	figures := layout.items.filter(it.kind == .plugin)
	assert figures.len == 1
	assert figures[0].block == 0
	assert figures[0].frame.height == figures[0].frame.width / 2
	assert layout.items.any(it.kind == .text && it.text == 'broken')
	assert layout.items.any(it.kind == .text && it.text == 'println(1)')
	assert doc.text == preview.doc.text
	heading := preview.headings[0]
	assert doc.text[heading.range.start..heading.range.end] == 'Following heading'
}
