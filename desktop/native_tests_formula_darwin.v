module main

$if desktop_ui_test ? {
	import os
	import ui

	fn check_formula_studio() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_formula_studio)
			return
		}
		on_action('plugin:studio')
		after_native_test(fn () {
			click_studio_button('plugin-studio:pane:scripts')
			click_studio_button('plugin-studio:formula')
			click_studio_button('plugin-studio:run')
			after_native_test(wait_for_formula_trial)
		})
	}

	fn wait_for_formula_trial() {
		mut window := unsafe { desktop }
		if window.script_busy {
			after_native_test(wait_for_formula_trial)
			return
		}
		assert window.plugin_studio.error == '', window.plugin_studio.error
		trial := window.plugin_studio.test or { panic('Missing formula trial') }
		assert trial.outcome.message == '96'
		click_studio_button('plugin-studio:formula-install')
		installed := desktop_plugin_files()
		assert installed.len == 1 && installed[0].manifest.functions[0].name == 'TIERED_DISCOUNT'
		other := window.plugin_studio.text.replace(installed[0].manifest.id, 'test.duplicate.formula')
		install_desktop_plugin_code(other, '.ts') or {
			assert err.msg().contains('Function already installed')
			on_action('plugin-studio:close')
			after_native_test(set_quote_formula)
			return
		}
		panic('Installed a duplicate formula')
	}

	fn set_quote_formula() {
		mut window := unsafe { desktop }
		mut app := window.current()
		app.switch_mode(.edit)
		pos := (app.source.index('1200 | 0') or { panic('quote fixture') }) + '1200 | '.len
		assert app.focus_table_position(pos)
		cell := visual_table_cell(app.source, pos) or { panic('quote fixture cell') }
		assert cell.menu_items().any(it.id == 'grid-formula')
		before := app.source
		C.vmd_test_grid_pick_function(c'SUM', c'=SUM(B2:B2)', true)
		window.grid_action('formula') or { panic(err) }
		assert app.source == before && !window.grid_running
		C.vmd_test_grid_pick_function(c'TIERED_DISCOUNT', c'=TIERED_DISCOUNT(B2)', false)
		window.grid_action('formula') or { panic(err) }
		after_native_test(fn () { wait_for_quote_formula(0) })
	}

	fn wait_for_quote_formula(stage int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		if window.grid_running {
			after_native_test(fn [stage] () { wait_for_quote_formula(stage) })
			return
		}
		match stage {
			0 {
				assert app.source.contains('Tea | 1200 | 96'), app.status_text()
				delivery_focus(mut app, '1200')
				assert app.visual_text() == '1200'
				editor := native_text_view(app.visual_id()) or { panic('missing amount editor') }
				ui.text_area_set_selection(app.visual_id(), 0, 4)
				assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c'600')
				after_native_test(fn () { wait_for_quote_formula(1) })
			}
			1 {
				assert app.source.contains('Tea | 600 | 24'), app.status_text()
				assert run_desktop_edit_history(false)
				assert app.source.contains('Tea | 1200 | 96')
				assert run_desktop_edit_history(true)
				assert app.source.contains('Tea | 600 | 24')
				pos := (app.source.index('600 | 24') or { panic('missing discount') }) + '600 | '.len
				assert app.focus_table_position(pos)
				C.vmd_test_grid_input(3, c'', c'=TIERED_DISCOUNT(-1)')
				window.grid_action('formula') or { panic(err) }
				after_native_test(fn () { wait_for_quote_formula(2) })
			}
			2 {
				failed := app.active_grid_failure() or { panic('Missing runtime diagnostic') }
				assert failed.issue.cell == 'C2' && failed.issue.function == 'TIERED_DISCOUNT'
				assert failed.issue.detail.contains('Amount must be non-negative')
				assert app.source.contains('Tea | 600 | 24')
				app.save_document() or { panic(err) }
				installed := desktop_plugin_files()[0]
				os.rename(installed.path, installed.path + '.disabled') or { panic(err) }
				app.open_document(app.path) or { panic(err) }
				window.restore_active()
				app.switch_mode(.edit)
				pos := (app.source.index('600 | 24') or { panic('missing saved discount') }) + '600 | '.len
				assert app.focus_table_position(pos)
				before := app.source
				C.vmd_test_grid_missing_function(c'TIERED_DISCOUNT')
				window.grid_action('formula') or { panic(err) }
				assert app.source == before
				C.vmd_test_grid_input(4, c'', c'')
				window.grid_action('edit') or { panic(err) }
				after_native_test(fn () { wait_for_quote_formula(3) })
			}
			else {
				assert app.source.contains('Tea | 600 | 24')
				assert app.status == .formula_failed && app.status_detail.contains('TIERED_DISCOUNT')
				assert app.source == os.read_file(app.path) or { panic(err) }
				failure := app.active_grid_failure() or { panic('Missing asynchronous diagnostic') }
				assert failure.issue.cell == 'C2' && failure.issue.function == 'TIERED_DISCOUNT'
				C.vmd_test_grid_report_choice(0, c'C2', false)
				window.grid_action('diagnostics') or { panic(err) }
				C.vmd_test_grid_report_choice(0, c'B2', false)
				window.grid_action('dependencies') or { panic(err) }
				assert app.visual_text() == '600'
				C.vmd_test_grid_report_choice(0, c'C2', false)
				window.grid_action('dependencies') or { panic(err) }
				assert app.visual_text() == '24'
				before := app.source
				C.vmd_test_grid_input(3, c'', c'=SUM(B2)')
				window.grid_action('formula') or { panic(err) }
				assert app.source == before
				draft := app.active_grid_failure() or { panic('Missing draft diagnostic') }
				assert draft.issue.cell == 'C2' && draft.issue.function == 'SUM'
				assert draft.draft_formula == '=SUM(B2)'
				C.vmd_test_grid_report_choice(0, c'C2', true)
				C.vmd_test_grid_repair_draft(c'=SUM(B2)', c'=B2/20')
				window.grid_action('diagnostics') or { panic(err) }
				assert app.source.contains('Tea | 600 | 30')
				assert app.active_grid_failure() == none
				println('PASS: Formula diagnostics, missing functions, dependency jumps in both directions, failed draft repair and recalculation.')
				exit(0)
			}
		}
	}
}
