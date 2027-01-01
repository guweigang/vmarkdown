module main

$if workflow_ui_test ? {
	import os
	import ui
	#include "@VMODROOT/desktop/tests/workflow.m"
	fn C.workflow_preferences()
	fn C.workflow_capture(voidptr, &char)
	fn C.workflow_modal(int, bool)
	fn C.workflow_press(voidptr, &char)
}

$if workflow_ui_test ? {
	fn workflow_gui(stage int, tick int) {
		mut window := unsafe { desktop }
		mut app := window.current()
		h := ui.native_window_handle()
		base := os.read_file('baseline.md') or { panic(err) }
		other := os.read_file('对照文稿.md') or { panic(err) }
		assert tick < 800
		mut next := stage + 1
		if tick % 10 == 0 || stage != 3 && stage != 7 {
			eprintln('step ${stage} tab ${window.active} turns ${app.agent.turns.len} busy ${app.agent.ticket != ''} ${app.agent.notice}')
		}
		match stage {
			0 {
				C.workflow_preferences()
				assert window.documents.len == 2
				assert app.source == base
				on_action('agent:show')
			}
			1 {
				if os.getenv('REPLAY') == '1' {
					next = 7
				} else {
					if app.agent.turns.len > 0 { on_action('agent:new') }
					on_action('agent:mode:3')
					app.agent.draft = '核查第一张表的报价合计是否和文末一致。如果有误，修正正文合计，同时把第二张表海川包装交期改为8，并把第一张图表改为森林主题折线图。'
					ui.refresh()
				}
			}
			2 {
				C.workflow_capture(h, c'01-start')
				assert unsafe { cstring_to_vstring(C.mdx_agent_model()) }.contains('workbuddy')
				C.workflow_press(h, c'send')
			}
			3 {
				assert app.source == base
				if app.agent.turns.len >= 2 && app.agent.ticket != '' {
					C.workflow_capture(h, c'02-running')
					C.workflow_press(h, c'send')
				} else {
					next = 3
				}
			}
			4 {
				assert app.agent.ticket == '' && app.source == base
				C.workflow_capture(h, c'03-stop')
				window.activate_tab(0)
			}
			5, 11, 15 {
				assert app.source == other
				window.activate_tab(1)
			}
			6 {
				assert app.source == base
				C.workflow_press(h, c'agent:task')
				next = 20
			}
			20 {
				assert app.agent.ticket != '' && app.source == base
				window.activate_tab(0)
			}
			21 {
				assert app.source == other && app.agent.turns.len == 0
				if window.documents[1].agent.ticket != '' {
					next = 21
				} else {
					C.workflow_capture(h, c'control')
					window.activate_tab(1)
					next = 7
				}
			}
			7 {
				assert app.source == base
				if app.agent.ticket != '' {
					next = 7
				} else {
					C.workflow_capture(h, c'04-result')
					for turn in app.agent.turns {
						eprintln('${turn.tool} ${turn.citations} ${turn.refs} ${turn.changes.len}')
					}
					assert app.agent.turns.last().changes.len == 3
					C.workflow_press(h, c'agent:cell:T1.D2:')
				}
			}
			8 {
				assert app.editor_selection.caret == base.all_before('1200').len_utf8()
				C.workflow_capture(h, c'05-cell')
				C.workflow_press(h, c'agent:locate:39:')
			}
			9, 10, 12 {
				assert app.source == base
				if stage == 9 {
					assert app.editor_selection.anchor == base.all_before('第一张表报价合计').len_utf8()
					C.workflow_capture(h, c'06-line')
				}
				C.workflow_modal(if stage == 12 { 2 } else { stage - 9 }, false)
				C.workflow_press(h, c'agent:preview:')
				if stage == 10 { next = 16 }
				if stage == 12 {
					assert app.source.contains('4300')
				}
			}
			16 {
				assert app.source == base && app.visual.history.undo.len == 0
				window.activate_tab(0)
				next = 11
			}
			13, 17 {
				assert app.source.contains('4300') && app.source.contains('1560 | 8') && app.source.contains('"forest"') && app.source.contains('"lines"')
				if stage == 13 {
					C.workflow_capture(h, c'07-applied')
					os.write_file('changed.md', app.source) or { panic(err) }
					assert run_desktop_edit_history(false)
				} else {
					assert app.source == os.read_file('changed.md') or { panic(err) }
					C.workflow_capture(h, c'09-redo')
					window.activate_tab(0)
					next = 15
				}
			}
			14 {
				assert app.source == base
				C.workflow_capture(h, c'08-undo')
				assert run_desktop_edit_history(true)
				next = 17
			}
			else { panic('bad stage') }
		}
		if stage == 15 {
			assert os.read_file('采购报告.md') or { panic(err) } == base
			eprintln('PASS')
			exit(0)
		}
		ui.after(0.35, fn [next, tick] () { workflow_gui(next, tick + 1) })
	}
}
