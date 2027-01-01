module main

import vmarkdown
import json2
import os

#include "@VMODROOT/desktop/presentation_darwin.h"

fn C.mdx_present_slides(&char, &char, &char, &char, bool)

struct SlideImages {
	keys   map[string]string
	assets string = '{}'
}

// Worker only. File references stay on the host, including in Studio trials.
fn slide_images(source string, path string) SlideImages {
	if path == '' { return SlideImages{} }
	reading := vmarkdown.presentation_projection(source, {}) or { return SlideImages{} }
	mut b := ShareBuilder{ path: path }
	root := os.real_path(os.dir(path)) + os.path_separator
	for block in reading.blocks {
		if block.kind != 'img' || block.text in b.keys { continue }
		if b.keys.len >= 512 || b.size >= 32 * 1024 * 1024 { break }
		url := block.text
		file := local_image_path(url, path) or { continue }
		if native_path(path) {
			if os.is_link(file) { continue }
		} else if os.is_abs_path(url) || url.contains(':') || !os.real_path(file).starts_with(root) {
			continue
		}
		key := b.resource(url) or { break }
		if native_path(path) && key != url { b.keys[url] = '' }
	}
	return SlideImages{ keys: b.keys, assets: json2.encode(b.output.assets) }
}

fn post_plugin_result(result DesktopScriptResult) {
	if result.outcome.slides.len > 0 && result.origin != '' {
		post_desktop_script(DesktopScriptResult{ ...result, slide_images: slide_images(result.before, result.path) })
		return
	}
	post_desktop_script(result)
}

fn presentation_pages(source string, views map[string]vmarkdown.BlockView, starts []int, keys map[string]string) ![][]vmarkdown.ReadingBlock {
	return split_deck(vmarkdown.presentation_projection(source, views)!, starts, keys)!
}

fn split_deck(reading vmarkdown.Reading, starts []int, keys map[string]string) ![][]vmarkdown.ReadingBlock {
	if starts.len == 0 || starts.len > 300 || starts[0] != 0 { return error('Invalid slides') }
	mut pages := [][]vmarkdown.ReadingBlock{}
	for i, start in starts {
		end := starts[i + 1] or { reading.blocks.len }
		if start < 0 || start >= end || end > reading.blocks.len {
			return error('Invalid slide range')
		}
		mut page := []vmarkdown.ReadingBlock{}
		for block in reading.blocks[start..end] {
			if block.kind == 'hr' { continue }
			if block.kind == 'img' {
				page << vmarkdown.ReadingBlock{ kind: 'img', text: keys[block.text] }
			} else {
				page << block
			}
		}
		if page.len == 0 { return error('Empty slide') }
		pages << page
	}
	return pages
}

fn show_presentation(source string, views map[string]vmarkdown.BlockView, starts []int, plan RenderPlan, images SlideImages, zh bool) ! {
	reading := vmarkdown.presentation_projection(source, views)!
	pages := split_deck(reading, starts, images.keys)!
	notes := slide_notes(reading, starts)
	C.mdx_present_slides(json2.encode(pages).str, images.assets.str, json2.encode(plan).str, json2.encode(notes).str, zh)
}

fn slide_notes(reading vmarkdown.Reading, starts []int) []string {
	mut notes := []string{}
	for i, start in starts {
		end := starts[i + 1] or { reading.blocks.len }
		mut lines := []string{}
		for j in start .. end {
			if note := reading.speaker_notes[j] { lines << note }
		}
		notes << lines.join('\n')
	}
	return notes
}
