module main

import ui

// The native editor replaces the glyphs of its active block. TextView still
// supplies the rounded inline-code backgrounds, selection marks and bullets.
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
	for child in content.children {
		if child.kind == .label && code_label_key(child.frame, child.text) in labels {
			continue
		}
		if child.accessibility_role == 'link' && child.children.len == 1
			&& child.children[0].kind == .label
			&& code_label_key(child.frame, child.children[0].text) in labels {
			continue
		}
		children << child
	}
	return ui.Element{ ...content, children: children }
}
