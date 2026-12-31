module main

$if desktop_ui_test ? {
	import os
	import json2
	import vmarkdown
	import ui
	#flag -DMDX_FORMAT_TEST
	fn check_format_conversion() {
		scripts := run_conversion_check() or {
			eprintln(err)
			exit(1)
		}
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(fn [scripts] () { start_conversion_studio(scripts) })
			return
		}
		start_conversion_studio(scripts)
	}
	fn start_conversion_studio(scripts []string) {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(fn [scripts] () { start_conversion_studio(scripts) })
			return
		}
		assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
		after_native_test(fn [scripts] () { conversion_trial(scripts, 0) })
	}
	fn conversion_trial(scripts []string, i int) {
		window := unsafe { desktop }
		editor := ui.code_editor_text_id(plugin_studio_editor)
		ui.set_text(editor, scripts[i])
		on_action(editor)
		if window.plugin_studio.sample { click_studio_button('plugin-studio:current') }
		click_studio_button('plugin-studio:run')
		wait_conversion_trial(scripts, i)
	}
	fn wait_conversion_trial(scripts []string, i int) {
		after_native_test(fn [scripts, i] () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_conversion_trial(scripts, i)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			doc := window.current()
			assert trial.origin == doc.id, 'Studio trial origin "${trial.origin}", active "${doc.id}", sample=${window.plugin_studio.sample}'
			assert !doc.dirty(), 'Running a read-only Studio trial changed the saved MDocX document'
			assert doc.preview.headings.len == 1
			assert trial.outcome.message == doc.preview.headings[0].label + '|1', trial.outcome.message
			println('PASS Plugin Studio current document ' + trial.outcome.message)
			capture_studio_snapshot('host-${i}')
			if i == 0 {
				conversion_trial(scripts, 1)
				return
			}
			exit(0)
		})
	}
	fn run_conversion_check() ![]string {
		mut win := unsafe { desktop }
		original := win.current().path
		assert os.file_name(original) == '采购报告.md'
		source := os.read_bytes(original)!
		side := os.read_bytes(original + review_sidecar_suffix)!
		C.vmd_test_document_size(ui.native_window_handle(), 1170, 760)
		inspector_snapshot('format-before')
		assert win.toolbar_menu('chrome:convert')[0].id == 'native-save'
		on_action('dismiss-format')
		assert win.current().format_hint_hidden
		_, sample := native_read(os.join_path(os.dir(original), '样例.mdocx'))!
		mut doc := win.current()
		doc.paper_options = sample.layout.paper
		doc.paged = sample.layout.paged
		draft := doc.source.replace('# 采购报告', '# 采购报告\n\n未保存的采购说明。')
		doc.install_object_source(draft, draft.len)!
		assert doc.dirty()
		delivery := os.join_path(os.dir(original), '异地 交付')
		os.mkdir_all(delivery)!
		target := os.join_path(delivery, '采购报告.mdocx')
		os.setenv('MDX_TEST_NATIVE', json2.encode(NativeChoice{ path: target }), true)
		win.save_native_copy(false)!
		assert win.current().path == target
		assert win.toolbar_menu('chrome:share').any(it.id == 'markdown-export')
		before, book := native_read(target)!
		assert doc.dirty() && doc.source == draft
		assert book.text.contains('未保存的采购说明。')
		assert book.assets.len == 1
		assert book.text.count('assets/') == 2
		for entry in book.entries {
			r := entry.anchor.locate(book.text) or { return error('丢失审阅锚点') }
			assert book.text[r.start..r.end] == entry.anchor.exact
		}
		assert book.entries.len == 2 && book.entries[0].replies.len == 1
		assert book.entries[1].anchor.locate(book.text) != none
		assert book.text.contains(book_prefix)
		assert win.current().package_layout() == book.layout
		assert book.layout == sample.layout
		mut reopened := &Desktop{ id: 'format-reopen' }
		reopened.load_document(target, read_desktop_document(target)!)!
		win.load_review_entries(mut reopened)!
		assert reopened.package_layout() == sample.layout
		assert reopened.review.entries == book.entries
		assert reopened.source == book.text
		inspector_snapshot('format-native')
		host := MarkdownHost{}
		snapshot := host.share_snapshot(draft, original)!
		assert snapshot == host.share_snapshot(book.text, target)!
		os.write_file_array(os.join_path(delivery, 'host.json'), snapshot)!
		mixed := '---\nprivate: SECRET\n---\n<!-- SECRET --><!-- SECRET -->\n# 采购报告\n\n| 货物 | 金额 |\n| --- | --- |\n| A\\|B | **1200** |\n\n~~~\n<!-- 示例 -->\n~~~\n\n![缺图](missing.png)\n\n' + draft
		os.write_file(os.join_path(delivery, 'mixed.md'), mixed)!
		os.write_file(os.join_path(delivery, 'draft.md'), draft)!
		mixed_data := host.share_snapshot(mixed, original)!
		field := OnlineThread{ field: '1200', prefix: '1', quote: '200', cells: ['A|B', '1200'], col: 1, row: 1, block: 1 }
		view := vmarkdown.reading_projection(mixed)!
		hit := field.locate_field(mixed, view, true)!
		assert hit.start == (mixed.index('**1200**') or { -4 }) + 3
		assert hit.exact == '200'
		code := OnlineThread{ field: '<!-- 示例 -->', prefix: '<!-- ', quote: '示例', block: 2 }
		assert code.locate_field(mixed, view, true)!.exact == '示例'
		assert field.anchor('前言🙂\n\n' + mixed)!.exact == '200'
		if _ := field.anchor(mixed + '\n\n' + mixed) { return error('ambiguous field') }
		legacy := OnlineThread{ field: '1,200', quote: '200', prefix: '1,', cells: [
			'纸箱',
			'10',
			'1,200',
		], col: 2 }
		assert legacy.anchor('| 胶带 | 10 | 1,200 |\n  | 纸箱 | 10 | 1,200 |')!.exact == '200'
		if file := os.getenv_opt('MDX_REVIEW_FIXTURE') {
			threads := json2.decode[[]OnlineThread](os.read_file(file)!)!
			assert threads.len == 3
			for discussion in threads {
				anchor := discussion.locate_field(mixed, view, true)!
				assert anchor.exact == discussion.quote
				assert mixed[anchor.start..anchor.start + anchor.exact.len] == discussion.quote
			}
			println('PASS browser discussion anchors mapped to original UTF-8')
		}
		println('PASS cell and code anchors, moved and duplicate rows')
		os.write_file_array(os.join_path(delivery, 'mixed.json'), mixed_data)!
		assert !mixed_data.bytestr().contains('SECRET')
		assert !mixed_data.bytestr().contains('missing.png')
		assert !snapshot.bytestr().contains('vmd-styles1')
		if _ := host.share_snapshot('a'.repeat(2000001), original) {
			return error('oversize snapshot')
		}
		println('PASS share snapshot parity and privacy')
		mut native_doc := win.current()
		export_draft := native_doc.source + '\n原生未保存备注。\n'
		native_doc.install_object_source(export_draft, export_draft.len)!
		assert native_doc.dirty()
		for mode in 0 .. 3 {
			folder := os.join_path(delivery, '输出 ${mode}')
			os.mkdir_all(folder)!
			out := os.join_path(folder, '采购报告') + if mode == 2 { '.zip' } else { '.md' }
			os.setenv('MDX_TEST_EXPORT', json2.encode(MarkdownChoice{ path: out, mode: mode, proposed: mode == 1 }), true)
			win.export_markdown()!
			assert os.is_file(out)
			assert native_doc.source == export_draft && native_doc.dirty()
			if mode == 2 {
				result := os.execute('/usr/bin/ditto -xk ' + os.quoted_path(out) + ' ' + os.quoted_path(folder))
				assert result.exit_code == 0, result.output
			}
			name := if mode == 2 { 'document.md' } else { os.file_name(out) }
			text := os.read_file(os.join_path(folder, name))!
			assert text.contains('<!-- vmd-p1:') == (mode == 1)
			assert text.contains('width="96"') && text.contains('| 纸箱 | 10 | 125 | 1200 |')
			assert text.contains(book_prefix) == (mode == 1)
			assert text.contains(if mode == 1 { '45 日' } else { '30 日' })
			assert text.contains('未保存的采购说明。') && text.contains('原生未保存备注。')
			assert !text.contains('请确认交付地点。')
			moved := folder + ' 已转移'
			os.mv(folder, moved)!
			path := os.join_path(moved, name)
			mut check := &Desktop{ id: 'export-${mode}' }
			check.load_document(path, read_desktop_document(path)!)!
			win.load_review_entries(mut check)!
			check.resolve_images()
			assert check.source == text && check.review.entries.len == 0
			assert check.preview.image_urls.len == 1
			assert image_reference_count(check.preview.doc.root) == 2
			for url in check.preview.image_urls {
				image := check.images[url] or { return error('缺图') }
				assert image.width > 0 && image.path.starts_with(moved + '/')
			}
			assert package_native(text, path, NativeLayout{}, [], [])!.assets == book.assets
			os.mv(moved, folder)!
			if _ := win.export_markdown() { return error('duplicate export') }
		}
		println('PASS moved Markdown, unsaved drafts, decoded local images')
		stale := os.join_path(delivery, '遗留.md')
		os.write_file_array(stale + review_sidecar_suffix, side)!
		os.setenv('MDX_TEST_EXPORT', json2.encode(MarkdownChoice{ path: stale }), true)
		if _ := win.export_markdown() {
			return error('stale sidecar: ${win.review_store.load(stale)!.entries.len} records on exported copy')
		}
		assert !os.exists(stale) && os.read_bytes(stale + review_sidecar_suffix)! == side
		println('PASS stale review sidecar protected')
		assert doc.dirty() && doc.source == draft
		native_doc.install_object_source(book.text, book.text.len)!
		mut logs := []string{}
		scripts := [
			'// markdocx-plugin: {"apiVersion":3,"id":"check.macro","name":"Check","commands":[{"id":"check","name":"Check","macro":true,"reads":["document.text"]}]}\nfunction main({document}) {return document.headings[0].label+"|"+document.tables.length}',
			'// markdocx-plugin: {"apiVersion":3,"id":"check.ast","name":"Check","commands":[{"id":"check","name":"Check","reads":["markdown.ast"],"queries":{"h":{"kinds":["heading"]},"t":{"kinds":["table"]}}}]}\nfunction run(id,ctx){return {message:ctx.ast.queries.h[0].attributes.label+"|"+ctx.ast.queries.t.length}}',
		]
		for script in scripts {
			reply := evaluate_desktop_plugin(script, false, desktop_plugin_manifest(script)!, 'check', book.text, none, {}, mut logs)!
			assert reply.message == '采购报告|1', reply.message
		}
		println('PASS VJSX macro + named AST query on MDocX')
		assert os.read_bytes(original)! == source
		assert os.read_bytes(original + review_sidecar_suffix)! == side
		assert os.read_bytes(target)! == before
		println('PASS conversion, layout, comments, replies, revisions, images, exclusive export')
		return scripts
	}
}
