module main

import encoding.base64
import json2
import vmarkdown

// Only display data crosses the native WebKit bridge. Never serialize a Desktop.
struct ShareProjection {
	version int = 1
mut:
	blocks  []vmarkdown.ReadingBlock
	assets  map[string]string
	missing int
}

struct ShareBuilder {
	path string
mut:
	output ShareProjection
	keys   map[string]string
	size   int
}

fn (mut b ShareBuilder) resource(url string) !string {
	if key := b.keys[url] { return key }
	b.keys[url] = ''
	if b.keys.len > 512 { return error('分享图片地址过多。') }
	if remote_image_url(url) { return '' }
	path := local_image_path(url, b.path) or { return '' }
	data := native_asset_bytes(path) or { return '' }
	key := native_asset(data)!
	if key !in b.output.assets {
		b.size += data.len
		if b.size > 32 * 1024 * 1024 || b.output.assets.len >= 512 {
			return error('分享图片过多或过大。')
		}
		b.output.assets[key] = base64.encode(data)
	}
	b.keys[url] = key
	return key
}

fn (_ MarkdownHost) share_snapshot(source string, path string) ![]u8 {
	view := vmarkdown.reading_projection(source)!
	mut b := ShareBuilder{ path: path }
	b.output.missing = view.missing
	for block in view.blocks {
		if block.kind != 'img' {
			b.output.blocks << block
			continue
		}
		key := b.resource(block.text)!
		if key == '' {
			b.output.missing++
			b.output.blocks << vmarkdown.ReadingBlock{ kind: 'p', text: '〔图片未包含〕' }
		} else {
			b.output.blocks << vmarkdown.ReadingBlock{ kind: 'img', text: key }
		}
	}
	data := json2.encode(b.output).bytes()
	if data.len > 32 * 1024 * 1024 {
		return error('分享快照超过 32 MB，请先缩小图片。')
	}
	return data
}
