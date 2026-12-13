module main

import math
import ui

fn centered_image_ordinals(node ui.TextViewNode, mut ordinals []int, start int) int {
	mut index := start
	if node.kind == .image {
		if node.title == centered_html_image {
			ordinals << index
		}
		index++
	}
	for child in node.children {
		index = centered_image_ordinals(child, mut ordinals, index)
	}
	return index
}

fn center_block_images(layout ui.TextViewLayout, ordinals []int) ui.TextViewLayout {
	if ordinals.len == 0 {
		return layout
	}
	mut items := layout.items.clone()
	mut index := 0
	for i, item in items {
		if item.kind != .image {
			continue
		}
		center := index in ordinals
		index++
		if !center || item.container >= 0 {
			continue
		}
		for line in layout.lines {
			if line.container == -1 && line.rendered_start < 0 && line.frame.y == item.frame.y
				&& line.frame.height == item.frame.height {
				x := line.frame.x + math.max(0, (line.frame.width - item.frame.width) / 2)
				items[i] = ui.TextViewItem{
					...item
					frame: ui.rect(x, item.frame.y, item.frame.width, item.frame.height)
				}
				break
			}
		}
	}
	return ui.TextViewLayout{ ...layout, items: items }
}
