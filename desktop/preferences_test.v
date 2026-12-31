module main

import ui

fn test_search_is_to_the_right_of_new_tab_without_overlapping_the_rail() {
	mut window := DesktopWindow{}
	window.new_tab()
	theme := desktop_theme()
	header := window.tab_header(1080, theme)
	$if macos {
		assert header.children.any(it.children.any(it.id == 'new-tab'))
		assert !header.children.any(it.id == tabs_id)
		return
	}
	button := header.children.filter(it.id == 'new-tab' || it.children.any(it.id == 'new-tab'))[0].frame
	search := header.children.filter(it.id == 'workspace-search-open'
		|| it.children.any(it.id == 'workspace-search-open'))[0].frame
	tabs := window.tab_config(1080, theme).frame
	assert button.y + button.height / 2 == tabs.y + tabs.height / 2
	assert search.y == button.y
	assert tabs.x + tabs.width < button.x
	assert button.x + button.width < search.x
	assert search.x + search.width < 1080
}

fn test_language_override_and_system_fallback() {
	mut prefs := DesktopPreferences{ system_language: .chinese }
	assert translated(.new_tab, prefs.chinese()) == '新建标签页'
	assert translated(.read_mode, prefs.chinese()) == '浏览'
	prefs.language = .english
	assert translated(.new_tab, prefs.chinese()) == 'New Tab'
	assert translated(.read_mode, prefs.chinese()) == 'Read'
	prefs.system_language = .english
	prefs.language = .chinese
	assert translated(.outline, prefs.chinese()) == '大纲'
}

fn test_appearance_overrides_system() {
	assert DesktopPreferences{ appearance: .dark }.dark()
	assert !DesktopPreferences{ appearance: .light }.dark()
}

fn test_right_sidebar_switches_content_independently_of_document_tabs() {
	mut window := DesktopWindow{}
	window.new_tab()
	mut first := window.current()
	theme := desktop_theme()
	default_tabs := first.sidebar_config(250, theme)
	assert default_tabs.items.map(it.id) == $if macos {['outline','review','styles','properties','agent']} $else {['outline','review']}
	assert default_tabs.state.selected == $if macos {'properties'} $else {'outline'}
	first.sidebar_tab = .outline
	assert first.sidebar(720, 250, 580, theme).children[0].children[0].id == outline_scroll_id
	first.sidebar_tab = .review
	assert first.sidebar_config(250, theme).state.selected == 'review'
	assert first.sidebar(720, 250, 580, theme).children[0].children[0].id == 'review-save-first'
	window.new_tab()
	assert window.current().sidebar_config(250, theme).state.selected == default_tabs.state.selected
	assert first.sidebar_config(250, theme).state.selected == 'review'
}

fn test_sidebar_keeps_all_tabs_visible_at_minimum_width() {
	app := Desktop{}
	theme := desktop_theme()
	for width in int(outline_min_width) .. 481 {
		config := app.sidebar_config(width, theme)
		layout := ui.tab_bar_layout(config) or { panic(err) }
		assert !layout.scrolls
		assert config.items.map(it.accessibility_label) == $if macos {[tr(.outline),tr(.review_title),style_tab_title(),property_title(),'AI']} $else {[tr(.outline),tr(.review_title)]}
	}
}

fn test_document_shortcuts_use_the_platform_modifier_and_enabled_menu_actions() {
	mut window := DesktopWindow{}
	primary := ui.KeyEvent{ cmd: desktop_uses_appkit, ctrl: !desktop_uses_appkit }
	empty := window.document_menus()
	assert document_menu_key(empty, ui.KeyEvent{ ...primary, code: .t })? == 'new-tab'
	assert document_menu_key(empty, ui.KeyEvent{ ...primary, code: .w }) == none

	window.new_tab()
	assert document_menu_key(window.document_menus(), ui.KeyEvent{ code: .tab, ctrl: true }) == none
	window.new_tab()
	menus := window.document_menus()
	assert document_menu_key(menus, ui.KeyEvent{ ...primary, code: .w })? == 'close'
	assert document_menu_key(menus, ui.KeyEvent{ ...primary, code: .o })? == 'open'
	assert document_menu_key(menus, ui.KeyEvent{ ...primary, code: .o, shift: true })? == 'open-directory'
	assert document_menu_key(menus, ui.KeyEvent{ ...primary, code: .s })? == 'save'
	assert document_menu_key(menus, ui.KeyEvent{ ...primary, code: ._2 })? == 'read-only'
	assert document_menu_key(menus, ui.KeyEvent{ ...primary, code: ._3 })? == 'source'
	assert document_menu_key(menus, ui.KeyEvent{ code: .tab, ctrl: true })? == 'tab-next'
	assert document_menu_key(menus, ui.KeyEvent{ code: .tab, ctrl: true, shift: true })? == 'tab-previous'
	assert document_menu_key(menus, ui.KeyEvent{ code: .t }) == none
	assert document_menu_key(menus, ui.KeyEvent{ code: .w, cmd: !primary.cmd, ctrl: !primary.ctrl }) == none
}

fn test_glass_tab_rail_surrounds_a_translucent_selected_pill_when_tabs_scroll() {
	mut window := DesktopWindow{}
	for _ in 0 .. 18 {
		window.new_tab()
	}
	theme := desktop_theme()
	header := window.tab_header(740, theme)
	bar := header.children.filter(it.id == tabs_id)[0]
	strip := bar.children.filter(it.id == ui.tab_bar_scroll_id(tabs_id))[0]
	$if windows {
		assert header.children.all(it.id != 'toolbar-glass-tab-rail')
		assert window.tab_config(740, theme).variant == .tab
		assert strip.children.len >= 8
	} $else {
		rail := header.children.filter(it.id == 'toolbar-glass-tab-rail')[0]
		indicator := strip.children.filter(it.key.starts_with('indicator:'))[0]
		assert rail.frame.x < bar.frame.x
		assert rail.frame.x + rail.frame.width > bar.frame.x + bar.frame.width
		assert strip.box.transparent
		assert indicator.box.opacity == 0.12
	}
}

$if windows {
	fn test_windows_document_tab_keeps_its_width_and_toolbar_stays_inside_header() {
		mut window := DesktopWindow{}
		window.new_tab()
		theme := desktop_theme()
		config := window.tab_config(1050, theme)
		layout := ui.tab_bar_layout(config)!
		assert layout.tabs[0].width <= config.max_tab_width
		assert config.frame.y + config.frame.height == header_height
		header := window.tab_header(1050, theme)
		new_tab := header.children.filter(it.id == 'new-tab')[0]
		search := header.children.filter(it.id == 'workspace-search-open')[0]
		assert new_tab.frame.y == search.frame.y
		assert new_tab.frame.y + new_tab.frame.height <= header_height
		assert new_tab.frame.x + new_tab.frame.width < search.frame.x
	}
}

fn test_macos_defaults_do_not_open_as_documents() {
	$if macos {
		assert macos_document_paths(['-DesktopAppearance', 'dark', 'one.md', '-DesktopLanguage',
			'chinese', 'light', 'two.md']) == ['one.md', 'light', 'two.md']
		assert macos_document_paths(['-DesktopAppearance', 'light']) == []
	}
}

fn test_mac_primary_actions_use_template_blue_in_both_appearances() {
	$if macos {
		for dark in [false, true] {
			theme := ui.component_theme_default_set().theme(dark)
			frame := ui.rect(0, 0, 100, 30)
			for id in ['plugin-studio:run', 'plugin-studio:apply', 'settings-close'] {
				button := semantic_settings_button(id, 'Run', frame, true, true, theme)
				assert button.box.bg == 0x007aff && button.text_style.color == 0xffffff
				assert button.enabled && button.id == id && button.frame == frame
			}
			secondary := semantic_settings_button('cancel', 'Cancel', frame, false, true, theme)
			assert secondary.box.bg == theme.background && secondary.text_style.color == theme.foreground
			busy := semantic_settings_button('plugin-studio:run', 'Running', frame, true, false, theme)
			assert !busy.enabled && busy.box.bg == theme.border
		}
	}
}
