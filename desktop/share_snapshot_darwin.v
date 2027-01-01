module main

import encoding.base64
import json2
import vmarkdown

#include "@VMODROOT/desktop/component_snapshot_darwin.h"

fn C.mdx_component_png(&char, f64, f64) &char

fn snapshot_component(canvas ComponentCanvas, width f64) ![]u8 {
	mut marks:=canvas.marks.clone()
	for i,m in marks {
		if m.size<0 {marks[i]=ComponentMark{...m,text:chart_image(m)}}
	}
	raw := C.mdx_component_png(json2.encode(marks).str, width, canvas.height)
	if isnil(raw) { return error('No component image') }
	defer { unsafe { C.free(raw) } }
	return base64.decode(unsafe { cstring_to_vstring(raw) })
}

// Only display data crosses the native WebKit bridge. Never serialize a Desktop.
struct ShareProjection {
	version int = 1
mut:
	suggestions []OnlineSuggestion @[omitempty]
	blocks  []vmarkdown.ReadingBlock
	assets  map[string]string
	charts map[string][]vmarkdown.ComponentNode @[omitempty]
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
	return share_with_blocks(source, path, map[string]vmarkdown.BlockView{})
}

fn share_with_blocks(source string, path string, views map[string]vmarkdown.BlockView, records ...ReviewEntry) ![]u8 {
	view := vmarkdown.reading_with_blocks(source, views)!
	mut b := ShareBuilder{ path: path }
	b.output.missing = view.missing
	b.output.suggestions = online_suggestions(source, view, records)
	mut rendered := map[string]string{}
	mut addresses:=map[string]int{}
	if views.values().any(it.nodes.any(it.kind=='chart')) {
		idx:=binding_index(source,[],views) or {BindingIndex{}}
		for name,t in idx.tables {
			for field in view.fields {
				if field.row<0 || field.pieces.len==0 {continue}
				span:=field.locate(0,field.text.len) or {continue}
                start:=span.start
				if start>=t.start && start<t.end {addresses[name]=field.block break}
			}
		}
	}
	for i, block in view.blocks {
		if id := view.component_keys[i] {
			if id !in rendered {
				rendered[id] = ''
				if data := snapshot_component(component_canvas(views[id], 456, false), 456) {
					if key := native_asset(data) {
						if key in b.output.assets || (b.output.assets.len < 512 && b.size + data.len <= 32 * 1024 * 1024) {
							if key !in b.output.assets {
								b.output.assets[key] = base64.encode(data)
								b.size += data.len
							}
							rendered[id] = key
						}
					}
				}
			}
			if rendered[id] != '' {
				card:=views[id]
				if card.nodes.any(it.kind=='chart') {
					refs:=binding_refs(id.all_after('\n')) or {[]string{}}
					mut nodes:=[]vmarkdown.ComponentNode{}
					for node in card.nodes {
						mut targets:=[]string{}
						for target in node.sources {
							targets<<share_chart_target(target,refs,addresses,view.blocks)
						}
						nodes<<vmarkdown.ComponentNode{...node,sources:targets}
					}
					b.output.charts[i.str()]=nodes
				}
				b.output.blocks << vmarkdown.ReadingBlock{ kind: 'img', text: rendered[id] }
				continue
			}
		}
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

fn share_chart_target(target string, refs []string, addresses map[string]int, blocks []vmarkdown.ReadingBlock) string {
	name:=target.all_before('.')
	if '@table '+name !in refs && '@cell '+target !in refs {return ''}
	at:=addresses[name] or {return ''}
	r,c:=grid_coords(target.all_after('.')) or {return ''}
	row:=blocks[at].rows[r] or {return ''}
	if c>=row.len {return ''}
	return '${at},${r},${c}'
}
