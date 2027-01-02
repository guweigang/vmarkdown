module main

import os
import ui

fn dropped_image(path string, document string) ?string {
	url := local_image_reference(path, document)?
	return '![' + escape_visual_literal(os.file_name(path), false) + '](' + url + ')'
}

fn local_image_reference(path string, document string) ?string {
	if !os.is_abs_path(path) || !os.is_file(path) || os.file_ext(path).to_lower() !in [
		'.jpg',
		'.png',
		'.gif',
		'.webp',
		'.jpeg',
		'.tiff',
		'.bmp',
	] || path.contains_any('\n\r\t') {
		return none
	}
	if native_path(document) {
		data:=native_asset_bytes(path) or {return none}
		key:=native_asset(data) or {return none}
		cache_native_asset(document,key,data) or {return none}
		return key
	}
	name := os.file_name(path)
	value := if document != '' && os.dir(document) == os.dir(path) && !name.contains(':') {
		name
	} else {
		path
	}
	return value.replace_each(['%', '%25', ' ', '%20', '(', '%28', ')', '%29', '[', '%5B', ']',
		'%5D', '#', '%23', '?', '%3F', '<', '%3C', '>', '%3E', '\\', '%5C', '&', '%26', '"', '%22'])
}

fn (mut app Desktop) insert_drop(event ui.DropEvent, frame ui.Rect) ! {
	mut at := 0
	mut table := false
	if app.source != '' {
		layout := app.reader_display_layout(frame)
		x := event.x - frame.x - reader_inset(frame.width)+app.horizontal_offset()
		y := event.y - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		item := visual_pointer_item(layout, x, y, true) or { return error(tr(.visual_edit_source)) }
		i := visual_navigation_block(app.preview.visual_blocks, item) or { return error(tr(.visual_edit_source)) }
		block := app.preview.visual_blocks[i]
		if block.kind == .code_block || block.html_text { return error(tr(.visual_edit_source)) }
		table = block.kind == .table_cell
		offset := visual_pointer_offset(layout, item, x, ui.text_view_colors(desktop_theme()))
		at = block.source_position_after_boundary(offset)
	}
	newline := if app.source.contains('\r\n') { '\r\n' } else { '\n' }
	mut content := ''
	if event.paths.len > 0 {
		if table { return error(tr(.visual_edit_source)) }
		mut images := []string{}
		for path in event.paths {
			images << dropped_image(path, app.path) or { return error(tr(.visual_edit_source)) }
		}
		at = visual_table_line_end(app.source, at)
		content = if at == 0 { '' } else { newline + newline }
		content += images.join(newline + newline)
		if at < app.source.len && !app.source[at..].starts_with(newline + newline) {
			content += newline
		}
	} else {
		if event.text == '' || event.text.contains('\x00') || event.text.len > desktop_document_bytes {
			return error(tr(.visual_edit_source))
		}
		plain := event.text.replace('\r\n', '\n').replace('\r', '\n')
		if table && plain.contains_any('\n\t') { return error(tr(.table_paste_failed)) }
		content = visual_literal(plain).replace('\n', newline)
	}
	app.install_object_source(app.source[..at] + content + app.source[at..], at + content.len)!
}

fn handle_document_drop(event ui.DropEvent) {
	mut window := unsafe { desktop }
	mut app := window.current()
	if window.about_open || window.settings_open || studio_is_key() || app.id == '' || !app.editing_surface() || app.review.tracking || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return
	}
	frame := app.content_frame(ui.bounds())
	if event.x < frame.x || event.x >= frame.x + frame.width || event.y < frame.y || event.y >= frame.y + frame.height {
		return
	}
	app.capture_view()
	if event.paths.len == 0 && app.import_external_text(event, frame) {return}
	app.insert_drop(event, frame) or {
		app.set_status(.visual_edit_source, err.msg())
		ui.refresh()
	}
}
