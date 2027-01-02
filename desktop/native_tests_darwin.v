module main

$if desktop_ui_test ? {
	import macos
	import math
	import json2
	import os
	import ui
	import vmarkdown

	#flag -framework ApplicationServices

	#include "@VMODROOT/desktop/tests/welcome_open.m"
	#include "@VMODROOT/desktop/tests/language_switch.m"
	#include "@VMODROOT/desktop/tests/edit_save.m"
	#include "@VMODROOT/desktop/tests/pinyin_input.m"
	#include "@VMODROOT/desktop/tests/web_import_dialog.m"

	#include "@VMODROOT/desktop/tests/print_panel.m"
	#include "@VMODROOT/desktop/tests/command_center.m"
	fn C.vmd_test_clear_controls(voidptr) bool
	fn C.vmd_test_paragraph_menu(voidptr, f64, f64) bool
	fn C.vmd_test_dark_window(voidptr) bool
	fn C.vmd_test_choose_command(int)
	fn C.vmd_test_interrupt_recovery(bool)
	fn C.vmd_test_double_margin(voidptr,&char) bool
	fn C.vmd_test_margin_events(voidptr,&char,bool) bool
	fn C.vmd_test_paper(&char, bool)
	fn C.vmd_test_paged_edit()
	fn C.vmd_test_macro_shortcut(int) bool
	fn C.vmd_test_professional_panel(int)
	fn C.vmd_test_publication(int,&char)
	fn C.vmd_test_grip_motion(voidptr,&char,int,int) bool
	fn C.vmd_test_grip_edge_motion(voidptr,&char,int,int) bool
	fn C.vmd_test_structure_sheet(bool)
	fn C.vmd_test_drag_grip(voidptr, &char, int) bool
	fn C.vmd_test_rtf_content() &char
	fn C.vmd_test_edit_object(int)
	fn C.vmd_test_decisions(int)
	fn C.vmd_test_review_proof()
	fn C.vmd_test_card_press(voidptr)
	fn C.vmd_test_workbench(int)
	fn C.vmd_test_heading_trace()
	fn C.vmd_test_preview_only() bool
	fn C.vmd_test_gallery(&char)
	fn C.vmd_test_debugger(&char)
	fn C.vmd_test_in_modal() bool
	fn C.vmd_test_debug_navigation() bool
	fn C.vmd_test_prompt(int, &char)
	fn C.vmd_test_saw_form() bool
	fn C.vmd_test_steps(int, &char)
	fn C.vmd_test_recorder() voidptr
	fn C.vmd_test_record_step(int) bool
	fn C.vmd_test_macro_properties(&char)
	fn C.vmd_test_open_welcome(voidptr, &char, &char) bool
	fn C.vmd_test_choose_semantic_model(voidptr, &char, &char) bool
	fn C.vmd_test_has_index_progress(voidptr) bool
	fn C.vmd_test_has_document_tab(voidptr, &char, &char) bool
	fn C.vmd_test_select_language(bool) bool
	fn C.vmd_test_download_cli(bool) bool
	fn C.vmd_test_download_model(voidptr, bool) bool
	fn C.vmd_test_open_about(bool) bool
	fn C.vmd_test_about_contents(voidptr, &char, &char) bool
	fn C.vmd_test_mode_labels(voidptr, bool) bool
	fn C.vmd_test_schedule_web_import_input(voidptr, &char)
	fn C.vmd_test_long_web_import_scrolls() bool
	fn C.vmd_test_schedule_plugin_error_details(&char, &char)
	fn C.vmd_test_plugin_error_details_matched() bool
	fn C.vmd_test_schedule_plugin_source_click(&char)
	fn C.vmd_test_ruler(voidptr,bool) bool
	fn C.vmd_test_delivery(&char)
	fn C.vmd_test_grid_input(int, &char, &char)
	fn C.vmd_test_grid_pick_function(&char, &char, bool)
	fn C.vmd_test_grid_missing_function(&char)
	fn C.vmd_test_grid_report_choice(int, &char, bool)
	fn C.vmd_test_grid_repair_draft(&char, &char)
	fn C.vmd_test_grid(int,&char)
	fn C.vmd_test_app_active() bool
	fn C.vmd_test_style_form(int)
	fn C.vmd_test_style_pdf(&char)
	fn C.vmd_test_window_ready(voidptr) bool
	fn C.vmd_test_run_plugin(&char) bool
	fn C.vmd_test_click_studio_button(voidptr, &char) bool
	fn C.mdx_binding_hit(voidptr,&char) bool
	fn C.vmd_test_view_command(&char, &char) bool
	fn C.vmd_test_click_mode(voidptr, &char) bool
	fn C.vmd_test_press_command(voidptr, &char, u16)
	fn C.vmd_test_press_command_key(voidptr, &char, u16, bool)
	fn C.vmd_test_insert_text(voidptr, macos.Id, &char) bool
	fn C.vmd_test_mark_text(macos.Id, &char) bool
	fn C.vmd_test_baseline_delta(voidptr, &char, &char) f64
	fn C.vmd_test_copy_code(voidptr, &char, &char) bool
	fn C.vmd_test_press_text_key(voidptr, &char, u16, bool)
	fn C.vmd_test_has_struck_text(macos.Id, &char, u32) bool
	fn C.vmd_test_search_shortcut(voidptr)
	fn C.vmd_test_focus_search(voidptr) bool
	fn C.vmd_test_type_search(voidptr, &char) bool
	fn C.vmd_test_press_search_result(voidptr, &char) bool
	fn C.vmd_test_snapshot(voidptr, &char) bool
	fn C.vmd_test_studio_toolbar(voidptr) bool
	fn C.vmd_test_directory_has_no_glass(voidptr) bool
	fn C.vmd_test_studio_message_lines(voidptr, &char) bool
	fn C.vmd_test_studio_location_aligned(voidptr, u64, i64) bool
	fn C.vmd_test_search_chrome(voidptr) bool
	fn C.vmd_test_search_highlights(voidptr, u32) bool
	fn C.vmd_test_search_result_has_no_tooltip(voidptr) bool
	fn C.vmd_test_document_search_highlight(voidptr, &char, u32) bool
	fn C.vmd_test_after(f64, fn ())
	fn C.vmd_test_double_click_tree_row(voidptr, &char) bool
	fn C.vmd_test_click_document_point(voidptr, f64, f64)
	fn C.vmd_test_document_tool_group(voidptr) bool
	fn C.vmd_test_activation_pixel_changes(voidptr, &char, bool, f64, f64, f64, f64) int
	fn C.vmd_test_mixed_inline_code_alignment(voidptr) bool
	fn C.vmd_test_click_rendered_glyph(macos.Id, f64, f64, u64) bool
	fn C.vmd_test_check_rendered_glyph(macos.Id, f64, f64, u64) bool
	fn C.vmd_test_selection_center(macos.Id, &char, f64) f64

	struct NativeTestTimer {
	mut:
		builds int
		callback fn () = unsafe { nil }
	}

	const native_test_timer = &NativeTestTimer{}
	const native_saved_text = '已修改，版本 0.3.0. Done.'

	fn after_native_test(callback fn ()) {
		mut timer := unsafe { native_test_timer }
		timer.callback = callback
		C.vmd_test_after(0.1, run_native_test_callback)
	}

	fn run_native_test_callback() {
		timer := unsafe { native_test_timer }
		timer.callback()
	}

	// Sample moving targets on the main queue. Under load the run-loop timer
	// can be deferred across whole pages of queued scroll updates.
	fn sample_native_drag(callback fn ()) {
		mut timer := unsafe { native_test_timer }
		timer.callback = callback
		C.dispatch_after_f(C.dispatch_time(0, 100_000_000), C.dispatch_get_main_queue(),
			unsafe { nil }, run_drag_sample)
	}

	fn run_drag_sample(_ voidptr) {
		run_native_test_callback()
	}

	fn check_composite_render() {
		mut window:=unsafe{desktop}
		mut app:=window.current()
		app.switch_mode(.edit)
		wanted:=os.getenv('VMD_TEST_FORMAT_PAGED')=='1'
		if app.paged!=wanted {window.page_action('paper:toggle') or {panic(err)}}
		app.resolve_block_views()
		ui.refresh()
		after_native_test(capture_composite_render)
	}

	fn series_test(stage int) {
  mut app:=(unsafe{desktop}).current()
  if app.blocks_loading {after_native_test(fn [stage](){series_test(stage)}) return}
  path:=os.getenv('VMD_COMPONENT_CAPTURE')
  handle:=ui.native_window_handle()
  assert app.cards.len==if stage in [6,8,9] {3} else {2},app.cards.len.str()
  println('series '+stage.str())
  match stage {
   0 {
    assert C.vmd_test_snapshot(handle,path.str)
    assert C.vmd_test_click_studio_button(handle,c'chart:edit:0')
   }
   1 {
    assert app.chart_draft.kind=='dual',app.chart_draft.str()
    assert C.vmd_test_snapshot(handle,(path+'.panel.png').str)
    assert C.vmd_test_click_studio_button(handle,c'chart:field:2')
    assert C.vmd_test_click_studio_button(handle,c'chart:column:2')
    assert C.vmd_test_click_studio_button(handle,c'chart:forest')
    assert C.vmd_test_click_studio_button(handle,c'chart:lines')
    assert !app.dirty()
    assert C.vmd_test_click_studio_button(handle,c'chart:apply')
   }
   2,3,4 {
    assert app.cards[0].nodes[0].theme==if stage==3 {'ocean'} else {'forest'}
    assert app.cards[0].nodes[0].series[1]==if stage==3 {'交期'} else {'单价'}
    assert app.dirty()==(stage!=3)
    if stage==2 {assert C.vmd_test_snapshot(handle,(path+'.lines.png').str)}
    if stage<4 {app.undo_visual_edit(stage==3) or {panic(err)}} else {
     assert C.vmd_test_click_studio_button(handle,c'binding:jump:0:2:quotes.D3')
    }
   }
   5 {
    assert app.component_links().active=='quotes.D3'
    assert C.vmd_test_click_studio_button(handle,c'chart:new')
    assert C.vmd_test_click_studio_button(handle,c'chart:apply')
   }
   6,7 {app.undo_visual_edit(stage==7) or {panic(err)}}
   8 {
    app.save_document() or {panic(err)}
    app.install_block_views([], {})
    app.open_document(app.path) or {panic(err)}
   }
   else {
    assert !app.dirty()
    assert app.cards[0].nodes[0].value=='grouped'
    assert app.cards[1].nodes[0].theme=='forest'
    println('PASS series')
    exit(0)
   }
  }
  ui.refresh()
  after_native_test(fn [stage](){series_test(stage+1)})
 }

 fn capture_composite_render() {
		mut window:=unsafe{desktop}
		mut app:=window.current()
		if app.blocks_loading {after_native_test(capture_composite_render) return}
		if os.getenv('VMD_TEST_CASE')=='series-render' {series_test(0) return}
  expected:=if os.getenv('VMD_TEST_CASE')=='series-data' {2} else if window.local_plugins.len==0 {0} else if os.getenv('VMD_TEST_CASE') in ['bound-render','interactive-render'] {2} else {3}
		assert app.cards.len==expected,app.cards.str()
		assert !app.dirty()
		assert C.vmd_test_snapshot(ui.native_window_handle(),os.getenv('VMD_COMPONENT_CAPTURE').str)
		if os.getenv('VMD_TEST_CASE')=='interactive-render' && expected==2 {
			assert app.binding_index.blocks.len==2,app.binding_index.str()
			assert C.mdx_binding_hit(ui.native_window_handle(),c'binding:jump:0:0:quotes.D2')
		assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'binding:jump:0:0:quotes.D2')
			after_native_test(check_dashboard_metric)
			return
		}
		if os.getenv('VMD_TEST_CASE') in ['bound-render','series-data'] && expected==2 {
   if os.getenv('VMD_TEST_CASE')=='series-data' {
    assert app.cards[0].nodes[0].points[0].value=='1200'
    assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'chart:edit:0')
    assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'chart:forest')
    assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'chart:cancel')
    assert !app.dirty() && app.chart_draft.source==''
   } else {assert app.cards[0].summary().contains('1200 元')}
			pos:=app.source.index('10 | 120') or {panic('missing price')}
			cell:=visual_table_cell(app.source,pos) or {panic('missing table')}
			edit:=table_paste(app.source,pos,cell,'10\t137') or {panic(err)}
			assert app.install_table_edit(edit)
			ui.refresh()
			after_native_test(check_bound_change)
			return
		}
		println('PASS composite render '+app.cards.len.str())
		exit(0)
	}

	fn check_dashboard_metric() {
		app:=(unsafe{desktop}).current()
		assert app.component_links().active=='quotes.D2',app.component_links().active
		assert C.vmd_test_snapshot(ui.native_window_handle(),(os.getenv('VMD_COMPONENT_CAPTURE')+'.jump.png').str)
		assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'binding:back:0')
		after_native_test(check_dashboard_chart)
	}

	fn check_dashboard_chart() {
		mut app:=(unsafe{desktop}).current()
		if app.cards[0].nodes.any(it.kind=='chart'){
			frame:=app.content_frame(ui.bounds())
			layout:=app.reader_display_layout(frame)
			item:=layout.items.filter(it.kind==.plugin && it.block==0)[0]
			scale:=if app.paged {app.sheets.scale} else {1.0}
			canvas:=component_canvas(app.cards[0],item.frame.width/scale,desktop_is_dark())
			plot:=canvas.plots[0].frame
			x:=frame.x+reader_inset(frame.width)-app.horizontal_offset()+item.frame.x+(plot.x+0.5*plot.width)*scale
			y:=frame.y-ui.scroll_offset(ui.text_view_scroll_id(preview_id))+item.frame.y+(plot.y+0.5*plot.height)*scale
			assert C.mdx_binding_hit(ui.native_window_handle(),c'plot:0:0')
			on_action('pointer:up:plot:0:0:${x}:${y}')
			after_native_test(check_dashboard_column)
			return
		}
		assert C.mdx_binding_hit(ui.native_window_handle(),c'binding:jump:0:4:quotes.D3')
		assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'binding:jump:0:4:quotes.D3')
		after_native_test(check_dashboard_column)
	}

	fn check_dashboard_column() {
		app:=(unsafe{desktop}).current()
		assert app.component_links().active=='quotes.D3',app.component_links().active
		assert C.mdx_binding_hit(ui.native_window_handle(),c'binding:jump:0:8:quotes.E4')
		assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'binding:jump:0:8:quotes.E4')
		after_native_test(check_dashboard_form)
	}

	fn check_dashboard_form() {
		app:=(unsafe{desktop}).current()
		assert app.component_links().active=='quotes.E4',app.component_links().active
		assert !app.dirty()
		assert C.mdx_binding_hit(ui.native_window_handle(),c'binding:edit:0')
		assert C.vmd_test_click_studio_button(ui.native_window_handle(),c'binding:edit:0')
		after_native_test(check_dashboard_update)
	}

	fn check_dashboard_update() {dashboard_stage(0,check_dashboard_update,check_dashboard_undo)}
	fn check_dashboard_undo() {dashboard_stage(1,check_dashboard_undo,check_dashboard_redo)}
	fn check_dashboard_redo() {dashboard_stage(2,check_dashboard_redo,check_dashboard_reopen)}
	fn check_dashboard_reopen() {dashboard_stage(3,check_dashboard_reopen,check_dashboard_reopen)}
	fn dashboard_stage(stage int,retry fn (),next fn ()) {
		mut app:=(unsafe{desktop}).current()
		if app.blocks_loading {after_native_test(retry) return}
		assert app.source.contains('budget=1700')==(stage!=1)
		assert app.source.contains('@table quotes')==(stage==1)
		assert app.cards[0].summary().contains(if stage==1 {'1200 元'} else {'1490 元'})
		assert app.cards[1].summary().contains(if stage==1 {'110 元'} else {'210 元'})
		assert app.dirty()==(stage==0 || stage==2)
		println('PASS dashboard stage '+stage.str())
		if stage==0 {assert C.vmd_test_snapshot(ui.native_window_handle(),(os.getenv('VMD_COMPONENT_CAPTURE')+'.updated.png').str)}
		if stage<2 {
			app.undo_visual_edit(stage==1) or {panic(err)}
		} else if stage==2 {
			app.save_document() or {panic(err)}
			app.install_block_views([], {})
			app.open_document(app.path) or {panic(err)}
		} else {exit(0)}
		ui.refresh()
		after_native_test(next)
	}

	fn check_bound_change() { bound_stage(0, check_bound_change, check_bound_undo) }
	fn check_bound_undo() { bound_stage(1, check_bound_undo, check_bound_redo) }
	fn check_bound_redo() { bound_stage(2, check_bound_redo, check_bound_reopen) }
	fn check_bound_reopen() { bound_stage(3, check_bound_reopen, check_bound_reopen) }

	fn bound_stage(stage int, retry fn (), next fn ()) {
		mut window:=unsafe{desktop}
		mut app:=window.current()
		if app.blocks_loading {after_native_test(retry) return}
		expected:=if stage==1 {'1200'} else {'1370'}
		assert app.source.contains(expected),app.source
		if os.getenv('VMD_TEST_CASE')=='series-data' {
   assert app.cards[0].nodes[0].points[0].value==expected
   assert app.cards[1].nodes[0].points[1].value=='1192'
   assert app.cards[0].nodes[0].theme=='ocean'
  } else {
   assert app.cards[0].summary().contains(expected+' 元'),app.cards.str()
   assert app.cards[1].summary().contains('1490 元')
  }
		assert app.dirty()==(stage==0 || stage==2)
		println('PASS binding stage '+stage.str()+' '+expected)
		if stage==0 {
			dest:=os.getenv('VMD_COMPONENT_CAPTURE')+'.changed.png'
			assert C.vmd_test_snapshot(ui.native_window_handle(),dest.str)
		}
		if stage<2 {
			app.undo_visual_edit(stage==1) or {panic(err)}
		} else if stage==2 {
			app.save_document() or {panic(err)}
			app.install_block_views([], {})
			app.open_document(app.path) or {panic(err)}
		} else {exit(0)}
		ui.refresh()
		after_native_test(next)
	}

	// Exercise the actual polling receiver with a recorded owner response on a disposable copy.
	fn check_online_opinions() {
		mut window := unsafe { desktop }
		mut app := window.current()
		dir := os.getenv('MDX_D3_QA')
		assert dir != '' && app.path == os.join_path(dir, 'D3-test.mdocx')
		raw := os.read_file(os.join_path(dir, 'pull.json')) or { panic(err) }
		data := json2.decode[OnlineDiscussion](raw) or { panic(err) }
		before := app.source
		batch := OnlineDiscussion{ ...data, binding: online_binding(app.path, before) + '.p2', automatic: true }
		window.show_review_tab(mut app)
		app.select_review_section(.revisions)
		assert app.review.entries[0].ai_votes.len == 0
		for _ in 0 .. 2 {
			window.import_online(batch) or { panic(err) }
			assert app.source == before
			assert app.review.entries[0].ai_votes.len == 2
			assert app.review.entries[0].divided()
		}
		_, saved := native_read(app.path) or { panic(err) }
		assert saved.text == before && saved.entries == app.review.entries
		assert revision_choices(before, app.batch_candidates())[0].divided
		println('D3 native review sync passed')
		ui.refresh()
	}

	fn run_macos_ui_test() {
		if os.getenv('VMD_TEST_CASE') in ['document-data','parameter-template','template-designer','source-fill'] {
			after_native_test(fn () { data_test_step(0) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'online-opinions' {
			after_native_test(check_online_opinions)
			return
		}
		if os.getenv('VMD_TEST_CASE') in ['composite-render','bound-render','interactive-render','series-render','series-data'] {
			after_native_test(check_composite_render)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'native-behavior' {
			after_native_test(fn () { native_behavior_step(0) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'window-drop' {
			after_native_test(fn () { check_window_drop(0) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'tab-drop' {
			after_native_test(fn () { check_tab_drop(0,0) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'text-drop' {
			after_native_test(fn () { check_text_drop(0,0) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'selection-switch' {
			after_native_test(fn () { selection_switch(0, -1) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'multi-click' {
			after_native_test(fn () { multi_click_step(0) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'editor-polish' {
			after_native_test(check_editor_polish)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'format-conversion' {
            after_native_test(check_format_conversion)
            return
        }
        if os.getenv('VMD_TEST_CASE') == 'object-inspector' {
			after_native_test(check_object_inspector)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'image-wrap' {
			after_native_test(check_native_image_wrap)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'image-layout' {
			after_native_test(check_native_image_layout)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'read-only-editor' {
			after_native_test(check_native_read_only)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'footer-modes' {
			after_native_test(check_native_footer_modes)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'read-only-save-close' {
			after_native_test(check_read_only_save_close)
			return
		}
		// Explicit command-only suites for an inactive native window. The
		// normal foreground cases still require an active key window.
		if os.getenv('VMD_TEST_CASE') == 'long-edit-commands' {
			after_native_test(run_long_edit_commands)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'stability-commands' {
			after_native_test(run_stability_commands)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'long-edit' {
			after_native_test(check_long_edit)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'stability' {
			after_native_test(check_stability)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'workbench-batch-undo' {
			after_native_test(check_native_workbench_batch_undo)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'desktop-scripts' {
			after_native_test(check_native_desktop_scripts)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'memory-budget' {
			after_native_test(start_native_memory_test)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'source-tail' {
			C.vmd_test_document_size(ui.native_window_handle(), os.getenv('VMD_TAIL_WIDTH').int(), 700)
			after_native_test(fn () {
				mut app := (unsafe { desktop }).current()
				app.switch_mode(.source)
				after_native_test(fn () { check_source_tail(0, 0, 30) })
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'about' {
			after_native_test(check_native_about)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'language' {
			after_native_test(fn () {
				assert C.vmd_test_select_language(false), 'Could not set the initial language to Simplified Chinese.'
				after_native_test(fn () {
					switch_test_language(true)
				})
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-save' {
			after_native_test(check_native_edit_save)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-chrome' {
			after_native_test(check_native_edit_chrome)
			return
		}
		if os.getenv('VMD_TEST_CASE')=='delivery' {
			after_native_test(check_delivery)
			return
		}
		if os.getenv('VMD_TEST_CASE')=='commands' {
			after_native_test(check_commands)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'header-toolbar' {
			after_native_test(check_header_toolbar)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'document-tabs' {
			after_native_test(check_many_document_tabs)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'dirty-document-tab' {
			after_native_test(check_dirty_document_tab)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'dirty-tab-lifecycle' {
			after_native_test(check_dirty_tab_lifecycle)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'rapid-dirty-tab-history' {
			after_native_test(check_rapid_dirty_tab_history)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'system-pinyin' {
			after_native_test(check_native_pinyin)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'system-pinyin-commands' {
			after_native_test(check_native_pinyin_commands)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'system-pinyin-escape' {
			after_native_test(check_native_pinyin_escape)
			return
		}
		if os.getenv('VMD_TEST_CASE') in ['system-pinyin-app-switch', 'system-pinyin-resume',
			'system-pinyin-replace', 'system-pinyin-passage'] {
			after_native_test(check_native_pinyin_app_switch)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'crowded-dirty-tabs' {
			after_native_test(check_crowded_dirty_tabs)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'tab-close' {
			after_native_test(check_native_tab_close)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'tab-save-close' {
			after_native_test(check_native_tab_save_close)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'tab-save-retry' {
			after_native_test(check_native_tab_save_retry)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'draft-recovery-restore' {
			after_native_test(check_restored_draft_session)
			return
		}
		$if studio_sci ? {
			if os.getenv('VMD_TEST_CASE') == 'studio-scintilla' {
				after_native_test(fn () { check_studio_scintilla(0) })
				return
			}
		}
		if os.getenv('VMD_TEST_CASE') == 'studio-navigation' {
			after_native_test(fn () { test_navigation_step(0) })
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'studio-editing' {
			after_native_test(check_studio_display)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'grid-formula-plugin' {
			after_native_test(check_formula_studio)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-focus' {
			after_native_test(check_table_focus)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-edges' {
			after_native_test(check_native_table_edges)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-auto-fill' {
			after_native_test(check_native_table_auto_fill)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-fill' {
			after_native_test(check_native_table_fill)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-block-drag' {
			after_native_test(check_native_block_drag)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-axis-drag' {
			after_native_test(check_native_axis_drag)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-context' {
			after_native_test(check_native_table_context)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-range' {
			after_native_test(check_native_table_range)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'inline-format' {
			after_native_test(check_native_inline_format)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-insert-press' {
			after_native_test(check_native_table_insert_press)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-plus-edges' {
			after_native_test(check_native_table_plus)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-rails' {
			after_native_test(check_native_table_rails)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'table-axis' {
			after_native_test(check_native_table_axis)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'quote-selection' {
			after_native_test(check_quote_selection)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-drag-selection' {
			after_native_test(check_edit_drag_selection)
			return
		}
		if os.getenv('VMD_TEST_CASE') in ['long-drag-selection', 'long-drag-edit'] {
			after_native_test(check_long_drag_selection)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'grid' {
			after_native_test(check_grid)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'style-book' {
			after_native_test(check_style_book)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'publishing' {
			after_native_test(check_publishing)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'structure-edit' {
			after_native_test(check_structure_edit)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'professional-edit' {
			after_native_test(check_professional_edit)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'unified-edit' {
			after_native_test(check_unified_edit)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'paged-edit' {
			after_native_test(check_paged_edit)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'paper' {
			after_native_test(check_native_paper)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'wysiwyg' {
			after_native_test(check_wysiwyg)
			return
		}
		if os.getenv('VMD_TEST_CASE') in ['tracked-deletion','paged-review'] {
			after_native_test(check_native_tracked_deletion)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'review-return' {
			after_native_test(check_review_return)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-history' {
			after_native_test(check_native_edit_history)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-row-hit' {
			after_native_test(fn () {
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
				after_native_test(fn () { click_native_edit_row('Second', true) })
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'edit-activation-paint' {
			if os.args.len > 2 && os.args[1] == '-DesktopAppearance' {
				window := unsafe { desktop }
				assert window.preferences.appearance.str() == os.args[2]
				assert window.documents.len == 1 && window.empty.status == .none
			}
			after_native_test(fn () {
			on_action('read-only')
				assert C.vmd_test_mixed_inline_code_alignment(ui.native_window_handle())
				check_native_reader_refresh_paint()
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
				after_native_test(fn () { check_native_activation_paint('Plain row') })
			})
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'inline-code-baseline' {
			after_native_test(fn () {
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'preview')
				mut app := (unsafe { desktop }).current()
				heading := app.preview.headings.filter(it.label == 'Writing your own app.php')[0] or {
					panic('Missing code heading')
				}
				app.jump(heading.range)
				after_native_test(check_native_inline_code_baseline)
			})
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'copy-code' {
			after_native_test(fn () {
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'preview')
				after_native_test(check_native_copy_code)
			})
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'reader-scroll' {
			after_native_test(fn () {
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'preview')
				after_native_test(check_native_reader_scroll)
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') in ['heading-tab', 'indented-code'] {
			after_native_test(check_native_block_keys)
			return
		}

		if os.getenv('VMD_TEST_CASE') == 'block-edit' {
			after_native_test(fn () {
				assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
				after_native_test(fn () { advance_native_block_edit(0, 50) })
			})
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'nested-list' {
			after_native_test(check_native_nested_list)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'move-list' {
			after_native_test(check_native_move_list)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'tree-double-click' {
			after_native_test(check_native_tree_double_click)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'file-tree' {
			after_native_test(check_native_workspace_tree)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'workspace-semantic' {
			after_native_test(check_native_workspace_semantic)
			return
		}
		if os.getenv('VMD_TEST_CASE') == 'workspace-search' {
			after_native_test(check_native_workspace_search)
			return
		}
		run_welcome_open_test()
	}

	fn check_source_tail(step int, previous f64, remaining int) {
		app := (unsafe { desktop }).current()
		id := ui.code_editor_scroll_id(app.editor_id())
		field := native_text_view(app.editor_text_id()) or { panic('Missing Markdown source') }
		scroll := macos.msg_id(field, 'enclosingScrollView')
		visible := macos.msg_rect(scroll, 'documentVisibleRect')
		manager := macos.msg_id(field, 'layoutManager')
		// A gutter refresh can invalidate TextKit's extra fragment until the next paint.
		macos.msg_void1(manager, 'ensureLayoutForTextContainer:', macos.msg_id(field, 'textContainer'))
		last := macos.msg_rect(manager, 'extraLineFragmentRect')
		y := ui.scroll_offset(id)
		assert ui.text(app.editor_text_id()) == app.source && !app.dirty()
		doc := macos.msg_rect(macos.msg_id(scroll, 'documentView'), 'frame')
		cached := app.source_editor_view or { panic('No source view cache') }
		// Wait for the initial text metrics and the UI diff that applies them.
		// Once scrolling starts, check every frame without retries.
		if step == 0 && (!cached.measured || doc.height < last.y + last.height + 8) {
			assert remaining > 0, 'Initial source layout never settled: ${doc.height}, end ${last.y + last.height}'
			after_native_test(fn [remaining] () { check_source_tail(0, 0, remaining - 1) })
			return
		}
		if step > 1 {
			assert cached.measured
			assert y > 5000 && math.abs(y - previous) < 1, 'Source bounced at step ${step} from ${previous} to ${y}'
			assert last.height > 0 && visible.y + visible.height >= last.y + last.height + 8
		}
		if step == 12 {
			println('PASS: Native source reaches the trailing line and remains stationary across gutter refreshes.')
			exit(0)
		}
		if step < 7 { ui.scroll_to_offset(id, 1000000) }
		if step > 0 && step < 10 { ui.refresh() }
		after_native_test(fn [step, y] () { check_source_tail(step + 1, y, 0) })
	}

	fn check_native_about() {
		handle := ui.native_window_handle()
		assert C.vmd_test_select_language(true)
		assert C.vmd_test_click_mode(handle, c'source')
		after_native_test(fn () {
			app := (unsafe { desktop }).current()
			editor := native_text_view(app.editor_text_id()) or { panic('missing Source editor') }
			ui.text_area_set_caret(app.editor_text_id(), 0)
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c'Draft ')
			assert app.dirty()
			assert C.vmd_test_open_about(true)
			after_native_test(fn () {
				window := unsafe { desktop }
				assert window.about_open
				handle := ui.native_window_handle()
				version := 'Version ${vmarkdown.version}'
				date := about_release_date(false)
				assert C.vmd_test_about_contents(handle, version.str, date.str), 'Expected About with ${version} and ${date}.'
				assert C.vmd_test_select_language(false)
				after_native_test(fn () {
					window := unsafe { desktop }
					assert window.about_open && C.vmd_test_open_about(false)
					handle := ui.native_window_handle()
					version := '版本 ${vmarkdown.version}'
					date := about_release_date(true)
					assert C.vmd_test_about_contents(handle, version.str, date.str), 'Expected About with ${version} and ${date}.'
					C.vmd_test_press_text_key(handle, c'\x1b', 53, false)
					after_native_test(fn () {
						window := unsafe { desktop }
						app := window.current()
						assert !window.about_open && app.mode == .source && app.dirty()
						assert app.source == 'Draft Original\n'
						assert ui.text(app.editor_text_id()) == app.source
						println('PASS: Native About menu, branding and copyright in both languages, with unsaved Source restored.')
						exit(0)
					})
				})
			})
		})
	}

	fn check_native_inline_code_baseline() {
		handle := ui.native_window_handle()
		delta := C.vmd_test_baseline_delta(handle, c'Writing your own', c'app.php')
		assert delta <= 1.5, 'Inline code and heading text must share the visible baseline.'
		println('PASS: Native inline code and heading baseline.')
		exit(0)
	}

	fn check_native_copy_code() {
		handle := ui.native_window_handle()
		mut app := (unsafe { desktop }).current()
		assert app.uses_reader_pages()
		assert C.vmd_test_copy_code(handle, c'document:component:code:0:copy', c'first()')
		assert (app.copied_code_block or { -1 }) == 0
		title := app.preview.headings.filter(it.label == 'Second snippet')[0] or { panic('Missing snippet heading') }
		app.jump(title.range)
		after_native_test(fn () {
			handle := ui.native_window_handle()
			mut app := (unsafe { desktop }).current()
			assert app.uses_reader_pages()
			assert C.vmd_test_copy_code(handle, c'document:component:code:1:copy', c'if ready {\n\tsecond()\n}')
			assert (app.copied_code_block or { -1 }) == 1
			assert C.vmd_test_click_mode(handle, c'edit')
			title := app.preview.headings.filter(it.label == 'Second snippet')[0] or { panic('Missing snippet heading in Edit') }
			app.jump(title.range)
			after_native_test(fn () {
				handle := ui.native_window_handle()
				app := (unsafe { desktop }).current()
				assert app.mode == .edit
				assert C.vmd_test_copy_code(handle, c'document:component:code:1:copy', c'if ready {\n\tsecond()\n}')
				assert (app.copied_code_block or { -1 }) == 1
				println('PASS: Native code copy clicks in Read and Edit, including a later page and tab indentation.')
				exit(0)
			})
		})
	}

	fn check_review_return() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_review_return)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		start := app.source.index('server') or { panic('missing review fixture') }
		mut snapshot := window.review_store.load(app.path) or { panic(err) }
		snapshot.entries << ReviewEntry{
			id: 'return-deletion'
			author: 'Reviewer'
			kind: .replacement
			anchor: make_review_anchor(app.source, ui.TextViewRange{start, start + 'server'.len}) or {panic(err)}
		}
		window.review_store.save(app.path, snapshot) or { panic(err) }
		app.review.entries = snapshot.entries
		if os.getenv('VMD_REVIEW_RETURN_TRACKING') == '1' {
			assert window.review_action('review:track')
			window.page_action('paper:toggle') or { panic(err) }
		} else {
			app.switch_mode(.edit)
		}
		delivery_focus(mut app, 'It is')
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			assert ui.focused_text_area_id() == app.visual_id()
			before := app.source
			text_y, strike_y, tint_y, following_y := review_return_layout(mut app)
			C.vmd_test_press_text_key(ui.native_window_handle(), c'\r', 36, false)
			after_native_test(fn [before, text_y, strike_y, tint_y, following_y] () {
				mut app := (unsafe { desktop }).current()
				assert app.visual.pending_lines == 0, 'Return stayed inside the native text field'
				assert app.current_blank() != none
				at := before.index('It is') or { panic('missing fixture paragraph') }
				assert app.source == before[..at] + '\n\n' + before[at..], app.source
				if !app.review.tracking {
					entry := app.review.entries.filter(it.id == 'return-deletion')[0]
					assert entry.anchor.locate(app.source) == none
				}
				new_text_y, new_strike_y, new_tint_y, new_following_y := review_return_layout(mut app)
				shift := new_text_y - text_y
				assert shift > 10 && math.abs(new_strike_y - strike_y - shift) < 1
				assert math.abs(new_tint_y - tint_y - shift) < 1
				assert math.abs(new_following_y - following_y - shift) < 1
				assert os.read_file(app.path) or { panic(err) } == before
				println('PASS: Return moves the paragraph, deletion decoration and following list together.')
				exit(0)
			})
		})
	}

	fn review_return_layout(mut app Desktop) (f64, f64, f64, f64) {
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		text := layout.items.filter(it.kind == .text && it.text.contains('It is'))[0]
		following := layout.items.filter(it.kind == .text && it.text.contains('php-worker'))[0]
		mark := app.review_decorations().filter(it.id == 'return-deletion')
		assert mark.len == 1
		assert layout.document.text[mark[0].range.start..mark[0].range.end] == 'server'
		drawn := draw_review_marks(mark, layout, reader_inset(frame.width),
			ui.text_view_colors(desktop_theme()), desktop_is_dark())
		assert drawn.len == 1
		tint := review_highlights(mark, desktop_is_dark())[0].color
		document := app.document_view(frame, desktop_theme())
		tint_y := review_return_tint_y(document, tint, 0) or { panic('Missing review background') }
		return text.frame.y, drawn[0].frame.y, tint_y, following.frame.y
	}

	fn review_return_tint_y(element ui.Element, color u32, parent_y f64) ?f64 {
		y := parent_y + element.frame.y
		if !element.box.transparent && element.box.bg == color {
			return y
		}
		for child in element.children {
			if tint_y := review_return_tint_y(child, color, y) {
				return tint_y
			}
		}
		return none
	}

	fn check_native_tracked_deletion() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_native_tracked_deletion)
			return
		}
		mut window := unsafe { desktop }
		if os.getenv('VMD_TEST_CASE') == 'paged-review' {
			window.page_action('paper:toggle') or { panic(err) }
			assert window.current().paged
		}
		assert window.review_action('review:track')
		mut app := window.current()
		assert app.review.tracking && app.mode == .edit
		app.set_source_caret('Keep x'.len)
		app.prepare_visual_editor()
		ui.refresh()
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			app.restore_visual_selection()
			assert ui.focused_text_area_id() == app.visual_id()
			C.vmd_test_press_text_key(ui.native_window_handle(), c'\x7f', 51, false)
			after_native_test(fn () {
				mut app := (unsafe { desktop }).current()
				assert app.review.tracking && app.mode == .edit
				assert app.source == 'Keep x.\n'
				assert os.read_file(app.path) or { panic(err) } == 'Keep x.\n'
				entry := app.review.entries[0]
				assert entry.anchor.exact == 'x' && entry.replacement == '' && entry.state == .pending
				assert app.source_caret() == 'Keep '.len
				editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
				assert C.vmd_test_has_struck_text(editor, c'x', review_deletion_accent(desktop_is_dark()))
				C.vmd_test_press_text_key(ui.native_window_handle(), c'\x7f', 51, false)
				after_native_test(fn () {
					app := (unsafe { desktop }).current()
					assert app.review.entries[0].anchor.exact == ' x'
					assert app.source == 'Keep x.\n' && app.source_caret() == 'Keep'.len
					editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
					assert C.vmd_test_has_struck_text(editor, c'x', review_deletion_accent(desktop_is_dark()))
					C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
					after_native_test(check_native_tracked_deletion_shortcuts)
				})
			})
		})
	}

	fn check_native_tracked_deletion_shortcuts() {
		app := (unsafe { desktop }).current()
		assert app.review.entries[0].anchor.exact == 'x'
		C.vmd_test_press_command_key(ui.native_window_handle(), c'Z', 6, true)
		after_native_test(fn () {
			app := (unsafe { desktop }).current()
			assert app.review.entries[0].anchor.exact == ' x', 'Command-Shift-Z should redo the tracked deletion.'
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			after_native_test(fn () {
				app := (unsafe { desktop }).current()
				assert app.review.entries[0].anchor.exact == 'x'
				C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
				after_native_test(fn () {
					app := (unsafe { desktop }).current()
					assert app.review.entries.len == 0, 'Undoing the last tracked deletion should clear the pending revision.'
					assert app.source == 'Keep x.\n'
					C.vmd_test_press_command_key(ui.native_window_handle(), c'Z', 6, true)
					after_native_test(check_native_tracked_deletion_undo)
				})
			})
		})
	}

	fn check_native_tracked_deletion_undo() {
		mut window := unsafe { desktop }
		mut app := window.current()
		assert app.review.entries[0].anchor.exact == 'x'
		app.set_source_caret('Keep x.'.len)
		app.restore_visual_selection()
		editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
		assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c' New')
		after_native_test(fn () {
			mut window := unsafe { desktop }
			mut app := window.current()
			assert app.review.tracking && app.source == 'Keep x. New\n'
			assert app.source_caret() == 'Keep x. New'.len
			editor := native_text_view(app.visual_id()) or { panic('missing tracked editor') }
			assert C.vmd_test_has_struck_text(editor, c'x', review_deletion_accent(desktop_is_dark()))
			assert !C.vmd_test_has_struck_text(editor, c'New', review_deletion_accent(desktop_is_dark()))
			assert os.read_file(app.path) or { panic(err) } == 'Keep x.\n'
			id := app.review.entries[0].id
			window.perform_review_action(mut app, 'review:accept:${id}') or { panic(err) }
			assert os.read_file(app.path) or { panic(err) } == 'Keep .\n'
			assert app.source == 'Keep . New\n'
			println('PASS: Native tracked deletion stays struck through across Backspace, undo and continued typing until accepted.')
			check_review_experience(mut window,mut app)
			check_review_decisions(mut window,mut app)
			exit(0)
		})
	}

	fn delivery_focus(mut app Desktop, needle string) {
		pos := app.source.index(needle) or { panic(needle) }
		app.set_source_caret(pos)
		app.prepare_visual_editor()
		app.refresh_visual_at_scroll()
		app.restore_visual_selection()
		app.reveal_visual_caret()
	}

	fn check_stability() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_stability)
			return
		}
		run_stability_commands()
	}

	fn run_stability_commands() {
		mut window := unsafe { desktop }
		mut app := window.current()
		saved := app.source
		id := app.id
		on_action('new-tab')
		assert window.current().path == ''
		assert window.document_menus().any(it.items.any(it.id=='review:track' && !it.enabled))
		assert !window.current().review.tracking
		on_action('tab-previous')
		assert window.current().id == id
		for i in 0 .. 4 {
			window.preferences.language = if i%2==0 { .chinese } else { .english }
			window.preferences.appearance = if i<2 { .dark } else { .light }
			apply_window_appearance(window.preferences.appearance)
			window.restore_active()
			assert C.vmd_test_dark_window(ui.native_window_handle()) == (i<2)
			on_action('show-outline')
			assert C.vmd_test_view_command(c'Styles Pane', c'样式窗格')
			assert C.vmd_test_view_command(c'Horizontal Ruler', c'水平标尺')
			assert C.vmd_test_ruler(ui.native_window_handle(), true)
			assert C.vmd_test_clear_controls(ui.native_window_handle())
			assert C.vmd_test_view_command(c'Format', c'格式')
			assert app.sidebar_tab == .properties && app.sidebar_visible
			on_action('review:show')
			assert app.sidebar_tab == .review
			assert C.vmd_test_view_command(c'Horizontal Ruler', c'水平标尺')
			assert C.vmd_test_ruler(ui.native_window_handle(), false)
			assert C.vmd_test_view_command(c'Source',c'源码')
			on_action('toggle-sidebar')
			on_action('toggle-sidebar')
			assert C.vmd_test_view_command(c'Source',c'源码')
			assert C.vmd_test_view_command(c'Read Only',c'只读')
			assert C.vmd_test_view_command(c'Read Only',c'只读')
			assert app.source == saved && !app.dirty()
		}
		delivery_focus(mut app,'稳定性')
		ui.text_area_set_selection(app.visual_id(),0,2)
		assert app.rendered_selection() != none, 'Selection was not set'
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			assert app.rendered_selection() != none, 'Selection was lost after the deferred focus callback'
			before := (unsafe { native_test_timer }).builds
			for _ in 0 .. 40 { app.track_preview_scroll() }
			after_native_test(fn [before] () {
				diff := (unsafe { native_test_timer }).builds - before
				assert diff < 10, 'Repeated stationary scroll caused ${diff} builds'
				mut window := unsafe { desktop }
				app := window.current()
				id := app.id
				assert ui.focused_text_area_id()==app.visual_id()
				ui.text_area_set_caret(app.visual_id(),0)
				editor := native_text_view(app.visual_id()) or {panic('missing field')}
				assert C.vmd_test_mark_text(editor,c'zi')
				for action in ['tab-next','toggle-sidebar','paper:ruler','review:track','new-tab','source'] {
					on_action(action)
					assert window.current().id==id && app.mode==.edit && !app.review.tracking
					assert visual_has_marked_text(),action
				}
				assert C.vmd_test_insert_text(ui.native_window_handle(),editor,c'字')
				after_native_test(fn [id] () {
					window := unsafe { desktop }
					assert window.current().source.starts_with('字稳定性'),window.current().source
					on_action('tab-next')
					assert window.current().id!=id && window.current().source==''
					on_action('tab-previous')
					assert window.current().id==id && window.current().source.starts_with('字稳定性')
					original:=os.read_file(window.current().path) or {panic(err)}
					assert original.starts_with('稳定性')
					println('PASS: Repeated menus, pane changes, ruler, mode loops, stationary scroll, IME protection and unsaved tab isolation.')
					exit(0)
				})
			})
		})
	}

	fn check_delivery() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_delivery)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		window.preferences.language = .chinese
		window.preferences.appearance = .light
		apply_window_appearance(.light)
		window.restore_active()
		assert C.vmd_test_view_command(c'Styles Pane', c'样式窗格')
		assert C.vmd_test_view_command(c'Horizontal Ruler', c'水平标尺')
		assert app.ruler_visible() && app.paged && app.sidebar_tab == .styles
		ui.validate_element_tree(build()) or {panic(err)}
		assert C.vmd_test_ruler(ui.native_window_handle(),true)
		assert C.vmd_test_view_command(c'Horizontal Ruler', c'水平标尺')
		assert C.vmd_test_ruler(ui.native_window_handle(),false)
		assert C.vmd_test_view_command(c'Horizontal Ruler', c'水平标尺')
		assert C.vmd_test_ruler(ui.native_window_handle(),true)
		delivery_focus(mut app,'今年春天')
		assert C.vmd_test_press_search_result(ui.native_window_handle(),c'inspector:show')
		after_native_test(fn () {
			mut window := unsafe { desktop }
			mut app := window.current()
			handle := ui.native_window_handle()
			assert app.sidebar_tab == .properties && app.sidebar_visible
			assert app.properties(true).detail == 'paper:paragraph',app.properties(true).title
			assert C.vmd_test_press_search_result(handle, c'inspector:spacing')
			for _ in 0 .. 2 { assert C.vmd_test_press_search_result(handle,c'inspector:run:paragraph:left:1') }
			assert app.effective_design().left == 12
			assert find_native_view(macos.msg_id(macos.Id(handle), 'contentView'), 'inspector:run:paragraph:leading', false) != none
			mut design := app.effective_design()
			design.leading=1.5
			app.apply_design(StyleCommand{operation:'panel:leading',design:design},true) or {panic(err)}
			assert app.effective_design().leading == 1.5
			assert C.vmd_test_snapshot(handle,(app.path+'.light.png').str)
			editor := native_text_view(app.visual_id()) or {panic('paragraph')}
			ui.text_area_set_caret(app.visual_id(),0)
			assert C.vmd_test_insert_text(handle,editor,c'已确认。')
			after_native_test(fn () {
				mut window := unsafe { desktop }
				mut app := window.current()
				assert app.source.contains('已确认。今年春天'),app.visual_text()
				delivery_focus(mut app,'2 | 800')
				assert app.properties(true).detail=='grid:edit',app.properties(true).title
				assert app.cell_properties(true)[0][1]=='B2',app.cell_properties(true).str()
				editor := native_text_view(app.visual_id()) or {panic('table')}
				ui.text_area_set_selection(app.visual_id(),0,1)
				assert C.vmd_test_insert_text(ui.native_window_handle(),editor,c'3')
				after_native_test(check_delivery_save)
			})
		})
	}

	fn check_delivery_save() {
		mut window := unsafe { desktop }
		mut app := window.current()
		assert app.source.contains('场地 | 3 | 800 | 2400') && app.source.contains('4200'),app.source
		assert run_desktop_edit_history(false)
		assert app.source.contains('3400')
		assert run_desktop_edit_history(true)
		assert app.source.contains('4200')
		delivery_focus(mut app,'4200')
		assert app.cell_properties(true).any(it[1]=='=SUM(D2:D4)'),app.cell_properties(true).str()
		window.preferences.appearance=.dark
		apply_window_appearance(.dark)
		on_action('save')
		assert !app.dirty()
		saved:=app.source
		app.open_document(app.path) or {panic(err)}
		assert app.source==saved && app.source.contains('已确认。')
		window.restore_active()
		app.switch_mode(.edit)
		if !app.paged { window.page_action('paper:toggle') or {panic(err)} }
		assert app.paged
		delivery_focus(mut app,'4200')
		after_native_test(fn () {
			mut window := unsafe { desktop }
			app:=window.current()
			assert C.vmd_test_snapshot(ui.native_window_handle(),(app.path+'.dark.png').str)
			path:=app.path+'.pdf'
			C.vmd_test_delivery(path.str)
			window.page_action('paper:show') or {panic(err)}
			assert os.exists(path)
			println('PASS: Bookshop delivery through inspector, native Chinese typing, budget recalculation, undo/redo, save, reopen and paginated PDF.')
			exit(0)
		})
	}

	fn check_header_toolbar() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_header_toolbar)
			return
		}
		mut window := unsafe { desktop }
		for _ in 0 .. 5 { window.new_tab() }
		check_header_toolbar_layout(0)
	}

	fn check_header_toolbar_layout(stage int) {
		mut window := unsafe { desktop }
		widths := [550.0, 639.0, 640.0, 689.0, 690.0, 739.0, 740.0, 1170.0]
		appearance := if stage < widths.len { ui.ComponentThemeMode.light } else { ui.ComponentThemeMode.dark }
		width := widths[stage % widths.len]
		last := stage == 2 * widths.len - 1
		window.preferences.language = if stage % 2 == 0 { .chinese } else { .english }
		window.preferences.appearance = appearance
		apply_window_appearance(appearance)
		C.vmd_test_document_width(ui.native_window_handle(), width)
		window.restore_active()
		after_native_test(fn [stage, appearance, width, last] () {
			assert math.abs(ui.bounds().width - width) < 1
			assert C.vmd_test_dark_window(ui.native_window_handle()) == (appearance == .dark)
			assert C.vmd_test_document_tool_group(ui.native_window_handle()), '${appearance} header at ${width} points'
			handle := ui.native_window_handle()
			app := (unsafe { desktop }).current()
			assert C.vmd_test_click_studio_button(handle, c'chrome:ai')
			assert app.sidebar_visible && app.sidebar_tab == .agent
			assert C.vmd_test_click_studio_button(handle, c'chrome:review')
			assert app.sidebar_visible && app.sidebar_tab == .review
			assert C.vmd_test_click_studio_button(handle, c'chrome:ai')
			assert app.sidebar_visible && app.sidebar_tab == .agent
			assert C.vmd_test_click_studio_button(handle, c'chrome:ai')
			assert !app.sidebar_visible
			println('PASS: Native toolbar height, corner radius, gaps and hit areas at ${width} points in ${appearance}.')
			if last { exit(0) }
			check_header_toolbar_layout(stage + 1)
		})
	}

	fn check_commands() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_commands)
			return
		}
		mut window:=unsafe{desktop}
		mut app:=window.current()
		window.preferences.language=.chinese
		window.preferences.appearance=.dark
		apply_window_appearance(.dark)
		window.restore_active()
		app.switch_mode(.edit)
		assert C.vmd_test_view_command(c'Styles Pane',c'样式窗格')
		assert app.sidebar_visible && app.sidebar_tab==.styles
		after_native_test(fn(){
			mut window:=unsafe{desktop}
			mut app:=window.current()
			main_window:=ui.native_window_handle()
			assert C.vmd_test_document_tool_group(main_window)
			assert C.vmd_test_clear_controls(main_window)
			assert C.vmd_test_view_command(c'Source',c'源码')
			assert app.mode==.source
			assert C.vmd_test_view_command(c'Styles Pane',c'样式窗格')
			assert !app.sidebar_visible && app.mode==.source
			assert C.vmd_test_view_command(c'Source',c'源码')
			assert app.mode==.edit
			assert C.vmd_test_view_command(c'Read Only',c'只读')
			assert app.read_only
			C.vmd_test_choose_command(0)
			on_action('commands')
			assert app.sidebar_visible && app.sidebar_tab==.styles && app.read_only
			on_action('show-outline')
			on_action('review:show')
			assert C.vmd_test_press_search_result(main_window, c'review:section:comments')
			assert app.sidebar_tab == .review && app.review.section == .comments
			assert C.vmd_test_press_search_result(main_window, c'review:section:marks')
			assert app.review.section == .marks
			assert C.vmd_test_press_search_result(main_window, c'review:section:revisions')
			assert app.review.section == .revisions
			assert C.vmd_test_view_command(c'Styles Pane',c'样式窗格')
			assert C.vmd_test_view_command(c'Read Only',c'只读')
			assert !app.read_only
			after_native_test(fn(){
				mut window:=unsafe{desktop}
				mut app:=window.current()
				main_window:=ui.native_window_handle()
				assert C.vmd_test_clear_controls(main_window)
				assert C.vmd_test_snapshot(main_window,(app.path+'.dark.png').str)
				frame := app.content_frame(ui.bounds())
				layout := app.reader_display_layout(frame)
				original := app.source
				item := layout.items.filter(it.kind == .text && it.text.contains('选'))[0] or {
					panic('Commands.md is missing the Chinese paragraph')
				}
				line := layout.lines[item.line].frame
				assert C.vmd_test_paragraph_menu(main_window, frame.x + reader_inset(frame.width) + item.text_x + 5,
					frame.y + line.y + line.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id)))
				assert app.source == original
				C.vmd_test_choose_command(1)
				on_action('plugin:workbench')
				on_action('plugin:studio')
				assert C.vmd_test_dark_window(C.vmd_studio_window())
				window.preferences.appearance=.light
				apply_window_appearance(.light)
				assert !C.vmd_test_dark_window(C.vmd_studio_window())
				on_action('plugin-studio:close')
				C.vmd_test_choose_command(2)
				on_action('plugin:workbench')
				apply_window_appearance(.system)
				println('PASS: Quick commands, View menu, style panel and footer hit testing, workbench and Studio themes.')
				exit(0)
			})
		})
	}

	fn check_grid() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_grid)
			return
		}
		mut window:=unsafe{desktop}
		mut app:=window.current()
		app.switch_mode(.edit)
		mut src:='| Name | Units | Price | Total |\n| --- | --- | --- | --- |\n| Tea | 10 | 3 | 0 |'
		for i in 0..65 {src+='\n| Item'+i.str()+' | 2 | 4 | 8 |'}
		app.install_object_source(src,2) or {panic(err)}
		after_native_test(fn(){
			mut window:=unsafe{desktop}
			mut app:=window.current()
			frame:=app.content_frame(ui.bounds())
			handles:=app.resize_controls(app.reader_display_layout(frame),reader_inset(frame.width))
			grip:=handles.filter(it.id.contains(':row:'))[1]
			assert C.vmd_test_grip_edge_motion(ui.native_window_handle(),grip.id.str,0,35)
			assert app.source.contains(grid_prefix)
			assert run_desktop_edit_history(false)
			assert !app.source.contains(grid_prefix)
			assert run_desktop_edit_history(true)
			path:=app.path+'.pdf'
			for step in [0,1,2,3] {
				pos:=if step==3 {(app.source.index('3 | 0') or {panic('total')})+4}else{app.source.index('Tea') or {panic('tea')}}
				assert app.focus_table_position(pos)
				C.vmd_test_grid(step,path.str)
				window.grid_action('edit') or {panic(err)}
				if step==1 {assert app.source.contains('Tea · 10')}
				if step==2 {assert app.source.contains('Tea | 10')}
			}
			assert app.source.contains('Tea | 10 | 3 | 30 |')
			C.vmd_test_grid(-1,path.str)
			window.page_action('paper:show') or {panic(err)}
			assert os.exists(path)
			before:=app.source
			window.import_grid(app.path+'.xlsx') or {panic(err)}
			draft:=window.current()
			assert draft.id!=app.id && draft.dirty() && before==app.source
			assert draft.source.contains('产品 | Qty | Total') && draft.source.contains('Tea\\|Cup |  | 42'),draft.source
			assert os.read_file(app.path) or {panic(err)} == 'Keep x.\n'
			println('PASS: Table row drag, undo/redo, merge, split, formulas, repeated PDF headers and XLSX import.')
			exit(0)
		})
	}

	fn check_style_book() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_style_book)
			return
		}
		mut window:=unsafe {desktop}
		mut app:=window.current()
		app.switch_mode(.edit)
		app.install_object_source('Alpha\n\nBeta',2) or {panic(err)}
		window.style_action('show') or {panic(err)}
		after_native_test(fn () {
			mut window:=unsafe {desktop}
			mut app:=window.current()
			assert app.sidebar_visible && app.sidebar_tab==.styles
			window.style_action('apply:7') or {panic(err)}
			assert app.active_design().name=='引文'
			assert C.vmd_test_press_search_result(ui.native_window_handle(), c'style:brush')
			app.set_source_caret(app.source.len-1)
			app.prepare_visual_editor()
			assert app.apply_painter()
			assert app.active_design().left==24 && app.active_design().name==''
			assert run_desktop_edit_history(false)
			assert app.active_design().left==0
			before:=app.source
			C.vmd_test_style_form(3)
			window.style_action('cover') or {panic(err)}
			assert app.source==before
			C.vmd_test_style_form(0)
			window.style_action('templates') or {panic(err)}
			mut draft:=window.current()
			assert draft.id!=app.id && app.source==before && draft.dirty() && draft.paged
			assert (cover_range(draft.source) or {panic(err)}).spec.title=='Native report'
			C.vmd_test_style_form(1)
			window.style_action('edit:0') or {panic(err)}
			window.style_action('theme:2') or {panic(err)}
			book:=(book_range(draft.source) or {panic(err)}).book
			assert book.theme==2 && (book.resolve('引文') or {panic(err)}).size==17
			pdf_path:=app.path+'.styles.pdf'
			C.vmd_test_style_pdf(pdf_path.str)
			window.page_action('paper:show') or {panic(err)}
			assert os.exists(pdf_path)
			broken:=ParagraphDesign{left:600}.comment()+'\n\nWrong'
			draft.install_object_source(broken,broken.len) or {panic(err)}
			C.vmd_test_style_form(2)
			window.style_action('check') or {panic(err)}
			assert format_notes(draft.source)[0].design.left<600
			assert run_desktop_edit_history(false)
			assert draft.source==broken
			assert os.read_file(app.path) or {panic(err)} == 'Keep x.\n'
			println('PASS: Styles pane, painter, template, cover cancellation, inheritance, PDF theme, repair and undo.')
			exit(0)
		})
	}

	fn check_publishing() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_publishing)
			return
		}
		mut window:=unsafe {desktop}
		mut app:=window.current()
		app.switch_mode(.edit)
		path:=app.path+'.pdf'
		source:='# Alpha\n\n## Detail\n\nBody[^x]\n\n'+SectionDesign{}.comment()+'\n\n# Beta\n\nLast'
		app.install_object_source(source,source.len) or {panic(err)}
		assert 'publication' in structure_labels(true)
		C.vmd_test_publication(0,path.str)
		window.structure_action('publication') or {panic(err)}
		window.structure_action('toc') or {panic(err)}
		pos:=app.source.index('Last') or {panic('lost')}
		app.set_source_caret(pos+4)
		app.prepare_visual_editor()
		ui.refresh()
		app.restore_visual_selection()
		C.vmd_test_structure_sheet(true)
		window.structure_action('pageref') or {panic(err)}
		assert app.source.contains(page_link)
		C.vmd_test_publication(1,path.str)
		window.structure_action('fields') or {panic(err)}
		assert app.source.contains(locked_page)
		C.vmd_test_publication(1,path.str)
		window.structure_action('fields') or {panic(err)}
		assert app.source.contains(page_link)
		app.install_object_source(app.source+'\n\n[^x]: Note on first sheet.',0) or {panic(err)}
		window.page_action('paper:toggle') or {panic(err)}
		assert app.sheets.page_label(1)=='iv'
		assert app.sheets.count==2
		C.vmd_test_publication(2,path.str)
		window.page_action('paper:show') or {panic(err)}
		assert os.exists(path)
		println('PASS: Publication fields, page references, field locks, even header, PDF links and nested bookmarks.')
		exit(0)
	}

	fn check_structure_edit() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_structure_edit)
			return
		}
		mut window:=unsafe {desktop}
		mut app:=window.current()
		app.switch_mode(.edit)
		app.sidebar_visible=true
		app.sidebar_tab=.outline
		app.install_object_source('# Alpha\n\nBody\n\n## Child\n\nChild text\n\n# Beta\n\nLast',13) or {panic(err)}
		window.structure_action('on') or {panic(err)}
		window.structure_action('toc') or {panic(err)}
		assert app.source.contains('## 1.1　Child')
		after_native_test(fn () {
			mut window:=unsafe {desktop}
			mut app:=window.current()
			before:=app.source
			assert C.vmd_test_grip_motion(ui.native_window_handle(),c'chapter:0',0,56)
			assert app.source.contains('# 1　Beta') && app.source.contains('[2.1　Child]')
			assert run_desktop_edit_history(false)
			assert app.source==before
			assert run_desktop_edit_history(true)
			for key in ['fig','ref','end','foot'] {
				pos:=app.source.index('Body') or {panic('lost body')}
				app.set_source_caret(pos+4)
				app.prepare_visual_editor()
				ui.refresh()
				app.restore_visual_selection()
				C.vmd_test_structure_sheet(key=='ref')
				window.structure_action(key) or {panic(err)}
			}
			assert app.source.contains('图 1　示例内容')
			assert app.source.contains('尾注 1　示例内容')
			assert app.source.contains('Body[^vmd') && app.source.contains('[1　Beta]')
			assert '#fn-1' in app.preview.anchors
			assert app.preview.anchors.keys().filter(it.starts_with(field_link)).len==5
			window.page_action('paper:toggle') or {panic(err)}
			assert app.paged
			paper:=app.paper_snapshot() or {panic(err)}
			assert paper.doc.text.contains('2.1　Child') && !paper.doc.text.contains(field_prefix)
			assert os.read_file(app.path) or {panic(err)} == 'Keep x.\n'
			println('PASS: Native chapter drag and undo, numbering, contents, captions, references and notes.')
			exit(0)
		})
	}

	fn check_professional_edit() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_professional_edit)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		app.switch_mode(.edit)
		app.install_object_source('Hello中文\n\nNext',5) or {panic(err)}
		window.page_action('paper:ruler') or {panic(err)}
		window.page_action('paper:zoom:150') or {panic(err)}
		after_native_test(fn () {
			mut window := unsafe { desktop }
			mut app := window.current()
			assert app.ruler_visible()
			C.vmd_test_professional_panel(0)
			window.page_action('paper:styles') or {panic(err)}
			assert app.active_design().name=='正文'
			C.vmd_test_professional_panel(3)
			window.page_action('paper:styles') or {panic(err)}
			assert app.active_design().after==8
			after_native_test(fn () {
				mut window := unsafe { desktop }
				mut app := window.current()
				assert C.vmd_test_drag_grip(ui.native_window_handle(),c'ruler:0:left',18)
				assert app.active_design().left==36
				assert run_desktop_edit_history(false)
				assert app.active_design().name=='正文' && app.active_design().left==24
				assert run_desktop_edit_history(true)
				assert app.active_design().left==36
				assert C.vmd_test_drag_grip(ui.native_window_handle(),c'ruler:0:tab:0',15)
				assert app.active_design().tabs==[90.0,160]
				ui.text_area_set_caret(app.visual_id(),5)
				C.vmd_test_press_text_key(ui.native_window_handle(),c'\t',48,false)
				assert app.source.contains('Hello&#9;中文')
				ui.text_area_set_caret(app.visual_id(),6)
				window.page_action('paper:section') or {panic(err)}
				after_native_test(fn () {
					mut window := unsafe { desktop }
					mut app := window.current()
					assert app.sheets.count==2 && app.sheets.sections.len==1
					C.vmd_test_professional_panel(1)
					assert C.vmd_test_margin_events(ui.native_window_handle(),c'visual-position:margin:1:0',false)
					assert section_notes(app.source)[0].design.header=='Section B {page}'
					C.vmd_test_professional_panel(2)
					window.page_action('paper:show') or {panic(err)}
					assert os.read_file(app.path) or {panic(err)} == 'Keep x.\n'
					println('PASS: Professional layout, styles, ruler at 150%, tabs, sections and PDF')
					exit(0)
				})
			})
		})
	}

	fn check_unified_edit() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_unified_edit)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		os.cp(os.join_path(@VMODROOT,'assets','markdocx.png'),os.join_path(os.dir(app.path),'sheet.png')) or { panic(err) }
		app.switch_mode(.edit)
		fixture := 'First\n\n'+page_break_marker+'\n\nTail 中文\n\n| Name | Qty |\n| --- | --- |\n| tea | 3 |\n\n![sheet](sheet.png)\n'
		at := fixture.index('Tail') or { panic('tail') }
		app.install_object_source(fixture,at) or { panic(err) }
		after_native_test(fn [fixture,at] () {
			mut window := unsafe { desktop }
			mut app := window.current()
			ui.text_area_set_selection(app.visual_id(),0,4)
			C.vmd_test_press_command(ui.native_window_handle(), c'4',21)
			assert app.paged && app.sheets.count==2 && app.source==fixture
			assert app.mode==.edit
			r := app.rendered_selection() or { panic('lost native selection') }
			assert app.preview.doc.text[r.start..r.end]=='Tail'
			window.page_action('paper:zoom:150') or {panic(err)}
			assert app.sheets.scale==1.5 && app.sheets.count==2
			assert app.rendered_selection() or {panic('lost zoom selection')} == r
			assert app.table_regions.len==1
			window.page_action('paper:widows') or {panic(err)}
			assert (app.paper_session() or {panic(err)}).allow_orphans
			window.page_action('paper:widows') or {panic(err)}
			window.page_action('paper:zoom:0') or {panic(err)}
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			assert app.selection_actions(frame,desktop_theme())!=none
			assert app.table_regions.len==1
			assert app.table_regions[0].frame.y>app.sheets.origin(1)
			grips := app.resize_controls(layout,reader_inset(frame.width))
			assert grips.any(it.id.contains(':image:') && it.frame.y>app.sheets.origin(1))
			assert grips.any(it.id.contains(':column:') && it.frame.y>app.sheets.origin(1))
			anchor := make_review_anchor(fixture,ui.TextViewRange{start:at,end:at+4}) or {panic(err)}
			app.review.entries << ReviewEntry{id:'sheet-comment',author:'Ada',anchor:anchor,message:'Check Tail'}
			assert app.review_decorations().any(it.range==r)
			app.visual.selection=VisualSelection{anchor:0,end:r.end}
			assert C.vmd_test_view_command(c'Page View',c'分页视图')
			assert !app.paged && app.visual.selection.end==r.end
			assert app.review_decorations().any(it.range==r)
			window.page_action('paper:toggle') or {panic(err)}
			assert app.visual.selection.anchor==0 && app.visual.selection.end==r.end
			app.visual.selection=VisualSelection{}
			app.review.entries.clear()
			ui.refresh()
			app.restore_visual_selection()
			assert C.vmd_test_double_margin(ui.native_window_handle(),c'visual-position:margin:1:0')
			assert app.sheets.options.header=='Report {page}/{pages}'
			assert C.vmd_test_double_margin(ui.native_window_handle(),c'visual-position:margin:1:1')
			assert app.sheets.options.footer=='Report {page}/{pages}'
			assert app.source==fixture
			ui.text_area_set_caret(app.visual_id(),0)
			editor := native_text_view(app.visual_id()) or {panic('missing editor')}
			assert C.vmd_test_insert_text(ui.native_window_handle(),editor,c'Hello ')
			after_native_test(fn [fixture] () {
				mut window := unsafe { desktop }
				mut app := window.current()
				assert app.source.contains('Hello Tail'),app.source
				window.page_action('paper:toggle') or {panic(err)}
				C.vmd_test_press_command(ui.native_window_handle(),c'z',6)
				after_native_test(fn [fixture] () {
					mut window := unsafe { desktop }
					mut app := window.current()
					assert app.source==fixture,app.source
					app.switch_mode(.preview)
					window.page_action('paper:toggle') or {panic(err)}
					assert app.mode==.preview && app.paged
					window.page_action('paper:spread') or {panic(err)}
					assert app.sheets.columns==2 && app.sheets.count==2
					assert app.sheets.origin(0)==app.sheets.origin(1)
					assert app.reader_display_layout(app.content_frame(ui.bounds())).items.any(it.text.contains('Tail') && it.frame.x>app.sheets.width)
					app.switch_mode(.edit)
					assert app.sheets.columns==1
					app.switch_mode(.preview)
					assert app.sheets.columns==2
					app.switch_mode(.source)
					window.page_action('paper:toggle') or {panic(err)}
					assert app.mode==.edit && app.paged && app.source==fixture
					frame := app.content_frame(ui.bounds())
					layout := app.reader_display_layout(frame)
					grips := app.resize_controls(layout,reader_inset(frame.width))
					picture := grips.filter(it.id.contains(':image:'))[0]
					assert C.vmd_test_drag_grip(ui.native_window_handle(),picture.id.str,-40)
					assert app.source.contains('width="'),app.source
					pos := app.source.index('tea | 3') or {panic('table')}
					assert app.focus_table_position(pos)
					ui.refresh()
					app.restore_visual_selection()
					assert window.table_input(false,'甲\t乙')
					assert app.source.contains('甲') && app.source.contains('乙')
					assert os.read_file(app.path) or {panic(err)} == 'Keep x.\n'
					println('PASS: Unified editing, zoom, two-page reading, widow control, page switch, native selection, toolbar, table and image grips, review, header, typing and undo.')
					exit(0)
				})
			})
		})
	}

	fn check_paged_edit() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_paged_edit)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		app.switch_mode(.edit)
		fixture := 'Write across pages with a natural paragraph. '.repeat(160) + 'End\n\n' + page_break_marker + '\n\nTail'
		app.install_object_source(fixture, 0) or { panic(err) }
		after_native_test(fn [fixture] () {
			app := (unsafe { desktop }).current()
			C.vmd_test_paged_edit()
			mut panel_window := unsafe { desktop }
			panel_window.page_action('paper:preview') or { panic(err) }
			assert app.source.starts_with('中文🙂\n\nWrite'), app.source[..50]
			assert app.source.count(page_break_marker) == 1
			assert os.read_file(app.path) or { panic(err) } == 'Keep x.\n'
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			after_native_test(fn [fixture] () {
				app := (unsafe { desktop }).current()
				assert app.source == fixture
				println('PASS: Paged editing, native cross-page drag and keys, IME, manual breaks, inline margins and session undo.')
				exit(0)
			})
		})
	}

	fn check_native_paper() {
		mut window := unsafe { desktop }
		mut app := window.current()
		app.switch_mode(.edit)
		app.install_object_source('AlphaBeta 中文\n\n# Layout\n\n| Name | Qty |\n| --- | ---: |\n| 茶 | 42 |\n\n~~~v\nprintln(123)\n~~~\n', 5) or { panic(err) }
		after_native_test(fn () {
			mut window := unsafe { desktop }
			mut app := window.current()
			ui.text_area_set_caret(app.visual_id(), 5)
			C.vmd_test_press_command(ui.native_window_handle(), c'\r', 36)
			assert app.source.starts_with('Alpha\n\n<!-- pagebreak -->\n\nBeta'), app.source
			path := os.join_path(os.dir(app.path), 'printed.pdf')
			assert !os.exists(path)
			before := app.source
			C.vmd_test_paper(path.str, false)
			C.vmd_test_press_command(ui.native_window_handle(), c'p', 35)
			assert os.exists(path)
			assert app.source == before && app.dirty()
			C.vmd_test_paper(path.str, true)
			window.page_action('paper:show') or { panic(err) }
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			after_native_test(fn () {
				mut window := unsafe { desktop }
				mut app := window.current()
				assert app.source.starts_with('AlphaBeta')
				app.switch_mode(.source)
				after_native_test(fn () {
					mut window := unsafe { desktop }
					mut app := window.current()
					ui.text_area_set_caret(app.editor_text_id(), 5)
					window.page_action('paper:break') or { panic(err) }
					assert ui.text(app.editor_text_id()).starts_with('Alpha\n\n<!-- pagebreak -->\n\nBeta')
					C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
					after_native_test(fn () {
						app := (unsafe { desktop }).current()
						assert ui.text(app.editor_text_id()).starts_with('AlphaBeta')
						println('PASS: Page breaks and undo in Edit and Source, PDFKit pagination, A4, Letter landscape, margins, fields, saved settings, matching PDF and print job.')
						exit(0)
					})
				})
			})
		})
	}

	fn check_wysiwyg() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_wysiwyg)
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		if app.paged { window.page_action('paper:toggle') or { panic(err) } }
		window.directory.shown = false
		C.vmd_test_document_size(ui.native_window_handle(), 1060, 790)
		assert !os.exists(os.join_path(os.dir(app.path), "cat.png"))
		os.cp(os.join_path(@VMODROOT, 'assets', 'markdocx.png'), os.join_path(os.dir(app.path), 'cat.png')) or { panic(err) }
		app.switch_mode(.edit)
		fixture := 'Keep \$x\$.\n\n![cat](cat.png)\n\n~~~v\nprintln(0)\n~~~\n\n| A | B |\n| --- | --- |\n| x | y |\n'
		app.install_object_source(fixture, 0) or { panic(err) }
		after_native_test(fn [fixture] () { edit_wysiwyg_objects(fixture, 0) })
	}

	fn edit_wysiwyg_objects(fixture string, step int) {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [fixture, step] () { edit_wysiwyg_objects(fixture, step) })
			return
		}
		mut window := unsafe { desktop }
		mut app := window.current()
		mode := [3, 0, 1, 2][step]
		C.vmd_test_edit_object(mode)
		if mode == 1 {
			layout := app.reader_display_layout(app.content_frame(ui.bounds()))
			images := layout.items.filter(it.kind == .image)
			assert images.len == 1 && images[0].path.ends_with('cat.png')
			r := images[0].frame
			point := rail_view_point(app, ui.rect(reader_inset(app.content_frame(ui.bounds()).width) + r.x, r.y, 24, 24))
			C.vmd_test_hover_document_point(handle, point.x, point.y)
			ui.refresh()
			click_studio_button(image_control_id(images[0]))
		} else {
			window.edit_local_object('object:edit') or { panic(err) }
		}
		if mode == 3 {
			assert app.source == fixture
		}
		if step < 3 {
			after_native_test(fn [fixture, step] () { edit_wysiwyg_objects(fixture, step + 1) })
			return
		}
		assert app.source.contains('Keep \$y+1\$.')
		assert app.source.contains('<center><img src="cat.png" alt="cat" width="280" height="280"></center>'), app.source
		assert app.source.contains('~~~v\nprintln(42)\n~~~')
		after_native_test(finish_wysiwyg_objects)
	}

	fn finish_wysiwyg_objects() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(finish_wysiwyg_objects)
			return
		}
		C.vmd_test_press_command(handle, c'z', 6)
		after_native_test(fn () {
			mut window := unsafe { desktop }
			mut app := window.current()
			assert app.source.contains('println(0)') && app.source.contains('width="280"')
			frame := app.content_frame(ui.bounds())
			layout := app.reader_display_layout(frame)
			for item in layout.items {
				if item.text.starts_with('Keep') {
					handle_document_drop(ui.DropEvent{ x: frame.x + reader_inset(frame.width) + item.text_x, y: frame.y + item.frame.y + 3, text: '中文🙂' })
					break
				}
			}
			assert app.source.starts_with('中文🙂Keep'), app.source
			ui.text_area_set_selection(app.visual_id(), 0, 4)
			app.switch_mode(.preview)
			range := app.rendered_selection() or { panic('missing read selection') }
			assert app.preview.doc.text[range.start..range.end] == '中文🙂'
			app.switch_mode(.source)
			after_native_test(check_wysiwyg_source)
		})
	}

	fn check_wysiwyg_source() {
		mut window := unsafe { desktop }
		mut app := window.current()
		app.capture_view()
		a, b := app.editor_selection.ordered()
		assert a == 0 && b == 3, app.editor_selection.str()
		app.switch_mode(.edit)
		after_native_test(check_wysiwyg_table)
	}

	fn check_wysiwyg_table() {
		mut window := unsafe { desktop }
		mut app := window.current()
		range := app.rendered_selection() or { panic('missing edit selection') }
		assert app.preview.doc.text[range.start..range.end] == '中文🙂'
		rtf := unsafe { cstring_to_vstring(C.vmd_test_rtf_content()) }
		markdown := paste_html(rtf) or { panic(rtf) }
		assert app.insert_clipboard(markdown)
		assert app.source.starts_with('Plain **Bold** textKeep'), app.source
		frame := app.content_frame(ui.bounds())
		mut handles := app.resize_controls(app.reader_display_layout(frame), reader_inset(frame.width))
		picture := handles.filter(it.id.contains('object:image:'))
		assert picture.len == 1
		before := app.source
		on_action('pointer:down:' + picture[0].id + ':100:100')
		on_action('pointer:drag:' + picture[0].id + ':135:100')
		assert (app.object_drag or { panic('missing drag') }).target == 315
		assert app.source == before
		assert handle_review_shortcut(27)
		assert app.object_drag == none && app.source == before
		assert C.vmd_test_drag_grip(ui.native_window_handle(), picture[0].id.str, -64)
		assert app.source.contains('width="216"'), app.source
		handles = app.resize_controls(app.reader_display_layout(frame), reader_inset(frame.width))
		columns := handles.filter(it.id.contains(':column:'))
		assert columns.len == 2, handles.str()
		point := rail_view_point(app, columns[0].frame)
		C.vmd_test_hover_document_point(ui.native_window_handle(), point.x, point.y)
		ui.refresh()
		assert C.vmd_test_grip_motion(ui.native_window_handle(), columns[0].id.str, 88, 0)
		assert app.source.contains('--------'), app.source
		println('PASS: Native image and column drags, Escape, local math preview and RTF paste.')
		pos := app.source.index('x | y') or { panic('cell') }
		assert app.focus_table_position(pos)
		ui.refresh()
		app.restore_visual_selection()
		after_native_test(fn () {
			mut window := unsafe { desktop }
			mut app := window.current()
			assert window.table_input(false, '甲\t乙')
			assert app.source.contains('| 甲 | 乙 |')
			assert window.table_input(false, '')
			assert app.visual_text() == '乙'
			assert window.table_input(false, '')
			assert app.current_blank() != none
			println('PASS: Local object editing, cancel, undo, Unicode drop, table paste and Tab.')
			exit(0)
		})
	}

	fn check_review_experience(mut window DesktopWindow,mut app Desktop) {
		store := window.review_store
		mut snapshot := store.load(app.path) or { panic(err) }
		anchor := make_review_anchor(app.original.text,ui.TextViewRange{start:0,end:4}) or {panic(err)}
		snapshot.entries << ReviewEntry{id:'talk',author:'Ada',anchor:anchor,message:'Check this'}
		store.save(app.path,snapshot) or {panic(err)}
		window.load_review_entries(mut app) or {panic(err)}
		app.select_review_section(.comments)
		C.vmd_test_card_press(ui.native_window_handle())
		assert app.review.target != none && app.review.selected_id == 'talk'
		click_studio_button('review:next')
		assert app.review.selected_id == 'talk'
		click_studio_button('review:reply:talk')
		input := app.review_draft_input_id()
		ui.set_text(input,'已核对 🙂')
		assert window.review_action(input)
		click_studio_button('review:draft:post')
		assert app.review.entries.last().replies.len == 1
		click_studio_button('review:resolve:talk')
		assert app.review.entries.last().resolved_by != '' && !app.review_decorations().any(it.id=='talk')
		click_studio_button('review:expand:talk')
		assert app.review.expanded=='talk'
		click_studio_button('review:reopen:talk')
		assert app.review.entries.last().resolved_by == '' && app.review.entries.last().replies[0].text=='已核对 🙂'
		app.review.filter=.done
		app.review.author_filter='Bob'
		app.select_review_section(.revisions)
		app.switch_mode(.preview)
		frame := app.content_frame(ui.bounds())
		layout := app.reader_display_layout(frame)
		item := layout.items.filter(it.kind == .text && it.text.contains('Keep'))[0]
		line := layout.lines[item.line].frame
		C.vmd_test_click_document_point(ui.native_window_handle(),frame.x+reader_inset(frame.width)+item.text_x+5,
			frame.y+line.y+line.height/2-ui.scroll_offset(ui.text_view_scroll_id(preview_id)))
		app.switch_mode(.edit)
		assert app.review.section==.comments && app.review_rows().len==1
		before := store.load(app.path) or {panic(err)}
		assert window.review_action('review:simple')
		assert app.review_decorations().any(it.id=='talk' && it.simple)
		C.vmd_test_review_proof()
		window.review_options(mut app,'review:final') or {panic(err)}
		assert window.review_action('review:all')
		after := store.load(app.path) or {panic(err)}
		assert before.token==after.token && app.review.tracking && !app.review.simple
		assert os.read_file(app.path) or {panic(err)} == 'Keep .\n'
		assert app.source=='Keep . New\n'
		println('PASS: Review sidebar navigation, reply, resolve, reopen, reverse lookup and read-only original/final preview.')
	}

	fn check_review_decisions(mut window DesktopWindow,mut app Desktop) {
		store:=window.review_store
		mut snap:=store.load(app.path) or {panic(err)}
		for i,word in ['Keep','.','Gone'] {
			base:=if i==2{'Gone'}else{app.original.text}
			at:=base.index(word) or {panic('missing fixture')}
			anchor:=make_review_anchor(base,ui.TextViewRange{start:at,end:at+word.len}) or {panic(err)}
			snap.entries<<ReviewEntry{id:'edit'+i.str(),kind:.replacement,author:'Dora',anchor:anchor,replacement:['保留🙂','！','恢复'][i]}
		}
		store.save(app.path,snap) or {panic(err)}
		window.load_review_entries(mut app) or {panic(err)}
		app.review.author_filter='Dora'
		app.select_review_section(.revisions)
		initial:=store.load(app.path) or {panic(err)}
		C.vmd_test_decisions(0)
		click_studio_button('review:batch')
		assert (store.load(app.path) or {panic(err)}).token==initial.token
		C.vmd_test_decisions(1)
		click_studio_button('review:batch')
		assert app.original.text=='保留🙂 ！\n'
		assert app.review.entries.filter(it.id=='talk')[0].anchor.exact=='保留🙂'
		assert app.review.entries.filter(it.id=='talk')[0].replies.len==1
		assert app.batch_candidates().len==1 && app.review.entries.any(it.author!='Dora' && it.kind==.replacement && it.state==.pending)
		click_studio_button('review:undo-decision')
		assert app.original.text=='Keep .\n' && app.review.entries==initial.entries
		click_studio_button('review:redo-decision')
		assert app.original.text=='保留🙂 ！\n'
		click_studio_button('review:undo-decision')
		C.vmd_test_decisions(2)
		click_studio_button('review:batch')
		assert app.batch_candidates().len==0 && app.review.decisions.redo.len==0
		assert os.read_file(app.path) or {panic(err)} == 'Keep .\n'
		click_studio_button('review:undo-decision')
		assert app.review.entries==initial.entries
		app.switch_mode(.source)
		app.set_source_selection(0,4)
		app.apply_editor_selection()
		C.vmd_test_decisions(3)
		click_studio_button('review:reanchor:edit2')
		assert app.review.entries.last().anchor.exact=='Keep'
		assert app.review.entries.last().state==.pending
		click_studio_button('review:undo-decision')
		assert app.review.entries==initial.entries
		click_studio_button('review:redo-decision')
		assert app.review.entries.last().anchor.exact=='Keep'
		assert os.read_file(app.path) or {panic(err)} == 'Keep .\n'
		println('PASS: Author-filtered batch preview, cancellation, accept, reject, undo, redo, history branching and manual relocation.')
	}

	fn check_native_reader_refresh_paint() {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text.trim_space() == 'Mixed')[0] or {
			panic('Missing mixed paragraph')
		}
		line := layout.lines[item.line].frame
		handle := ui.native_window_handle()
		inset := frame.x + reader_inset(frame.width)
		assert C.vmd_test_activation_pixel_changes(handle, c'Read Only', true,
			inset + line.x, frame.y + line.y, line.width, line.height) == 0
		for _ in 0 .. 3 {
			ui.refresh()
			assert C.vmd_test_activation_pixel_changes(handle, c'Read Only', false, 0, 0, 0, 0) == 0
		}
	}

	fn check_native_activation_paint(text string) {
		// The first click on an inactive window can be consumed by activation.
		// Wait before measuring and sending the one click under test.
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(fn [text] () { check_native_activation_paint(text) })
			return
		}
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text.trim_space() == text)[0] or {
			panic('Missing fixture run ${text}')
		}
		if text == 'Wrap target' {
			index := visual_navigation_block(app.preview.visual_blocks, item) or { panic('Missing wrapped block') }
			assert layout.lines[item.line].rendered_start > app.preview.visual_blocks[index].range.start
		}
		line := layout.lines[item.line]
		handle := ui.native_window_handle()
		scroll_id := ui.text_view_scroll_id(preview_id)
		scroll := ui.scroll_offset(scroll_id)
		if line.frame.y < scroll || line.frame.y + line.frame.height > scroll + frame.height {
			ui.scroll_to_rect(scroll_id, item.text_x, line.frame.y, item.advance, line.frame.height)
			assert ui.scroll_offset(scroll_id) != scroll, 'Could not reveal ${text} before taking a snapshot'
			after_native_test(fn [text] () { check_native_activation_paint(text) })
			return
		}
		inset := frame.x + reader_inset(frame.width)
		y := frame.y + line.frame.y - scroll
		assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), true,
			inset + line.frame.x - 4, y, line.frame.width + 8, line.frame.height) == 0
		x := inset + item.text_x + item.advance / 2
		C.vmd_test_click_document_point(handle, x, y + line.frame.height / 2)
		assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), false, 0, 0, 0, 0) == 0
		after_native_test(fn [text, scroll, line] () {
			app := (unsafe { desktop }).current()
			assert app.visual_text().contains(text), text
			assert ui.focused_text_area_id() == app.visual_id(), text
			assert ui.scroll_offset(ui.text_view_scroll_id(preview_id)) == scroll
			assert C.vmd_test_activation_pixel_changes(ui.native_window_handle(), &char(text.str), false, 0, 0, 0, 0) == 0
			if text == 'Mixed' {
				assert C.vmd_test_mixed_inline_code_alignment(ui.native_window_handle())
				glyph := app.visual.metrics.glyphs.filter(it.start == 'Mixed '.len)[0] or {
					panic('Missing inline code insertion position')
				}
				row := app.visual.metrics.caret_rows[glyph.row]
				editor := native_text_view(app.visual_id()) or { panic('missing visual editor') }
				x := glyph.left + 0.25
				y := row.top + row.height / 2
				index := u64(glyph.start)
				assert C.vmd_test_click_rendered_glyph(editor, x, y, index)
				after_native_test(fn [x, y, index] () {
					current := (unsafe { desktop }).current()
					view := native_text_view(current.visual_id()) or { panic('missing visual editor') }
					assert C.vmd_test_check_rendered_glyph(view, x, y, index)
					check_native_activation_paint('混合中文 workflow 保持文字对齐。')
				})
				return
			}
			if text in ['Plain row', 'Wrap target'] {
				editor := native_text_view(app.visual_id()) or { panic('missing visual editor') }
				baseline := line.baseline - macos.msg_rect(editor, 'frame').y
				assert C.vmd_test_selection_center(editor, &char(text.str), baseline) <= 1.0
			}
			next := match text {
				'Plain row' { 'First' }
				'First' { 'Plain baseline workflow.' }
				'Plain baseline workflow.' { 'Mixed' }
				'混合中文 workflow 保持文字对齐。' { 'Heading freeze' }
				'Heading freeze' { 'Wrap target' }
				else { '' }
			}
			if next != '' {
				after_native_test(fn [next] () { check_native_activation_paint(next) })
				return
			}
			println('PASS: Rendered blocks keep their glyphs during activation.')
			println('PASS: Selection paint centers on both plain and wrapped text.')
			after_native_test(fn () { check_native_idle_paint(0) })
		})
	}

	fn check_native_idle_paint(index int) {
		rows := ['Plain row', 'Mixed', 'Heading freeze', 'Wrap target', 'return code_idle_probe',
			'List refresh', 'Quote refresh', 'Body cell']
		text := rows[index]
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text.trim_space() == text)[0] or {
			panic('Missing fixture run ${text}')
		}
		line := layout.lines[item.line].frame
		block_index := visual_navigation_block(app.preview.visual_blocks, item) or {
			panic('Missing editable block for ${text}')
		}
		block := app.preview.visual_blocks[block_index]
		app.set_source_caret(block.source_position_after_boundary(item.rendered_start))
		app.visual.active = block_index
		app.refresh_visual_at_scroll()
		scroll_id := ui.text_view_scroll_id(preview_id)
		ui.scroll_to_rect(scroll_id, item.text_x, line.y, item.advance, line.height)
		app.restore_visual_selection()
		after_native_test(fn [index, rows, text, frame, line, scroll_id] () {
			app := (unsafe { desktop }).current()
			assert app.visual_text().contains(text), text
			assert ui.focused_text_area_id() == app.visual_id(), text
			handle := ui.native_window_handle()
			x := frame.x + reader_inset(frame.width) + line.x
			y := frame.y + line.y - ui.scroll_offset(scroll_id)
			assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), true,
				x, y, line.width, line.height) == 0
			// Sample before the asynchronous editor bind. A redraw must not
			// briefly hide the glyphs held by the active editor.
			for _ in 0 .. 3 {
				ui.refresh()
				assert C.vmd_test_activation_pixel_changes(handle, &char(text.str), false,
					0, 0, 0, 0) == 0
			}
			if index + 1 < rows.len {
				after_native_test(fn [index] () { check_native_idle_paint(index + 1) })
				return
			}
			println('PASS: Paragraphs, headings, lists, quotes, tables and fenced code stay visible during editor refreshes.')
			exit(0)
		})
	}

	fn click_native_edit_row(text string, right bool) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		layout := app.preview_layout(frame.width)
		item := layout.items.filter(it.kind == .text && it.text == text)[0] or {
			panic('Missing test row ${text}')
		}
		line := layout.lines[item.line].frame
		x := if right { frame.x + frame.width - 30 } else { frame.x + 12 }
		y := frame.y + line.y + line.height / 2 - ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		C.vmd_test_click_document_point(ui.native_window_handle(), x, y)
		after_native_test(fn [text, right] () {
			app := (unsafe { desktop }).current()
			assert app.visual_text() == text, 'Clicking beside the text should activate ${text}.'
			assert ui.focused_text_area_id() == app.visual_id()
			start := app.source.index(text) or { panic('Missing fixture text') }
			caret := if right { text.len } else { 0 }
			assert app.source_caret() == start + caret
			assert desktop_text_selection(app.visual_id(), text) == ui.TextSelection{caret, caret}
			if right {
				click_native_edit_row('Third', false)
				return
			}
			println('PASS: Native Edit places the caret at either end when clicking beside text on an inactive row.')
			exit(0)
		})
	}

	fn check_native_desktop_scripts() {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(check_native_desktop_scripts)
			return
		}
		mut window := unsafe { desktop }
		assert window.workspace_menu_items().any(it.id == 'import-web' && it.enabled)
		assert !window.workspace_menu_items().any(it.id == 'import-web-browser')
		long_url := native_web_import_long_url()
		C.vmd_test_schedule_web_import_input(ui.native_window_handle(), long_url.str)
		web_import_prompt(check_native_web_import_url)
	}

	fn native_web_import_long_url() string {
		return 'https://example.org/article?token=' + 'a%2Fbc-123_'.repeat(250) + '&lang=zh#end'
	}

	fn check_native_web_import_url(raw &char) {
		assert raw != unsafe { nil }, 'Return did not submit the URL dialog.'
		assert unsafe { cstring_to_vstring(raw) } == native_web_import_long_url(),
			'Expected to type immediately and submit the exact URL.'
		assert C.vmd_test_long_web_import_scrolls()
		println('PASS: The native URL field accepts the first keystroke on open, can be refocused by clicking, and submits long URLs byte for byte.')
		// Let AppKit finish returning the sheet's keyboard and mouse routing to
		// the parent window before the next test sends native input.
		C.vmd_test_after(0.35, check_native_desktop_plugins)
	}

	fn check_native_desktop_plugins() {
		mut window := unsafe { desktop }
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		examples := os.join_path(os.dir(os.dir(os.executable())), 'Resources', 'plugins')
		install_desktop_plugin(os.join_path(examples, '生成目录.js')) or { panic(err) }
		fixture_dir := os.getenv_opt('VMD_TEST_PLUGINS') or { panic('A test plugin directory is required.') }
		renamed_script := os.join_path(os.dir(fixture_dir), 'renamed-link-tool.ts')
		os.cp(os.join_path(examples, '链接工具.ts'), renamed_script) or { panic(err) }
		install_desktop_plugin(renamed_script) or { panic(err) }
		assert os.is_file(os.join_path(fixture_dir, 'app.markdocx.links.ts'))
		legacy_path := os.join_path(fixture_dir, 'legacy-fixture.js')
		os.write_file(legacy_path, 'function run() { return { start: 0, end: 0, text: "Unexpected edit" }; }') or { panic(err) }
		window.local_plugins = desktop_plugin_files()
		window.install_menus()
		original := window.current().source
		assert !C.vmd_test_run_plugin(c'legacy-fixture')
		assert window.local_plugins.len == 2
		items := window.plugin_menu_items()
		links := items.filter(it.title == '链接工具')
		assert links.len == 1
		assert links[0].items.map(it.id) == [
			'plugin:run:app.markdocx.links:count',
			'plugin:run:app.markdocx.links:organize',
		]
		check_native_declared_plugin(original)
	}

	fn check_native_declared_plugin(original string) {
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		assert C.vmd_test_run_plugin(c'生成目录')
		wait_for_toc(original)
	}

	fn wait_for_toc(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_toc(original)
				return
			}
			app := window.current()
			assert app.source.ends_with(original), app.status_text()
			assert app.source.contains('- [中文目录](#%E4%B8%AD%E6%96%87%E7%9B%AE%E5%BD%95)')
			assert app.source.contains('  - [Details](#details)')
			assert app.source.contains('  - [Details](#details-1)')
			assert !app.source.contains('[Not a heading]')
			assert app.mode == .edit && app.dirty() && app.visual.history.undo.len == 1
			assert '#details-1' in app.preview.doc.links
			window.navigate_url('#details-1')
			assert app.source_caret() == app.preview.headings.last().source_offset
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert app.source == original && !app.dirty()
			assert app.visual.history.undo.len == 0
			println('PASS: Installed JavaScript plugin generated links from the Markdown AST and one native Command-Z restored the document.')
			assert C.vmd_test_run_plugin(c'统计链接')
			wait_for_link_count(original)
		})
	}

	fn wait_for_link_count(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_link_count(original)
				return
			}
			app := window.current()
			assert app.source == original && !app.dirty() && app.visual.history.undo.len == 0
			assert app.status == .plugin_message && app.status_detail == '链接数：2', app.status_text()
			assert C.vmd_test_run_plugin(c'整理链接')
			wait_for_link_organization(original)
		})
	}

	fn wait_for_link_organization(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_link_organization(original)
				return
			}
			app := window.current()
			expected := original.replace('[中文   链接]', '[中文 链接]').replace('[Second   link]', '[Second link]')
			assert app.status == .plugin_message && app.status_detail == '已整理链接：2', app.status_text()
			assert app.source == expected && app.dirty() && app.visual.history.undo.len == 1
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert app.source == original && !app.dirty() && app.visual.history.undo.len == 0
			println('PASS: One installed TypeScript plugin counted links and normalized two labels in one edit, restored by one Command-Z.')
			second := os.getenv('VMD_TEST_PLUGIN_SECOND_FILE')
			window.open_tab(second) or { panic(err) }
			window.restore_active()
			assert window.current().mode == .edit
			assert C.vmd_test_run_plugin(c'统计链接')
			wait_for_second_file_link_count(original)
		})
	}

	fn wait_for_second_file_link_count(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_second_file_link_count(original)
				return
			}
			app := window.current()
			assert app.mode == .edit && !app.dirty()
			assert app.status == .plugin_message && app.status_detail == '链接数：1', app.status_text()
			assert C.vmd_test_run_plugin(c'整理链接')
			wait_for_second_file_organization(original, app.source)
		})
	}

	fn wait_for_second_file_organization(original string, second string) {
		after_native_test(fn [original, second] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_second_file_organization(original, second)
				return
			}
			app := window.current()
			assert app.mode == .edit && app.source == second.replace('One   link', 'One link')
			assert app.visual.history.undo.len == 1 && window.documents[0].source == original
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert app.source == second && !app.dirty()
			window.activate_tab(0)
			assert window.current().source == original
			println('PASS: Both installed commands work in a newly opened Read tab. One Command-Z restores only that file.')
			begin_native_workbench_batch(original, second)
		})
	}

	fn check_native_workbench_batch_undo() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_workbench_batch_undo)
			return
		}
		mut window := unsafe { desktop }
		original := window.current().source
		path := os.getenv('VMD_TEST_PLUGIN_SECOND_FILE')
		window.open_tab(path) or { panic(err) }
		window.restore_active()
		second := window.current().source
		window.activate_tab(0)
		after_native_test(fn [original, second] () { begin_native_workbench_batch(original, second) })
	}

	fn begin_native_workbench_batch(original string, second string) {
		C.vmd_test_workbench(0)
		assert C.vmd_test_run_plugin(tr(.macro_workbench).str)
		shelf, _ := read_shelf(shelf_path()) or { panic(err) }
		assert shelf.favorites == ['builtin.demote']
		C.vmd_test_workbench(1)
		assert C.vmd_test_run_plugin(tr(.macro_workbench).str)
		wait_for_workbench(original, second, false)
	}

	fn wait_for_workbench(original string, second string, applied bool) {
		after_native_test(fn [original, second, applied] () {
			mut window := unsafe { desktop }
			handle := ui.native_window_handle()
			if window.script_busy || C.vmd_test_in_modal() || !C.vmd_test_window_ready(handle) {
				wait_for_workbench(original, second, applied)
				return
			}
			assert window.active == 0
			if !applied {
				assert window.current().source == original && window.documents[1].source == second
				C.vmd_test_workbench(5)
				assert C.vmd_test_run_plugin(tr(.macro_workbench).str)
				wait_for_workbench(original, second, true)
				return
			}
			assert window.current().source.starts_with('## 中文目录')
			assert window.documents[1].source.starts_with('## Second')
			assert window.documents.all(it.visual.history.undo.len == 1)
			assert os.read_file(window.documents[0].path) or { panic(err) } == original
			assert os.read_file(window.documents[1].path) or { panic(err) } == second
			second_edited := window.documents[1].source
			assert desktop_edit_history_state(false) == 1, 'The first tab has no available undo action.'
			C.vmd_test_press_command(handle, c'z', 6)
			assert window.current().source == original && !window.current().dirty(), 'Command-Z did not restore the first tab.'
			assert window.current().visual.history.undo.len == 0
			assert window.documents[1].source == second_edited && window.documents[1].dirty()
			assert window.documents[1].visual.history.undo.len == 1
			window.activate_tab(1)
			// Let AppKit route the next keyboard event to the newly active editor.
			after_native_test(fn [original, second] () { undo_second_workbench_tab(original, second) })
		})
	}

	fn undo_second_workbench_tab(original string, second string) {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [original, second] () { undo_second_workbench_tab(original, second) })
			return
		}
		mut window := unsafe { desktop }
		assert window.active == 1 && desktop_edit_history_state(false) == 1
		C.vmd_test_press_command(handle, c'z', 6)
		assert window.current().source == second && !window.current().dirty()
		assert window.current().visual.history.undo.len == 0 && window.documents[0].source == original
		assert os.read_file(window.current().path) or { panic(err) } == second
		window.activate_tab(0)
		println('PASS: Workbench favorites, canceled preview, batch edits, one Command-Z per tab, and both files unchanged on disk.')
		if os.getenv('VMD_TEST_CASE') == 'workbench-batch-undo' {
			exit(0)
		}
		check_native_plugin_studio(original)
	}

	fn capture_studio_snapshot(name string) {
		if folder := os.getenv_opt('VMD_TEST_STUDIO_SNAPSHOTS') {
			path := os.join_path(folder, name + '.png')
			assert C.vmd_test_snapshot(active_native_window(), path.str), path
		}
	}

	fn click_studio_button(action string) {
		mut handle := active_native_window()
		if !C.vmd_test_app_active() {
			window := unsafe { desktop }
			if window.plugin_studio.open {
				handle = C.vmd_studio_window()
			}
			C.vmd_test_window_ready(handle)
		}
		assert C.vmd_test_click_studio_button(handle, action.str), action
	}

	fn check_native_plugin_studio(original string) {
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			after_native_test(fn [original] () { check_native_plugin_studio(original) })
			return
		}
		assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
		after_native_test(fn [original] () { check_studio_tabs(original) })
	}

	fn check_studio_tabs(original string) {
		window := unsafe { desktop }
		assert window.plugin_studio.open
		if !C.vmd_test_app_active() {
			C.vmd_test_window_ready(C.vmd_studio_window())
			after_native_test(fn [original] () { check_studio_tabs(original) })
			return
		}
		assert studio_is_key()
		assert active_native_window() != ui.native_window_handle()
		template := window.plugin_studio.text
		tab_id := window.plugin_studio.number
		id := ui.code_editor_text_id(plugin_studio_editor)
		ui.text_area_set_caret(id, 0)
		assert window.current().source == original
		ui.insert_text_area_text(id, '// first\n')
		click_studio_button('plugin-studio:new')
		assert window.plugin_studio.number != tab_id
		second := window.plugin_studio.number
		click_studio_button('plugin-studio:pane:scripts')
		capture_studio_snapshot('scripts')
		click_studio_button('plugin-studio:tab:' + tab_id.str())
		assert ui.text(id) == '// first\n' + template, 'studio text ${ui.text(id).len} expected ${template.len+9} tab ${window.plugin_studio.number} active ${window.active}'
		assert ui.text_area_caret(id) == 9
		C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
		assert ui.text(id) == template
		assert window.current().source == original, 'main ${window.active} / ${window.current().source.len} expected ${original.len} focus ${ui.focused_text_area_id()}'
		click_studio_button('plugin-studio:pane:api')
		capture_studio_snapshot('api')
		click_studio_button('plugin-studio:pane:')
		click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs', second.str()))
		assert window.studio_parked.len == 0
		println('PASS: Separate Studio window preserves text, caret and undo across script tabs.')
		assert template.contains('MarkDocX.AstContext')
		probe := template.replace_once('  const {', '  context.ast.queries.l;\n  const {')
		editor := ui.code_editor_text_id(plugin_studio_editor)
		body := template.all_before('  const {')
		offset_before := body.runes().len
		start, _ := ui.code_editor_selection_to_native(template, ui.TextSelection{offset_before, offset_before})
		ui.text_area_set_caret(editor, start)
		C.vmd_test_press_text_key(C.vmd_studio_window(), c'\t', 48, false)
		assert ui.text(editor) == body + '  ' + template[body.len..]
		assert ui.text_area_caret(editor) == start + 2
		C.vmd_test_press_text_key(C.vmd_studio_window(), c'\x19', 48, true)
		assert ui.text(editor) == template
		assert ui.text_area_caret(editor) == start
		println('PASS: Plugin Studio Tab inserts two spaces and Shift-Tab outdents.')
		check_studio_editor_keys(editor)
		// Each user command gets its own AppKit undo group on the next turn.
		after_native_test(fn [editor, original, template, probe] () {
			on_action(plugin_studio_editor + ':component:search:replace_all')
			assert ui.text(editor).starts_with('let text'), ui.text(editor)
			C.vmd_test_press_text_key(C.vmd_studio_window(), c'\x1b', 53, false)
			window := unsafe { desktop }
			assert window.plugin_studio.open, 'Escape closed Studio during replace'
			assert !window.plugin_studio.search.open, 'Search remained open, key=${studio_is_key()} focus=${ui.focused_text_area_id()}'
			studio_editor := native_text_view(editor) or { panic('Missing Studio editor') }
			assert macos.msg_id(macos.Id(C.vmd_studio_window()), 'firstResponder') == studio_editor
			after_native_test(fn [editor, original, template, probe] () {
				C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
				assert ui.text(editor).starts_with('const text'), ui.text(editor)
				println('PASS: Studio pairs, smart Return, comments, Find/Replace, Escape and native undo.')
				check_studio_completion_input(editor, original, template, probe)
			})
		})
	}

	fn check_studio_completion_input(editor string, original string, template string, probe string) {
		handle := C.vmd_studio_window()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(fn [editor, original, template, probe] () {
				check_studio_completion_input(editor, original, template, probe)
			})
			return
		}
		ui.set_text(editor, probe)
		prefix := probe.all_before('context.ast.queries.l;') + 'context.ast.queries.l'
		offset := prefix.runes().len
		location, _ := ui.code_editor_selection_to_native(probe, ui.TextSelection{offset, offset})
		ui.text_area_set_selection(editor, location, 0)
		on_action(editor)
		assert ui.focused_text_area_id() == editor
		C.vmd_test_press_text_key(handle, c'i', 34, false)
		assert ui.text(editor).contains('context.ast.queries.li;')
		wait_for_studio_completion(original, template)
	}

	fn check_studio_editor_keys(editor string) {
		handle := active_native_window()
		window := unsafe { desktop }
		source := 'const text = "中文🙂";\nfunction run() '
		ui.set_text(editor, source)
		reset_plugin_editor()
		on_action(editor)
		ui.text_area_set_caret(editor, source.runes().len + 1)
		C.vmd_test_press_text_key(handle, c'{', 33, true)
		assert ui.text(editor) == source + '{}', ui.text(editor)
		C.vmd_test_press_text_key(handle, c'\r', 36, false)
		assert ui.text(editor) == source + '{\n  \n}', ui.text(editor)
		ui.text_area_set_selection(editor, 0, 5)
		C.vmd_test_press_command(handle, c'/', 44)
		assert ui.text(editor).starts_with('// const'), ui.text(editor)
		C.vmd_test_press_command(handle, c'/', 44)
		assert ui.text(editor).starts_with('const')
		ui.text_area_set_selection(editor, 0, 5)
		C.vmd_test_press_command(handle, c'f', 3)
		assert window.plugin_studio.search.open && window.plugin_studio.search.query == 'const'
		on_action('plugin-studio:replace')
		assert window.plugin_studio.search.replace
		replacement := ui.code_search_replace_field_id(plugin_studio_editor)
		ui.set_text(replacement, 'let')
		on_action(replacement)
		capture_studio_snapshot('search')
	}

	fn wait_for_studio_completion(original string, template string) {
		after_native_test(fn [original, template] () {
			window := unsafe { desktop }
			language := window.plugin_language
			if language.pending || language.running || language.timer {
				wait_for_studio_completion(original, template)
				return
			}
			assert language.error == '', language.error
			assert language.completions.any(it.name == 'links')
			config := window.plugin_completion_config(ui.bounds())
			assert ui.code_completion_items(config).first().label == 'links'
			C.vmd_test_press_text_key(active_native_window(), c'\t', 48, false)
			editor := ui.code_editor_text_id(plugin_studio_editor)
			assert ui.text(editor).contains('context.ast.queries.links;')
			assert window.plugin_language.completions.len == 0
			assert window.current().source == original
			println('PASS: AppKit typing triggered host API completion and Tab inserted the AST query name.')
			long_line := '// ' + '宽🙂'.repeat(180)
			with_error := template.replace_once('  const {', '  ${long_line}\n  const invalid: \'long-example-expected-literal\' | \'another-example-expected-literal\' = context.snapshot;\n  const {')
			ui.set_text(editor, with_error)
			on_action(editor)
			wait_for_studio_type_error(original, template)
		})
	}

	fn wait_for_studio_type_error(original string, template string) {
		after_native_test(fn [original, template] () {
			window := unsafe { desktop }
			language := window.plugin_language
			handle := C.vmd_studio_window()
			if language.pending || language.running || language.timer || !C.vmd_test_window_ready(handle) {
				wait_for_studio_type_error(original, template)
				return
			}
			assert language.error == '', language.error
			assert language.diagnostics.len == 1
			item := language.diagnostics[0]
			assert item.code == 2322 && item.column == 9
			assert C.vmd_test_studio_toolbar(handle), 'Plugin Studio toolbar has no native glass or its controls overlap.'
			assert C.vmd_test_studio_message_lines(handle, item.message.str),
				'The wrapped TypeScript message is clipped or incomplete.'
			capture_studio_snapshot('diagnostics')
			assert C.vmd_test_studio_location_aligned(handle, u64(item.start),
				i64(item.line)), 'TypeScript position does not align with the native gutter.'
			click_studio_button('plugin-studio:type-error:0')
			editor := ui.code_editor_text_id(plugin_studio_editor)
			source := window.plugin_studio.text
			selection := desktop_text_selection(editor, source)
			assert source.runes()[selection.anchor..selection.caret].string() == 'invalid'
			assert window.current().source == original
			println('PASS: A semantic TypeScript error on a host field selected its exact source range.')
			click_studio_button('plugin-studio:panel')
			assert window.plugin_studio.panel_hidden
			capture_studio_snapshot('focus')
			click_studio_button('plugin-studio:inspect')
			wait_for_studio_info(original, template)
		})
	}

	fn wait_for_studio_info(original string, template string) {
		after_native_test(fn [original, template] () {
			window := unsafe { desktop }
			if window.plugin_language.pending || window.plugin_language.running || window.plugin_language.timer {
				wait_for_studio_info(original, template)
				return
			}
			assert !window.plugin_studio.panel_hidden
			assert window.plugin_language.info.contains('invalid'), window.plugin_language.info
			println('PASS: Studio reopens the inspector with the selected symbol type.')
			capture_studio_snapshot('info')
			editor := ui.code_editor_text_id(plugin_studio_editor)
			ui.set_text(editor, template.replace_once('const edits: MarkDocX.Edit[] = [];', 'const edits: MarkDocX.Edit[]=[];'))
			on_action(editor)
			click_studio_button('plugin-studio:format')
			wait_for_studio_format(original)
		})
	}

	fn wait_for_studio_format(original string) {
		after_native_test(fn [original] () {
			window := unsafe { desktop }
			if window.plugin_language.pending || window.plugin_language.running || window.plugin_language.timer {
				wait_for_studio_format(original)
				return
			}
			assert window.plugin_language.error == '', window.plugin_language.error
			assert window.plugin_studio.text.contains('const edits: MarkDocX.Edit[] = [];'), window.plugin_studio.text
			println('PASS: Native Studio formats the active TypeScript buffer.')
			capture_studio_snapshot('formatted')
			// Command-Return is also a document shortcut. Focus the intended window
			// even if another app became key during asynchronous formatting.
			C.vmd_test_press_command(C.vmd_studio_window(), c'\r', 36)
			assert studio_is_key()
			assert (unsafe { desktop }).script_busy, window.plugin_studio.error
			wait_for_studio_sample(original)
		})
	}

	fn wait_for_studio_sample(original string) {
		after_native_test(fn [original] () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_studio_sample(original)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			// New Studio drafts localize the sample. Installed fixtures keep their original text.
			expected := if window.preferences.chinese() { '链接数：2' } else { 'Links: 2' }
			assert trial.origin == ''
			assert trial.outcome.message == expected, trial.outcome.message
			assert trial.outcome.edits.len == 0 && window.current().source == original
			assert !C.vmd_test_click_studio_button(active_native_window(), c'plugin-studio:apply')
			click_studio_button('plugin-studio:pane:console')
			assert window.plugin_studio.log_lines.any(it.contains(expected))
			click_studio_button('plugin-studio:clear')
			assert window.plugin_studio.log_lines.len == 0
			click_studio_button('plugin-studio:pane:')
			click_studio_button('plugin-studio:current')
			click_studio_button('plugin-studio:command:organize')
			click_studio_button('plugin-studio:run')
			wait_for_studio_preview(original)
		})
	}

	fn wait_for_studio_preview(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_studio_preview(original)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			app := window.current()
			assert trial.origin == app.id && trial.outcome.edits.len == 2
			assert window.current().source == original && !app.dirty()
			C.vmd_studio_return(ui.native_window_handle(), false)
			assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
			assert window.current().id != trial.origin && !window.can_apply_plugin_trial(trial)
			other := window.current().source
			window.apply_plugin_trial()
			assert window.current().source == other && app.source == original
			assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
			window.confirm_close(1)
			assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
			assert window.can_apply_plugin_trial(trial)
			println('PASS: Switching the main document cannot redirect a Studio edit.')
			click_studio_button('plugin-studio:apply')
			assert window.plugin_studio.open && !studio_is_key() && app.dirty() && app.visual.history.undo.len == 1
			C.vmd_test_press_command(active_native_window(), c'z', 6)
			assert app.source == original && !app.dirty()
			println('PASS: TypeScript plugin development ran a sample, previewed two edits, applied once and undid once.')
			assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
			click_studio_button('plugin-studio:record')
			assert C.vmd_test_recorder() != unsafe { nil }
			assert !C.vmd_test_record_step(-1)
			C.vmd_record_format(c'other-document', c'bold')
			assert !C.vmd_test_record_step(-2)
			handle := ui.native_window_handle()
			C.vmd_studio_return(handle, false)
			assert C.vmd_test_click_mode(handle, c'edit')
			ui.focus(app.visual_id())
			ui.text_area_set_selection(app.visual_id(), 0, 2)
			C.vmd_test_press_command(handle, c'b', 11)
			assert app.source != original && app.source.contains('**中文**')
			C.vmd_test_press_command(handle, c'z', 6)
			assert app.source == original
			assert C.vmd_test_click_mode(handle, c'preview')
			assert !C.vmd_test_record_step(8)
			assert C.vmd_test_record_step(-2)
			assert C.vmd_test_record_step(8)
			assert !C.vmd_test_record_step(0)
			if folder := os.getenv_opt('VMD_TEST_STUDIO_SNAPSHOTS') {
				path := os.join_path(folder, 'recorder.png')
				assert C.vmd_test_snapshot(C.vmd_test_recorder(), path.str)
			}
			assert C.vmd_test_click_mode(handle, c'edit')
			assert !app.read_only
			assert C.vmd_test_record_step(-1)
			assert window.plugin_studio.command == 'play'
			generated := window.plugin_studio.text
			assert generated.contains('Math.min(6')
			folder := os.getenv('VMD_TEST_STUDIO_SNAPSHOTS')
			path := if folder == '' { '' } else { os.join_path(folder,'properties.png') }
			C.vmd_test_macro_properties(path.str)
			click_studio_button('plugin-studio:properties')
			updated := window.plugin_studio.valid_manifest() or { panic(err) }
			assert updated.name == '整理' && updated.commands[0].name == '整理标题'
			assert updated.commands[0].shortcut == 'cmd+ctrl+alt+3'
			fixture := os.join_path(os.dir(os.getenv('VMD_TEST_PLUGINS')), 'captured.ts')
			os.write_file(fixture, window.plugin_studio.text) or { panic(err) }
			install_desktop_plugin(fixture) or { panic(err) }
			window.local_plugins = desktop_plugin_files()
			conflict := window.plugin_studio.text.replace(updated.id, 'other.macro')
			os.write_file(fixture, conflict) or { panic(err) }
			mut rejected := false
			install_desktop_plugin(fixture) or { rejected = err.msg().contains(tr(.macro_conflict)) }
			assert rejected
			assert updated.commands[0].reads == ['document.text','document.selection']
			assert window.plugin_studio.text.all_after_first('\n') == generated.all_after_first('\n')
			// Let the modal panel close and AppKit finish the edit undo group.
			after_native_test(fn [original, generated] () {
				mut window := unsafe { desktop }
				C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
				window.capture_plugin_draft()
				assert window.plugin_studio.text == generated
				window.plugin_studio.saved_text = generated
				click_studio_button('plugin-studio:current')
				C.vmd_test_heading_trace()
				click_studio_button('plugin-studio:debug')
				wait_for_recording(original)
			})
		})
	}

	fn wait_for_recording(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy || C.vmd_test_in_modal() {
				wait_for_recording(original)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			assert trial.outcome.edits.len == 3 && window.current().source == original
			assert C.vmd_test_preview_only() && window.can_apply_plugin_trial(trial)
			click_studio_button('plugin-studio:apply')
			assert window.current().source.starts_with('## 中文目录')
			C.vmd_test_press_command(ui.native_window_handle(),c'z',6)
			assert window.current().source == original
			assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
			C.vmd_test_workbench(9)
			click_studio_button('plugin-studio:save-template')
			shelf, _ := read_shelf(shelf_path()) or { panic(err) }
			assert shelf.templates.len == 1 && macro_headings(shelf.templates[0].plan.steps)
			println('PASS: Saved a visual macro as a personal template.')
			println('PASS: Debugging headings on a real document waits for Apply and undoes in one command.')
			click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs', window.plugin_studio.number.str()))
			C.vmd_studio_return(ui.native_window_handle(), false)
			C.vmd_test_workbench(10)
			assert C.vmd_test_run_plugin(tr(.macro_workbench).str)
			copy := window.plugin_studio.text
			assert editable_plan(copy) or { panic(err) } == shelf.templates[0].plan
			manifest := desktop_plugin_manifest(copy) or { panic(err) }
			assert manifest.commands[0].shortcut == '' && window.plugin_studio.path == ''
			window.plugin_studio.saved_text = copy
			click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs', window.plugin_studio.number.str()))
			C.vmd_studio_return(ui.native_window_handle(), false)
			C.vmd_test_workbench(11)
			assert C.vmd_test_run_plugin(tr(.macro_workbench).str)
			remaining, _ := read_shelf(shelf_path()) or { panic(err) }
			assert remaining.templates.len == 0 && remaining.favorites == ['builtin.demote']
			println('PASS: Reused a personal template as an independent draft, canceled deletion, then confirmed deletion.')
			assert C.vmd_test_macro_shortcut(3)
			wait_for_macro_shortcut(original)
		})
	}

	fn wait_for_macro_shortcut(original string) {
		after_native_test(fn [original] () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_macro_shortcut(original)
				return
			}
			assert window.current().source.starts_with('## 中文目录')
			C.vmd_test_press_command(ui.native_window_handle(), c'z', 6)
			assert window.current().source == original
			println('PASS: The installed macro runs via its native menu shortcut and duplicate bindings are rejected.')
			assert C.vmd_test_run_plugin(tr(.macro_record).str)
			C.vmd_test_steps(3,c'')
			assert C.vmd_test_record_step(-3)
			assert C.vmd_test_record_step(-2)
			assert C.vmd_test_record_step(-2)
			assert !C.vmd_test_record_step(-2)
			assert C.vmd_test_record_step(0)
			assert C.vmd_test_record_step(3)
			folder := os.getenv('VMD_TEST_STUDIO_SNAPSHOTS')
			path := if folder == '' { '' } else { os.join_path(folder, 'steps.png') }
			C.vmd_test_steps(0,path.str)
			assert C.vmd_test_record_step(-3)
			assert C.vmd_test_record_step(-1)
			before := window.plugin_studio.text
			plan := editable_plan(before) or { panic(err) }
			assert plan.steps.map(it.action) == ['replace','upper','bold']
			saved := os.join_path(os.dir(os.getenv('VMD_TEST_PLUGINS')), 'steps.ts')
			window.plugin_studio.write_draft(saved) or { panic(err) }
			disk := os.read_file(saved) or { panic(err) }
			reopened := editable_plan(disk) or { panic(err) }
			assert reopened == plan
			assert plan.steps[0].times == 3 && plan.steps[0].operand == '  '
			C.vmd_test_steps(1,c'')
			click_studio_button('plugin-studio:steps')
			assert window.plugin_studio.text == before
			C.vmd_test_steps(2,c'')
			click_studio_button('plugin-studio:steps')
			after := window.plugin_studio.text
			reordered := editable_plan(after) or { panic(err) }
			assert reordered.steps.map(it.action) == ['upper','replace','bold']
			assert before.all_before('\n') == after.all_before('\n')
			// Let the modal panel close and AppKit finish the edit undo group.
			after_native_test(fn [original, before] () {
				C.vmd_test_press_command(C.vmd_studio_window(), c'z', 6)
				assert ui.text(ui.code_editor_text_id(plugin_studio_editor)) == before
				println('PASS: Visual steps support parameter editing, drag reorder, cancellation, reopening and native undo.')
				click_studio_button('plugin-studio:run')
				wait_for_recorded_selection(original)
			})
		})
	}

	fn run_visual_steps(steps []MacroStep, source string) !DesktopPluginOutcome {
		code := new_visual_macro('test',MacroPlan{version:1,steps:steps})!
		manifest := desktop_plugin_manifest(code)!
		mut logs := []string{}
		return evaluate_desktop_plugin(code,true,manifest,'play',source,
			DesktopPluginSelection{start:0,end:source.len,text:source},map[string]string{},mut logs)!
	}

	fn check_macro_trace_runtime() ! {
		mut logs := []string{}
		for item in macro_templates(true) {
			script := item.draft('选择文字')!
			manifest := desktop_plugin_manifest(script)!
			plan := editable_plan(script)!
			mut answers := map[string]string{}
			for step in plan.steps {
				if step.action == 'input' { answers[step.first] = step.second }
			}
			selection := DesktopPluginSelection{start:0,end:item.before.len,text:item.before}
			normal := evaluate_desktop_plugin(script,true,manifest,'play',item.before,selection,answers,mut logs)!
			debug := plan.compile_body(true)!
			run := evaluate_desktop_plugin(debug,true,manifest,'play',item.before,selection,answers,mut logs)!
			assert normal.edits == run.edits
			after,_ := desktop_plugin_apply_to_text(item.before,run.edits)!
			assert after == item.after, after
			trace := json2.decode[MacroTrace](run.message)!
			assert trace.failure == '' && trace.frames.len > 0
			if item.steps.len == 11 {
				assert trace.frames[0].after == '星河'
				assert trace.frames[3].status == 'yes' && trace.frames[7].status == 'skip'
				answers['渠道'] = '内部'
				other := evaluate_desktop_plugin(debug,true,manifest,'play',item.before,selection,answers,mut logs)!
				other_trace := json2.decode[MacroTrace](other.message)!
				assert other_trace.frames[3].status == 'no' && other_trace.frames[7].status == 'run'
			}
			if item.headings {
				doc := '# test\n\n'.repeat(205)
				many := evaluate_desktop_plugin(debug,true,manifest,'play',doc,none,answers,mut logs)!
				bounded := json2.decode[MacroTrace](many.message)!
				assert bounded.truncated && bounded.frames.len == 200 && many.edits.len == 205
			}
		}
		error_plan := MacroPlan{version:1,steps:[
			MacroStep{action:'replace',first:'a',second:'a'.repeat(100),times:5},
		]}
		broken := new_visual_macro('test',error_plan)!
		error_run := evaluate_desktop_plugin(error_plan.compile_body(true)!,true,desktop_plugin_manifest(broken)!,
			'play','a',DesktopPluginSelection{start:0,end:1,text:'a'},map[string]string{},mut logs)!
		failure := json2.decode[MacroTrace](error_run.message)!
		assert failure.frames.last().status == 'error' && failure.failure.contains('Replacement exceeds')
		assert error_run.edits.len == 0
		println('PASS: Six template previews agree with real macro edits. Debug traces cover both branches, failures and truncation.')
	}

	fn check_visual_step_runtime() ! {
		selection := run_visual_steps([
			MacroStep{action:'wrap',first:'!',condition:'excludes',operand:'!',times:10},
			MacroStep{action:'lower',condition:'ends',operand:'x'},
			MacroStep{action:'replace',first:'中',second:r'$&'},
		], '中文A')!
		assert selection.edits.len == 1 && selection.edits[0].text == r'!$&文A'
		doc := '# 附录 A\n\n## 正文\n\n##### 附录 B\n'
		headings := run_visual_steps([
			MacroStep{action:'demote',condition:'starts',operand:'附录',times:2},
		],doc)!
		after, _ := desktop_plugin_apply_to_text(doc, headings.edits)!
		assert after == '### 附录 A\n\n## 正文\n\n###### 附录 B\n'
		mut blocked := false
		run_visual_steps([MacroStep{action:'replace',first:'a',second:'a'.repeat(100),times:5}], 'a') or {
			blocked = err.msg().contains('Replacement exceeds')
		}
		assert blocked
		println('PASS: Conditions skip, exit early, bound text expansion and adjust only matching headings.')
	}

	fn wait_for_recorded_selection(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_recorded_selection(original)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			assert trial.outcome.edits.len == 1 && trial.outcome.edits[0].text == '**PROJECT NOTES**', trial.outcome.str()
			assert window.current().source == original
			window.plugin_studio.saved_text = window.plugin_studio.text
			click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs', window.plugin_studio.number.str()))
			check_visual_step_runtime() or { panic(err) }
			println('PASS: Recorder captures Command-B, isolates documents, composes selection edits and macro properties undo in one edit.')
			folder := os.getenv('VMD_TEST_STUDIO_SNAPSHOTS')
			path := if folder == '' { '' } else { os.join_path(folder,'templates.png') }
			C.vmd_test_gallery(path.str)
			click_studio_button('plugin-studio:templates')
			code := window.plugin_studio.text
			plan := editable_plan(code) or { panic(err) }
			assert plan.steps[0].action == 'replace' && window.plugin_studio.sample
			debug_path := if folder == '' { '' } else { os.join_path(folder,'trace.png') }
			C.vmd_test_debugger(debug_path.str)
			click_studio_button('plugin-studio:debug')
			wait_for_debugger(original,code)
		})
	}

	fn wait_for_debugger(original string, debug_draft string) {
		after_native_test(fn [original,debug_draft] () {
			mut window := unsafe { desktop }
			if window.script_busy || C.vmd_test_in_modal() {
				wait_for_debugger(original,debug_draft)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			assert C.vmd_test_debug_navigation()
			assert trial.outcome.message == '' && trial.outcome.edits[0].text == 'Project notes'
			assert window.plugin_studio.log_lines.len == 0 && window.plugin_studio.text == debug_draft
			assert window.current().source == original && !window.can_apply_plugin_trial(trial)
			window.plugin_studio.saved_text = debug_draft
			click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs',window.plugin_studio.number.str()))
			check_macro_trace_runtime() or { panic(err) }
			println('PASS: Template filters, debug replay, navigation and jumping to the original step preserve the draft and document.')
			click_studio_button('plugin-studio:record')
			C.vmd_test_steps(5,c'')
			assert C.vmd_test_record_step(-3)
			assert C.vmd_test_record_step(-1)
			custom := editable_plan(window.plugin_studio.text) or { panic(err) }
			assert custom.steps.map(it.action) == ['input','branch','upper','wrap','otherwise','trim','end']
			assert custom.steps[1].first == '客户' && custom.steps[3].first == '{{客户}}'
			window.plugin_studio.saved_text = window.plugin_studio.text
			click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs', window.plugin_studio.number.str()))
			println('PASS: A blank recorder builds an input, a variable comparison and both arms without code.')
			click_studio_button('plugin-studio:record')
			folder := os.getenv('VMD_TEST_STUDIO_SNAPSHOTS')
			path := if folder == '' { '' } else { os.join_path(folder, 'business.png') }
			C.vmd_test_steps(4,path.str)
			assert C.vmd_test_record_step(-3)
			assert C.vmd_test_record_step(-1)
			code := window.plugin_studio.text
			plan := editable_plan(code) or { panic(err) }
			assert plan.version == 2 && plan.steps.len == 11
			C.vmd_test_prompt(0,c'')
			click_studio_button('plugin-studio:run')
			assert C.vmd_test_saw_form() && !window.script_busy && window.plugin_studio.test == none
			form := if folder == '' { '' } else { os.join_path(folder,'inputs.png') }
			C.vmd_test_prompt(1,form.str)
			click_studio_button('plugin-studio:run')
			assert C.vmd_test_saw_form()
			wait_for_business_macro(original,code,false)
		})
	}

	fn wait_for_business_macro(original string, code string, internal bool) {
		after_native_test(fn [original,code,internal] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_business_macro(original,code,internal)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			assert trial.outcome.edits.len == 1, trial.outcome.str()
			result := trial.outcome.edits[0].text
			assert window.plugin_studio.text == code && window.current().source == original
			if !internal {
				assert result == '**[A"中{{x}}] PROJECT   NOTES**', result
				C.vmd_test_prompt(2,c'')
				click_studio_button('plugin-studio:run')
				assert C.vmd_test_saw_form()
				wait_for_business_macro(original,code,true)
				return
			}
			assert result in ['**[内部] Project   notes**','**[Internal] Project   notes**'], result
			path := os.join_path(os.dir(os.getenv('VMD_TEST_PLUGINS')), 'business.ts')
			bound := code.replace_once('"macro":true','"macro":true,"shortcut":"cmd+ctrl+alt+4"')
			os.write_file(path,bound) or { panic(err) }
			install_desktop_plugin(path) or { panic(err) }
			window.local_plugins = desktop_plugin_files()
			name := (desktop_plugin_manifest(code) or { panic(err) }).commands[0].name
			window.plugin_studio.saved_text = code
			click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs', window.plugin_studio.number.str()))
			C.vmd_studio_return(ui.native_window_handle(),false)
			C.vmd_test_prompt(0,c'')
			assert C.vmd_test_run_plugin(name.str)
			assert C.vmd_test_saw_form() && !window.script_busy && window.current().source == original
			handle := ui.native_window_handle()
			assert C.vmd_test_click_mode(handle,c'edit')
			ui.focus(window.current().visual_id())
			ui.text_area_set_selection(window.current().visual_id(),0,2)
			C.vmd_test_prompt(1,c'')
			assert C.vmd_test_macro_shortcut(4)
			assert C.vmd_test_saw_form() && window.script_busy
			wait_for_installed_business_macro(original)
		})
	}

	fn wait_for_installed_business_macro(original string) {
		after_native_test(fn [original] () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_installed_business_macro(original)
				return
			}
			assert window.current().source.contains('**[A"中{{x}}] 中文**'), window.current().source
			C.vmd_test_press_command(ui.native_window_handle(),c'z',6)
			assert window.current().source == original
			println('PASS: A parameterized keyboard shortcut edits the bound selection and undoes once.')
			assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
			println('PASS: Parameter forms reset and cancel in Studio and installed macros. Both branches and shared steps use literal values.')
			click_studio_button('plugin-studio:macro')
			assert window.plugin_studio.is_macro()
			click_studio_button('plugin-studio:current')
			click_studio_button('plugin-studio:run')
			wait_for_macro(original, false)
		})
	}

	fn wait_for_macro(original string, review bool) {
		after_native_test(fn [original,review] () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_macro(original,review)
				return
			}
			trial := window.plugin_studio.test or { panic(window.plugin_studio.error) }
			app := window.current()
			assert app.source == original
			if !review {
				assert trial.outcome.edits.len == 3, trial.outcome.str()
				capture_studio_snapshot('macro')
				click_studio_button('plugin-studio:apply')
				assert app.source.starts_with('## 中文目录') && app.source.contains('\n## Not a heading\n')
				C.vmd_test_press_command(active_native_window(), c'z', 6)
				assert app.source == original && !app.dirty()
				assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
				click_studio_button('plugin-studio:command:check')
				click_studio_button('plugin-studio:run')
				wait_for_macro(original,true)
				return
			}
			assert trial.outcome.reviews.len == 1, trial.outcome.str()
			capture_studio_snapshot('macro-review')
			click_studio_button('plugin-studio:apply')
			assert app.source == original && !app.dirty()
			assert app.review.entries.last().anchor.exact == 'Details'
			assert app.review.entries.last().kind == .comment
			assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
			click_studio_button(ui.tab_bar_close_action('plugin-studio-tabs', window.plugin_studio.number.str()))
			println('PASS: Studio macros edit headings, undo together and add a real review comment without changing Markdown.')
			editor := ui.code_editor_text_id(plugin_studio_editor)
			header := window.plugin_studio.text.all_before('\n')
			source := header + '\ntype Word = string;\nfunction run(command: Word) {\n  console.log("test log", command); throw new Error("test failure");\n}\n'
			ui.set_text(editor, source)
			on_action(editor)
			click_studio_button('plugin-studio:run')
			wait_for_studio_diagnostic(original)
		})
	}

	fn wait_for_studio_diagnostic(original string) {
		after_native_test(fn [original] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_studio_diagnostic(original)
				return
			}
			studio := window.plugin_studio
			assert studio.line == 4 && studio.error.contains('test failure'), studio.error
			failure := studio.failure or { panic('Missing Studio runtime error.') }
			assert failure.summary == 'Error: test failure'
			capture_studio_snapshot('runtime')
			click_studio_button('plugin-studio:pane:console')
			assert window.plugin_studio.log_lines.any(it.contains('test log'))
			capture_studio_snapshot('console')
			click_studio_button('plugin-studio:pane:')
			draft_location := failure.location(tr(.plugin_studio_draft))
			C.vmd_test_schedule_plugin_error_details(draft_location.str, c'test failure')
			click_studio_button('plugin-studio:error-details')
			assert C.vmd_test_plugin_error_details_matched()
			click_studio_button('plugin-studio:jump')
			editor := ui.code_editor_text_id(plugin_studio_editor)
			selection := desktop_text_selection(editor, studio.text)
			assert selection.anchor == studio.text.split('\n')[..3].join('\n').runes().len + 1
			assert window.current().source == original
			click_studio_button('plugin-studio:close')
			println('PASS: Studio shows the original TypeScript line in error details and can jump to it.')
			check_installed_plugin_error(original)
		})
	}

	fn check_installed_plugin_error(original string) {
		mut window := unsafe { desktop }
		root := desktop_plugin_directory()
		path := os.join_path(root, 'failure-fixture.ts')
		os.write_file(path, '// markdocx-plugin: {"apiVersion":3,"id":"vmd.failure","name":"Failure fixture","commands":[{"id":"fail","name":"Force plugin error"}]}\ntype Command = string;\nfunction run(command: Command) {\n  throw new Error("installed failure");\n}\n') or { panic(err) }
		window.local_plugins = desktop_plugin_files()
		window.install_menus()
		assert C.vmd_test_run_plugin(c'Force plugin error')
		wait_for_installed_plugin_error(original, path)
	}

	fn wait_for_installed_plugin_error(original string, path string) {
		after_native_test(fn [original, path] () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_installed_plugin_error(original, path)
				return
			}
			app := window.current()
			failure := app.plugin_failure or { panic('Missing installed plugin error.') }
			assert failure.file == path && failure.line == 4 && failure.command == 'Force plugin error'
			assert failure.summary == 'Error: installed failure' && app.source == original
			location := failure.location(path)
			C.vmd_test_schedule_plugin_error_details(location.str, c'installed failure')
			click_studio_button('plugin:error-details')
			assert C.vmd_test_plugin_error_details_matched()
			draft := window.plugin_studio.text
			assert draft != window.plugin_studio.saved_text
			C.vmd_test_schedule_plugin_source_click(location.str)
			click_studio_button('plugin:error-details')
			assert window.studio_parked.any(it.text == draft)
			studio := window.plugin_studio
			assert studio.open && studio.path == path
			window.load_plugin_draft(path) or { panic(err) }
			assert window.script_tabs().len == 2 && window.plugin_studio.number == studio.number
			assert window.plugin_studio.log_lines.len == 0
			assert studio.text == os.read_file(path) or { panic(err) }
			editor := ui.code_editor_text_id(plugin_studio_editor)
			selection := desktop_text_selection(editor, studio.text)
			assert studio.text.runes()[selection.anchor..selection.caret].string() == '  throw new Error("installed failure");'
			assert app.source == original && !app.dirty()
			ui.text_area_set_caret(editor, 0)
			ui.insert_text_area_text(editor, ' ')
			C.vmd_test_press_command(active_native_window(), c's', 1)
			assert os.read_file(path) or { panic(err) } == ' ' + studio.text
			assert window.plugin_studio.saved_text == ui.text(editor)
			println('PASS: Command-S saves the open script in place.')
			click_studio_button('plugin-studio:close')
			click_studio_button('plugin:error-close')
			assert app.plugin_failure == none
			println('PASS: Clicking the installed TypeScript error location preserves the unsaved tab, then opens the plugin at its mapped source line.')
			window.begin_web_import(os.getenv('VMD_TEST_VERIFICATION_URL'))
			wait_for_web_verification()
		})
	}

	fn wait_for_web_verification() {
		after_native_test(fn () {
			mut window := unsafe { desktop }
			if window.script_busy {
				wait_for_web_verification()
				return
			}
			assert window.documents.len == 1
			assert window.current().status == .import_web_verification
			assert window.web_verification_url == os.getenv('VMD_TEST_VERIFICATION_URL')
			assert window.document_menus()[0].items.any(it.items.any(it.id == 'import-web-browser'))
			assert window.workspace_menu_items().any(it.id == 'import-web-browser')
			println('PASS: HTTP 200 verification page offered a browser fallback without opening a Markdown tab.')
			window.begin_web_import(os.getenv('VMD_TEST_IMPORT_URL'))
			wait_for_web_import()
		})
	}

	fn wait_for_web_import() {
		after_native_test(fn () {
			window := unsafe { desktop }
			if window.script_busy {
				wait_for_web_import()
				return
			}
			app := window.current()
			assert window.documents.len == 2, app.status_text()
			assert window.web_verification_url == ''
			assert app.mode == .edit && app.dirty() && app.path == ''
			assert app.title() == 'QuickJS Article'
			assert app.source.contains('## Notes') && app.source.contains('[relative reference](')
			assert app.source.contains('127.0.0.1:') && app.source.contains('/more)')
			assert !app.source.contains('Navigation') && !app.source.contains('<article>')
			println('PASS: A local HTTP article went through Defuddle in vjsx and opened as an unsaved editable tab.')
			url := os.getenv('VMD_TEST_IMAGE_URL')
			assert url in app.preview.image_urls, app.source
			assert url in window.remote_images.requested && window.remote_images.in_flight > 0
			assert url !in app.images
			os.write_file(os.getenv('VMD_TEST_IMAGE_GATE'), '') or { panic(err) }
			wait_for_remote_image(url)
		})
	}

	fn wait_for_remote_image(url string) {
		after_native_test(fn [url] () {
			window := unsafe { desktop }
			if url !in window.remote_images.completed {
				wait_for_remote_image(url)
				return
			}
			mut app := window.current()
			image := app.images[url] or { panic('The downloaded image is missing from the editor.') }
			assert image.width == 128 && image.height == 64
			layout := app.preview_layout(800)
			pictures := layout.items.filter(it.kind == .image && it.path == image.path)
			assert pictures.len > 0
			println('PASS: Remote image loaded in the background with the shared headers and appeared in the editor.')
			exit(0)
		})
	}

	fn check_native_edit_history() {
		handle := ui.native_window_handle()
		assert C.vmd_test_click_mode(handle, c'edit')
		mut app := (unsafe { desktop }).current()
		assert app.mode == .edit && !app.review.tracking && app.source == '- First'
		app.set_source_caret(app.source.len)
		app.prepare_visual_editor()
		ui.refresh()
		after_native_test(fn () {
			handle := ui.native_window_handle()
			app := (unsafe { desktop }).current()
			app.restore_visual_selection()
			C.vmd_test_press_text_key(handle, c'\r', 36, false)
			after_native_test(fn () {
				handle := ui.native_window_handle()
				app := (unsafe { desktop }).current()
				assert app.source == '- First\n- ' && app.current_blank() != none
				editor := native_text_view(app.visual_id()) or { panic('missing empty list item') }
				assert C.vmd_test_insert_text(handle, editor, c'中文🙂')
				after_native_test(check_native_edit_history_shortcuts)
			})
		})
	}

	fn check_native_edit_history_shortcuts() {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		assert app.source == '- First\n- 中文🙂'
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == '- First\n- ' && app.current_blank() != none
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == '- First' && app.source_caret() == '- First'.len
		C.vmd_test_press_command_key(handle, c'Z', 6, true)
		assert app.source == '- First\n- ' && app.current_blank() != none
		C.vmd_test_press_command_key(handle, c'Z', 6, true)
		assert app.source == '- First\n- 中文🙂' && app.source_caret() == app.source.len
		assert os.read_file(app.path) or { panic(err) } == '- First'
		println('PASS: Native Command-Z and Command-Shift-Z undo and redo ordinary Edit across list continuation and Unicode input.')
		exit(0)
	}

	fn check_native_edit_chrome() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(check_native_edit_chrome)
			return
		}
		C.vmd_test_document_width(handle, 1040)
		mut owner:=unsafe { desktop }
		// Exercise deferred outline updates without a paragraph inspector forcing full refresh.
		if owner.current().sidebar_visible {on_action('toggle-sidebar')}
		owner.navigate(.outline)
		after_native_test(begin_native_edit_chrome)
	}

	fn begin_native_edit_chrome() {
		mut app := (unsafe { desktop }).current()
		assert app.editing_surface()
		assert ui.text('status') == app.footer_status()
		app.set_source_caret('# Heading'.len)
		app.prepare_visual_editor()
		ui.refresh()
		after_native_test(fn () {
			window := unsafe { desktop }
			mut app := window.current()
			id := app.visual_id()
			editor := native_text_view(id) or { panic('missing heading editor') }
			app.restore_visual_selection()
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor, c'字')
			assert app.visual_text() == 'Heading字'
			assert app.source_caret() == '# Heading字'.len
			assert window.edit_chrome_pending && window.edit_chrome.outline
			after_native_test(fn () { check_native_edit_chrome_update(20) })
		})
	}

	fn check_native_edit_chrome_update(retries int) {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		view := macos.msg_id(macos.Id(handle), 'contentView')
		heading := find_native_view(view, 'heading:0', false) or { panic('missing outline row') }
		if macos.utf8_string(macos.msg_id(heading, 'accessibilityLabel')) != 'Heading字'
			|| ui.text('status') != tr(.unsaved) {
			assert retries > 0, 'The deferred outline or unsaved indicator did not update.'
			after_native_test(fn [retries] () { check_native_edit_chrome_update(retries - 1) })
			return
		}
		C.vmd_test_press_text_key(handle, c'\r', 36, false)
		after_native_test(fn () {
			handle := ui.native_window_handle()
			app := (unsafe { desktop }).current()
			editor := native_text_view(app.visual_id()) or { panic('missing paragraph editor') }
			assert C.vmd_test_insert_text(handle, editor, c'正文')
			assert app.source.starts_with('# Heading字\n\n正文')
			assert app.visual_text() == '正文'
			assert app.source_caret() == '# Heading字\n\n正文'.len
			assert app.visual.metrics.caret_rows.len == 1
			after_native_test(check_native_wrapped_paragraph)
		})
	}

	fn check_native_wrapped_paragraph() {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		editor := native_text_view(app.visual_id()) or { panic('missing paragraph editor after insertion') }
		tail := ' wrapped prose'.repeat(24)
		assert C.vmd_test_insert_text(handle, editor, &char(tail.str))
		assert app.visual_text() == '正文' + tail
		assert app.visual.metrics.caret_rows.len > 1
		assert app.source_caret() == '# Heading字\n\n正文'.len + tail.len
		assert app.source.ends_with('\n\nBody.\n')
		println('PASS: Native edit updates the heading and footer, then types and wraps in a new paragraph.')
		exit(0)
	}

	fn check_native_reader_scroll() {
		mut owner:=unsafe{desktop}
		if owner.current().navigation!=.outline {owner.navigate(.outline)}
		mut app := (unsafe { desktop }).current()
		assert app.uses_reader_pages()
		pages := app.reader_pages.pages.len
		assert pages > 60
		assert app.reader_pages.cache.len < 10
		assert app.reader_layout == none
		ui.scroll_to_offset(outline_scroll_id, 250 * outline_row_height)
		after_native_test(fn () {
			mut app := (unsafe { desktop }).current()
			assert ui.scroll_offset(outline_scroll_id) > 6000
			assert C.vmd_test_press_search_result(ui.native_window_handle(), c'heading:255')
			assert app.selected == 255
			ui.scroll_to_offset(outline_scroll_id, 0)
			println('PASS: Native outline scroll mounts the distant heading and it remains clickable.')
			advance_native_reader(1)
		})
	}

	fn advance_native_reader(step int) {
		mut app := (unsafe { desktop }).current()
		frame := app.content_frame(ui.bounds())
		scroll := ui.text_view_scroll_id(preview_id)
		ui.scroll_to_offset(scroll, frame.height * f64(step) * 0.8)
		app.track_preview_scroll()
		after_native_test(fn [step] () {
			mut app := (unsafe { desktop }).current()
			frame := app.content_frame(ui.bounds())
			assert app.preview_mount_y > 0
			layout := app.reader_display_layout(frame)
			visible := reader_viewport(layout, app.preview_y, frame.height)
			assert visible.items.any(it.kind == .text && it.frame.y >= app.preview_y
				&& it.frame.y < app.preview_y + frame.height)
			assert app.reader_layout == none
			assert app.reader_pages.weight <= reader_cache_budget
			if step < 10 {
				advance_native_reader(step + 1)
				return
			}
			app.select_heading(app.preview.headings.len - 1)
			after_native_test(fn () {
				mut app := (unsafe { desktop }).current()
				frame := app.content_frame(ui.bounds())
				last := app.preview.headings.last().range
				layout := app.reader_display_layout(frame)
				line := layout.range_rect(last.start, last.end) or { panic('Missing last heading') }
				assert line.y >= app.preview_y - 1 && line.y < app.preview_y + frame.height
				assert app.reader_pages.cache.len < app.reader_pages.pages.len / 2
				app.select_heading(0)
				ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), 0)
				app.track_preview_scroll()
				after_native_test(check_native_reader_footnote)
			})
		})
	}

	fn check_native_reader_footnote() {
		mut app := (unsafe { desktop }).current()
		scroll := ui.text_view_scroll_id(preview_id)
		assert ui.scroll_offset(scroll) < 1
		app.navigate_anchor('#fn-1')
		after_native_test(fn [scroll] () {
			assert ui.scroll_offset(scroll) > 1000
			on_action('back')
			after_native_test(fn [scroll] () {
				assert ui.scroll_offset(scroll) < 1
				println('Native reader scrolling, prefetch, distant outline jump and footnote return passed.')
				exit(0)
			})
		})
	}

	const semantic_original = '海底光缆承载全球互联网流量。'
	const semantic_saved = '维护良好的**海底光缆**承载全球互联网流量。'

	fn check_native_workspace_semantic() {
		handle := ui.native_window_handle()
		assert C.vmd_test_click_mode(handle, c'preview')
		assert C.vmd_test_press_search_result(handle, c'workspace-search-open')
		after_native_test(fn () {
			handle := ui.native_window_handle()
			assert C.vmd_test_press_search_result(handle, c'workspace-search-semantic')
			assert C.vmd_test_type_search(handle, c'Submarine cables carry international internet traffic')
			if os.getenv('VMD_TEST_MODEL_PICKER') != '' {
				assert C.vmd_test_press_search_result(handle, c'settings')
				after_native_test(fn () {
					select_native_semantic_model(os.getenv('VMD_TEST_MODEL_PICKER'))
					wait_native_index_activity(180)
				})
				return
			}
			wait_native_semantic(.initial, 180)
		})
	}

	fn select_native_semantic_model(path string) {
		window := unsafe { desktop }
		assert window.settings_open
		expected := os.real_path(path)
		folder := os.dir(expected)
		name := os.file_name(expected)
		handle := ui.native_window_handle()
		assert C.vmd_test_choose_semantic_model(handle, &char(folder.str), &char(name.str))
		assert window.settings_model == expected
		assert C.vmd_test_press_search_result(handle, c'settings-close')
	}

	fn wait_native_index_activity(tries int) {
		window := unsafe { desktop }
		assert window.search.visible && window.search.query == 'Submarine cables carry international internet traffic'
		if !C.vmd_test_has_index_progress(ui.native_window_handle()) {
			assert tries > 0, 'Index progress was not displayed in the native footer'
			after_native_test(fn [tries] () {
				wait_native_index_activity(tries - 1)
			})
			return
		}
		assert window.search.running
		wait_native_semantic(.initial, 240)
	}

	fn wait_native_reused_semantic_index(index WorkspaceSemanticIndex, tries int) {
		window := unsafe { desktop }
		if window.search.running || window.search.result.hits.len == 0 {
			assert tries > 0, 'The retained query did not run with the relocated model'
			after_native_test(fn [index, tries] () {
				wait_native_reused_semantic_index(index, tries - 1)
			})
			return
		}
		assert window.search.semantic_index.key == index.key
		assert window.search.semantic_index.model_path != index.model_path
		assert window.search.semantic_index.stamp == index.stamp
		assert window.search.result.hits[0].text == semantic_original
		println('PASS: Native model settings, footer indexing progress, queued query and index reuse after model relocation.')
		start_native_semantic_repeated_query(0)
	}

	const native_semantic_repeated_queries = [
		'Undersea cables carry internet traffic',
		'海底光缆承载什么流量？',
		'Global internet traffic over submarine cables',
		'海底光缆和全球互联网流量',
	]

	fn start_native_semantic_repeated_query(step int) {
		query := native_semantic_repeated_queries[step]
		assert C.vmd_test_type_search(ui.native_window_handle(), &char(query.str))
		wait_native_semantic_repeated_query(step, 180)
	}

	fn wait_native_semantic_repeated_query(step int, tries int) {
		window := unsafe { desktop }
		if window.search.query != native_semantic_repeated_queries[step] || window.search.running
			|| window.search.result.hits.len == 0 {
			assert tries > 0, window.search.result.detail
			after_native_test(fn [step, tries] () {
				wait_native_semantic_repeated_query(step, tries - 1)
			})
			return
		}
		assert window.search.result.hits[0].text == semantic_original
		match step {
			0 {
				ui.after(6.0, fn () {
					start_native_semantic_repeated_query(1)
				})
			}
			1 {
				ui.after(f64(semantic_session_idle_ms) / 1000.0 + 0.5, fn () {
					start_native_semantic_repeated_query(2)
				})
			}
			2 {
				assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-close')
				after_native_test(fn () {
					on_action('workspace-search-open')
					after_native_test(fn () {
						start_native_semantic_repeated_query(3)
					})
				})
			}
			else {
				println('PASS: Native semantic search returns the correct hits between queries, after idling, and after reopening the search panel.')
				assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-hit:0')
				after_native_test(check_native_semantic_read_and_save)
			}
		}
	}

	enum NativeSemanticPhase {
		initial
		saved
		renamed
		deleted
	}

	fn wait_native_semantic(phase NativeSemanticPhase, tries int) {
		window := unsafe { desktop }
		hits := window.search.result.hits
		ready := match phase {
			.initial {
				hits.len > 0 && hits[0].label == '资料/光缆.md' && hits[0].text == semantic_original
			}
			.saved {
				hits.len > 0 && hits[0].label == '资料/光缆.md' && hits[0].line == 3 && hits[0].text == semantic_saved
			}
			.renamed {
				hits.len > 0 && hits[0].label == '归档 光缆.md' && hits.all(it.label != '资料/光缆.md')
			}
			.deleted { hits.len > 0 && hits.all(it.label == 'Recipes.md') }
		}
		if window.search.running || !ready {
			assert tries > 0, '${phase}: ${window.search.result.detail}; ${hits.map(it.label + ' ' + it.text)}'
			after_native_test(fn [phase, tries] () {
				wait_native_semantic(phase, tries - 1)
			})
			return
		}
		assert window.search.result.detail == ''
		handle := ui.native_window_handle()
		match phase {
			.initial {
				if moved := os.getenv_opt('VMD_TEST_MOVED_MODEL') {
					index := window.search.semantic_index
					assert C.vmd_test_press_search_result(handle, c'settings')
					after_native_test(fn [moved, index] () {
						select_native_semantic_model(moved)
						wait_native_reused_semantic_index(index, 180)
					})
					return
				}
				start_native_semantic_repeated_query(0)
			}
			.saved {
				// Rename while results are open. Verify they update without entering a query again.
				root := window.directory.root
				os.mv(os.join_path(root, '资料', '光缆.md'), os.join_path(root, '归档 光缆.md')) or { panic(err) }
				wait_native_semantic(.renamed, 180)
			}
			.renamed {
				// Separate a ranking change after the rename from a navigation error.
				assert hits[0].line == 3 && hits[0].text == semantic_saved,
					'Unexpected result before navigation: ${window.search.query}, ${hits.map(it.label + " " + it.text)}'
				assert C.vmd_test_press_search_result(handle, c'workspace-search-hit:0')
				after_native_test(check_native_semantic_edit_and_delete)
			}
			.deleted {
				println('PASS: macOS workspace semantic search uses a real model, updates after save/rename/delete, and highlights the correct passage in Read and Edit.')
				exit(0)
			}
		}
	}

	fn check_native_semantic_read_and_save() {
		window := unsafe { desktop }
		app := window.current()
		handle := ui.native_window_handle()
		assert !window.search.visible && app.reading_surface() && app.title() == '光缆.md'
		range := app.search_highlight or { panic('missing Read semantic highlight') }
		assert app.preview.doc.text[range.start..range.end] == semantic_original
		assert_native_semantic_paint()
		assert C.vmd_test_click_mode(handle, c'edit')
		assert app.editing_surface()
		assert C.vmd_test_click_mode(handle, c'source')
		after_native_test(fn () {
			handle := ui.native_window_handle()
			mut app := (unsafe { desktop }).current()
			id := app.editor_text_id()
			editor := native_text_view(id) or { panic('missing source field') }
			ui.text_area_set_selection(id, 0, app.source.runes().len)
			source := '维护记录\n\n' + semantic_saved + '\n'
			assert C.vmd_test_insert_text(handle, editor, &char(source.str))
			assert app.dirty()
			stamp := (unsafe { desktop }).search.semantic_index.stamp
			on_action('save')
			assert !app.dirty()
			assert os.read_file(app.path) or { panic(err) } == source
			assert C.vmd_test_click_mode(handle, c'edit')
			wait_native_semantic_closed(stamp, .saved, 180)
		})
	}

	fn check_native_semantic_edit_and_delete() {
		window := unsafe { desktop }
		app := window.current()
		assert !window.search.visible && app.mode == .edit && app.title() == '归档 光缆.md'
		range := app.search_highlight or { panic('missing Edit semantic highlight') }
		assert app.preview.doc.text[range.start..range.end] == '维护良好的海底光缆承载全球互联网流量。'
		assert_native_semantic_paint()
		assert app.editor_selection.anchor == '维护记录\n\n'.runes().len
		// Wait for the index to change while the panel is closed, then reopen it.
		stamp := window.search.semantic_index.stamp
		os.rm(app.path) or { panic(err) }
		wait_native_semantic_closed(stamp, .deleted, 180)
	}

	fn wait_native_semantic_closed(stamp string, phase NativeSemanticPhase, tries int) {
		window := unsafe { desktop }
		assert !window.search.visible
		if window.search.semantic_index.stamp == stamp {
			assert tries > 0, '${phase} was not indexed in the background'
			after_native_test(fn [stamp, phase, tries] () {
				wait_native_semantic_closed(stamp, phase, tries - 1)
			})
			return
		}
		// The 30-second idle check may leave another application in front.
		// A synthetic shortcut needs a key window to reach the menu.
		if !C.vmd_test_window_ready(ui.native_window_handle()) {
			assert tries > 0, 'Document did not regain keyboard focus'
			after_native_test(fn [stamp, phase, tries] () {
				wait_native_semantic_closed(stamp, phase, tries - 1)
			})
			return
		}
		C.vmd_test_search_shortcut(ui.native_window_handle())
		assert window.search.visible, 'Command-Shift-F did not reopen workspace search'
		wait_native_semantic(phase, 180)
	}

	fn assert_native_semantic_paint() {
		id := ui.text_view_scroll_id(preview_id)
		assert C.vmd_test_document_search_highlight(ui.native_window_handle(), &char(id.str),
			workspace_match_background(desktop_is_dark()))
	}

	fn check_native_workspace_search() {
		window := unsafe { desktop }
		assert window.directory.workspace
		on_action('workspace-search-open')
		after_native_test(fn () {
			verify_native_search_chrome(50)
		})
	}

	fn verify_native_search_chrome(tries int) {
		window := unsafe { desktop }
		assert window.search.visible, 'The toolbar search button did not open search.'
		handle := ui.native_window_handle()
		if !C.vmd_test_search_chrome(handle) {
			assert tries > 0, 'The search field must center its text and the close button must have glass.'
			after_native_test(fn [tries] () {
				verify_native_search_chrome(tries - 1)
			})
			return
		}
		assert C.vmd_test_press_search_result(handle, c'workspace-search-close')
		assert !window.search.visible
		check_native_search_modes()
	}

	fn check_native_search_modes() {
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'source')
		after_native_test(fn () {
			mut app := unsafe { desktop }.current()
			id := app.editor_text_id()
			editor := native_text_view(id) or { panic('missing native source editor') }
			ui.text_area_set_selection(id, 0, app.source.runes().len)
			assert C.vmd_test_insert_text(ui.native_window_handle(), editor,
				c'# Draft\n\n未保存匹配，匹配')
			assert app.dirty()
			after_native_test(open_native_workspace_search_with_shortcut)
		})
	}

	fn open_native_workspace_search_with_shortcut() {
		handle := ui.native_window_handle()
		if !C.vmd_test_window_ready(handle) {
			after_native_test(open_native_workspace_search_with_shortcut)
			return
		}
		C.vmd_test_search_shortcut(handle)
		after_native_test(fn () {
			assert (unsafe { desktop }).search.visible, 'Command-Shift-F did not open the search pane.'
			assert C.vmd_test_type_search(ui.native_window_handle(), c'匹配')
			after_native_test(fn () { verify_native_search_hits(80) })
		})
	}

	fn verify_native_search_hits(tries int) {
		mut window := unsafe { desktop }
		if window.search.running || window.search.query == '' {
			assert tries > 0, 'The search results did not arrive.'
			after_native_test(fn [tries] () {
				verify_native_search_hits(tries - 1)
			})
			return
		}
		hits := window.search.result.hits
		assert window.search.result.detail == ''
		assert hits.len == 3
		assert hits[0].label == 'Draft.md' && hits[1].label == 'Draft.md'
		assert hits[0].text == '未保存匹配，匹配'
		assert hits[2].label == 'Saved 中文.md' && hits[2].text == '磁盘匹配'
		window.handle_preferences('appearance:light')
		after_native_test(fn () {
			assert C.vmd_test_search_highlights(ui.native_window_handle(), 0xffe391)
			mut window := unsafe { desktop }
			window.handle_preferences('appearance:dark')
			after_native_test(check_native_dark_search_highlights)
		})
	}

	fn check_native_dark_search_highlights() {
		assert C.vmd_test_search_highlights(ui.native_window_handle(), 0x665020)
		println('PASS: Search results highlight both UTF-8 matches in the native light and dark palettes.')
		window := unsafe { desktop }
		C.vmd_test_press_text_key(ui.native_window_handle(), c'\x1b', 53, false)
		assert !window.search.visible && window.current().mode == .source
		C.vmd_test_search_shortcut(ui.native_window_handle())
		after_native_test(fn () {
			open_native_source_search_hit(80)
		})
	}

	fn open_native_source_search_hit(tries int) {
		window := unsafe { desktop }
		// Results can arrive before the native overlay mounts its clickable rows.
		if window.search.running || window.search.result.hits.len < 3
			|| !C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-hit:1') {
			assert tries > 0, 'The second search result was not clickable after reopening with the keyboard.'
			after_native_test(fn [tries] () {
				open_native_source_search_hit(tries - 1)
			})
			return
		}
		after_native_test(fn () {
			window := unsafe { desktop }
			app := window.current()
			assert !window.search.visible && app.mode == .source && app.dirty()
			assert app.editor_selection.anchor == '# Draft\n\n未保存匹配，'.runes().len
			assert app.editor_selection.caret == app.editor_selection.anchor + 2
			assert os.read_file(app.path) or { panic(err) } == '# Draft\n\n磁盘匹配\n'
			assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
			C.vmd_test_search_shortcut(ui.native_window_handle())
			after_native_test(fn () {
				open_native_edit_search_hit(80)
			})
		})
	}

	fn open_native_edit_search_hit(tries int) {
		window := unsafe { desktop }
		if window.search.running || window.search.result.hits.len < 3 {
			assert tries > 0, 'The retained Edit search did not return its matches.'
			after_native_test(fn [tries] () {
				open_native_edit_search_hit(tries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		assert window.search.selected == 1
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x80', 126, false)
		assert window.search.selected == 0
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		C.vmd_test_press_text_key(handle, c'\r', 36, false)
		after_native_test(fn () {
			window := unsafe { desktop }
			app := window.current()
			assert !window.search.visible && app.mode == .edit && app.dirty()
			range := app.search_highlight or { panic('missing Edit highlight') }
			assert app.preview.doc.text[range.start..range.end] == '匹配'
			assert app.editor_selection.anchor == '# Draft\n\n未保存匹配，'.runes().len
			assert desktop_text_selection(app.visual_id(), app.visual_text()) == ui.TextSelection{6, 8}
			assert C.vmd_test_click_mode(ui.native_window_handle(), c'preview')
			C.vmd_test_search_shortcut(ui.native_window_handle())
			after_native_test(fn () {
				open_native_disk_search_hit(80)
			})
		})
	}

	fn open_native_disk_search_hit(tries int) {
		window := unsafe { desktop }
		if window.search.running || window.search.result.hits.len < 3 {
			assert tries > 0, 'The retained search did not return the saved document.'
			after_native_test(fn [tries] () {
				open_native_disk_search_hit(tries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		assert window.search.visible && C.vmd_test_focus_search(handle)
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		assert window.search.selected == 2
		C.vmd_test_press_text_key(handle, c'\x03', 76, false)
		after_native_test(fn () {
			window := unsafe { desktop }
			app := window.current()
			assert app.title() == 'Saved 中文.md' && app.mode == .edit
			range := app.search_highlight or { panic('missing Read highlight') }
			assert app.preview.doc.text[range.start..range.end] == '匹配'
			assert app.editor_selection.anchor == app.source.all_before('匹配').runes().len
			assert app.editor_selection.caret == app.editor_selection.anchor + 2
			assert window.documents.len == 2
			assert ui.scroll_offset(ui.text_view_scroll_id(preview_id)) > 0
			println('PASS: Workspace search accepts arrows, Return, keypad Enter and Escape, preserves Source, Edit and Read, and reveals the highlighted hit.')
			C.vmd_test_search_shortcut(ui.native_window_handle())
			after_native_test(fn () {
				assert C.vmd_test_type_search(ui.native_window_handle(), c'队列')
				after_native_test(fn () {
					verify_native_search_scroll(80)
				})
			})
		})
	}

	fn verify_native_search_scroll(tries int) {
		window := unsafe { desktop }
		if window.search.result.hits.len < 90 {
			assert tries > 0, 'The long search result list did not load.'
			after_native_test(fn [tries] () {
				verify_native_search_scroll(tries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		assert window.search.result.hits[0].text.len > 1000
		assert C.vmd_test_search_result_has_no_tooltip(handle)
		generation := window.search.generation
		assert C.vmd_test_press_search_result(handle, c'workspace-search-text')
		assert window.search.generation == generation
		assert C.vmd_test_search_result_has_no_tooltip(handle)
		assert C.vmd_test_press_search_result(handle, c'workspace-search-semantic')
		assert C.vmd_test_press_search_result(handle, c'workspace-search-text')
		assert window.search.query == '队列'
		after_native_test(fn () {
			verify_native_search_after_mode_switch(80)
		})
	}

	fn verify_native_search_after_mode_switch(tries int) {
		window := unsafe { desktop }
		handle := ui.native_window_handle()
		if window.search.running || !C.vmd_test_search_result_has_no_tooltip(handle) {
			assert tries > 0, 'The text search should remount its results without a native tooltip.'
			after_native_test(fn [tries] () {
				verify_native_search_after_mode_switch(tries - 1)
			})
			return
		}
		assert !window.search.semantic && window.search.result.hits.len >= 90
		println('PASS: Long results remain usable without native tooltips after switching to Text Search.')
		for _ in 0 .. 50 {
			C.vmd_test_press_text_key(handle, c'\xef\x9c\x81', 125, false)
		}
		after_native_test(fn () {
			window := unsafe { desktop }
			assert window.search.selected == 50 && ui.scroll_offset(workspace_results_id) > 0
			assert C.vmd_test_press_search_result(ui.native_window_handle(), c'workspace-search-hit:50')
			assert !window.search.visible && window.current().title() == 'Queue.md'
			assert window.current().mode == .edit
			assert window.current().search_highlight != none
			println('PASS: The search result list scrolls to and opens a hit beyond the initially mounted rows.')
			exit(0)
		})
	}

	fn run_welcome_open_test() {
		after_native_test(fn () {
			window := unsafe { desktop }
			assert window.documents.len == 1 && window.current().path == ''
			C.vmd_test_press_command(ui.native_window_handle(), c'w', 13)
			after_native_test(check_native_standalone_tree)
		})
	}

	fn check_native_standalone_tree() {
		path := os.real_path(os.getenv('VMD_TEST_MARKDOWN'))
		assert os.is_file(path)
		window := unsafe { desktop }
		assert window.documents.len == 0
		assert C.vmd_test_open_welcome(ui.native_window_handle(), &char(os.dir(path).str),
			&char(os.file_name(path).str))
		after_native_test(fn [path] () {
			opened := unsafe { desktop }
			assert opened.documents.len == 1
			app := opened.current()
			assert app.path == path
			assert app.title() == os.file_name(path)
			assert app.preview.doc.text.contains('The native file picker opened this Markdown document.')
			assert opened.directory.root == os.dir(path)
			assert !opened.directory.workspace
			if !opened.directory.shown { on_action('toggle-directory') }
			assert opened.directory.shown
			assert ui.tree_view_selected_ids(opened.directory.nodes) == [path]
			tab := ui.tab_bar_tab_action(tabs_id, app.id)
			assert C.vmd_test_has_document_tab(ui.native_window_handle(), &char(tab.str),
				&char(app.title().str))
			println('PASS: Welcome Open activated the document tab and highlighted its file in the containing folder.')
			exit(0)
		})
	}

	fn check_native_tree_double_click() {
		mut window := unsafe { desktop }
		root := os.dir(os.real_path(os.args[1]))
		path := os.join_path(root, 'Notes', 'Nested.md')
		assert window.directory.root == root && !window.directory.workspace
		if !window.directory.shown {window.toggle_directory()}
		assert window.documents.len == 1
		assert window.handle_directory_action(ui.tree_view_toggle_action(directory_tree_id,
			os.dir(path)))
		after_native_test(fn [root, path] () {
			row := ui.tree_view_row_action(directory_tree_id, path)
			assert C.vmd_test_double_click_tree_row(ui.native_window_handle(), &char(row.str))
			after_native_test(fn [root, path] () {
				window := unsafe { desktop }
				assert window.current().path == path
				assert window.directory.root == root
				assert ui.tree_view_selected_ids(window.directory.nodes) == [path]
				assert window.documents.len == 2
				row := ui.tree_view_row_action(directory_tree_id, path)
				assert C.vmd_test_double_click_tree_row(ui.native_window_handle(), &char(row.str))
				after_native_test(fn [root, path] () {
					window := unsafe { desktop }
					assert window.current().path == path
					assert window.directory.root == root
					assert window.documents.len == 2
					println('PASS: Native tree double-click preserves the root and opens only one tab.')
					exit(0)
				})
			})
		})
	}

	fn check_native_workspace_tree() {
		window := unsafe { desktop }
		root := os.real_path(os.args[1])
		outside := os.real_path(os.args[4])
		assert window.current().path == outside
		assert window.directory.root == root && window.directory.workspace
		assert ui.tree_view_selected_ids(window.directory.nodes).len == 0
		assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
		after_native_test(fn [root, outside] () {
			check_native_workspace_tabs(root, outside)
		})
	}

	fn check_native_workspace_tabs(root string, outside string) {
		window := unsafe { desktop }
		nested := os.real_path(os.args[2])
		assert window.current().path == nested
		assert window.directory.root == root
		assert ui.tree_view_selected_ids(window.directory.nodes) == [nested]
		mut parent := os.dir(nested)
		for parent != root {
			node := ui.tree_view_find(window.directory.nodes, parent) or { panic('missing ancestor: ${parent}') }
			assert node.expanded
			parent = os.dir(parent)
		}
		scroll := ui.tree_view_scroll_id(directory_tree_id)
		assert ui.scroll_offset(scroll) > 0
		id := ui.tree_view_row_action(directory_tree_id, nested)
		native_window := macos.Id(ui.native_window_handle())
		content := macos.msg_id(native_window, 'contentView')
		assert find_native_view(content, id, false) != none
		assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
		assert window.current().path == os.real_path(os.args[3])
		assert window.directory.root == root
		assert ui.tree_view_selected_ids(window.directory.nodes) == [window.current().path]
		assert C.vmd_test_view_command(c'Next Tab', c'下一个标签页')
		assert window.current().path == outside
		assert window.directory.root == root
		assert ui.tree_view_selected_ids(window.directory.nodes).len == 0
		assert C.vmd_test_view_command(c'Show in File Tree', c'在目录树中显示')
		assert window.directory.root == os.dir(outside)
		assert ui.tree_view_selected_ids(window.directory.nodes) == [outside]
		println('PASS: Native tab switches reveal unloaded workspace folders and preserve the root until Show in File Tree.')
		assert C.vmd_test_directory_has_no_glass(ui.native_window_handle())
		assert C.vmd_test_run_plugin(tr(.plugin_studio).str)
		after_native_test(fn [outside] () { wait_tree_studio(outside, 15) })
	}

	fn wait_tree_studio(outside string, retries int) {
		owner := unsafe { desktop }
		assert owner.plugin_studio.open
		// Native material is installed after the initial button hierarchy.
		if retries > 0 && !C.vmd_test_studio_toolbar(C.vmd_studio_window()) {
			after_native_test(fn [outside, retries] () { wait_tree_studio(outside, retries - 1) })
			return
		}
		assert C.vmd_test_studio_toolbar(C.vmd_studio_window())
		assert C.vmd_test_click_studio_button(C.vmd_studio_window(),c'plugin-studio:close')
		after_native_test(fn [outside] () {
			window := unsafe { desktop }
			assert !window.plugin_studio.open
			assert window.directory.root == os.dir(outside)
			assert C.vmd_test_directory_has_no_glass(ui.native_window_handle()),
				'Closing Plugin Development left a glass backdrop in the file tree.'
			println('PASS: Closing Plugin Development leaves the file tree visible without a glass backdrop.')
			exit(0)
		})
	}

	fn switch_test_language(english bool) {
		assert C.vmd_test_select_language(english), 'Could not select the language from the macOS menu.'
		// Give AppKit a turn to apply the new footer after the menu action.
		after_native_test(fn [english] () {
			check_native_language_switch(english)
			if english {
				switch_test_language(false)
			} else {
				exit(0)
			}
		})
	}

	fn check_native_language_switch(english bool) {
		handle := ui.native_window_handle()
		assert C.vmd_test_mode_labels(handle, english), 'The footer and View menu must show the same localized mode names.'
		assert C.vmd_test_download_cli(english), 'The localized application menu must open the CLI release assets.'
		// Start somewhere other than Read so the shortcut has to switch modes.
		mode := if english { 'source' } else { 'edit' }
		assert C.vmd_test_click_mode(handle, &char(mode.str))
		window := unsafe { desktop }
		assert window.current().mode == if english { DesktopMode.source } else { DesktopMode.edit }
		C.vmd_test_press_command(handle, c'2', 19)
		assert window.current().read_only, 'Command-2 must lock the current tab.'
		C.vmd_test_press_command(handle, c'2', 19)
		on_action('settings')
		assert window.settings_open
		model := window.settings_model
		assert C.vmd_test_download_model(handle, english), 'The model download link must open the Hugging Face file directory.'
		assert window.settings_open && window.settings_model == model
		assert C.vmd_test_click_studio_button(handle, c'settings-close')
		language := if english { 'English' } else { 'Simplified Chinese' }
		println('PASS: ${language} footer, View menu, Command-2, CLI downloads and model downloads.')
	}
	fn check_native_edit_save() {
		handle := ui.native_window_handle()
		mut window := unsafe { desktop }
		mut app := window.current()
		path := app.path
		original := os.read_file(path) or { panic(err) }
		assert app.mode == .edit
		assert app.preview.doc.text.contains('Footnote detail')
		assert app.preview.doc.text.contains('Table cell')
		println('Native edit regression: opening rendered Edit.')

		// Enter rendered Edit at the end of a paragraph that contains Chinese
		// and a non-BMP rune. This also exercises the source caret conversion.
		text := '中文写作🙂'
		start := original.index(text) or { panic('missing mixed-document fixture text') }
		caret := start + text.len
		app.set_source_caret(caret)
		app.prepare_visual_editor()
		ui.refresh()
		app.restore_visual_selection()
		assert app.mode == .edit
		assert app.visual_text() == text
		assert app.source_caret() == caret
		after_native_test(fn [path, original, caret] () {
			check_native_rendered_edit(path, original, caret, 50)
		})
	}

	fn check_native_rendered_edit(path string, original string, caret int, retries int) {
		window := unsafe { desktop }
		app := window.current()
		editor := native_text_view(app.visual_id())
		selection := desktop_text_selection(app.visual_id(), app.visual_text())
		if editor == none || selection.caret != app.visual_text().runes().len {
			assert retries > 0, 'Rendered editor did not restore the caret. Window: ${ui.bounds()}; editor mounted: ${editor != none}; caret: ${selection.caret}'
			after_native_test(fn [path, original, caret, retries] () {
				check_native_rendered_edit(path, original, caret, retries - 1)
			})
			return
		}
		ui.text_area_set_selection(app.visual_id(), 0, 2)
		after_native_test(fn [path, original, caret, selection] () {
			app := (unsafe { desktop }).current()
			view := macos.msg_id(macos.Id(ui.native_window_handle()), 'contentView')
			assert find_native_view(view, 'selection-actions', false) != none
			location, _ := ui.code_editor_selection_to_native(app.visual_text(), selection)
			ui.text_area_set_caret(app.visual_id(), location)
			after_native_test(fn [path, original, caret] () {
				check_native_collapsed_selection_and_edit(path, original, caret)
			})
		})
	}

	fn check_native_collapsed_selection_and_edit(path string, original string, caret int) {
		handle := ui.native_window_handle()
		mut app := (unsafe { desktop }).current()
		view := macos.msg_id(macos.Id(handle), 'contentView')
		assert find_native_view(view, 'selection-actions', false) == none
		editor := native_text_view(app.visual_id()) or { panic('missing rendered editor') }
		assert C.vmd_test_mark_text(editor, c'zi')
		assert visual_has_marked_text()
		app.switch_mode(.source)
		assert app.mode == .edit
		assert ui.text(app.visual_id()) == '中文写作🙂zi'
		assert app.source == original
		after_native_test(fn [path, original, caret] () {
			check_native_commit_marked_text(path, original, caret)
		})
	}

	fn check_native_commit_marked_text(path string, original string, caret int) {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		assert visual_has_marked_text() && app.source == original
		editor := native_text_view(app.visual_id()) or { panic('missing marked-text editor') }
		assert C.vmd_test_insert_text(handle, editor, c'字')
		assert app.source == original[..caret] + '字' + original[caret..]
		assert app.source_caret() == caret + '字'.len
		after_native_test(fn [path, original, caret] () {
			check_native_paragraph_undo(path, original, caret)
		})
	}

	fn check_native_paragraph_undo(path string, original string, caret int) {
		handle := ui.native_window_handle()
		app := (unsafe { desktop }).current()
		editor := native_text_view(app.visual_id()) or { panic('missing rendered editor before undo') }
		assert app.visual.history.undo.len > 0, 'Rendered editor has no undo action.'
		assert macos.msg_id(macos.Id(handle), 'firstResponder') == editor
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == original, 'Undo left the paragraph as ${app.visual_text()}. Native text is ${ui.text(app.visual_id())}.'
		assert app.source_caret() == caret, 'Undo put the caret at ${app.source_caret()} instead of ${caret}.'
		assert app.visual_text() == '中文写作🙂'
		assert ui.text(app.visual_id()) == app.visual_text()
		field := native_text_view(app.visual_id()) or { panic('missing rendered editor') }
		assert C.vmd_test_insert_text(handle, field, &char(native_saved_text.str))
		after := original[..caret] + native_saved_text + original[caret..]
		assert app.source == after
		assert app.dirty()
		assert os.read_file(path) or { panic(err) } == original
		println('Native edit regression: checking Source and undo.')

		assert C.vmd_test_click_mode(handle, c'source')
		after_native_test(fn [path, original, after, caret] () {
			check_native_source_save(path, original, after, caret, 50)
		})
	}

	fn check_native_source_save(path string, original string, after string, caret int, retries int) {
		handle := ui.native_window_handle()
		window := unsafe { desktop }
		app := window.current()
		assert app.mode == .source
		assert app.source_caret() == caret + native_saved_text.len
		editor := native_text_view(app.editor_text_id())
		selection := desktop_text_selection(app.editor_text_id(), app.source)
		if editor == none || selection.caret != app.editor_selection.caret {
			assert retries > 0, 'Source editor did not restore the caret. Window: ${ui.bounds()}; editor mounted: ${editor != none}; caret: ${selection.caret}'
			after_native_test(fn [path, original, after, caret, retries] () {
				check_native_source_save(path, original, after, caret, retries - 1)
			})
			return
		}
		field := editor or { panic('missing source editor') }
		undo := macos.msg_id(field, 'undoManager')
		assert undo != unsafe { nil } && undo != macos.msg_id(macos.Id(handle), 'undoManager')
		assert !macos.msg_bool(undo, 'canUndo'), 'A new source editor must not inherit undo actions from Edit.'
		assert C.vmd_test_insert_text(handle, field, c'A')
		assert app.source == original[..caret] + native_saved_text + 'A' + original[caret..]
		// AppKit closes its event's undo group before a separate keyboard event.
		after_native_test(fn [path, after] () {
			check_native_undo_and_save(path, after)
		})
	}

	fn check_native_undo_and_save(path string, after string) {
		handle := ui.native_window_handle()
		mut window := unsafe { desktop }
		app := window.current()
		C.vmd_test_press_command(handle, c'z', 6)
		assert app.source == after
		C.vmd_test_press_command(handle, c'2', 19)
		assert app.read_only
		C.vmd_test_press_command(handle, c'1', 18)
		assert app.mode == .edit
		assert app.preview.doc.text.contains('中文写作🙂' + native_saved_text)
		C.vmd_test_press_command(handle, c's', 1)
		assert !app.dirty()
		assert os.read_file(path) or { panic(err) } == after

		C.vmd_test_press_command(handle, c'w', 13)
		assert window.documents.len == 0
		window.open_tab(path) or { panic(err) }
		window.restore_active()
		reopened := window.current()
		assert reopened.source == after
		assert reopened.preview.doc.text.contains('中文写作🙂' + native_saved_text)
		assert !reopened.dirty()
		println('PASS: Native rendered Edit, Source caret, undo, Read, save and reopen.')
		exit(0)
	}

	fn advance_native_block_edit(step int, retries int) {
		handle := ui.native_window_handle()
		app := unsafe { desktop }.current()
		id := app.visual_id()
		if ui.focused_text_area_id() != id {
			assert retries > 0, 'The rendered block editor did not receive keyboard focus.'
			after_native_test(fn [step, retries] () { advance_native_block_edit(step, retries - 1) })
			return
		}
		editor := native_text_view(id) or { panic('missing rendered block editor') }
		match step {
			0 {
				assert C.vmd_test_insert_text(handle, editor, c'```v')
			}
			2 {
				assert C.vmd_test_insert_text(handle, editor, c'x := 1')
			}
			5 {
				assert C.vmd_test_insert_text(handle, editor, c'正文')
			}
			else { C.vmd_test_press_text_key(handle, c'\r', 36, false) }
		}
		if step == 1 {
			blank := app.current_blank() or { panic('missing empty code field') }
			assert blank.kind == .code_block
		} else if step == 3 {
			assert app.visual_text() == 'x := 1\n'
		} else if step == 4 {
			blank := app.current_blank() or { panic('missing body field after the fence') }
			assert blank.kind == .paragraph
		} else if step == 5 {
			assert app.source == '```v\nx := 1\n```\n\n正文'
			println('Native fence entry, continuation, exit, and following text passed.')
			exit(0)
		}
		after_native_test(fn [step] () { advance_native_block_edit(step + 1, 50) })
	}

	fn check_native_block_keys() {
		mut app := unsafe { desktop }.current()
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		place_native_test_caret(mut app, app.source.len)
		steps := if os.getenv('VMD_TEST_CASE') == 'heading-tab' {
			['# Heading\n\n', '# Heading\n\n', '# Heading\n\nBody']
		} else {
			['# Heading\n\n\tfirst', '# Heading\n\n\tfirst\n\tBody', '# Heading\n\n\tfirst\n\tBody',
				'# Heading\n\n\tfirst\n\tBody\n\n', '# Heading\n\n\tfirst\n\tBody\n\nBody']
		}
		after_native_test(fn [steps] () {
			advance_native_block_keys(steps, 0, 50)
		})
	}

	fn advance_native_block_keys(steps []string, step int, retries int) {
		app := unsafe { desktop }.current()
		id := app.visual_id()
		if ui.focused_text_area_id() != id {
			assert retries > 0, 'The rendered editor did not receive keyboard focus.'
			after_native_test(fn [steps, step, retries] () {
				advance_native_block_keys(steps, step, retries - 1)
			})
			return
		}
		handle := ui.native_window_handle()
		heading := steps.len == 3
		if step == steps.len - 1 || (!heading && step == 1) {
			editor := native_text_view(id) or { panic('missing rendered text editor') }
			assert C.vmd_test_insert_text(handle, editor, c'Body')
		} else if heading && step == 1 {
			C.vmd_test_press_text_key(handle, c'\t', 48, false)
			assert ui.text(id) == ''
		} else {
			C.vmd_test_press_text_key(handle, c'\r', 36, false)
		}
		assert app.source == steps[step]
		if step == steps.len - 1 {
			assert app.preview.visual_blocks.last().kind == .paragraph
			assert app.source_caret() == app.source.len
			println('PASS: Native rendered block keys (${os.getenv('VMD_TEST_CASE')}).')
			exit(0)
		}
		after_native_test(fn [steps, step] () {
			advance_native_block_keys(steps, step + 1, 50)
		})
	}

	fn check_native_nested_list() {
		mut app := unsafe { desktop }.current()
		assert app.source == '- Parent'
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		place_native_test_caret(mut app, app.source.len)
		after_native_test(fn () {
			advance_native_nested_list(0, 50)
		})
	}

	fn advance_native_nested_list(step int, retries int) {
		handle := ui.native_window_handle()
		app := unsafe { desktop }.current()
		id := app.visual_id()
		if ui.focused_text_area_id() != id {
			assert retries > 0, 'The nested list editor did not receive keyboard focus.'
			after_native_test(fn [step, retries] () {
				advance_native_nested_list(step, retries - 1)
			})
			return
		}
		match step {
			1 { C.vmd_test_press_text_key(handle, c'\t', 48, false) }
			2, 6 {
				editor := native_text_view(id) or { panic('missing rendered list editor') }
				assert C.vmd_test_insert_text(handle, editor, if step == 2 {
					c'Child'
				} else {
					c'Body'
				})
			}
			else { C.vmd_test_press_text_key(handle, c'\r', 36, false) }
		}
		expected := [
			'- Parent\n- ',
			'- Parent\n  - ',
			'- Parent\n  - Child',
			'- Parent\n  - Child\n  - ',
			'- Parent\n  - Child\n- ',
			'- Parent\n  - Child\n\n',
			'- Parent\n  - Child\n\nBody',
		]
		assert app.source == expected[step]
		if step == expected.len - 1 {
			println('PASS: Native Return and Tab nest list items and leave each level in turn.')
			exit(0)
		}
		after_native_test(fn [step] () {
			advance_native_nested_list(step + 1, 50)
		})
	}

	fn check_native_move_list() {
		mut app := unsafe { desktop }.current()
		caret := (app.source.index('Move') or { panic('missing list fixture') }) + 2
		assert C.vmd_test_click_mode(ui.native_window_handle(), c'edit')
		place_native_test_caret(mut app, caret)
		after_native_test(fn () {
			move_native_list(false, 50)
		})
	}

	fn place_native_test_caret(mut app Desktop, caret int) {
		app.set_source_caret(caret)
		app.prepare_visual_editor()
		ui.refresh()
		app.restore_visual_selection()
		app.reveal_visual_caret()
	}

	fn move_native_list(outdent bool, retries int) {
		app := unsafe { desktop }.current()
		if ui.focused_text_area_id() != app.visual_id() {
			assert retries > 0, 'The populated list item did not receive keyboard focus.'
			after_native_test(fn [outdent, retries] () {
				move_native_list(outdent, retries - 1)
			})
			return
		}
		assert app.visual_text() == 'Move'
		assert desktop_text_selection(app.visual_id(), 'Move').caret == 2
		C.vmd_test_press_text_key(ui.native_window_handle(), c'\t', 48, outdent)
		assert app.source == if outdent {
			'- Parent\n- Move\n  - Child\n'
		} else {
			'- Parent\n  - Move\n    - Child\n'
		}
		assert app.visual_text() == 'Move'
		if outdent {
			println('PASS: Native Tab and Shift+Tab move a populated list item with its children.')
			exit(0)
		}
		after_native_test(fn () {
			move_native_list(true, 50)
		})
	}
}
