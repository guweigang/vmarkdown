module main

import ui

const visual_reader_ink_prefix = 'visual-reader-ink:'

// Keep the glyph views for the active block available to AppKit. It can keep
// displaying them while the native overlay only needs to display its caret.
fn hide_visual_glyphs(content ui.Element, layout ui.TextViewLayout, active ui.TextViewRange) ui.Element {
	mut labels := map[string]bool{}
	for item in layout.items {
		if item.kind == .text && item.container == -1 && item.rendered_start >= active.start
			&& item.rendered_end <= active.end && item.rendered_end > item.rendered_start {
			text := item.text.trim(' ').replace('\t', '    ')
			if text != '' {
				labels[code_label_key(item.frame, text)] = true
			}
		}
	}
	mut children := []ui.Element{cap: content.children.len}
	for index, child in content.children {
		replaced_label := child.kind == .label && code_label_key(child.frame, child.text) in labels
		replaced_link := child.accessibility_role == 'link' && child.children.len == 1
			&& child.children[0].kind == .label
			&& code_label_key(child.frame, child.children[0].text) in labels
		if replaced_label || replaced_link {
			$if macos {
				children << ui.Element{
					...child
					id:                        visual_reader_ink_prefix + index.str()
					hidden:                    true
					native_manages_visibility: true
				}
			}
			continue
		}
		children << child
	}
	return ui.Element{ ...content, children: children }
}
