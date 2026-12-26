module main

import os
import ui

fn test_move_figure_retains_caption_identity_and_updates_references() ! {
	source := '# Report\n\nSee [图 1](#vmd-ref-alpha).\n\n<img src="test.png" width="140" height="78" data-vmd-wrap="left">\n\n' +
		doc_marker('fig', 'alpha', '1') + '\n\n图 1　First\n\nOriginal detail.\n\n<!-- pagebreak -->\n\n![Other](other.png)\n\n' +
		doc_marker('fig', 'beta', '2') + '\n\n图 2　Other\n\nNew paragraph with wrapping.\n'
	with_directory, _ := refresh_fields(source, 0, 'figures', true)!
	objects := local_objects(with_directory)!
	new_anchor := with_directory.index('New paragraph') or { return error('missing new paragraph') }
	original := with_directory.index('Original detail') or { return error('missing original paragraph') }
	same, _ := move_local_image(with_directory, objects[0], original, true)!
	assert same == with_directory
	moved, caret := move_local_image(with_directory, objects[0], new_anchor, true)!
	assert moved.contains('See [图 2](#vmd-ref-alpha)')
	assert moved.contains('[图 2　First](#vmd-ref-alpha)')
	assert moved.contains(doc_marker('fig', 'alpha', '2') + '\n\n图 2　First\n\nNew paragraph')
	assert moved.contains(doc_marker('fig', 'beta', '1'))
	assert moved.contains('data-vmd-wrap="left"')

	mut app := Desktop{source: with_directory, mode: .edit, grid_applying: true}
	app.update_preview()!
	app.accept_visual_source(moved, build_preview(moved)!, caret)
	assert app.visual.history.undo.len == 1 && app.source == moved
	app.undo_visual_edit(false)!
	assert app.source == with_directory
	app.undo_visual_edit(true)!
	assert app.source == moved
}

$if macos {
	#include "@VMODROOT/desktop/tests/image_wrap_pdf.h"

	fn C.vmd_test_wrapped_figure_export(voidptr, voidptr) bool

	fn test_wrapped_figure_exports_on_its_new_page_with_a_pdf_link() ! {
		path := os.join_path(@VMODROOT, 'desktop', 'tests', 'purchase-report-wrap.md')
		image := os.join_path(@VMODROOT, 'assets', 'vmarkdown_logo.png')
		source := (os.read_file(path)!).replace('包装.png', image).replace('存档.png', image)
		picture := (local_objects(source)!)[0]
		at := source.index('续页验收说明') or { return error('missing anchor') }
		updated, _ := move_local_image(source, picture, at, true)!
		wrapped := updated.replace('width="150" height="75"', 'width="150" height="75" data-vmd-wrap="right"')
		mut app := Desktop{ source: wrapped, path: path, paged: true, mode: .edit, paper_zoom: 100 }
		app.update_preview()!
		layout := app.preview_layout(680)
		assert app.sheets.count == 2
		picture_on_page := layout.items.filter(it.kind == .image && it.alt == '供应商包装图')[0]
		caption_on_page := layout.items.filter(it.kind == .text && it.text.contains('定稿包装图'))[0]
		body := layout.items.filter(it.kind == .text && it.text.starts_with('续页验收说明'))[0]
		page_top := app.sheets.origin(1)
		assert picture_on_page.frame.y > page_top && caption_on_page.frame.y > page_top
		assert layout.lines[body.line].frame.y == picture_on_page.frame.y
		assert layout.lines[body.line].frame.x + layout.lines[body.line].frame.width < picture_on_page.frame.x
		mut session := app.paper_session()!
		assert C.vmd_test_wrapped_figure_export(voidptr(&session), voidptr(draw_paper))
	}

	fn test_figure_drop_accepts_a_paragraph_on_the_next_page_and_rejects_the_gap() ! {
		path := os.join_path(@VMODROOT, 'desktop', 'tests', 'purchase-report-wrap.md')
		source := os.read_file(path)!
		mut app := Desktop{source: source, paged: true, mode: .edit, paper_zoom: 100}
		app.update_preview()!
		layout := app.preview_layout(680)
		assert app.sheets.count == 2
		target := layout.items.filter(it.kind == .text && it.text.starts_with('续页验收说明'))[0]
		line := layout.lines[target.line].frame
		assert line.y > app.sheets.origin(1)
		drop := app.image_drop_in_layout(layout, line.x + 12, line.y + line.height / 2) or {
			return error('Did not resolve the second-page paragraph')
		}
		assert source[drop.at..].starts_with('续页验收说明')
		assert app.image_drop_in_layout(layout, line.x + 12, app.sheets.origin(1) - sheet_gap / 2) == none
	}

	fn test_anchored_figure_wrap_preserves_mapped_text_and_reclaims_width() ! {
		chinese := '包装验收记录和交付照片应逐项归档。'.repeat(25)
		for side in ['left', 'right'] {
			source := '<img src="test.png" width="140" height="75" data-vmd-wrap="${side}">\n\n' +
				doc_marker('fig', 'only', '1') + '\n\n图 1　题注\n\n' + chinese + '\n'
			preview := build_preview(source)!
			layout := ui.text_view_layout(preview.doc, width: 460)
			picture := layout.items.filter(it.kind == .image)[0]
			figure := layout.items.filter(it.figure_band)[0]
			offset := preview.doc.text.index(chinese) or { return error('missing body text') }
			lines := layout.lines.filter(it.rendered_start >= offset)
			assert lines.len > 2
			assert lines[0].frame.y == picture.frame.y
			assert if side == 'left' { lines[0].frame.x >= picture.frame.x + picture.frame.width } else {
				lines[0].frame.x + lines[0].frame.width <= picture.frame.x
			}
			assert layout.lines.any(it.frame.y >= figure.frame.y + figure.frame.height && it.frame.width == layout.width)
			assert layout.items.filter(it.kind == .text && it.rendered_start >= 0
				&& it.rendered_start >= offset).map(it.text).join('') == chinese
		}
	}
}
