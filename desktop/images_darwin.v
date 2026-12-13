module main

import macos
import os
import ui

fn desktop_image(path string) ui.TextViewImage {
	if path == '' || !os.is_file(path) {
		return ui.TextViewImage{}
	}
	image := macos.msg_id1(macos.alloc('NSImage'), 'initWithContentsOfFile:', macos.nsstring(path))
	if image == unsafe { nil } {
		return ui.TextViewImage{}
	}
	defer { macos.release(image) }
	size := macos.msg_point(image, 'size')
	return ui.TextViewImage{ path: path, width: size.x, height: size.y }
}
