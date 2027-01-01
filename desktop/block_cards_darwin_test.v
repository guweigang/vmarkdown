module main

import encoding.base64
import os
import rand
import json2
import vmarkdown

#include "@VMODROOT/desktop/tests/block_pdf.h"

fn C.mdx_test_slide(&char) bool
fn C.mdx_block_test_pdf(voidptr, voidptr, &char) bool

fn test_purchase_block_plugin() ! {
	path := os.join_path(@VMODROOT, 'examples/plugins/采购风险.js')
	manifest := desktop_plugin_manifest(os.read_file(path)!)!
	plugin := InstalledDesktopPlugin{path, manifest}
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-report-risk.md'))!
	mut app := Desktop{ source: source, mode: .edit, paper_zoom: 100 }
	app.update_preview()!
	assert app.preview.doc.code_blocks.len == 2, app.preview.doc.code_blocks.str()
	assert app.preview_layout(680).items.all(it.kind != .plugin)
	assert app.preview.doc.text.contains('level: high')
	assert run_block_plugins(source, [], '').len == 0
	helper := os.getenv('MARKDOCX_BLOCK_HELPER')
	if helper == '' { return }
	views := run_block_plugins(source, [plugin], helper)
	assert views.len == 2, views.str()
	app.install_block_views(app.preview.doc.code_blocks, views)
	assert app.cards.len == 2, app.preview.doc.code_blocks.str()
	assert app.cards[0].tone == 'danger' && app.cards[1].tone == 'warning'
	assert app.preview_layout(680).items.filter(it.kind == .plugin).len == 2
	app.paged = true
	app.reader_layout = none
	layout := app.preview_layout(680)
	assert layout.items.filter(it.kind == .plugin).len == 2 && app.sheets.count == 2
	mut session := app.paper_session()!
	out := os.getenv('MARKDOCX_BLOCK_QA')
	pdf := if out != '' { os.join_path(out, 'risk.pdf') } else { '' }
	assert C.mdx_block_test_pdf(voidptr(&session), voidptr(draw_paper), pdf.str)
	data := share_with_blocks(source, '', views)!
	if out != '' { os.write_file(os.join_path(out, 'risk.json'), data.bytestr())! }
	shared := json2.decode[ShareProjection](data.bytestr())!
	cards := shared.blocks.filter(it.kind == 'blockquote')
	assert cards.len == 2 && cards[0].text == app.cards[0].heading() + '\n' + app.cards[0].text
	assert !data.bytestr().contains('level:') && !data.bytestr().contains('registerBlock')
	assert app.source == source
	app.source = '~~~text\nother\n~~~\n\n' + source
	app.update_preview()!
	assert 0 !in app.cards && app.cards[1].tone == 'danger'
	app.source = source
	app.update_preview()!
	assert app.cards[0].tone == 'danger' && 2 !in app.cards
	slide_script := os.read_file(os.join_path(@VMODROOT, 'examples/plugins/放映文稿.js'))!
	cmd := desktop_plugin_manifest(slide_script)!.commands[0]
	ctx := desktop_plugin_context(cmd, source, none, 'qa', {})!
	res := desktop_script_reply_at(helper, 'plugin', DesktopScriptRequest{ script: slide_script, command: cmd.id, input: ctx })!
	deck := presentation_pages(source, views, desktop_plugin_outcome(cmd, res.result, 'qa')!.slides, {})!
	assert deck.len == 3
	assert C.mdx_test_slide(json2.encode(deck).str)
	changed := source.replace('1250', '1350')
	next := run_block_plugins(changed, [plugin], helper)
	app.source = changed
	app.install_block_views(build_preview(changed)!.doc.code_blocks, next)
	app.prepare_block_output(true)!
	assert app.preview_source == source && app.source == changed
	assert 0 !in app.cards
	assert share_with_blocks(app.source, '', app.block_views)!.bytestr().contains('1350')
	app.update_preview()!
	assert app.cards[0].text.contains('1350')
	app.install_block_views([], {})
	assert app.cards.len == 0 && app.preview.doc.text.contains('level: high')
	assert next.values().any(it.text.contains('1350'))
	assert run_block_plugins(source.replace('level: high', 'bad'), [plugin], helper).len == 1
	assert run_block_plugins(source, [plugin, plugin], helper).len == 0
	assert vmarkdown.reading_projection(source)!.blocks.any(it.kind == 'pre')
}

fn test_presentation_command_preserves_markdown() ! {
	script := os.read_file(os.join_path(@VMODROOT, 'examples/plugins/放映文稿.js'))!
	command := desktop_plugin_manifest(script)!.commands[0]
	source := '# 采购评估\n\n## 报价\n\n~~~md\n## 假标题\n---\n~~~\n\n---\n\n供应商交付\n\n## 结论\n\n验收付款'
	payload := desktop_plugin_context(command, source, none, 'v', {})!
	assert !payload.contains('供应商') && payload.contains('"hr"'), payload
	for bad in ['{"slides":[1],"snapshot":"v"}', '{"slides":[0,0],"snapshot":"v"}',
		'{"slides":[0],"snapshot":"old"}', '{"slides":[0],"snapshot":"v","edits":[]}'] {
		if _ := desktop_plugin_outcome(command, bad, 'v') {
			assert false
		}
	}
	if _ := presentation_pages(source, {}, [0, 999], {}) {
		assert false
	}
	helper := os.getenv('MARKDOCX_BLOCK_HELPER')
	if helper == '' { return }
	reply := desktop_script_reply_at(helper, 'plugin', DesktopScriptRequest{ script: script, command: command.id, input: payload })!
	assert reply.error == '', reply.error
	out := desktop_plugin_outcome(command, reply.result, 'v')!
	pages := presentation_pages(source, {}, out.slides, {})!
	assert pages.len == 4, pages.str()
	assert pages[1][1].text.contains('假标题') && pages[2][0].text == '供应商交付'
	assert out.edits.len == 0 && out.reviews.len == 0
}

fn C.mdx_test_slide_images(&char, &char) bool

fn test_slide_images_and_manual_boundaries() ! {
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-report-images.md'))!
	dir := os.join_path(os.temp_dir(), 'slides-' + rand.uuid_v4())
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, '采购.md')
	data := os.read_bytes(os.join_path(@VMODROOT, 'assets/markdocx-128.png'))!
	os.write_file_array(os.join_path(dir, '原图.png'), data)!
	images := slide_images(source, path)
	assert images.keys.len == 1, images.keys.str()
	assert slide_images(source, '').keys.len == 0
	untrusted := '![a](https://example.com/1.png)\n\n![b](../outside.png)\n\n![c](' + os.join_path(dir, '原图.png') + ')'
	assert slide_images(untrusted, path).keys.len == 0
	native := path + '.mdocx'
	key := native_asset(data)!
	cache_native_asset(native, key, data)!
	location := native_cache(native, key) or { return error('missing cache') }
	defer { os.rm(location) or {} }
	assert slide_images(source.replace('原图.png', key), native).keys[key] == key
	script := os.read_file(os.join_path(@VMODROOT, 'examples/plugins/放映文稿.js'))!
	commands := desktop_plugin_manifest(script)!.commands
	helper := os.getenv('MARKDOCX_BLOCK_HELPER')
	if helper == '' { return }
	for cmd in commands {
		manual := cmd.id == 'manual'
		doc := if manual {
			'***\n\n' + source + '\n\n---\n\n---\n\n结论\n\n---\n'
		} else {
			source
		}
		ctx := desktop_plugin_context(cmd, doc, none, 'qa', {})!
		assert !ctx.contains('原图') && !ctx.contains('供应商')
		res := desktop_script_reply_at(helper, 'plugin', DesktopScriptRequest{ script: script, command: cmd.id, input: ctx })!
		deck := presentation_pages(doc, {}, desktop_plugin_outcome(cmd, res.result, 'qa')!.slides, images.keys)!
		assert deck.len == 2, deck.str()
		if manual {
			assert deck[1][0].text == '结论'
		} else {
			assert C.mdx_test_slide_images(json2.encode(deck).str, images.assets.str)
		}
	}
}

fn test_render_contract_and_presenter_notes() ! {
	script := os.read_file(os.join_path(@VMODROOT, 'examples/plugins/图文演示.js'))!
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-briefing.md'))!
	reading := vmarkdown.presentation_projection(source, {})!
	assert reading.speaker_notes.len == 3, reading.speaker_notes.str()
	assert !json2.encode(vmarkdown.reading_projection(source)!).contains('最低报价')
	assert vmarkdown.presentation_projection('~~~html\n<!-- speaker: example -->\n~~~', {})!.speaker_notes.len == 0
	manifest := desktop_plugin_manifest(script)!
	cmd := manifest.commands[0]
	for bad in ['{}', '{"version":1,"theme":"paper","pages":[{"layout":"flow","html":"x"}]}',
		'{"version":1,"theme":"paper","pages":[{"layout":"flow","widgets":["bars","bars"]}]}',
		'{"version":1,"theme":"paper","pages":[{"layout":"bad"}]}',
		'{"version":1,"theme":"paper","pages":[]}'] {
		if _ := desktop_plugin_outcome(cmd, '{"snapshot":"qa","slides":[0],"render":' + bad + '}', 'qa') {
			assert false, bad
		}
	}
	helper := os.getenv('MARKDOCX_BLOCK_HELPER')
	if helper == '' { return }
	risk := os.join_path(@VMODROOT, 'examples/plugins/采购风险.js')
	views := run_block_plugins(source, [InstalledDesktopPlugin{risk, desktop_plugin_manifest(os.read_file(risk)!)!}], helper)
	assert views.len == 1
	out := os.getenv('MARKDOCX_BLOCK_QA')
	for command in manifest.commands {
		ctx := desktop_plugin_context(command, source, none, 'qa', {})!
		assert !ctx.contains('报价') && !ctx.contains('speaker') && !ctx.contains('样品')
		reply := desktop_script_reply_at(helper, 'plugin', DesktopScriptRequest{ script: script, command: command.id, input: ctx })!
		result := desktop_plugin_outcome(command, reply.result, 'qa')!
		assert result.render.theme == command.id
		assert result.render.pages.map(it.layout) == ['cover', 'flow', 'columns', 'flow']
		assert result.render.pages[1].widgets == ['cards', 'bars']
		notes := slide_notes(reading, result.slides)
		assert notes[1].contains('最低报价') && notes[3] == ''
		deck := presentation_pages(source, views, result.slides, {
			'样品.png': 'sample'
		})!
		assert !json2.encode(deck).contains('最低报价')
		assert deck[2].any(it.kind == 'img' && it.text == 'sample')
		if out != '' {
			os.write_file(os.join_path(out, command.id + '.json'), json2.encode(result.render))!
			os.write_file(os.join_path(out, 'audience.json'), json2.encode(deck))!
			os.write_file(os.join_path(out, 'notes.json'), json2.encode(notes))!
		}
	}
}

fn C.mdx_component_pdf(voidptr, voidptr, &char, &char) bool

fn test_composite_purchase_report() ! {
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-components.md'))!
	mut plugins := []InstalledDesktopPlugin{}
	for script in ['采购看板', '采购风险'] {
		path := os.join_path(@VMODROOT, 'examples/plugins/' + script + '.js')
		plugins << InstalledDesktopPlugin{path, desktop_plugin_manifest(os.read_file(path)!)!}
	}
	mut app := Desktop{ source: source, mode: .edit, paper_zoom: 100 }
	app.update_preview()!
	assert app.preview_layout(680).items.all(it.kind != .plugin)
	raw := vmarkdown.reading_projection(source)!
	assert raw.blocks.filter(it.kind == 'pre').len == 3
	helper := os.getenv('MARKDOCX_BLOCK_HELPER')
	if helper == '' { return }
	views := run_block_plugins(source, plugins, helper)
	assert views.len == 3, views.keys().str()
	app.install_block_views(app.preview.doc.code_blocks, views)
	assert app.cards[0].typ == 'composition'
	assert app.preview_layout(680).items.filter(it.kind == .plugin).len == 3
	assert component_canvas(app.cards[0], 320, false).height > component_canvas(app.cards[0], 456, false).height
	for width in [320.0, 456, 720] {
		canvas := component_canvas(app.cards[0], width, false)
		assert canvas.marks.all(it.x >= 0 && it.x + it.w <= width + 0.1 && it.y + it.h <= canvas.height + 0.1)
		assert canvas.marks.any(it.text == '1200 元')
	}
	app.paged = true
	app.reader_layout = none
	assert app.preview_layout(680).items.filter(it.kind == .plugin).len == 3
	assert app.sheets.count == 2, app.sheets.count.str()
	out := os.getenv('MARKDOCX_BLOCK_QA')
	mut session := app.paper_session()!
	pdf := if out != '' { os.join_path(out, '采购报告.pdf') } else { '' }
	assert C.mdx_component_pdf(voidptr(&session), voidptr(draw_paper), pdf.str, c'1200')
	data := share_with_blocks(source, '', views)!
	snapshot := json2.decode[ShareProjection](data.bytestr())!
	assert snapshot.assets.len == 2 && snapshot.blocks.filter(it.kind == 'img').len == 2
	assert snapshot.blocks.len == raw.blocks.len && snapshot.blocks.last() == raw.blocks.last()
	assert !data.bytestr().contains('purchase-compare') && !data.bytestr().contains('markdown.ui')
	if out != '' { os.write_file(os.join_path(out, 'purchase.json'), data.bytestr())! }
	mutated := source.replace('1200', '1370')
	next := run_block_plugins(mutated, plugins, helper)
	assert next.values().any(it.summary().contains('1370 元'))
	assert run_block_plugins(source.replace('1200', 'bad'), plugins, helper).len == 2
	assert app.source == source
}

fn test_chart_zero_and_bounds() {
	nodes := [vmarkdown.ComponentNode{ kind: 'columns', label: '周期', points: [
		vmarkdown.ChartDatum{'甲', '0'},
		vmarkdown.ChartDatum{'乙', '0'},
	] }]
	card := vmarkdown.BlockView{ typ: 'composition', version: 1, nodes: nodes }
	assert card.valid()
	canvas := component_canvas(card, 456, false)
	assert canvas.marks.filter(it.text == '' && it.color == canvas.accent).len == 0
	assert canvas.marks.filter(it.text == '0').len == 2
}

fn test_purchase_bindings() ! {
	source := os.read_file(os.join_path(@VMODROOT, 'desktop/tests/purchase-bound.md'))!
	path := os.join_path(@VMODROOT, 'examples/plugins/联动采购.js')
	plugins := [InstalledDesktopPlugin{path, desktop_plugin_manifest(os.read_file(path)!)!}]
	wanted := {'@table quotes':true, '@var budget':true}
	deps := component_sources(source, wanted)!
	assert deps.tables.len == 1 && deps.vars['budget']=='1600', deps.str()
	assert deps.tables['quotes'].formulas['D2']=='=B2*C2'
	assert deps.tables['quotes'].rows[1][3]=='1200'
	cell_payload:=bound_payload([vmarkdown.block_input('purchase-live','@cell quotes.D2')],deps)
	assert cell_payload.contains('1200') && cell_payload.contains('=B2*C2') && !cell_payload.contains('海川') && !cell_payload.contains('budget')
	assert bound_payload([vmarkdown.block_input('purchase-live','@cell quotes.D99')],deps)=='[null]'
	assert component_sources(source+'\n<!-- vmd-var:budget=0 -->\n', wanted)!.vars.len==0
	pos:=source.index('10 | 120') or {panic('price')}
	cell:=visual_table_cell(source,pos) or {panic('table')}
	mut grid:=read_grid(source,pos,cell)!
	grid.spec.formulas['D2']='=D2'
	invalid:=source[..grid.start]+grid_prefix+base64.encode_str(json2.encode(grid.spec))+' -->\n\n'+source[(source.index('| 供应商') or {panic('header')})..]
	assert component_sources(invalid,wanted)!.tables.len==0
	assert component_sources(source.replace(' 120 |',' 137 |'), wanted)!.tables['quotes'].rows[1][3]=='1370'
	assert component_sources('~~~md\n<!-- vmd-var:budget=9 -->\n~~~\n\n'+source,wanted)!.vars['budget']=='1600'
	assert component_sources(source.replace('rush','quotes'),wanted)!.tables.len==0
	helper := os.getenv('MARKDOCX_BLOCK_HELPER')
	if helper == '' { return }
	views := run_block_plugins(source,plugins,helper)
	assert views.len==2,views.str()
	mut app := Desktop{source:source, mode:.edit, paper_zoom:100}
	app.update_preview()!
	app.install_block_views(app.preview.doc.code_blocks,views)
	assert app.block_source==source
	assert app.cards[0].summary().contains('400 元')
	assert app.preview_layout(680).items.filter(it.kind == .plugin).len == 2
	app.paged=true
	app.reader_layout=none
	assert app.preview_layout(680).items.filter(it.kind == .plugin).len == 2
	assert app.sheets.count==2,app.sheets.count.str()
	out := os.getenv('MARKDOCX_BLOCK_QA')
	mut session := app.paper_session()!
	pdf := if out != '' { os.join_path(out, '采购报告.pdf') } else { '' }
	assert C.mdx_component_pdf(voidptr(&session), voidptr(draw_paper), pdf.str, c'1200')
	data:=share_with_blocks(source,'',views)!
	snapshot:=json2.decode[ShareProjection](data.bytestr())!
	assert snapshot.assets.len==2 && !data.bytestr().contains('purchase-live')
	if out!='' {os.write_file(os.join_path(out,'purchase.json'),data.bytestr())!}
	assert run_block_plugins(source.replace('budget=1600','budget=1700'),plugins,helper).values().any(it.summary().contains('500 元'))
	assert run_block_plugins(source.replace('@table quotes','@table missing'),plugins,helper).len==1
	edit:=table_paste(source,pos,cell,'10\t137')!
	updated:=run_block_plugins(edit.source,plugins,helper)
	assert updated.values().any(it.summary().contains('230 元'))
	mut changed:=Desktop{source:edit.source,mode:.edit,paged:true,paper_zoom:100}
	changed.update_preview()!
	changed.install_block_views(changed.preview.doc.code_blocks,updated)
	mut saved:=changed.paper_session()!
	dir:=if out!='' {os.join_path(out,'updated')} else {''}
	if dir!='' {os.mkdir_all(dir)!}
	file:=if dir!='' {os.join_path(dir,'采购报告.pdf')} else {''}
	assert C.mdx_component_pdf(voidptr(&saved),voidptr(draw_paper),file.str,c'1370')
	after:=share_with_blocks(edit.source,'',updated)!
	change:=json2.decode[ShareProjection](after.bytestr())!
	assert change.blocks[2]!=snapshot.blocks[2] && change.blocks[5]==snapshot.blocks[5]
	assert after.bytestr().contains('1370') && !after.bytestr().contains('1200"')
	if dir!='' {os.write_file(os.join_path(dir,'purchase.json'),after.bytestr())!}
}

fn test_dashboard_links() ! {
 source:=os.read_file(os.join_path(@VMODROOT,'desktop/tests/purchase-bound.md'))!
 helper:=os.getenv('MARKDOCX_BLOCK_HELPER')
 if helper=='' {return}
 path:=os.join_path(@VMODROOT,'examples/plugins/联动采购.js')
 plugins:=[InstalledDesktopPlugin{path,desktop_plugin_manifest(os.read_file(path)!)!}]
 views:=run_block_plugins(source,plugins,helper)
 preview:=build_preview(source)!
 idx:=binding_index(source,preview.doc.code_blocks,views)!
 assert idx.blocks.len==2,idx.str()
 assert 'quotes.D2' in idx.blocks[0].targets,idx.str()
 assert 'rush.E4' in idx.blocks[1].targets
 assert 'rush.E4' !in idx.blocks[0].targets
 assert idx.variables['budget'].text=='1600'
 edits:=idx.changes(source,0,BindingUpdates{['@table rush','@var budget'],{'budget':'1700'}})!
 edited,_:=structure_edits(source,0,edits)!
 assert edited==source.replace('@table quotes','@table rush').replace('budget=1600','budget=1700')
 assert binding_index(edited,build_preview(edited)!.doc.code_blocks,run_block_plugins(edited,plugins,helper))!.blocks.len==2
}

fn test_charts_purchase() ! {
 $if !swift_charts ? {return}
 source:=os.read_file(os.join_path(@VMODROOT,'desktop/tests/purchase-charts.md'))!
 helper:=os.getenv('MARKDOCX_BLOCK_HELPER')
 if helper=='' {return}
 path:=os.join_path(@VMODROOT,'examples/plugins/图表采购.js')
 plugins:=[InstalledDesktopPlugin{path,desktop_plugin_manifest(os.read_file(path)!)!}]
 pos:=source.index('10 | 120') or {panic('price')}
 cell:=visual_table_cell(source,pos) or {panic('cell')}
 changed:=table_paste(source,pos,cell,'10\t137')!
 for i,report in [source,changed.source,source.replace('column\nline','pie\nscatter').replace('bar\ndonut','area\ncolumn')] {
  views:=run_block_plugins(report,plugins,helper)
  assert views.len==2,views.str()
  mut app:=Desktop{source:report,mode:.edit,paper_zoom:100}
  app.update_preview()!
  app.install_block_views(app.preview.doc.code_blocks,views)
  assert app.cards.len==2, component_canvas(views.values()[0],360,false).height.str()
  first:=if i==1 {'1370'} else {'1200'}
  assert app.cards[0].summary().contains(first+' 元')
  assert app.preview_layout(680).items.filter(it.kind==.plugin).len==2
  canvas:=component_canvas(app.cards[0],456,false)
  assert canvas.plots.len==2
  plot:=canvas.plots[0]
  if i!=2 {
   assert plot.at(plot.frame.x+plot.frame.width/2,plot.frame.y+50) or {''}=='quotes.D3'
   assert plot.at(plot.frame.x+plot.frame.width/3,plot.frame.y+50) or {''}==''
   assert plot.at(plot.frame.x+plot.frame.width/2,plot.frame.y+1) or {''}==''
   line:=canvas.plots[1]
   assert line.at(line.frame.x+line.frame.width/2,line.frame.y+39) or {''}=='quotes.E3'
  }
  for m in canvas.marks {if m.size<0 {assert chart_image(m)!=''}}
  app.paged=true
  app.reader_layout=none
  assert app.preview_layout(680).items.filter(it.kind==.plugin).len==2
  assert app.sheets.count==2
  out:=os.getenv('MARKDOCX_BLOCK_QA')
  dir:=if out!='' {os.join_path(out,['charts','changed','gallery'][i])} else {''}
  if dir!='' {os.mkdir_all(dir)!}
  pdf:=if dir!='' {os.join_path(dir,'采购报告.pdf')} else {''}
  mut session:=app.paper_session()!
  assert C.mdx_component_pdf(voidptr(&session),voidptr(draw_paper),pdf.str,first.str)
  snapshot:=share_with_blocks(report,'',views)!.bytestr()
  if dir!='' {os.write_file(os.join_path(dir,'purchase.json'),snapshot)!}
  assert snapshot.contains('1,1,3') && snapshot.contains('4,3,4')
  assert !snapshot.contains('quotes.') && !snapshot.contains('=B2') && !snapshot.contains('purchase-charts')
 }
}

fn test_series_charts() ! {
 $if !swift_charts ? {return}
 helper:=os.getenv('MARKDOCX_BLOCK_HELPER')
 if helper=='' {return}
 source:=os.read_file(os.join_path(@VMODROOT,'desktop/tests/purchase-series.md'))!
 pos:=source.index('10 | 120') or {panic('price')}
 cell:=visual_table_cell(source,pos) or {panic('cell')}
 changed:=table_paste(source,pos,cell,'10\t137')!
 for i,report in [source,changed.source,source.replace('"dual"','"lines"').replace('"percent"','"grouped"'),source.replace('"dual"','"combo"').replace('"ocean"','"forest"')] {
  views:=run_block_plugins(report,[],helper)
  assert views.len==2, views.str()
  mut app:=Desktop{source:report,mode:.edit,paper_zoom:100}
  app.update_preview()!
  app.install_block_views(app.preview.doc.code_blocks,views)
  assert app.cards.len==2
  first:=if i==1 {'1370'} else {'1200'}
  assert app.cards[0].nodes[0].points[0].value==first
  canvas:=component_canvas(app.cards[0],456,false)
  plot:=canvas.plots[0]
  if i<2 {
   assert plot.pair_hit(0.5,0.5) or {''}=='quotes.D3'
   assert plot.pair_hit(0.5,1-8.0/13.2) or {''}=='quotes.E3'
   second:=component_canvas(app.cards[1],456,false).plots[0]
   assert second.pair_hit(0.5,0.05) or {''}=='rush.C3'
   assert second.pair_hit(0.5,0.9) or {''}=='rush.B3'
  }
  app.paged=true
  assert app.preview_layout(680).items.filter(it.kind==.plugin).len==2
  assert app.sheets.count==2
  out:=os.getenv('MARKDOCX_BLOCK_QA')
  if out=='' {continue}
  dir:=os.join_path(out,'series-'+i.str())
  os.mkdir_all(dir)!
  pdf:=os.join_path(dir,'采购报告.pdf')
  mut session:=app.paper_session()!
  assert C.mdx_component_pdf(voidptr(&session),voidptr(draw_paper),pdf.str,first.str)
  snapshot:=share_with_blocks(report,'',views)!.bytestr()
  os.write_file(os.join_path(dir,'purchase.json'),snapshot)!
  assert snapshot.contains('1,1,3') && snapshot.contains('4,3,2')
 }
}

fn test_create_anonymous_chart() ! {
 for nl in ['\n','\r\n'] {
  text:=['采购明细','','| 名称 | 包装 | 配送 |','| --- | --- | --- |','| 茶叶 | 0 | 0 |','| 咖啡 | 50 | 50 |','','后文保留'].join(nl)
  pos:=text.index('咖啡') or {panic('source')}
  mut d:=table_chart_draft(text,pos,-1)!
  assert d.marker
  d.kind='percent'
  next,caret:=d.apply_chart(pos)!
  assert next[caret..].starts_with('咖啡')
  assert next.ends_with('后文保留') && next.count('vmd-table:chartTable1')==1
  assert !next.contains('NaN')
  helper:=os.getenv('MARKDOCX_BLOCK_HELPER')
  if helper=='' {continue}
  views:=run_block_plugins(next,[],helper)
  assert views.len==1,next
  c:=component_canvas(views.values()[0],450,false)
  assert c.plots[0].data.values==[0.0,0.5,0.0,0.5]
  idx:=binding_index(next,build_preview(next)!.doc.code_blocks,views)!
  mut edit:=table_chart_draft(next,caret,idx.blocks[0].start)!
  edit.theme='forest'
  result,_:=edit.apply_chart(caret)!
  assert result.contains('forest') && result.count('~~~mdx-chart')==1
  missing:=run_block_plugins(result.replace('包装 | 配送','金额 | 配送'),[],helper)
  assert missing.values()[0].nodes.last().label.contains('包装')
 }
}

fn test_incomplete_chart_rows_keep_paired_coordinates() ! {
	helper := os.getenv('MARKDOCX_BLOCK_HELPER')
	header := '| 名称 | 金额 | 交期 |\n| --- | --- | --- |\n'
	blank := '|  |  |  |\n'
	partial := '| 未完成 | 120 |  |\n|  | 99 | 7 |\n| 待定 |  | 5 |\n'
	source := header + '| 甲 | 0 | 4 |\n' + blank + partial + '| 乙 | 100 | 0 |'
	pos := source.index('甲') or { panic('row') }
	draft := table_chart_draft(source,pos,-1)!
	next, caret := draft.apply_chart(pos)!
	if helper == '' { return }
	views := run_block_plugins(next,[],helper)
	assert views.len == 1
	node := views.values()[0].nodes[0]
	assert node.sources == ['chartTable1.B2','chartTable1.B7','chartTable1.C2','chartTable1.C7']
	assert node.points.map(it.value) == ['0','100','4','0']
	assert node.points.map(it.label) == ['甲','乙','甲','乙']
	idx := binding_index(next,build_preview(next)!.doc.code_blocks,views)!
	edit := table_chart_draft(next,caret,idx.blocks[0].start)!
	edit.apply_chart(caret)!
	filled := run_block_plugins(next.replace('未完成 | 120 |  |','未完成 | 120 | 6 |'),[],helper)
	assert filled.values()[0].nodes[0].sources == ['chartTable1.B2','chartTable1.B4','chartTable1.B7',
		'chartTable1.C2','chartTable1.C4','chartTable1.C7']
	empty := next.replace('甲 | 0 | 4','甲 |  | 4').replace('乙 | 100 | 0','乙 | 100 | ')
	waiting := run_block_plugins(empty,[],helper)
	assert waiting.values()[0].nodes.last().label.contains('Waiting for data')
}

fn C.mdx_dense_chart_pdf(voidptr, voidptr, &char, int) bool

fn test_dense_chart_layout_and_links() ! {
	for count in [7,12,24,64,256] {
		mut points := []vmarkdown.ChartDatum{}
		mut sources := []string{}
		for col in ['D','E'] {
			for i in 0..count {
				points << vmarkdown.ChartDatum{'华东绿色包装材料有限公司', (i+1).str()}
				sources << 'quotes.' + col + (i+2).str()
			}
		}
		node := vmarkdown.ComponentNode{kind:'chart',label:'报价 · 交期',value:'dual',
			theme:'ocean',series:['报价','交期'],points:points,sources:sources}
		card := vmarkdown.BlockView{typ:'composition',version:1,nodes:[node]}
		assert card.valid()
		for width in [320,360,456,810] {
			canvas := component_canvas(card,width,false)
			assert canvas.height <= 660
			assert canvas.hits.last().source == 'quotes.E'+(count+1).str()
			assert canvas.plots[0].sources.len == count*2
			assert canvas.plots[0].pair_hit((count-0.5)/count,0.65) or {''} == 'quotes.D'+(count+1).str()
			for hit in canvas.hits {
				assert hit.frame.x>=0 && hit.frame.x+hit.frame.width<=width
			}
		}
	}
}

fn test_dense_purchase_output() ! {
	dir := os.getenv('MARKDOCX_DENSE_QA')
	if dir == '' {return}
	source := os.read_file(os.join_path(dir,'长篇采购报告.md'))!
	views := run_block_plugins(source,[],os.getenv('MARKDOCX_BLOCK_HELPER'))
	mut app := Desktop{source:source,mode:.edit,paper_zoom:100,paged:true}
	app.update_preview()!
	app.install_block_views(app.preview.doc.code_blocks,views)
	assert app.cards.len == 2
	assert app.cards[0].nodes[0].points.len == 24
	assert app.preview_layout(680).items.filter(it.kind==.plugin).len==2
	snapshot := share_with_blocks(source,'',views)!
	os.write_file(os.join_path(dir,'purchase.json'),snapshot.bytestr())!
	mut session := app.paper_session()!
	pdf := os.join_path(dir,'采购报告.pdf')
	assert C.mdx_dense_chart_pdf(voidptr(&session),voidptr(draw_paper),pdf.str,app.sheets.count)
}
