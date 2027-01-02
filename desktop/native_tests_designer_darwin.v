module main

$if desktop_ui_test ? {
	import os
	import ui

	fn design_click(key string) {
		id := 'inspector:' + key
		assert C.vmd_test_click_studio_button(ui.native_window_handle(), id.str), id
	}

	fn designer_test_step(step int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		dir := os.getenv('VMD_DATA_SHOTS')
		if dir != '' && step in [4, 10, 14, 18, 19, 21, 23, 26, 27, 28] {
			assert C.vmd_test_snapshot(ui.native_window_handle(), os.join_path(dir, 'design-${step}.png').str)
		}
		match step {
			1 { design_click('data:pick:price') }
			2 { design_click('design:open') }
			3 {
				ui.set_text('inspector:design:input:label', '采购单价')
				ui.set_text('inspector:design:input:hint', '填写含税报价，单位为元')
				ui.set_text('inspector:design:input:low', '100')
				ui.set_text('inspector:design:input:high', '200')
				ui.set_text('inspector:design:input:initial', '150')
			}
			4 { design_click('design:save') }
			5 {
				assert app.source.contains(design_prefix)
				app.undo_visual_edit(false) or { panic(err) }
			}
			6 {
				assert !app.source.contains(design_prefix)
				app.undo_visual_edit(true) or { panic(err) }
			}
			7 {
				app.set_source_caret(app.source.index('需经财务复核') or { panic('missing clause') })
				design_click('design:open')
			}
			8 { design_click('design:page:1') }
			9 {
				design_click('design:op:3')
				ui.set_text('inspector:design:input:test', '150')
			}
			10 { design_click('design:clause') }
			11 {
				assert MarkdownHost{}.document_data(app.source) or { panic(err) }.design.clauses.len == 1
				app.set_source_caret(app.source.index('10 | 120') or { panic('missing row') })
				design_click('design:open')
			}
			12 { design_click('design:page:2') }
			13 { design_click('design:repeat') }
			14 {
				d := MarkdownHost{}.document_data(app.source) or { panic(err) }
				assert d.design.repeat_row.key == '海川包装'
				design_click('design:open')
			}
			15 { design_click('design:page:3') }
			16 { ui.set_text('inspector:design:input:file', '包装耗材采购模板') }
			17 { design_click('design:store') }
			18 {
				assert os.exists(os.join_path(template_directory(), '包装耗材采购模板.mdocx'))
				path := os.join_path(template_directory(), '包装耗材采购模板.mdocx')
				raw := os.read_bytes(path) or { panic(err) }
				ui.set_text('inspector:design:input:file', '包装耗材采购模板')
				mut refused := false
				window.design_action('store') or { refused = true }
				assert refused
				assert os.read_bytes(path) or { panic(err) } == raw
				design_click('design:use:0')
			}
			19 {
				f := app.data_inspector.form or { panic('no form') }
				assert ui.text(f.input_id('price')) == '150'
				ui.set_text(f.input_id('month'), '2027 年 2 月')
				ui.set_text(f.input_id('quantity'), '12')
				design_click('form:add')
			}
			20 {
				f := app.data_inspector.form or { panic('no form') }
				for i, v in ['东城纸品', '2', '100', '', '8'] {
					if i != 3 { ui.set_text(f.row_id(0, i), v) }
				}
			}
			21 { design_click('form:add') }
			22 { design_click('form:delete:1') }
			23 { design_click('form:preview') }
			24 { design_click('form:edit') }
			25 { design_click('form:preview') }
			26 {
				f := app.data_inspector.form or { panic('no form') }
				res := f.preview or { panic('no result') }
				assert res.text.contains('5100')
				assert res.text.contains('需经财务复核')
				assert !res.text.contains(design_prefix)
				window.save_template_result(f, os.join_path(os.dir(window.documents[0].path), '本期采购报告.mdocx')) or { panic(err) }
				mut generated := window.current()
				generated.resolve_block_views()
			}
			27 {
				assert app.cards[0].nodes[0].points[1].value == '200'
				app.open_document(app.path) or { panic(err) }
				app.resolve_block_views()
			}
			28 {
				assert app.source.contains('| 合计 |  |  | 5100 |')
				assert app.cards[0].nodes[0].points[1].value == '200'
				assert !app.dirty()
				println('PASS design, undo, redo, condition, repeat, library, fill, delete, preview, generate, chart, reopen')
				exit(0)
			}
			else { panic('invalid step') }
		}
		ui.refresh()
		after_native_test(fn [step] () { data_test_step(step + 1) })
	}
}
