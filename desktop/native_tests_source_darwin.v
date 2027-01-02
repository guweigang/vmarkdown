module main

$if desktop_ui_test ? {
	import os
	import ui
	fn C.vmd_test_template_cancel_button(voidptr, &char) bool
	fn C.vmd_test_select_fill_column(voidptr, &char, &char) bool

	fn fill_test_step(step int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		dir := os.dir(app.path)
		input := os.getenv('VMD_SOURCE_DATA')
		if shots := os.getenv_opt('VMD_DATA_SHOTS') {
			if step in [2, 4, 9, 10, 12, 13, 16] {
				assert C.vmd_test_snapshot(ui.native_window_handle(), os.join_path(shots, 'fill-${step}.png').str)
			}
		}
		refresh := os.getenv('VMD_TEST_REFRESH') == '1'
		if refresh && step >= 16 {
			refresh_test_step(step)
			ui.refresh()
			after_native_test(fn [step] () { data_test_step(step + 1) })
			return
		}
		match step {
			1 {
				if os.getenv('VMD_TEST_AUTOMATION') == '1' {
					grant := app.data_grant(review_digest(app.source), 'generate') or { panic(err) }
					window.preview_granted_data(grant, input) or { panic(err) }
				} else {
					design_click('form:open')
				}
			}
			2 {
				if os.getenv('VMD_TEST_AUTOMATION') != '1' {
					assert C.vmd_test_template_cancel_button(ui.native_window_handle(), c'inspector:form:source')
					f := app.data_inspector.form or { panic('form') }
					if _ := read_fill_source(os.join_path(os.dir(input), 'uncached.xlsx')) {
						assert false
					}
					window.attach_source(f, input) or { panic(err) }
				}
			}
			3 { design_click('form:map:mode:0') }
			4 { design_click('form:map:cancel') }
			5 {
				f := app.data_inspector.form or { panic('form') }
				assert ui.text(f.input_id('quantity')) == '10'
				window.attach_source(f, input) or { panic(err) }
			}
			6 {
				ui.set_text('inspector:form:map:field:2', '6. 单价')
				mut rejected := false
				window.form_action('map:apply') or { rejected = true }
				assert rejected
				f := app.data_inspector.form or { panic('form') }
				assert f.source == app.source && f.rows.len == 0 && f.preview == none
			}
			7 {
				assert C.vmd_test_select_fill_column(ui.native_window_handle(), c'inspector:form:map:field:2', c'3. 采购单价')
			}
			8 {
				assert ui.text('inspector:form:map:col:0') == '4. 供应商'
				f := app.data_inspector.form or { panic('form') }
				m := f.mapped or { panic('mapping') }
				assert m.fields[2] == 2
			}
			9 { design_click('form:map:apply') }
			10 { design_click('form:edit') }
			11 {
				f := app.data_inspector.form or { panic('form') }
				assert f.rows.len == 2
				window.attach_source(f, input) or { panic(err) }
			}
			12 {
				f := app.data_inspector.form or { panic('form') }
				m := f.mapped or { panic('mapping') }
				if refresh && !m.remember {
					design_click('form:map:remember:1')
					ui.refresh()
					after_native_test(fn () { data_test_step(12) })
					return
				}
				design_click('form:map:apply')
			}
			13 {
				f := app.data_inspector.form or { panic('form') }
				res := f.preview or { panic('preview') }
				assert f.rows.len == 2 && res.text.contains('5250') && res.text.contains('2027 年 3 月')
				assert !res.text.contains('private-column') && !res.text.contains(design_prefix)
				assert C.vmd_test_template_cancel(ui.native_window_handle())
				original := os.read_bytes(f.path) or { panic(err) }
				mut rejected := false
				window.save_template_result(f, os.join_path(dir, 'occupied.mdocx')) or { rejected = true }
				assert rejected
				window.save_template_result(f, os.join_path(dir, '三月采购报告.mdocx')) or { panic(err) }
				assert os.read_bytes(f.path) or { panic(err) } == original
				assert app.source == f.source
				mut active := window.current()
				active.resolve_block_views()
			}
			14 {
				assert app.cards[0].nodes[0].points[1].value == '200'
				app.open_document(app.path) or { panic(err) }
				app.resolve_block_views()
			}
			15 {
				assert app.cards[0].nodes[0].points[2].value == '150'
				window.inspect_action('data') or { panic(err) }
			}
			16 { design_click('data:pick:price') }
			17 {
				ui.set_text('inspector:data:value', '125')
				design_click('data:apply')
			}
			18, 19, 20 {
				assert app.source.contains(if step == 19 { '5250' } else { '4950' })
				assert app.cards[0].nodes[0].points[0].value == if step == 19 {
					'1800'
				} else {
					'1500'
				}
				if step == 20 {
					println('PASS fill ' + input + ' mapping, cancellation, collision, repeat, reopen, chart, undo and redo')
					exit(0)
				}
				app.undo_visual_edit(step == 19) or { panic(err) }
			}
			else { panic('step') }
		}
		ui.refresh()
		after_native_test(fn [step] () { data_test_step(step + 1) })
	}
}
