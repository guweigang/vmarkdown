module main

import math
import ui

const sidebar_tabs_id = 'sidebar-tabs'
const outline_scroll_id = 'outline-list'
const review_scroll_id = 'review-panel-list'
const outline_row_height = 28.0
const outline_scroll_step = 4

fn outline_visible_rows(count int, height f64, offset f64) (int, int) {
	tops := math.max(0, count * outline_row_height - height)
	top := math.min(tops, math.max(0, offset))
	row := int(top / outline_row_height)
	first := math.max(0, (row / outline_scroll_step - 1) * outline_scroll_step)
	end := math.min(count, row + int(math.ceil(height / outline_row_height)) + outline_scroll_step * 2)
	return first, end
}

struct VersionEvent {
	kind     string
	round_id string
	who      string
	digest   string
	source   string
	stamp    i64
	summary  string
}

enum SidebarTab {
	outline
	review
	styles
	properties
	agent
	versions
}

fn (tab SidebarTab) workspace_panel() bool {
	return tab in [.review, .agent, .versions]
}

fn (tab SidebarTab) scroll_id() string {
	return match tab {
		.outline { outline_scroll_id }
		.review { review_scroll_id }
		.styles { 'style-scroll' }
		.properties { 'property-scroll' }
		.agent { 'agent-scroll' }
		.versions { 'versions-scroll' }
	}
}

fn sidebar_selection_color(dark bool) u32 {
	return if dark { u32(0x424145) } else { u32(0xe5e4e8) }
}

fn sidebar_tab_theme(theme ui.ComponentTheme) ui.ComponentTheme {
	$if windows {
		return ui.ComponentTheme{ ...theme, background: theme.muted }
	}
	return ui.ComponentTheme{
		...theme
		primary:            sidebar_selection_color(desktop_is_dark())
		primary_foreground: theme.foreground
	}
}

fn (app &Desktop) sidebar_config(width f64, theme ui.ComponentTheme) ui.TabBarConfig {
	variant := $if windows { ui.TabVariant.underline } $else { ui.TabVariant.pill }
	show_icons := $if windows { false } $else { true }
	config := ui.TabBarConfig{
		id:                  sidebar_tabs_id
		frame:               ui.rect(10, 6, math.max(0, width - 20),
			ui.tab_bar_height(variant, .medium))
		items:               [
			ui.TabBarItem{
				id:                  'outline'
				icon:                if show_icons { 'list.bullet' } else { '' }
				label:               tr(.outline)
				accessibility_label: tr(.outline)
			},
			ui.TabBarItem{
				id:                  'review'
				icon:                if show_icons { 'bubble.left' } else { '' }
				label:               tr(.review_title)
				accessibility_label: tr(.review_title)
			},
		]
		state:               ui.TabBarState{ selected: app.sidebar_tab.str() }
		variant:             variant
		fill:                true
		size:                .medium
		min_tab_width:       52
		animate:             false
		theme:               sidebar_tab_theme(theme)
		accessibility_label: tr(.sidebar)
	}
	$if macos {
		mut items := config.items.clone()
		items << ui.TabBarItem{ id: 'styles', icon: 'paintbrush', label: style_tab_title(), accessibility_label: style_tab_title() }
		title := property_title()
		items << ui.TabBarItem{ id: 'properties', icon: 'slider.horizontal.3', label: title, accessibility_label: title }
		items << ui.TabBarItem{ id: 'agent', icon: 'star', label: 'AI', accessibility_label: 'AI', tooltip: 'AI' }
		return fit_sidebar_tabs(ui.TabBarConfig{ ...config, items: items, min_tab_width: 26 }, [
			'list.bullet',
			'bubble.left',
			'paintbrush',
			'slider.horizontal.3',
			'star',
		])
	}
	return fit_sidebar_tabs(config, ['list.bullet', 'bubble.left'])
}

fn fit_sidebar_tabs(config ui.TabBarConfig, icons []string) ui.TabBarConfig {
	layout := ui.tab_bar_layout(config) or { return config }
	if layout.length <= layout.strip.width {
		return config
	}
	// Prefer short text labels to icon-only tabs when four translated names fit.
	if config.items.len >= 4 {
		labels := config.items.map(ui.TabBarItem{ ...it, icon: '', tooltip: it.accessibility_label })
		text_only := ui.TabBarConfig{ ...config, size: .small, items: labels }
		if fit := ui.tab_bar_layout(text_only) {
			if !fit.scrolls { return text_only }
		}
	}
	mut compact := []ui.TabBarItem{cap: config.items.len}
	for i, item in config.items {
		compact << ui.TabBarItem{
			...item
			icon:    icons[i]
			label:   ''
			tooltip: item.accessibility_label
		}
	}
	// Icon-only pills derive their width from their height. Five medium
	// pills need 201pt including spacing. Keep the header height stable.
	if compact.len == 5 && config.frame.width < 201 {
		height := if config.frame.width < 156 { 22.0 } else { 24.0 }
		return ui.TabBarConfig{ ...config, items: compact, size: .small,
			frame: ui.rect(6, (44 - height) / 2, config.frame.width + 8, height) }
	}
	if compact.len >= 4 && config.frame.width < 176 {
		return ui.TabBarConfig{ ...config, items: compact, size: .small,
			frame: ui.rect(6, 9, config.frame.width + 8, 26) }
	}
	return ui.TabBarConfig{ ...config, items: compact }
}

fn (app &Desktop) sidebar(x f64, width f64, height f64, theme ui.ComponentTheme) ui.Element {
	config := app.sidebar_config(width, theme)
	y := $if macos { nav_header } $else { config.frame.y + config.frame.height + 9 }
	divider_width := 1.0
	content_width := math.max(0, width - divider_width)
	content_height := math.max(0, height - y)
	content := match app.sidebar_tab {
		.outline { app.outline_content(content_width, content_height, theme) }
		.review { app.review_content(content_width, content_height, theme) }
		.styles { app.style_sidebar(content_width, content_height, theme) }
		.versions {
			$if macos { app.version_sidebar(content_width, content_height, theme) }
			$else { app.outline_content(content_width, content_height, theme) }
		}
		.agent {
			$if macos { app.agent_sidebar(content_width, content_height, theme) }
			$else { app.outline_content(content_width, content_height, theme) }
		}
		.properties {
			$if macos { app.property_sidebar(content_width, content_height, theme) }
			$else { app.outline_content(content_width, content_height, theme) }
		}
	}
	mut children := [
		ui.view('sidebar-content', ui.rect(divider_width, y, content_width, content_height),
			ui.BoxStyle{ transparent: true }, [content]),
	]
	$if macos {
		zh := (unsafe { desktop }).preferences.chinese()
		title := match app.sidebar_tab {
			.outline { tr(.outline) }
			.review { tr(.review_title) }
			.versions { 'Versions' }
			.styles { style_tab_title() }
			.agent { if zh { 'AI 对话' } else { 'AI Chat' } }
			.properties { app.properties(zh).title }
		}
		if app.sidebar_tab.workspace_panel() {
			children << app.workspace_header(content_width, y, theme, zh)
		} else {
			mut header := [
				ui.label('sidebar-heading', title, ui.rect(34, 0, content_width - 68, y),
					ui.TextStyle{ size: 13, bold: true, align: .center, color: theme.foreground }),
				toolbar_icon_at('chrome:close', tr(.hide_sidebar), 'xmark',
					ui.rect(content_width - 33, (y - 28) / 2, 28, 28), 13, false, theme),
			]
			if app.sidebar_tab == .styles {
				header << toolbar_icon_at('inspector:back', if zh { '返回格式' } else { 'Back to Format' },
					'chevron.left', ui.rect(5, (y - 28) / 2, 28, 28), 14, false, theme)
			}
			children << ui.view('sidebar-tab-header', ui.rect(divider_width, 0, content_width, y),
				ui.BoxStyle{ bg: theme.muted, border_bottom: 1, border_color: theme.border }, header)
		}
	} $else {
		if tabs := ui.tab_bar(config) { children << tabs }
	}
	return ui.Element{...ui.view('right-sidebar', ui.rect(x, document_top(), width, height),
		ui.BoxStyle{ bg: theme.muted, border_left: 1, border_color: theme.border }, children),key:'document-sidebar'}
}

fn (mut app Desktop) track_outline_scroll() {
	index := int(SidebarTab.outline)
	previous := app.sidebar_offsets[index]
	current := ui.scroll_offset(outline_scroll_id)
	app.sidebar_offsets[index] = current
	// Nearby rows are already mounted, so sub-row scrolling needs no rebuild.
	step := outline_scroll_step * outline_row_height
	if int(previous / step) != int(current / step) {
		ui.request_refresh()
	}
}

fn (mut app Desktop) capture_sidebar_scroll() {
	if app.sidebar_visible {
		app.sidebar_offsets[int(app.sidebar_tab)] = ui.scroll_offset(app.sidebar_tab.scroll_id())
	}
}

fn (app &Desktop) restore_sidebar_scroll() {
	if app.sidebar_visible {
		ui.scroll_to_offset(app.sidebar_tab.scroll_id(), app.sidebar_offsets[int(app.sidebar_tab)])
	}
}

fn (mut app Desktop) select_sidebar_tab(tab SidebarTab) {
	bounds := ui.bounds()
	before := app.content_frame(bounds).width
	if tab in [.agent,.review] { app.load_agent() }
	$if macos {
		if tab == .versions { app.refresh_versions() }
	}
	if app.sidebar_tab != tab {
		app.capture_sidebar_scroll()
		app.sidebar_tab = tab
	}
	if !app.sidebar_visible {
		app.toggle_sidebar()
	} else {
		app.reflow_document(before, app.content_frame(bounds).width)
		app.restore_sidebar_scroll()
		$if macos { (unsafe { desktop }).install_menus() }
	}
}

fn (mut window DesktopWindow) handle_sidebar_action(action string) bool {
	mut app := window.current()
	if action == 'review:show' {
		if app.id != '' {
			window.show_review_tab(mut app)
		}
		return true
	}
	if !app.sidebar_visible || !action.starts_with(sidebar_tabs_id + ':component:') {
		return false
	}
	bounds := ui.bounds()
	width := bounds.width - workspace_left(bounds.width) - app.content_frame(bounds).width
	step := ui.tab_bar_update(app.sidebar_config(width, desktop_theme()), action) or { return true }
	if step.selected {
		if step.state.selected == 'agent' {
			app.select_sidebar_tab(.agent)
		} else if step.state.selected == 'review' {
			window.show_review_tab(mut app)
		} else if step.state.selected == 'properties' {
			app.select_sidebar_tab(.properties)
		} else if step.state.selected == 'styles' {
			app.select_sidebar_tab(.styles)
		} else {
			app.select_sidebar_tab(.outline)
		}
	}
	return true
}

fn (window &DesktopWindow) show_review_tab(mut app Desktop) {
	app.select_sidebar_tab(.review)
	if app.path != '' && !app.review.loaded {
		window.load_review_entries(mut app) or { ui.alert(tr(.review_title), err.msg()) }
		ui.refresh()
	}
}
