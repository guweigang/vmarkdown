module main

import os
import json2
import rand
import ui
import compress.szip

fn native_fixture(dir string) !NativeBook {
	os.mkdir_all(dir)!
	icon := os.join_path(os.dir(@FILE), '..', 'assets', 'markdocx-128.png')
	os.cp(icon, os.join_path(dir, '报价 图.png'))!
	styles := template_book(3, 1)
	src := styles.comment()! + '\n\n# 采购报告\n\n![报价图](报价%20图.png)\n\n<center><img src="报价%20图.png" width="96" alt="报价图"></center>\n\n' + styles.resolve('引文')!.comment() + '\n\n供应商确认交付。\n\n| 项目 | 数量 | 单价 | 金额 |\n| --- | ---: | ---: | ---: |\n| 纸箱 | 10 | 125 | 1200 |\n\n合同金额为 1200 元。\n\n验收后 30 日内付款。\n'
	mut entries := []ReviewEntry{}
	for i, quote in ['供应商', '30'] {
		start := src.index_after(quote, src.index('供应商确认') or { return error('fixture') }) or { return error('range') }
		anchor := make_review_anchor(src, ui.TextViewRange{ start: start, end: start + quote.len })!
		if i == 0 {
			entries << ReviewEntry{ id: 'c1', author: '采购主管', kind: .comment, message: '请确认交付地点。', anchor: anchor, replies: [ReviewReply{'r1', '项目经理', '已确认。'}] }
		} else {
			entries << ReviewEntry{ id: 'r2', author: '法务', kind: .replacement, anchor: anchor, replacement: '45' }
		}
	}
	path := os.join_path(dir, '采购报告.md')
	os.write_file(path, src)!
	store := JsonReviewStore{}
	store.save(path, ReviewSnapshot{ entries: entries })!
	item := macro_templates(true)[0]
	layout := NativeLayout{'{"paper":0,"header":"采购部","footer":"内部审阅","margins":["20","20","20","20"],"numbers":2,"initial":"1"}', true}
	return package_native(src, path, layout, entries, [PersonalMacro{item.key, item.name, MacroPlan{ version: visual_plan_version(item.steps), steps: item.steps, message: '完成' }}])
}

fn test_native_roundtrip() ! {
	dir := os.join_path(os.temp_dir(), rand.uuid_v4())
	defer { os.rmdir_all(dir) or {} }
	book := native_fixture(dir)!
	assert book.assets.len == 1
	assert book.text.count('assets/') == 2
	assert !book.text.contains('报价%20图')
	assert (book.entries[0].anchor.locate(book.text) or { panic('anchor') }).start == (book.text.index('供应商确认') or { -1 })
	raw := book.encode()!
	assert native_decode(raw)! == book
	file := os.join_path(dir, '交付.mdocx')
	os.write_file_array(file, raw)!
	mut app := Desktop{}
	app.open_document(file)!
	assert app.native_macros == book.macros
	assert app.package_layout() == book.layout
	assert book_range(app.source)!.book.theme == 1
	assert app.source == book.text
	store := JsonReviewStore{}
	initial := store.load(file)!
	before := DecisionPoint{ text: book.text, entries: initial.entries }
	after := before.decide(['r2'], true)!
	commit_decision(store, file, app.original, initial, after)!
	assert read_desktop_document(file)!.text.contains('45 日')
	assert !os.exists(file + review_sidecar_suffix)
	mut blocked := false
	app.save_document() or { blocked = true }
	assert blocked
	commit_decision(store, file, read_desktop_document(file)!, store.load(file)!, before)!
	assert native_decode(os.read_bytes(file)!)! == book
	app.source += '\n确认。'
	app.save_document()!
	app.open_document(file)!
	assert app.source.ends_with('确认。')
	assert app.native_macros == book.macros
	assert store.load(file)!.entries == book.entries
}

fn test_native_rejection() ! {
	for key in ['../x', 'assets/../../x', '/tmp/a', 'manifest.json', 'assets/abc.png'] {
		assert !native_resource(key)
	}
	mut z := szip.create_bytes(.best_speed)!
	defer { z.close() }
	z.open_entry('../outside')!
	z.write_entry('bad'.bytes())!
	z.close_entry()
	if _ := native_decode(z.to_bytes()!) {
		assert false
	}
	if _ := package_native('![缺失](gone.png)', '/tmp/a.md', NativeLayout{}, [], []) {
		assert false
	}
	if _ := package_native('![远端](https://example.com/logo.png)', '/tmp/a.md', NativeLayout{}, [], []) {
		assert false
	}
}

fn test_native_manual_fixture() ! {
	if dir := os.getenv_opt('MDX_NATIVE_FIXTURE') {
		book := native_fixture(dir)!
		os.write_file_array(os.join_path(dir, '样例.mdocx'), book.encode()!)!
	}
}

fn test_native_empty_and_corrupt() ! {
	for text in ['', '# 标题\n\n正文\n'] {
		book := NativeBook{ text: text }
		assert native_decode(book.encode()!)!.text == text
	}
	mut z := szip.create_bytes(.best_speed)!
	defer { z.close() }
	mut hashes := map[string]string{}
	for name, data in {
		'document.md':  'changed'
		'layout.json':  '{}'
		'reviews.json': '{"version":1,"entries":[]}'
		'macros.json':  '[]'
	} {
		hashes[name] = review_digest(if name == 'document.md' { 'original' } else { data })
		z.open_entry(name)!
		z.write_entry(data.bytes())!
		z.close_entry()
	}
	z.open_entry('manifest.json')!
	z.write_entry(json2.encode(NativeManifest{'','', 'MarkDocX', 1, hashes}).bytes())!
	z.close_entry()
	if _ := native_decode(z.to_bytes()!) {
		assert false
	}
}

$if macos {
 fn test_markdown_copy_formats() ! {
  dir:=os.join_path(os.temp_dir(),rand.uuid_v4())
  defer {os.rmdir_all(dir) or {}}
  mut book:=native_fixture(dir)!
  original:=os.read_file(os.join_path(dir,'采购报告.md'))!
  book.text+='\n~~~\n<!-- vmd-d1:example -->\n~~~\n'
  before:=book.encode()!
  plain:=markdown_copy(book,false,false)!
  assert plain.markers==2
  assert !plain.text.contains(book_prefix)
  assert plain.text.contains('<!-- vmd-d1:example -->')
  assert plain.text.contains('30 日')
  changed:=markdown_copy(book,true,true)!
  assert changed.text.contains(book_prefix)
  assert changed.text.contains('45 日')
  dest:=os.join_path(dir,'交付.md')
  plain.write_new(dest,false)!
  if _:=changed.write_new(dest,false){assert false}
  exported:=os.read_file(dest)!
  assert exported.contains('30 日')
  assert package_native(exported,dest,NativeLayout{},[],[])!.assets==book.assets
  zip:=dest+'.zip'
  plain.write_new(zip,true)!
  mut z:=szip.open_bytes_with_limits(os.read_bytes(zip)!,max_entries:3,max_total_size:native_max,max_entry_size:max_remote_image_bytes,max_ratio:1050,max_name_size:128)!
  defer{z.close()}
  assert z.total()! == 2
  for i in 0..2 {
   z.open_entry_by_index(i)!
   data:=z.read_entry_bytes()!
   if z.name()=='document.md'{assert data.bytestr()==plain.text}else{assert data==book.assets[z.name()]}
   z.close_entry()
  }
  assert os.read_file(os.join_path(dir,'采购报告.md'))! ==original
  assert native_decode(before)! ==book
 }
}
