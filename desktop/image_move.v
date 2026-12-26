module main

import ui

struct ImageDrop {
	at int
	frame ui.Rect
}

struct ImageMove {
	action string
	source string
	image LocalObject
	point TableMenuPointer
mut:
	active bool
	drop ?ImageDrop
}

fn image_group_end(source string, image LocalObject) int {
	if caption := image_caption(source, image.end) { return caption.end }
	return image.end
}

fn image_drop_boundary(source string, at int) int {
	previous := source[..at].trim_right(' \t\r\n')
	if previous == '' { return at }
	line := markdown_line_start(source, previous.len - 1)
	raw := previous[line..]
	if raw.starts_with(field_prefix) { return -1 }
	return if preceding_design(source, at) != none { line } else { at }
}

fn move_local_image(source string, image LocalObject, at int, zh bool) !(string, int) {
	if at < 0 || at >= source.len || markdown_line_start(source, at) != at {
		return error(tr(.visual_edit_source))
	}
	ast := doc_ast(source)!
	if !ast.find_all(.paragraph).any(it.depth == 1 && it.span.is_valid()
		&& markdown_line_start(source, it.span.start) == at) {
		return error(tr(.visual_edit_source))
	}
	end := image_group_end(source, image)
	after := end + source[end..].len - source[end..].trim_left('\r\n').len
	destination := image_drop_boundary(source, at)
	if destination < 0 { return error(tr(.visual_edit_source)) }
	if destination >= image.start && destination <= after { return source, image.start }
	nl := markdown_newline(source, destination)
	moved := source[image.start..end] + nl + nl
	next, _ := structure_edits(source, 0, [
		VisualChange{image.start, after, ''},
		VisualChange{destination, destination, moved},
	])!
	caret := if destination >= after { destination - (after - image.start) } else { destination }
	return refresh_fields(next, caret, '', zh)
}
