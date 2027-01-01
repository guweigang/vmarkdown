module main

import math
import ui
import vmarkdown

const card_plugin_name = 'vmd:callout'

fn card_index(inputs []ui.TextViewCodeBlock, views map[string]vmarkdown.BlockView) map[int]vmarkdown.BlockView {
	mut cards := map[int]vmarkdown.BlockView{}
	if views.len > 0 {
		for input in inputs {
			if card := views[vmarkdown.block_input(input.lang, input.code).key()] {
				if card.valid() { cards[input.index] = card }
			}
		}
	}
	return cards
}

fn (mut app Desktop) install_block_views(inputs []ui.TextViewCodeBlock, views map[string]vmarkdown.BlockView) {
	app.block_source = if inputs.any(it.code.trim_space().starts_with('@cell ') || it.code.trim_space().starts_with('@table ') || it.code.trim_space().starts_with('@var ')) { app.source } else { '' }
	app.block_inputs = inputs.clone()
	mut accepted := views.clone()
	// Keep the same fallback in editor, paper, and share for oversized trees.
	for key, view in views {
		if view.typ == 'composition' && (!view.valid() || component_canvas(view, 360, false).height > 660) {
			accepted.delete(key)
		}
	}
	app.block_views = accepted.clone()
	app.binding_index = BindingIndex{}
	if app.block_source != '' && accepted.len > 0 {
		app.binding_index = binding_index(app.source, inputs, accepted) or { BindingIndex{} }
	}
	app.reindex_cards(app.preview.doc.code_blocks)
}

fn (mut app Desktop) reindex_cards(inputs []ui.TextViewCodeBlock) {
	cards := card_index(inputs, app.block_views)
	if cards == app.cards { return }
	app.cards = cards.clone()
	app.reader_layout = none
	app.blank_reader_layout = none
	app.reader_pages = ReaderPages{}
	app.image_layout_doc = ui.TextViewDocument{}
}

fn card_root(n ui.TextViewNode, cards map[int]vmarkdown.BlockView) ui.TextViewNode {
	if cards.len == 0 { return n }
	if n.kind == .code_block {
		if n.index in cards { return ui.TextViewNode{ ...n, lang: card_plugin_name } }
		if n.lang.to_lower() == card_plugin_name { return ui.TextViewNode{ ...n, lang: '' } }
	}
	if n.children.len == 0 { return n }
	return ui.TextViewNode{ ...n, children: n.children.map(card_root(it, cards)) }
}

struct CardLine {
	text string
	bold bool
}

fn card_lines(card vmarkdown.BlockView, width f64) []CardLine {
	mut lines := []CardLine{}
	for i, text in [card.heading(), card.text] {
		style := ui.TextStyle{ size: 14, bold: i == 0 }
		mut line := ''
		for ch in text.runes() {
			if ch == 10 || (line != '' && ui.measure_text_width(line + ch.str(), style) > width - 32) {
				lines << CardLine{line, i == 0}
				line = ''
			}
			if ch != 10 { line += ch.str() }
		}
		lines << CardLine{line, i == 0}
	}
	return lines
}

fn card_color(card vmarkdown.BlockView, dark bool) u32 {
	return match card.tone {
		'danger' {
			if dark { u32(0xffa39b) } else { u32(0xad3025) }
		}
		'warning' {
			if dark { u32(0xffcd83) } else { u32(0x895300) }
		}
		else {
			if dark { u32(0x90c9ff) } else { u32(0x165bae) }
		}
	}
}

fn document_block_plugins(images map[int]ui.TextViewImage, cards map[int]vmarkdown.BlockView, scale f64, options ...ComponentLinks) []ui.TextViewBlockPlugin {
	mut plugins := []ui.TextViewBlockPlugin{}
	if images.len > 0 { plugins << mermaid_plugin(images) }
	if cards.len == 0 { return plugins }
	links := options[0] or {ComponentLinks{}}
	plugins << ui.TextViewBlockPlugin{
		name:   card_plugin_name
		height: fn [cards,links] (block ui.TextViewPluginBlock) f64 {
			card := cards[block.index] or { return 0 }
			if card.typ == 'composition' {
				canvas:=component_canvas(card, block.width, false)
				return canvas.height + if block.index in links.blocks && !canvas.binding_top {28} else {0}
			}
			return 20 + 22 * card_lines(card, block.width).len
		}
		render: fn [cards, scale, links] (block ui.TextViewPluginBlock, frame ui.Rect) ui.Element {
			card := cards[block.index] or { return ui.view('', frame, ui.BoxStyle{}, []) }
			z := math.max(0.01, scale)
			dark := desktop_is_dark()
			if card.typ == 'composition' {
				return component_element(component_canvas(card, frame.width / z, dark), frame, z, block.index, links)
			}
			accent := card_color(card, dark)
			ink := if dark { u32(0xf2f3f5) } else { u32(0x161c27) }
			mut children := []ui.Element{}
			for i, line in card_lines(card, frame.width / z) {
				children << ui.label('', line.text, ui.rect(14 * z, (10 + 22 * i) * z, frame.width - 26 * z, 22 * z),
					ui.TextStyle{
						size:  14 * z
						bold:  line.bold
						color: if line.bold {
							accent
						} else {
							ink
						}
					})
			}
			return ui.view('', frame, ui.BoxStyle{
				bg:           if dark {
					u32(0x2e3036)
				} else {
					u32(0xf4f6fa)
				}
				border_color: accent
				border_left:  3 * z
			}, children)
		}
	}
	return plugins
}
