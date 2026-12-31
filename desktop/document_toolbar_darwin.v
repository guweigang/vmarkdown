module main

import macos
import math
import ui

// Keep the symbol independent of the selected font and the full button hit area.
fn menu_caption(id string, title string, frame ui.Rect, box ui.BoxStyle, style ui.TextStyle) ui.Element {
	icon := 12.0
	gap := 5.0
	width := math.min(math.ceil(ui.measure_text_width(title, style)), frame.width - icon - gap - 8)
	x := math.floor((frame.width - width - icon - gap) / 2)
	button := ui.button(id, '', ui.rect(0, 0, frame.width, frame.height), ui.BoxStyle{ transparent: true }, ui.TextStyle{})
	return ui.view('', frame, box, [
		ui.label('', title, ui.rect(x, 0, width, frame.height), style),
		ui.Element{ ...ui.image('', 'symbol:chevron.down', ui.rect(x + width + gap,
			(frame.height - icon) / 2, icon, icon)), text_style: ui.TextStyle{ color: style.color } },
		ui.Element{ ...button, accessibility_label: title },
	])
}

fn refresh_sidebar_menu(_ voidptr) {
	(unsafe { desktop }).install_menus()
}

// Only restore an inspector hidden by layout. A deliberate close or a
// different task always takes precedence over the width transition.
fn (mut app Desktop) fit_format_sidebar(width f64) bool {
	if width <= 0 || app.id == '' { return false }
	compact := width < 690 || (app.navigation != .none && width < 850)
	if !compact { app.compact_override = false }
	if app.sidebar_tab != .properties {
		app.compact_inspector = false
		return false
	}
	if compact && app.sidebar_visible && !app.compact_override {
		app.compact_inspector = true
		app.sidebar_visible = false
		return true
	}
	if !compact && app.compact_inspector {
		app.compact_inspector = false
		app.sidebar_visible = true
		return true
	}
	return false
}

struct WindowTool {
	id     string
	label  string
	icon   string
	active bool
}

// The fixed actions stay in the same order when an insertion group collapses.
const document_glyph_size = 22.0
const toolbar_full_insert_width = 740.0
const toolbar_zoom_width = 676.0

fn (app &Desktop) delivery_item(id string, zh bool) ui.MenuItem {
	native := native_path(app.path)
	ready := app.id != '' && app.review.draft == none && !app.review.tracking
	match id {
		'native-save' {
			title := if native {
				if zh { '另存为 MDocX…' } else { 'Save As MDocX…' }
			} else {
				if zh { '创建 MDocX 副本…' } else { 'Create MDocX Copy…' }
			}
			return ui.MenuItem{ id: id, title: title, enabled: ready }
		}
		'native-share' {
			return ui.MenuItem{ id: id, title: if zh { '存储审阅副本…' } else { 'Save Review Copy…' },
				enabled: native && ready && !app.dirty() }
		}
		'markdown-export' { return markdown_export_item(zh, native && ready) }
		'paper:docx' {
			return ui.MenuItem{ id: id, title: if zh { '导出 Word 文档…' } else { 'Export Word Document…' }, enabled: app.id != '' }
		}
		'paper:show' {
			return ui.MenuItem{ id: id, title: if zh { '页面设置与导出 PDF…' } else { 'Page Setup & Export PDF…' },
				shortcut: 'cmd+p', enabled: app.id != '' }
		}
		else { panic('Unknown delivery action: ' + id) }
	}
}

fn (app &Desktop) link_items(zh bool) []ui.MenuItem {
	return [
		ui.MenuItem{ id: 'online-share', title: if zh { '创建分享链接…' } else { 'Create Share Link…' },
			enabled: app.id != '' && app.review.draft == none },
		online_manage_item(zh),
	]
}

fn (window &DesktopWindow) document_toolbar(width f64, theme ui.ComponentTheme) ui.Element {
	app := window.current()
	zh := window.preferences.chinese()
	visible := app.sidebar_visible && app.id != ''
	size := toolbar_control_size
	top := (header_height - size) / 2
	// In full screen the traffic lights live in a transient AppKit overlay.
	// The entire header clears the overlay vertically, including the menu anchor.
	view_x := if C.vmd_document_full_screen(ui.native_window_handle()) { header_edge_inset } else { 95.0 }
	title_x := view_x + size + 14
	mut controls := [toolbar_glass('navigation', view_x, size, header_height),
		toolbar_icon_at('chrome:view', tr(.view), 'sidebar.left', ui.rect(view_x, top, size, size), document_glyph_size, window.left_width(width) > 0, theme)]
	mut groups := [][]WindowTool{}
	add := WindowTool{'new-tab', tr(.new_tab), 'plus.square', false}
	if app.id == '' {
		groups << [WindowTool{'chrome:open', tr(.open), 'folder', false}, add]
	} else {
		if width >= 600 { groups << [add] }
		can_insert := app.editing_surface() && !app.review.tracking
		if width < toolbar_zoom_width {
			groups << [WindowTool{'chrome:more', if zh { '更多工具' } else { 'More Tools' }, 'ellipsis', false}]
		} else if width < toolbar_full_insert_width && can_insert {
			groups << [WindowTool{'chrome:insert', if zh { '插入' } else { 'Insert' }, 'text.badge.plus', false}]
		} else if can_insert {
			groups << [
				WindowTool{'chrome:table', if zh { '插入表格' } else { 'Insert Table' }, 'tablecells', false},
				WindowTool{'chrome:insert', if zh { '插入' } else { 'Insert' }, 'text.badge.plus', false},
				WindowTool{'chrome:image', if zh { '插入图片' } else { 'Insert Image' }, 'photo', false},
			]
		}
		groups << [
			WindowTool{'chrome:review', tr(.review_title), 'text.bubble', visible && app.sidebar_tab == .review},
			WindowTool{'chrome:ai', if zh { 'AI 助手' } else { 'AI Assistant' }, 'sparkles', visible && app.sidebar_tab == .agent},
		]
		if width >= toolbar_zoom_width {
			percent := if app.paged && app.mode != .source {
				int(math.round(app.sheets.scale * 100))
			} else {
				0
			}
			groups << [WindowTool{'chrome:zoom', if percent > 0 {
				'${percent}%'
			} else {
				if zh { '分页' } else { 'Pages' }
			}, '', false}]
		}
		groups << [WindowTool{'chrome:share', if zh { '分享与导出' } else { 'Share & Export' }, 'square.and.arrow.up', false}]
		groups << [
			WindowTool{'inspector:show', if zh { '格式' } else { 'Format' }, 'paintbrush', visible && (app.sidebar_tab == .styles || (app.sidebar_tab == .properties && !app.inspect_document))},
			WindowTool{'inspector:document', if zh {'文稿'}else{'Document'}, 'doc.text', visible && app.sidebar_tab == .properties && app.inspect_document},
		]
	}
	mut right := width - header_edge_inset - size
	controls << account_control(ui.rect(right, top, size, size), zh, theme)
	gap := if width < 780 { 4.0 } else { 8.0 }
	right -= gap
	for i := groups.len - 1; i >= 0; i-- {
		group := groups[i]
		w := if group[0].icon == '' { 80.0 } else { size + header_action_step * (group.len - 1) }
		right -= w
		controls << toolbar_glass('group-${group[0].id}', right, w, header_height)
		for j, t in group {
			if t.icon == '' {
				controls << menu_caption(t.id, t.label, ui.rect(right, top, w, size), ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: 13, bold: true, color: theme.foreground, align: .center })
			} else {
				controls << toolbar_icon_at(t.id, t.label, t.icon, ui.rect(right + j * header_action_step, top, size, size), document_glyph_size, t.active, theme)
			}
		}
		right -= gap
	}
	title := if app.id == '' { 'MarkDocX' } else { app.title() }
	dirty := app.id != '' && app.dirty() && window.documents.len == 1
	if dirty {
		controls << ui.with_tooltip(ui.view('title-dirty', ui.rect(title_x, header_height / 2 - 4, 8, 8), ui.BoxStyle{ bg: 0xffbc20, radius: 4 }, []), tr(.unsaved_tab))
	}
	x := if dirty { title_x + 16 } else { title_x }
	// A long filename takes priority over the optional copy hint.
	label := if zh { '创建 MDocX 副本' } else { 'Create MDocX Copy' }
	title_style := ui.TextStyle{ size: 15, bold: true, color: theme.foreground }
	hint_style := ui.TextStyle{ size: 12, color: theme.muted_foreground, align: .center }
	hint_width := math.ceil(ui.measure_text_width(label, hint_style)) + 34
	if app.path.to_lower().ends_with('.md') && !app.format_hint_hidden && !C.mdx_hint_disabled()
		&& width >= 840 && right - x >= hint_width + math.max(122.0, ui.measure_text_width(title, title_style) + 24) {
		right -= hint_width
		tip := if zh { '创建独立副本，保留原稿、图片、排版和审阅记录' } else { 'Keep the original and include images, layout and reviews in a new copy.' }
		controls << ui.with_tooltip(menu_caption('chrome:convert', label, ui.rect(right, top, hint_width, size),
			ui.BoxStyle{ transparent: true }, hint_style), tip)
	}
	controls << ui.with_tooltip(ui.label('document-title', title, ui.rect(x, top, math.max(0, right - x), size), title_style), title)
	if window.documents.len > 1 {
		config := window.tab_config(width, theme)
		if bar := ui.tab_bar(config) {
			// Draw the glass around the same frame used for selection and hit testing.
			r := config.frame
			controls << control_glass('tab-rail', ui.rect(r.x - tab_rail_outset, r.y - tab_rail_outset,
				r.width + 2 * tab_rail_outset, r.height + 2 * tab_rail_outset), theme)
			controls << tint_glass_tab_selection(bar, theme.foreground)
		}
	}
	return ui.view('document-header', ui.rect(0, C.vmd_document_toolbar_inset(ui.native_window_handle()), width, window.header_extent()), ui.BoxStyle{ bg: theme.background, border_bottom: 1, border_color: theme.border }, controls)
}

fn (window &DesktopWindow) toolbar_menu(key string) []ui.MenuItem {
	app := window.current()
	zh := window.preferences.chinese()
	sep := ui.MenuItem{ separator: true }
	if key == 'chrome:convert' {
        return [
          app.delivery_item('native-save', zh),
          ui.MenuItem{id:'dismiss-format',title:if zh {'暂不转换'}else{'Not Now'}},
          ui.MenuItem{id:'disable-format',title:if zh {'不再提示'}else{'Don’t Show Again'}}]
    }
    if key == 'chrome:zoom' {
		mut sizes := window.paper_view_menu()[0].items.clone()
		sizes.prepend([
			ui.MenuItem{ id: 'paper:toggle', title: tr(.paged_preview), checked: app.paged && app.mode != .source },
			sep,
		])
		return sizes
	}
	if key == 'chrome:insert' {
		mut entries := [
			ui.MenuItem{ id: 'chrome:table', title: if zh { '表格' } else { 'Table' } },
			ui.MenuItem{ id: 'chrome:image', title: if zh { '图片…' } else { 'Image…' } },
			sep,
			ui.MenuItem{ id: 'paper:break', title: tr(.insert_page_break) },
		]
		entries << window.structure_menu().items.filter(it.id in ['structure:toc', 'structure:foot',
			'structure:fig', 'structure:table', 'structure:ref'])
		return entries
	}
	if key == 'chrome:more' {
		mut items := [ui.MenuItem{ id: 'new-tab', title: tr(.new_tab) }, sep]
		if app.editing_surface() && !app.review.tracking {
			items << ui.MenuItem{ title: if zh { '插入' } else { 'Insert' }, items: window.toolbar_menu('chrome:insert') }
			items << sep
		}
		items << window.toolbar_menu('chrome:zoom')
		return items
	}
	if key == 'chrome:share' {
		mut entries := app.link_items(zh)
		entries << sep
		if native_path(app.path) {
			entries << app.delivery_item('native-share', zh)
		}
		entries << app.delivery_item('native-save', zh)
		entries << sep
		if native_path(app.path) {
			entries << app.delivery_item('markdown-export', zh)
		}
		entries << app.delivery_item('paper:docx', zh)
		entries << app.delivery_item('paper:show', zh)
		return entries
	}
	if app.id == '' { return window.workspace_menu_items() }
	mut entries := [
		ui.MenuItem{ id: 'paper:toggle', title: tr(.paged_preview), checked: app.paged && app.mode != .source },
		ui.MenuItem{ id: if app.mode == .source { 'edit' } else { 'source' }, title: tr(.source), checked: app.mode == .source },
		ui.MenuItem{ id: 'read-only', title: tr(.read_only_mode), checked: app.read_only },
		sep,
		ui.MenuItem{ id: 'toggle-directory', title: if zh {'文件树'}else{'Files'}, checked: window.directory_width(ui.bounds().width) > 0 },
		ui.MenuItem{ id: 'chrome:pages', title: if zh {
			'页面缩略图'
		} else {
			'Page Thumbnails'
		}, checked: app.navigation == .pages && app.navigation_width(ui.bounds().width) > 0 },
		ui.MenuItem{ id: 'show-outline', title: tr(.outline), checked: app.navigation == .outline && app.navigation_width(ui.bounds().width) > 0 },
		ui.MenuItem{ id: 'chrome:only', title: if zh { '仅文稿' } else { 'Document Only' }, checked: !app.sidebar_visible && window.left_width(ui.bounds().width) == 0 },
		sep,
	]
	entries << window.inspector_items()
	entries << [
		sep,
		ui.MenuItem{ id: 'workspace-search-open', title: tr(.workspace_search) },
		ui.MenuItem{ id: 'paper:ruler', title: if zh { '水平标尺' } else { 'Horizontal Ruler' }, checked: app.ruler_visible(), enabled: !app.read_only && app.mode == .edit },
		ui.MenuItem{ id: 'commands', title: command_title(zh) },
	]
	entries << ui.MenuItem{ title: tr(.workspace_more), items: window.workspace_menu_items() }
	return entries
}

fn (mut window DesktopWindow) toolbar_action(key string) {
	mut app := window.current()
	if key == 'chrome:account' {
		C.mdx_show_account(ui.native_window_handle(), ui.bounds().width - header_edge_inset - toolbar_control_size / 2,
			C.vmd_document_toolbar_inset(ui.native_window_handle()) + header_height - 4, window.preferences.chinese())
		return
	}
	if key == 'chrome:open' {
		on_action('open')
		return
	}
	if key == 'chrome:pages' {
		window.navigate(.pages)
		return
	}
	if key == 'chrome:outline' {
		window.navigate(.outline)
		return
	}
	if key == 'chrome:hide-nav' {
		window.navigate(.none)
		return
	}
	if key.starts_with('chrome:page:') {
		app.go_to_sheet(key.all_after_last(':').int())
		return
	}
	if key == 'chrome:only' {
		if app.navigation != .none { window.navigate(.none) }
		if window.directory_width(ui.bounds().width) > 0 { window.toggle_directory() }
		if app.sidebar_visible { app.toggle_sidebar() }
		return
	}
	if key == 'chrome:close' {
		on_action('toggle-sidebar')
		return
	}
	if key == 'chrome:refresh-versions' {
		if app.sidebar_visible && app.sidebar_tab == .versions {
			app.refresh_versions()
			ui.refresh()
		}
		return
	}
	if key in ['chrome:review', 'chrome:ai', 'chrome:versions'] {
		if app.id == '' { return }
		tab := match key {
			'chrome:ai' { SidebarTab.agent }
			'chrome:review' { SidebarTab.review }
			else { SidebarTab.versions }
		}
		if key != 'chrome:versions' && app.sidebar_visible && app.sidebar_tab == tab {
			app.toggle_sidebar()
		} else if tab == .review {
			window.show_review_tab(mut app)
		} else {
			app.select_sidebar_tab(tab)
		}
		return
	}
	if key in ['chrome:table', 'chrome:image'] {
		if !app.editing_surface() || app.review.tracking || app.id == '' { return }
		zh := window.preferences.chinese()
		mut body := if zh { '| 第一列 | 第二列 | 第三列 |' } else { '| A | B | C |' }
		body += '\n| --- | --- | --- |\n| | | |\n| | | |'
		if key == 'chrome:image' {
			paths := ui.open_file_dialog(
				title:   if zh { '插入图片' } else { 'Insert Image' }
				filters: [ui.FileDialogFilter{
					name:       'Image'
					extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'tiff', 'bmp']
				}]
			)
			if paths.len == 0 || window.current().id != app.id { return }
			body = dropped_image(paths[0], app.path) or {
				ui.alert('MarkDocX', tr(.visual_edit_source))
				return
			}
		}
		if !app.insert_clipboard(ClipboardMarkdown{ text: body, block: true }) {
			ui.alert('MarkDocX', if zh {
				'请先将光标放在普通正文段落或空行中。'
			} else {
				'Place the caret in a plain paragraph or an empty line first.'
			})
		}
		return
	}
	if key !in ['chrome:more', 'chrome:convert','chrome:view', 'chrome:share', 'chrome:zoom', 'chrome:insert'] { return }
	menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
	defer { macos.release(menu) }
	mut ids := []string{}
	append_native_menu_commands(menu, window.toolbar_menu(key), mut ids)
	header := window.document_toolbar(ui.bounds().width, desktop_theme())
	item := header.children.filter(it.id == key || it.children.any(it.id == key))[0] or { return }
	n := C.vmd_run_workspace_menu(ui.native_window_handle(), menu, item.frame.x, header.frame.y + item.frame.y + item.frame.height + 2)
	if n > 0 && n <= ids.len && window.current().id == app.id { on_action(ids[n - 1]) }
}
