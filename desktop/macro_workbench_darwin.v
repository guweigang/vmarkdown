module main

import json2
import ui
import os

fn C.vmd_workbench(&char, int, bool) &char
fn C.vmd_personal_name(&char, bool) &char

struct WorkbenchRow {
	key     string
	name    string
	info    string
	kind    int
	marked  bool
	enabled bool
	batch   bool
}

struct WorkbenchChoice {
	action  string
	index   int
	marked  []string
	removed []string
}

fn workbench_panel(rows []WorkbenchRow, phase int, zh bool) !WorkbenchChoice {
	data := json2.encode(rows)
	raw := C.vmd_workbench(data.str, phase, zh)
	if isnil(raw) { return error(tr(.plugin_invalid)) }
	return json2.decode[WorkbenchChoice](unsafe { cstring_to_vstring(raw) }, strict: true)!
}

fn shelf_path() string {
	return os.join_path(desktop_plugin_directory(), 'workbench.json')
}

fn (mut window DesktopWindow) save_macro_template() ! {
	window.capture_plugin_draft()
	code := window.plugin_studio.text
	plan := editable_plan(code) or { return error(tr(.macro_steps_unavailable)) }
	manifest := desktop_plugin_manifest(code)!
	zh := window.preferences.chinese()
	name := C.vmd_personal_name(manifest.name.str, zh)
	if isnil(name) { return }
	title := unsafe { cstring_to_vstring(name) }
	mut shelf, original := read_shelf(shelf_path())!
	shelf.add_template(title, plan, zh)!
	shelf.write(shelf_path(), original)!
}

struct InstalledMacro {
	plugin  InstalledDesktopPlugin
	command DesktopPluginCommand
}

type MacroTarget = InstalledMacro | MacroPlan

struct WorkbenchMacro {
	key     string
	name    string
	purpose string
	target  MacroTarget
	kind    int
}

fn (mut window DesktopWindow) show_macro_workbench() ! {
	zh := window.preferences.chinese()
	mut shelf, original := read_shelf(shelf_path())!
	mut macros := []WorkbenchMacro{}
	for i,item in window.current().native_macros {
		macros << WorkbenchMacro{key:'embedded.'+review_digest(window.current().path)+'.'+i.str(),name:'[文档] '+item.name,kind:5,purpose:'随文档提供 · 请先检查步骤，再决定是否运行。',target:item.plan}
	}
	for item in macro_templates(zh) {
		macros << WorkbenchMacro{ key: item.key, name: item.name, kind: 4, purpose: item.purpose + '\n\n' + item.before + '\n→\n' + item.after, target: MacroPlan{ version: visual_plan_version(item.steps), steps: item.steps, message: tr(.macro_empty) } }
	}
	for item in shelf.templates {
		macros << WorkbenchMacro{
			key:     item.key
			name:    item.name
			kind:    2
			target:  item.plan
			purpose: item.plan.steps.len.str() + if zh {
				' 个步骤 · 使用后可编辑副本'
			} else {
				' steps · Opens an editable copy'
			}
		}
	}
	for plugin in window.local_plugins {
		for command in plugin.manifest.commands {
			if !command.automation { continue }
			macros << WorkbenchMacro{ key: 'installed.' + plugin.manifest.id + ':' + command.id, name: command.name, kind: 3, target: InstalledMacro{ plugin: plugin, command: command }, purpose: plugin.manifest.name + '\n' + plugin.path + '\n' + command.shortcut + '\n' + command.reads.join(', ') + ' → ' + command.writes.join(', ') }
		}
	}
	mut rows := []WorkbenchRow{}
	can_run := window.can_run_desktop_plugin()
	for m in macros {
		target := m.target
		selection := if target is InstalledMacro {
			'document.selection' in target.command.reads
		} else {
			true
		}
		enabled := if target is InstalledMacro {
			can_run && (!window.current().review.tracking || target.command.writes.len == 0)
		} else {
			true
		}
		full := if target is InstalledMacro {
			target.command.batch_capable()
		} else {
			macro_headings((target as MacroPlan).steps)
		}
		source := if zh {
			['', '', '个人模板', '已安装的宏', '内置模板', '文档宏']
		} else {
			['', '', 'Personal template', 'Installed macro', 'Built-in template', 'Document macro']
		}
		scope := if full {
			if zh { '全文 · 支持批量处理' } else { 'Whole document · Batch available' }
		} else if selection {
			if zh { '选区 · 仅单篇' } else { 'Selection · Single document' }
		} else {
			if zh { '仅单篇' } else { 'Single document' }
		}
		rows << WorkbenchRow{ key: m.key, kind: m.kind, name: m.name, info: source[m.kind] + '  /  ' + scope + '\n\n' + m.purpose, marked: m.key in shelf.favorites, enabled: enabled, batch: full && can_run && !m.key.starts_with('embedded.') }
	}
	result := workbench_panel(rows, 0, zh)!
	keys := rows.map(it.key)
	mut favorites := shelf.favorites.filter(it !in keys) // retain unavailable commands
	for row in rows {
		if row.key in result.marked && row.key !in result.removed { favorites << row.key }
	}
	if favorites != shelf.favorites || result.removed.len > 0 {
		shelf.favorites = favorites
		shelf.templates = shelf.templates.filter(it.key !in result.removed)
		shelf.write(shelf_path(), original)!
	}
	if result.action == '' { return }
	m := macros[result.index] or { return }
	if m.key in result.removed { return }
	target := m.target
	if target is InstalledMacro {
		if result.action == 'batch' {
			code := installed_macro_source(target.plugin, target.command)!
			window.begin_macro_batch(code, os.file_ext(target.plugin.path) == '.ts', desktop_plugin_manifest(code)!, target.command)!
		} else {
			window.begin_desktop_plugin(target.plugin, target.command)
		}
		return
	}
	if target is MacroPlan {
		code := new_visual_macro(m.name, target)!
		if result.action == 'batch' {
			manifest := desktop_plugin_manifest(code)!
			window.begin_macro_batch(code, true, manifest, manifest.commands[0])!
		} else {
			window.add_script(DesktopPluginStudio{ text: code, command: 'play' })
		}
	}
}

struct MacroBatchItem {
	id     string
	path   string
	title  string
	before string
mut:
	info  string
	ready bool
	edits []DesktopPluginPatch
}

fn (app &Desktop) batch_block(zh bool) string {
	if app.read_only { return tr(.read_only_mode) }
	if app.review.tracking { return if zh { '正在跟踪修订' } else { 'Tracking changes' } }
	if app.visual.pending_lines > 0 {
		return if zh { '编辑尚未结束' } else { 'Editing in progress' }
	}
	if app.source.len > desktop_script_limit { return tr(.plugin_document_too_large) }
	return ''
}

fn (app &Desktop) matches_batch(row MacroBatchItem) bool {
	return app.id == row.id && app.path == row.path && app.source == row.before && app.batch_block(false) == ''
}

fn select_batch(items []MacroBatchItem, phase int, zh bool) ![]MacroBatchItem {
	mut rows := []WorkbenchRow{}
	mut count := 0
	for item in items {
		marked := item.ready && count < 12
		if marked { count++ }
		rows << WorkbenchRow{ key: item.id, name: item.title, info: item.path + '\n\n' + item.info, enabled: item.ready, marked: marked }
	}
	result := workbench_panel(rows, phase, zh)!
	if result.action != 'use' || result.marked.len > 12 { return [] }
	return items.filter(it.ready && it.id in result.marked)
}

fn (mut window DesktopWindow) begin_macro_batch(code string, typescript bool, manifest DesktopPluginManifest, command DesktopPluginCommand) ! {
	if !command.batch_capable() || !window.can_run_desktop_plugin() || visual_has_marked_text() {
		return
	}
	zh := window.preferences.chinese()
	mut active := window.current()
	active.capture_view()
	mut rows := []MacroBatchItem{}
	for app in window.documents {
		reason := app.batch_block(zh)
		status := if app.dirty() {
			if zh { '未保存' } else { 'Unsaved' }
		} else {
			if zh { '已保存' } else { 'Saved' }
		}
		rows << MacroBatchItem{ id: app.id, title: app.title(), before: app.source, path: app.path, info: command.name + '\n' + status + '\n' + reason, ready: reason == '' }
	}
	selected := select_batch(rows, 1, zh)!
	if selected.len == 0 { return }
	answers := window.macro_answers(code, command) or { return }
	if !window.can_run_desktop_plugin() { return }
	window.start_desktop_script(.plugin_running)
	spawn run_macro_batch(active.id, selected, code, typescript, manifest, command.id, answers, zh)
}

fn batch_preview(row MacroBatchItem, edits []DesktopPluginPatch, zh bool) !string {
	after, _ := desktop_plugin_apply_to_text(row.before, edits)!
	if after == row.before { return '' }
	mut lines := [edits.len.str() + if zh { ' 处变更' } else { ' changes' }]
	// Walk the original once, even if a plugin returns edits out of order.
	mut sorted := edits.clone()
	sorted.sort(a.start < b.start)
	mut offset := 0
	mut line := 1
	for edit in sorted {
		line += row.before[offset..edit.start].count('\n')
		offset = edit.start
		position := if zh { '第 ' + line.str() + ' 行' } else { 'Line ' + line.str() }
		// Show the rest of the heading when a macro only changes its marker.
		mut end := edit.end
		for end < row.before.len && end - edit.end < 100 && row.before[end] != 10 { end++ }
		for end < row.before.len && row.before[end] & 0xc0 == 0x80 { end++ }
		suffix := row.before[edit.end..end]
		lines << '\n' + position + '\n− ' + row.before[edit.start..end] + '\n+ ' + edit.text + suffix
	}
	return lines.join('\n')
}

fn run_macro_batch(origin string, items []MacroBatchItem, code string, typescript bool, manifest DesktopPluginManifest, command string, answers map[string]string, zh bool) {
	mut results := items.clone()
	for mut row in results {
		row.ready = false
		mut logs := []string{}
		outcome := evaluate_desktop_plugin(code, typescript, manifest, command, row.before, none, answers, mut logs) or {
			row.info = err.msg()
			continue
		}
		preview := batch_preview(row, outcome.edits, zh) or {
			row.info = err.msg()
			continue
		}
		if preview == '' {
			row.info = if zh { '无变化' } else { 'No changes' }
			continue
		}
		row.info = preview
		row.ready = true
		row.edits = outcome.edits
	}
	post_desktop_script(DesktopScriptResult{ origin: origin, batch: results })
}

fn (mut window DesktopWindow) finish_macro_batch(items []MacroBatchItem) {
	zh := window.preferences.chinese()
	changed := if zh { '文档已变化或不可编辑' } else { 'Document changed or unavailable' }
	mut active := window.current()
	if visual_has_marked_text() || window.settings_open || window.about_open || studio_is_key() {
		ui.alert(tr(.macro_workbench), changed)
		return
	}
	active.capture_view()
	mut rows := items.clone()
	for mut row in rows {
		if row.ready && !window.documents.any(it.matches_batch(row)) {
			row.ready = false
			row.info = changed
		}
	}
	selected := select_batch(rows, 2, zh) or {
		ui.alert(tr(.macro_workbench), err.msg())
		return
	}
	if selected.len == 0 || visual_has_marked_text() { return }
	active.capture_view()
	mut report := []string{}
	original := window.active
	for row in rows {
		prefix := row.title + ' · '
		if !row.ready {
			report << prefix + row.info
			continue
		}
		if !selected.any(it.id == row.id) {
			report << prefix + if zh { '已跳过' } else { 'Skipped' }
			continue
		}
		mut index := -1
		for i, doc in window.documents {
			if doc.matches_batch(row) {
				index = i
				break
			}
		}
		if index < 0 {
			report << prefix + changed
			continue
		}
		if window.active != index { window.activate_tab(index) }
		mut doc := window.current()
		if !doc.matches_batch(row) {
			report << prefix + changed
			continue
		}
		doc.apply_desktop_plugin_patches(row.edits) or {
			report << prefix + err.msg()
			continue
		}
		ui.refresh()
		doc.sync_visual_editor_text()
		doc.restore_visual_selection()
		report << prefix + if zh { '已应用' } else { 'Applied' }
	}
	if window.active != original { window.activate_tab(original) }
	ui.alert(tr(.macro_workbench), report.join('\n'))
}
