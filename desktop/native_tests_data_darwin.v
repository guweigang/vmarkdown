module main

$if desktop_ui_test ? {
	import os
	import ui

	fn data_test_step(step int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		if app.blocks_loading {
			after_native_test(fn [step] () { data_test_step(step) })
			return
		}
		handle := ui.native_window_handle()
		println('data step ${step}')
		if step > 0 && os.getenv('VMD_TEST_CASE') == 'source-fill' {
			fill_test_step(step)
			return
		}
		if step > 0 && os.getenv('VMD_TEST_CASE') == 'template-designer' {
			designer_test_step(step)
			return
		}
		if step > 0 && os.getenv('VMD_TEST_CASE') == 'parameter-template' {
			template_test_step(step)
			return
		}
		if step >= 7 {
			data_test_author(step)
			return
		}
		if step == 0 {
			C.vmd_test_document_size(handle, if os.getenv('VMD_DATA_NARROW') == '1' {
				680
			} else {
				1180
			}, 840)
			if os.getenv('VMD_DATA_NATIVE') == '1' {
				path := os.join_path(os.dir(app.path), '采购评估.mdocx')
				layout := NativeLayout{'{"paper":0,"header":"采购部","footer":"内部审阅","margins":["20","20","20","20"],"numbers":2,"initial":"1"}', true}
				book := package_native(app.source, app.path, layout, [], []) or { panic(err) }
				raw := book.encode() or { panic(err) }
				os.write_file_array(path, raw) or { panic(err) }
				if dir := os.getenv_opt('VMD_DATA_SHOTS') {
					os.write_file_array(os.join_path(dir, '初始采购评估.mdocx'), raw) or { panic(err) }
				}
				app.open_document(path) or { panic(err) }
			}
			app.switch_mode(.edit)
			if app.paged != (os.getenv('VMD_TEST_FORMAT_PAGED') == '1') {
				window.page_action('paper:toggle') or { panic(err) }
			}
			app.resolve_block_views()
			window.inspect_action('data') or { panic(err) }
		} else if step == 1 {
			assert C.vmd_test_click_studio_button(handle, c'inspector:data:pick:price')
		} else {
			updated := step in [3, 5, 6]
			price := if updated { '150' } else { '120' }
			result := if updated { '1500' } else { '1200' }
			total := if updated { '4600' } else { '4300' }
			assert app.source.contains('本期单价为 ' + price + ' 元')
			assert app.source.contains('| 海川包装 | 10 | ' + price + ' | ' + result + ' |')
			assert app.source.contains('| 合计 |  |  | ' + total + ' |')
			assert app.cards.len > 0
			assert app.cards[0].nodes[0].points[0].value == result, app.cards[0].summary()
			assert ui.text('inspector:data:value') == price, ui.text('inspector:data:value')
			if dir := os.getenv_opt('VMD_DATA_SHOTS') {
				assert C.vmd_test_snapshot(handle, os.join_path(dir, 'step-${step}.png').str)
			}
			match step {
				2 {
					ui.set_text('inspector:data:value', '150')
					assert C.vmd_test_click_studio_button(handle, c'inspector:data:apply')
				}
				3, 4 { app.undo_visual_edit(step == 4) or { panic(err) } }
				5 {
					app.save_document() or { panic(err) }
					app.install_block_views([], {})
					app.open_document(app.path) or { panic(err) }
					app.resolve_block_views()
					if !app.inspect_document || app.inspect_paper_page != 2 || !app.sidebar_visible {
						window.inspect_action('data') or { panic(err) }
					}
					app.data_inspector.selected = 'price'
				}
				else {
					assert !app.dirty()
					println('PASS: document data, grid calculations, chart, undo, redo, save and reopen')
				}
			}
		}
		ui.refresh()
		after_native_test(fn [step] () { data_test_step(step + 1) })
	}

	fn data_test_author(step int) {
		mut app := (unsafe { desktop }).current()
		handle := ui.native_window_handle()
		println('author step ' + step.str())
		match step {
			7 {
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:new')
			}
			8 {
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:kind:1')
				ui.set_text('inspector:data:name', 'qty')
				ui.set_text('inspector:data:value', '10')
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:create')
			}
			9 {
				assert app.source.contains('vmd-var:qty=10')
				at := app.source.index('10 件') or { panic('paragraph') }
				app.set_source_selection(at, at + 2)
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:bind')
			}
			10 {
				assert app.focus_table_position((app.source.index('| 10 | 150') or { panic('table') }) + 2)
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:bind')
			}
			11 {
				ui.set_text('inspector:data:value', '12')
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:apply')
			}
			12 {
				assert app.source.contains('本期单价为 150 元，采购数量为 12 件。')
				assert app.source.contains('12 | 150 | 1800')
				assert app.cards[0].nodes[0].points[0].value == '1800'
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:pick:price')
			}
			13 {
				ui.set_text('inspector:data:value', '125')
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:apply')
			}
			else {
				assert app.source.contains('本期单价为 125 元，采购数量为 12 件。')
				assert app.source.contains('12 | 125 | 1500')
				assert app.cards[0].nodes[0].points[0].value == '1500'
				if dir := os.getenv_opt('VMD_DATA_SHOTS') {
					assert C.vmd_test_snapshot(handle, os.join_path(dir, 'combined.png').str)
				}
				app.read_only = true
				before := app.source
				app.update_data('unlink') or { panic(err) }
				assert app.source == before
				println('PASS: create, link selection and cell, refresh two variables in one paragraph, read-only')
				exit(0)
			}
		}
		ui.refresh()
		after_native_test(fn [step] () { data_test_step(step + 1) })
	}
}

$if desktop_ui_test ? {
	fn C.vmd_test_template_cancel(voidptr) bool

	fn template_test_step(step int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		handle := ui.native_window_handle()
		dir := os.dir(app.path)
		if shots := os.getenv_opt('VMD_DATA_SHOTS') {
			assert C.vmd_test_snapshot(handle, os.join_path(shots, 'form-${step}.png').str)
		}
		match step {
			1 {
				assert C.vmd_test_click_studio_button(handle, c'inspector:form:open')
			}
			2, 4 {
				f := app.data_inspector.form or { panic('form missing') }
				assert ui.text(f.input_id('price')) == '120'
				ui.set_text(f.input_id('month'), '2027 年 2 月')
				ui.set_text(f.input_id('price'), '150')
				ui.set_text(f.input_id('quantity'), '12')
			}
			3 {
				assert C.vmd_test_click_studio_button(handle, c'inspector:form:reset')
			}
			5, 7 {
				assert C.vmd_test_click_studio_button(handle, c'inspector:form:preview')
			}
			6 {
				assert C.vmd_test_click_studio_button(handle, c'inspector:form:edit')
			}
			8 {
				f := app.data_inspector.form or { panic('form missing') }
				assert app.source == f.source
				original := os.read_bytes(app.path) or { panic(err) }
				assert C.vmd_test_template_cancel(handle)
				assert app.source == f.source && window.current().id == f.id
				dest := os.join_path(dir, '二月采购报告.mdocx')
				collision := os.join_path(dir, 'occupied.mdocx')
				os.write_file(collision, 'keep') or { panic(err) }
				mut refused := false
				window.save_template_result(f, collision) or { refused = true }
				assert refused && os.read_file(collision) or { panic(err) } == 'keep'
				assert app.source == f.source
				window.save_template_result(f, dest) or { panic(err) }
				assert os.read_bytes(f.path) or { panic(err) } == original
				assert app.source == f.source
				assert window.current().path == dest
				mut generated := window.current()
				generated.resolve_block_views()
			}
			9 {
				assert app.source.contains('2027 年 2 月')
				assert app.source.contains('150 元，采购数量为 12 件')
				assert app.source.contains('12 | 150 | 1800')
				assert app.source.contains('4600') == false
				assert app.source.contains('4900')
				assert app.cards[0].nodes[0].points[0].value == '1800'
				window.inspect_action('data') or { panic(err) }
			}
			10 {
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:pick:price')
			}
			11 {
				ui.set_text('inspector:data:value', '125')
				assert C.vmd_test_click_studio_button(handle, c'inspector:data:apply')
			}
			12, 13, 14, 15 {
				expected := if step == 13 { '1800' } else { '1500' }
				assert app.cards[0].nodes[0].points[0].value == expected
				assert app.source.contains('| ' + expected + ' |')
				if step < 14 {
					app.undo_visual_edit(step == 13) or { panic(err) }
				} else if step == 14 {
					app.save_document() or { panic(err) }
					app.open_document(app.path) or { panic(err) }
					app.resolve_block_views()
				} else {
					assert !app.dirty()
					println('PASS template reset, preview, edit, protection, generate, recalculate, undo, redo, reopen')
					exit(0)
				}
			}
			else { panic('invalid step') }
		}
		ui.refresh()
		after_native_test(fn [step] () { data_test_step(step + 1) })
	}
}
