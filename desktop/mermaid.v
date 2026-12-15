module main

import crypto.sha256
import math
import os
import rand
import ui

const mermaid_plugin_name = 'vmd-rendered-mermaid'
const max_mermaid_source_bytes = 50000
const max_document_diagrams = 16
const max_pending_diagrams = 32
const max_cached_diagrams = 64

struct MermaidBlock {
	index int
	code  string
	key   string
}

struct MermaidRequest {
	key  string
	code string
	dark bool
}

struct MermaidResult {
	width  f64
	height f64
}

struct MermaidRenderer {
mut:
	images    map[string]ui.TextViewImage
	budget    CacheBudget
	revision  int
	requested map[string]bool
	queue     []MermaidRequest
	active    string
	output    string
	directory string
	results   chan MermaidResult = chan MermaidResult{cap: 1}
}

fn mermaid_blocks(doc ui.TextViewDocument) []MermaidBlock {
	mut blocks := []MermaidBlock{}
	for block in doc.code_blocks {
		if block.lang.to_lower() == 'mermaid' && block.code.len > 0
			&& block.code.len <= max_mermaid_source_bytes {
			blocks << MermaidBlock{ index: block.index, code: block.code, key: sha256.hexhash(block.code) }
			if blocks.len >= max_document_diagrams {
				break
			}
		}
	}
	return blocks
}

fn mermaid_resources() string {
	$if windows {
		return os.join_path(os.dir(os.executable()), 'mermaid')
	}
	return os.join_path(os.dir(os.dir(os.executable())), 'Resources', 'mermaid')
}

fn (mut renderer MermaidRenderer) request(block MermaidBlock, dark bool) ?ui.TextViewImage {
	key := block.key + if dark { '-dark' } else { '-light' }
	if image := renderer.images[key] {
		renderer.budget.touch(key, key.len, max_cached_diagrams, 1024 * 1024)
		return if image.path != '' { image } else { none }
	}
	if key !in renderer.requested && renderer.queue.len < max_pending_diagrams {
		renderer.requested[key] = true
		renderer.queue << MermaidRequest{ key: key, code: block.code, dark: dark }
		renderer.start_next()
	}
	return none
}

fn (mut renderer MermaidRenderer) start_next() {
	if renderer.active != '' || renderer.queue.len == 0 {
		return
	}
	if renderer.directory == '' {
		directory := os.join_path(os.temp_dir(), 'vmd-mermaid-' + rand.uuid_v4())
		os.mkdir(directory, mode: 0o700) or {
			for request in renderer.queue {
				renderer.requested.delete(request.key)
			}
			renderer.queue.clear()
			return
		}
		renderer.directory = directory
	}
	job := renderer.queue[0]
	renderer.queue.delete(0)
	renderer.active = job.key
	renderer.output = os.join_path(renderer.directory, job.key + '.png')
	render_mermaid_diagram(job.code, job.dark, renderer.output)
}

fn mermaid_rendered(width f64, height f64) {
	mut window := unsafe { desktop }
	mut renderer := &window.mermaid_renderer
	key := renderer.active
	if key == '' {
		return
	}
	renderer.images[key] = if width > 0 && height > 0 {
		ui.TextViewImage{ path: renderer.output, width: width, height: height }
	} else {
		ui.TextViewImage{}
	}
	for victim in renderer.budget.touch(key, key.len, max_cached_diagrams, 1024 * 1024) {
		renderer.images.delete(victim)
		renderer.requested.delete(victim)
		os.rm(os.join_path(renderer.directory, victim + '.png')) or {}
	}
	renderer.revision++
	ui.request_refresh()
	renderer.active = ''
	renderer.start_next()
}

fn (mut app Desktop) resolve_mermaid() {
	if app.preview.mermaid.len == 0 || unsafe { ui.native_window_handle() == nil } {
		return
	}
	resources := mermaid_resources()
	if !os.is_file(os.join_path(resources, 'mermaid.min.js')) {
		return
	}
	mut window := unsafe { desktop }
	dark := desktop_is_dark()
	mut images := map[int]ui.TextViewImage{}
	for block in app.preview.mermaid {
		if image := window.mermaid_renderer.request(block, dark) {
			images[block.index] = image
		}
	}
	if images != app.mermaid_images {
		app.mermaid_images = images.move()
		doc := app.preview.doc
		app.mermaid_doc = ui.TextViewDocument{ ...doc, root: mermaid_display_node(app.preview.empty_items.root, app.mermaid_images) }
		app.image_layout_doc = ui.TextViewDocument{}
		app.reader_pages.stale = true
		app.reader_layout = none
		app.blank_reader_layout = none
	}
}

// Relabel only successful diagrams for the block plugin. The parsed code
// blocks, rendered offsets, and ordinary code fallback remain available.
fn mermaid_display_node(node ui.TextViewNode, images map[int]ui.TextViewImage) ui.TextViewNode {
	if node.kind == .code_block && node.index in images {
		return ui.TextViewNode{ ...node, lang: mermaid_plugin_name }
	}
	if node.children.len == 0 {
		return node
	}
	return ui.TextViewNode{
		...node
		children: node.children.map(mermaid_display_node(it, images))
	}
}

fn mermaid_plugin(images map[int]ui.TextViewImage) ui.TextViewBlockPlugin {
	return ui.TextViewBlockPlugin{
		name:   mermaid_plugin_name
		height: fn [images] (block ui.TextViewPluginBlock) f64 {
			image := images[block.index] or { return 0 }
			return image.height * math.min(1, block.width / image.width)
		}
		render: fn [images] (block ui.TextViewPluginBlock, frame ui.Rect) ui.Element {
			image := images[block.index] or { return ui.view('', frame, ui.BoxStyle{}, []) }
			width := math.min(frame.width, image.width)
			return ui.Element{
				...ui.image('', image.path, ui.rect((frame.width - width) / 2, 0, width, frame.height))
				accessibility_label: 'Mermaid'
			}
		}
	}
}
