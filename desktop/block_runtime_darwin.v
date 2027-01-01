module main

import json2
import os
import ui
import vmarkdown

const builtin_chart = $embed_file('plugin-sdk/table-chart.js')
const block_runtime = $embed_file('plugin-sdk/block-host.js')

struct BlockReply {
	views []vmarkdown.BlockView
}

fn run_block_plugins(source string, plugins []InstalledDesktopPlugin, helper string) map[string]vmarkdown.BlockView {
	mut registry := vmarkdown.BlockRegistry{}
	mut bound := map[string]bool{}
	mut scripts := map[string]string{}
	mut duplicates := map[string]bool{}
	if source.contains('mdx-chart') {
  registry.register('mdx-chart','builtin:chart') or { return {} }
  scripts['builtin:chart']=builtin_chart.to_string()
  bound['builtin:chart']=true
 }
 for p in plugins {
		name := p.manifest.blocks[0] or { continue }
		if name=='mdx-chart' {continue}
		if os.is_link(p.path) || !is_desktop_plugin(p.path) { continue }
		script := os.read_file(p.path) or { continue }
		manifest := desktop_plugin_manifest(script) or { continue }
		if manifest.id != p.manifest.id || manifest.blocks != p.manifest.blocks { continue }
		registry.register(name, p.path) or {
			duplicates[name] = true
			continue
		}
		scripts[p.path] = script
		bound[p.path] = manifest.bindings
	}
	mut views := map[string]vmarkdown.BlockView{}
	if scripts.len == 0 { return views }
	doc := MarkdownHost{}.parse(source) or { return views }
	mut batches := map[string][]vmarkdown.BlockInput{}
	mut seen := map[string]bool{}
	mut wanted := map[string]bool{}
	mut total := 0
	for m in registry.resolve(doc) {
		if m.input.content.len > 8192 || duplicates[m.input.name] || seen[m.input.key()] {
			continue
		}
		if seen.len >= 64 || total + m.input.content.len > 128 * 1024 { break }
		seen[m.input.key()] = true
		total += m.input.content.len
		batches[m.owner] << m.input
		if bound[m.owner] {
			refs := binding_refs(m.input.content) or { continue }
			for ref in refs {
				key := if ref.starts_with('@cell ') { '@table ' + ref[6..].all_before('.') } else { ref }
				wanted[key] = true
			}
		}
	}
	mut sources := ComponentBindings{}
	if wanted.len > 0 { sources = component_sources(source, wanted) or { ComponentBindings{} } }
	for path, inputs in batches {
		payload := if bound[path] { bound_payload(inputs, sources) } else { json2.encode(inputs) }
		if payload == '' { continue }
		reply := desktop_script_reply_at(helper, 'plugin', DesktopScriptRequest{
			input:      payload
			command:    inputs[0].name
			script:     block_runtime.to_string() + '\n' + scripts[path]
			typescript: path.ends_with('.ts')
		}) or { continue }
		if reply.error != '' || reply.result.len > 256 * 1024 { continue }
		result := json2.decode[BlockReply](reply.result, strict: true) or { continue }
		if result.views.len != inputs.len { continue }
		for i, view in result.views {
			if view.valid() { views[inputs[i].key()] = view }
		}
	}
	return views
}

fn load_block_views(source string, results chan map[string]vmarkdown.BlockView) {
	helper := os.join_path(os.dir(os.executable()), 'markdocx-script')
	results <- run_block_plugins(source, desktop_plugin_files(), helper)
}

fn await_block_views(id string, source string, generation int, inputs []ui.TextViewCodeBlock, results chan map[string]vmarkdown.BlockView) {
	mut window := unsafe { desktop }
	for mut app in window.documents {
		if app.id != id { continue }
		if app.block_generation != generation { return }
		select {
			views := <-results {
				app.blocks_loading = false
				if app.source == source {
					app.install_block_views(inputs, views)
				}
				ui.refresh()
			}
			else {
				ui.after(0.05, fn [id, source, generation, inputs, results] () {
					await_block_views(id, source, generation, inputs, results)
				})
			}
		}
		return
	}
}

fn (mut app Desktop) resolve_block_views() {
	if app.id == '' || app.blocks_loading || app.preview_source != app.source { return }
	app.request_block_views(app.preview.doc.code_blocks)
}

// Source mode may have a stale visual preview. Build only a detached snapshot
// for output, preserving the current selection, scroll position and undo state.
fn (mut app Desktop) prepare_block_output(zh bool) ! {
	if !app.blocks_loading && app.preview_source != app.source {
		if app.source.contains('~~~') || app.source.contains('```') {
			preview := build_preview(app.source)!
			app.request_block_views(preview.doc.code_blocks)
		}
	} else {
		app.resolve_block_views()
	}
	if app.blocks_loading {
		return error(if zh {
			'正在渲染扩展块，请稍后重试。'
		} else {
			'Rendering document blocks. Please retry.'
		})
	}
}

fn (mut app Desktop) request_block_views(inputs []ui.TextViewCodeBlock) {
	if inputs == app.block_inputs && (app.block_source == '' || app.source == app.block_source) { return }
	if app.block_source != '' && app.source != app.block_source {
		// Keep matching chart geometry while recomputing. Leave block_source
		// on its old revision so stale cell links cannot be used.
		mut pending := map[string]vmarkdown.BlockView{}
		for input in inputs {
			if input.lang != 'mdx-chart' { continue }
			key := vmarkdown.block_input(input.lang, input.code).key()
			if view := app.block_views[key] { pending[key] = view }
		}
		// A rapid Undo can return to the previous source before this job
		// finishes. A partial display cache must never satisfy the cache hit.
		app.block_inputs = []ui.TextViewCodeBlock{}
		app.block_views = pending.clone()
		app.binding_index = BindingIndex{}
		app.reindex_cards(inputs)
	}
	if !inputs.any(it.lang.contains('-')) {
		app.install_block_views(inputs, {})
		return
	}
	app.blocks_loading = true
	results := chan map[string]vmarkdown.BlockView{cap: 1}
	spawn load_block_views(app.source, results)
	await_block_views(app.id, app.source, app.block_generation, inputs.clone(), results)
}

fn (mut window DesktopWindow) reload_block_plugins() {
	window.local_plugins = desktop_plugin_files()
	for mut app in window.documents {
		app.block_generation++
		app.blocks_loading = false
		app.install_block_views([], {})
	}
}
