module main

import json2
import macos
import os
import ui

#include "@VMODROOT/desktop/upgrade_darwin.h"

fn C.mdx_upgrade_preferences()

const recent_files_defaults_key = 'DesktopRecentFiles'

fn load_recent_files() []string {
	pool := macos.autorelease_pool_new()
	defer { macos.release(pool) }
	value := macos.msg_id1(desktop_defaults(), 'stringForKey:', macos.nsstring(recent_files_defaults_key))
	paths := json2.decode[[]string](macos.utf8_string(value)) or { return [] }
	mut recent := []string{cap: recent_file_limit}
	for path in paths {
		if path != '' && os.is_abs_path(path) && path !in recent {
			recent << path
			if recent.len == recent_file_limit {
				break
			}
		}
	}
	return recent
}

fn save_recent_files(paths []string) {
	macos.msg_void2(desktop_defaults(), 'setObject:forKey:', macos.nsstring(json2.encode(paths,
		escape_unicode: true
		time_as_unix:   true
	)),
		macos.nsstring(recent_files_defaults_key))
}

fn desktop_defaults() macos.Id {
	return macos.msg_id(macos.get_class('NSUserDefaults'), 'standardUserDefaults')
}

// NSUserDefaults reads launch overrides without removing them from argv.
fn macos_document_paths(args []string) []string {
	mut paths := []string{cap: args.len}
	for i := 0; i < args.len; i++ {
		if args[i] in ['-DesktopAppearance', '-DesktopLanguage'] && i + 1 < args.len {
			i++
			continue
		}
		paths << args[i]
	}
	return paths
}

fn load_desktop_preferences() DesktopPreferences {
	pool := macos.autorelease_pool_new()
	defer { macos.release(pool) }
	defaults := desktop_defaults()
	appearance := macos.utf8_string(macos.msg_id1(defaults, 'stringForKey:', macos.nsstring('DesktopAppearance')))
	language := macos.utf8_string(macos.msg_id1(defaults, 'stringForKey:', macos.nsstring('DesktopLanguage')))
	preferred := macos.msg_id(macos.get_class('NSLocale'), 'preferredLanguages')
	tag := macos.utf8_string(macos.msg_id(preferred, 'firstObject'))
	return DesktopPreferences{
		appearance:      ui.component_theme_mode_from_name(appearance) or { ui.ComponentThemeMode.system }
		language:        match language {
			'english' { .english }
			'chinese' { .chinese }
			else { .system }
		}
		system_language: if tag.split('-')[0] == 'zh' { .chinese } else { .english }
	}
}

fn save_desktop_preferences(prefs DesktopPreferences) {
	defaults := desktop_defaults()
	macos.msg_void2(defaults, 'setObject:forKey:', macos.nsstring(prefs.appearance.str()),
		macos.nsstring('DesktopAppearance'))
	macos.msg_void2(defaults, 'setObject:forKey:', macos.nsstring(prefs.language.str()),
		macos.nsstring('DesktopLanguage'))
}

fn apply_window_appearance(mode ui.ComponentThemeMode) {
	window := macos.Id(ui.native_window_handle())
	name := match mode {
		.light { 'NSAppearanceNameAqua' }
		.dark { 'NSAppearanceNameDarkAqua' }
		.system { '' }
	}
	appearance := if name == '' {
		macos.Id(unsafe { nil })
	} else {
		macos.msg_id1(macos.get_class('NSAppearance'), 'appearanceNamed:', macos.nsstring(name))
	}
	// NSApp supplies the inherited appearance for new panels and title bars.
	application := macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
	macos.msg_void1(application,'setAppearance:',appearance)
	macos.msg_void1(window, 'setAppearance:', appearance)
	if C.vmd_studio_window()!=unsafe{nil} {
		macos.msg_void1(macos.Id(C.vmd_studio_window()),'setAppearance:',appearance)
	}
}

fn localize_app_menu() {
	C.vmd_localize_app_menu(tr(.help).str, tr(.about).str, tr(.settings).str, tr(.quit).str, tr(.download_cli).str)
}

fn confirm_discard(title string, text string) bool {
	return confirm_destructive(title, text, tr(.discard))
}

fn confirmation_alert(title string, text string) macos.Id {
	alert := macos.msg_id(macos.alloc('NSAlert'), 'init')
	macos.msg_void_u64(alert, 'setAlertStyle:', 0)
	window := macos.msg_id(alert, 'window')
	parent := ui.native_window_handle()
	if parent != unsafe { nil } {
		appearance := macos.msg_id(macos.Id(parent), 'effectiveAppearance')
		macos.msg_void1(window, 'setAppearance:', appearance)
	}
	macos.msg_void1(alert, 'setMessageText:', macos.nsstring(title))
	macos.msg_void1(alert, 'setInformativeText:', macos.nsstring(text))
	return alert
}

fn confirm_destructive(title string, text string, action string) bool {
	alert := confirmation_alert(title, text)
	defer { macos.release(alert) }
	button := macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(action))
	macos.msg_void1(button, 'setKeyEquivalent:', macos.nsstring(''))
	cancel := macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(tr(.cancel)))
	macos.msg_void1(cancel, 'setKeyEquivalent:', macos.nsstring('\x1b'))
	// NSAlertFirstButtonReturn is the explicit confirmation.
	return macos.msg_i64(alert, 'runModal') == 1000
}

fn choose_tab_close(detail string) TabCloseChoice {
	alert := confirmation_alert(tr(.save_close_question), detail)
	defer { macos.release(alert) }
	macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(tr(.save_and_close)))
	cancel := macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(tr(.cancel)))
	macos.msg_void1(cancel, 'setKeyEquivalent:', macos.nsstring('\x1b'))
	discard := macos.msg_id1(alert, 'addButtonWithTitle:', macos.nsstring(tr(.discard_and_close)))
	macos.msg_void1(discard, 'setKeyEquivalent:', macos.nsstring(''))
	return match macos.msg_i64(alert, 'runModal') {
		1000 { .save }
		1002 { .discard }
		else { .cancel }
	}
}
