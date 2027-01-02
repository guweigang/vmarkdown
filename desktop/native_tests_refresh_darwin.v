module main

$if desktop_ui_test ? {
	import os
	import ui
	fn C.vmd_test_data_prompt(&char, bool)
	fn refresh_test_step(step int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		dir := os.getenv('VMD_DATA_SHOTS')
		input := os.getenv('VMD_SOURCE_DATA')
		assert dir != '' && input == os.join_path(dir, 'purchase.csv') && !os.is_link(input)
		key := app.connection_path()
		if step in [16, 17, 20, 23, 24, 26] {
			assert C.vmd_test_snapshot(ui.native_window_handle(), os.join_path(dir, 'refresh-${step}.png').str)
		}
		match step {
			16 {
				raw := os.read_file(key) or { panic(err) }
				assert !raw.contains('private-column')
				plan := refresh_plan(key, app.source, '') or { panic(err) }
				assert plan.before == plan.after
				os.cp(os.join_path(dir, 'april.csv'), input) or { panic(err) }
				if os.getenv('VMD_TEST_AUTOMATION') == '1' {
					version := review_digest(app.source)
					if _ := app.data_grant('stale', 'refresh') { panic('stale grant') }
					for op in ['compare', 'check', 'change'] {
						grant := app.data_grant(version, op) or { panic(err) }
						if _ := window.preview_granted_data(DataGrant{ ...grant, id: 'wrong' }, input) {
							panic('wrong tab')
						}
						status := window.preview_granted_data(grant, if op == 'check' {
							''
						} else {
							input
						}) or { panic(err) }
						assert !status.contains(input) && !status.contains('5370')
						if op != 'change' {
							mut denied := false
							window.refresh_action('apply') or { denied = true }
							assert denied && app.source == plan.before && os.read_file(key) or { panic(err) } == raw
						}
					}
				} else {
					design_click('refresh:preview')
				}
			}
			17 {
				plan := app.data_inspector.pending_refresh or { panic('no plan') }
				assert plan.after.contains('5370') && plan.before.contains('5250')
				os.write_file(input, 'month\nApril') or { panic(err) }
				mut failed := false
				window.refresh_action('apply') or { failed = true }
				assert failed && app.source == plan.before
				os.cp(os.join_path(dir, 'april.csv'), input) or { panic(err) }
			}
			18 {
				if os.getenv('VMD_TEST_AUTOMATION') == '1' {
					window.inspect_action('data') or { panic(err) }
					before := app.source
					job := AgentJob{ id: app.id, key: agent_key(app.path, app.id), version: review_digest(before), request: AgentRequest{ select_tool: true, prompt: '检查采购报告的来源并预览刷新' } }
					for accept in [false, true] {
						C.vmd_test_data_prompt(input.str, accept)
						agent_finish(mut app, job, '{"tool":"document_data","operation":"refresh"}') or { panic(err) }
						assert (app.data_inspector.pending_refresh != none) == accept && app.source == before
						assert app.agent.turns.last().tool == 'document_data' && !app.agent.turns.last().answer.contains(input)
					}
					println('PASS Agent cancel and confirm local read')
				} else {
					design_click('refresh:preview')
				}
			}
			19 { design_click('refresh:apply') }
			20, 21, 22 {
				assert app.source.contains(if step == 21 { '5250' } else { '5370' })
				assert app.cards[0].nodes[0].points[0].value == if step == 21 {
					'1800'
				} else {
					'1920'
				}
				if step == 22 {
					app.save_document() or { panic(err) }
					app.open_document(app.path) or { panic(err) }
					app.resolve_block_views()
					if !app.sidebar_visible || !app.inspect_document || app.inspect_paper_page != 2 {
						window.inspect_action('data') or { panic(err) }
					}
				} else {
					app.undo_visual_edit(step == 21) or { panic(err) }
				}
			}
			23 {
				assert app.source.contains('5370') && app.source.count('东城纸品') == 1
				design_click('refresh:preview')
			}
			24 {
				plan := app.data_inspector.pending_refresh or { panic('preview') }
				assert plan.before == plan.after
				design_click('refresh:cancel')
			}
			25 {
				if _ := refresh_plan(key, app.source.replace('东城纸品', '本地修改'), '') {
					panic('overwrite')
				}
				design_click('refresh:disconnect')
			}
			26 { design_click('refresh:remove') }
			27 {
				assert !os.exists(key) && app.source.contains('5370')
				println('PASS refresh, stale protection, undo, redo, reopen, conflict and disconnect')
				exit(0)
			}
			else { panic('step') }
		}
	}
}
