module main

import os
import ui

fn test_preview_resolves_image_paths_relative_to_the_document() {
	doc := '/tmp/docs/chapter/draft.md'
	assert local_image_path('../images/paper%20fold.png', doc)? == os.norm_path('/tmp/docs/images/paper fold.png')
	assert local_image_path('/tmp/images/logo.png', doc)? == os.norm_path('/tmp/images/logo.png')
	assert local_image_path('file://localhost/tmp/images/paper%20fold.png', doc)? == os.norm_path('/tmp/images/paper fold.png')
	assert local_image_path('missing.png', '') == none
	assert local_image_path('https://example.com/image.png', doc) == none
	assert remote_image_url('HTTPS://example.com/image.png')
	assert !remote_image_url('data:image/gif;base64,AA')
}

fn test_windows_image_file_urls_keep_the_drive_letter() {
	$if windows {
		document := 'C:/workspace/docs/index.md'
		target := os.norm_path('D:/images/图 像.png')
		assert local_image_path('file:///D:/images/图%20像.png', document)? == target
		assert local_image_path('file://localhost/D:/images/图%20像.png', document)? == target
		assert local_image_path('D:/images/图%20像.png', document)? == target
		assert local_image_path('file://remote/D:/images/图%20像.png', document) == none
	}
}

fn test_preview_discovers_images_in_nested_blocks() {
	preview := build_preview('> ![relative](./img.png)\n\n![remote](https://example.com/img.jpg)\n\n![copy](./img.png)')!
	assert preview.image_urls.len == 2
	assert './img.png' in preview.image_urls
	assert 'https://example.com/img.jpg' in preview.image_urls
}

fn test_image_only_document_keeps_the_edit_field_below_the_image() {
	mut app := Desktop{ source: '![figure](/tmp/figure.png)', mode: .edit }
	app.update_preview()!
	layout := app.preview_layout(800)
	assert layout.document.text == ''
	fields := app.visual_controls(layout, reader_inset(800), app.content_frame(ui.rect(0, 0, 800, 600)),
		ui.text_view_colors(desktop_theme()), [])
	assert fields.len == 1
	assert fields[0].frame.y >= layout.height
}

fn test_readme_html_image_is_centered_and_following_text_is_editable() {
	source := '<p align="center">\n  <img src="assets/vhttpd_app_icon.png" alt="vhttpd brand" />\n</p>\n\n# VHTTPD\n\nOpening paragraph.\n'
	mut app := Desktop{ source: source }
	app.update_preview()!
	assert app.preview.image_urls == ['assets/vhttpd_app_icon.png']
	assert app.preview.center_images == [0]
	assert app.preview.headings[0].label == 'VHTTPD'
	assert app.preview.headings[0].source_offset == source.index('VHTTPD')?
	assert !app.preview.doc.text.contains('<img')
	layout := app.preview_layout(800)
	images := layout.items.filter(it.kind == .image)
	assert images.len == 1
	assert images[0].frame.x == (layout.width - images[0].frame.width) / 2
	index := editable_visual_block(app.preview.visual_blocks, layout, 0)?
	block := app.preview.visual_blocks[index]
	assert app.preview.doc.text[block.range.start..block.range.end] == 'VHTTPD'
}

fn test_html_images_are_rebuilt_without_event_attributes_and_code_stays_literal() {
	source := '<img src="figure.png" alt="a &quot;quote&quot;" onerror="alert(1)">\n\n`<img src="example.png">`\n\n```html\n<img src="sample.png">\n```'
	html := desktop_preview_html(source)!.html
	assert !html.contains('onerror')
	assert html.contains('alt="a &quot;quote&quot;"')
	preview := build_preview(source)!
	assert preview.image_urls == ['figure.png']
	assert preview.doc.text.contains('<img src="example.png">')
	assert preview.doc.text.contains('<img src="sample.png">')
}

fn test_reader_viewport_preserves_document_coordinates_and_nested_items() {
	doc := ui.text_view_html('<p>Before</p><p>After</p>')
	layout := ui.TextViewLayout{
		document: doc
		width:    600
		height:   13000
		items:    [
			ui.TextViewItem{ kind: .text, frame: ui.rect(0, 30, 120, 24) },
			ui.TextViewItem{ kind: .container, frame: ui.rect(0, 4950, 500, 200), block: 3 },
			ui.TextViewItem{ kind: .text, frame: ui.rect(0, 5000, 120, 24), container: 1, link: 2 },
			ui.TextViewItem{ kind: .text, frame: ui.rect(0, 12700, 120, 24) },
		]
	}
	visible := reader_viewport(layout, 5000, 700)
	assert visible.height == 13000
	assert visible.document.text == doc.text
	assert visible.items.len == 2
	assert visible.items[0].block == 3
	assert visible.items[1].container == 0
	assert visible.items[1].link == 2
	assert visible.items[1].frame.y == 5000
}

fn test_preview_applies_html_dimensions_per_loaded_image() {
	preview := build_preview('<img src="figure.png" width="90">\n\n<img src="figure.png" height="30">\n\n<img src="figure.png" width="45" height="12">\n\n![Original](figure.png)')!
	images := {
		'figure.png': ui.TextViewImage{ path: '/tmp/figure.png', width: 300, height: 150 }
	}
	doc := ui.TextViewDocument{ ...preview.doc, root: size_preview_images(preview.doc.root, images) }
	layout := ui.text_view_layout(doc,
		width:  800
		images: fn [images] (url string, _ string) ui.TextViewImage {
			return ui.TextViewImage{ path: images[url].path }
		}
	)
	items := layout.items.filter(it.kind == .image)
	assert items.len == 4
	assert items.map(it.frame.width) == [90.0, 60, 45, 300]
	assert items.map(it.frame.height) == [45.0, 30, 12, 150]
}
