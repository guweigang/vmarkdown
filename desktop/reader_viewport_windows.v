module main

import math
import ui

fn windows_reader_origin(offset f64, height f64) f64 {
	return math.floor(math.max(0, offset - height))
}

fn windows_reader_local(children []ui.Element, origin f64) []ui.Element {
	return children.map(ui.Element{
		...it
		frame: ui.rect(it.frame.x, it.frame.y - origin, it.frame.width, it.frame.height)
	})
}

fn windows_reader_content(content ui.Element, offset f64, height f64) ui.Element {
	origin := windows_reader_origin(offset, height)
	return ui.Element{
		...content
		frame:    ui.rect(content.frame.x, origin, content.frame.width, offset + 2 * height - origin)
		children: windows_reader_local(content.children, origin)
	}
}

fn windows_reader_layers(layers []ui.Element, frame ui.Rect, document_height f64, offset f64) []ui.Element {
	// Keep native child coordinates near the visible page. A document-height
	// HWND can collapse distant descendant positions at Win32's coordinate
	// limits, painting unrelated text runs over one another.
	origin := windows_reader_origin(offset, frame.height)
	bottom := math.min(offset + 2 * frame.height, math.max(frame.height, document_height))
	mounted := ui.draggable_view(selection_hit_id,
		ui.rect(0, origin, frame.width, math.max(0, bottom - origin)), ui.BoxStyle{ transparent: true },
		windows_reader_local(layers, origin))
	// The scroll range is based on the whole document. This zero-width extent
	// supplies its logical height without a document-height paint surface.
	extent := ui.view('document-scroll-extent', ui.rect(0,
		math.max(0, document_height - 1), 0, 1), ui.BoxStyle{ transparent: true }, [])
	return [mounted, extent]
}
