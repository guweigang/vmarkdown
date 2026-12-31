module main

import ui
import macos
import json2

#include "@VMODROOT/desktop/command_center_darwin.h"

fn C.vmd_pick_command(&char, bool) int
fn C.vmd_context_coordinate(voidptr, bool) f64

const command_shortcut = 'cmd+shift+p'
const styles_shortcut = 'cmd+alt+s'
const paragraph_shortcut = 'cmd+alt+p'
const grid_shortcut = 'cmd+alt+t'

fn command_title(zh bool) string {
	return if zh { '常用命令…' } else { 'Quick Commands…' }
}

fn pane_title(zh bool) string {
	return if zh { '样式窗格' } else { 'Styles Pane' }
}

struct QuickCommand {
	index    int
	group    string
	title    string
	shortcut string
	search   string
}

fn collect_commands(group string, items []ui.MenuItem, mut rows []QuickCommand, mut ids []string) {
	for item in items {
		if !item.enabled || item.separator { continue }
		if item.items.len > 0 {
			collect_commands(item.title, item.items, mut rows, mut ids)
			continue
		}
		if item.id in ['', 'commands'] || item.id in ids || item.id.starts_with('recent-file:') {
			continue
		}
		label := ui.menu_shortcut_label(item.shortcut)
		aliases := match item.id {
			'inspector:show' { '属性 检查器 properties inspector' }
			'style:show' { '样式窗格 styles pane' }
			'paper:ruler' { '水平标尺 刻度 缩进 horizontal ruler' }
			'paper:paragraph' { '段落 行距 缩进 制表位 paragraph tabs spacing' }
			'grid:edit' { '表格 合并 拆分 排序 公式 table formula merge' }
			'grid:import' { '导入电子表格 Excel XLSX CSV TSV import spreadsheet' }
			'native-save' { '存储为 原生文档 打包 分享 mdocx bundle' }
			'proof-center' { 'AI 专业审校中心 术语 日期 引用 格式 报告 proof center' }
			'ai-check' { 'AI 智能审校 采购 报价 金额 合同 核查 audit check' }
			'ai-polish' { 'AI 全文润色 审阅 修订 polish review' }
			'ai-inline' { 'AI 原位编辑 选区 改写 inline edit' }
			'agent:show' { '智能助手 对话 会话 AI Agent chat' }
			'agent:settings' { '模型配置中心 AI model settings' }
			'workbench' { '智能文档工作台 AI 问答 改写 校对 assistant rewrite proofread' }
			'compare-word' { '比较 合并 Word 回传稿 差异 compare merge docx' }
			'import-word' { '导入 Word 文档 预览 草稿 office docx import' }
			'paper:docx' { '导出 Word 文档 副本 office docx export' }
			'paper:show' { '打印 页面设置 导出 PDF print export layout' }
			'paper:toggle' { '分页 连续 page view' }
			'object:edit' { '图片 公式 代码块 image equation code' }
			'structure:toc' { '自动目录 table of contents' }
			'plugin:workbench' { '宏工作台 macro workbench' }
			'plugin:studio' { '插件编写 plugin studio' }
			'style:templates' { '文档模板 templates' }
			'review:show' { '审阅 批注 修订 review comment' }
			else { '' }
		}
		rows << QuickCommand{ids.len, group, item.title, label, group + ' ' + item.title + ' ' + aliases + ' ' + item.id + ' ' + label}
		ids << item.id
	}
}

fn (window &DesktopWindow) pick_command() {
	if studio_is_key() || window.about_open || window.settings_open || visual_has_marked_text() {
		return
	}
	mut ids := []string{}
	mut rows := []QuickCommand{}
	menus := window.document_menus()
	for menu in menus { collect_commands(menu.title, menu.items, mut rows, mut ids) }
	app := window.current()
	id, src := app.id, app.source
	result := C.vmd_pick_command(json2.encode(rows).str, window.preferences.chinese())
	if result >= 0 && result < ids.len && window.current().id == id && app.source == src && !studio_is_key() {
		on_action(ids[result])
	}
}

fn (mut window DesktopWindow) document_context(event voidptr) bool {
	mut app := window.current()
	if window.about_open || window.settings_open || window.search.visible || app.mode == .source || app.id == '' || visual_has_marked_text() || app.visual.pending_lines > 0 {
		return false
	}
	frame := app.content_frame(ui.bounds())
	x := C.vmd_context_coordinate(event, false) - frame.x - reader_inset(frame.width) + app.horizontal_offset()
	y := C.vmd_context_coordinate(event, true) - frame.y + ui.scroll_offset(ui.text_view_scroll_id(preview_id))
	lay := app.reader_display_layout(frame)
	hit := app.sheet_pointer_item(lay, x, y) or { return false }
	block_index := visual_navigation_block(app.preview.visual_blocks, hit) or { return false }
	block := app.preview.visual_blocks[block_index]
	line := lay.lines[hit.line] or { return false }
	if y < line.frame.y || y > line.frame.y + line.frame.height { return false }
	at := visual_pointer_offset(lay, hit, x, ui.text_view_colors(desktop_theme()))
	mut choices := []string{}
	if app.mode == .edit && !app.review.tracking {
		if block.kind == .table_cell { choices << 'grid:edit' }
		if block.kind == .paragraph { choices << 'paper:paragraph' }
		if block.kind == .code_block || block.kind == .paragraph { choices << 'object:edit' }
	}
	choices << ['inspector:show', 'style:show', 'review:show', 'paper:toggle', 'commands']
	mut entries := []ui.MenuItem{}
	menus := window.document_menus()
	for key in choices {
		if key in ['inspector:show', 'commands'] && entries.len > 0 && !entries.last().separator {
			entries << ui.MenuItem{separator: true}
		}
		for menu in menus {
			for item in menu.items {
				if item.id == key && item.enabled {
					shortcut := ui.menu_shortcut_label(item.shortcut)
					entries << ui.MenuItem{
						...item
						title: item.title + if shortcut == '' {
							''
						} else {
							'    ' + shortcut
						}
					}
				}
			}
		}
	}
	menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
	defer { macos.release(menu) }
	mut ids := []string{}
	append_native_menu_commands(menu, entries, mut ids)
	id, src := app.id, app.source
	selected := C.vmd_run_tab_context_menu(event, menu)
	if selected <= 0 || selected > ids.len || window.current().id != id || app.source != src {
		return true
	}
	key := ids[selected - 1]
	if key in ['inspector:show', 'grid:edit', 'paper:paragraph', 'object:edit'] && (app.visual.active != block_index || app.current_blank() != none || app.visual.selection.range() != none) {
		app.visual.selection = VisualSelection{}
		app.visual.blank = none
		app.visual.active = block_index
		app.set_source_caret(block.source_position(at))
		app.refresh_visual_at_scroll()
		app.restore_visual_selection()
	}
	on_action(key)
	return true
}
