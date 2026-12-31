module main

import os
import voffice

fn (mut w WordDocument) image(obj LocalObject) voffice.Run {
	if pic := w.embed(obj) { return pic }
	label := if obj.body != '' { obj.body } else { os.base(obj.url.all_before('?')) }
	message := if w.zh { '未嵌入图片' } else { 'Image not embedded' }
	w.warn(message + ' · ' + label)
	return voffice.Run{ text: '[${message} · ${label}]' }
}

fn (mut w WordDocument) embed(obj LocalObject) ?voffice.Run {
	if w.path == '' { return none }
	path := os.real_path(local_image_path(obj.url, w.path)?)
	root := os.real_path(os.dir(w.path))
	if root == '' || root == '/' || (!native_path(w.path) && !path.starts_with(root + '/')) || !os.is_file(path) || os.file_size(path) > 16 * 1024 * 1024 {
		return none
	}
	size := desktop_image(path)
	if size.width <= 0 || size.height <= 0 { return none }
	mut rid := w.media[path]
	if rid == 0 {
		if w.media_bytes + int(os.file_size(path)) > 48 * 1024 * 1024 { return none }
		data := os.read_bytes(path) or { return none }
		if data.len < 8 { return none }
		if voffice.image_extension(data) == none { return none }
		w.images << data
		rid = w.images.len
		w.media[path] = rid
		w.media_bytes += data.len
	}
	width := if obj.width > 0 {
		f64(obj.width)
	} else if obj.height > 0 {
		obj.height * size.width / size.height
	} else {
		size.width
	}
	height := if obj.height > 0 { f64(obj.height) } else { width * size.height / size.width }

	// AppKit and the PDF renderer measure the layout in points. voffice
	// accepts 96 dpi logical pixels, including the width of the text frame.
	pixels_per_point := 96.0 / 72.0
	return voffice.Run{
		kind:     .image
		wrap:     match obj.wrap {
			'left' { voffice.Wrap.left }
			'right' { voffice.Wrap.right }
			else { voffice.Wrap.inline_image }
		}
		resource: rid - 1
		text:     obj.body
		width:    width * pixels_per_point
		height:   height * pixels_per_point
	}
}
