module main

import json2
import math
import os
import os.filelock
import ui
import vmarkdown

struct DraftRecovery {
mut:
	path string
	lock filelock.FileLock
	last DraftSession
}

struct DraftSession {
	version int = 1
	active  int
	tabs    []DraftTab
}

struct DraftTab {
	path            string
	destination     string
	title           string
	untitled        int
	dirty           bool
	baseline        string
	source          string
	mode            DesktopMode
	read_only       bool
	selection       ui.TextSelection
	passage         ui.TextViewRange
	preview_y       f64
	editor_y        f64
	paged           bool
	paper_options   string
	paper_zoom      int
	two_pages       bool
	allow_orphans   bool
	sidebar_visible bool
	sidebar_tab     SidebarTab
	show_ruler      bool
}

fn (mut window DesktopWindow) open_draft_recovery(folder string) ! {
	os.mkdir_all(folder)!
	lock_path := os.join_path(folder, 'session.lock')
	if !os.exists(lock_path) {
		vmarkdown.create_file_exclusive(lock_path, []) or {
			if !os.is_file(lock_path) { return err }
		}
	}
	window.recovery.lock = filelock.new_file(lock_path)
	if !window.recovery.lock.try_acquire() {
		return
	}
	path := os.join_path(folder, 'session.json')
	os.rm(path + '.tmp') or {}
	if os.exists(path) {
		if os.file_size(path) > 6 * desktop_open_text_bytes {
			return error(tr(.document_buffer_limit))
		}
		session := json2.decode[DraftSession](os.read_file(path)!)!
		if session.version != 1 || session.tabs.len > desktop_tab_limit {
			return error('Unsupported draft session')
		}
		window.restore_draft_session(session)!
		window.recovery.last = session
	}
	window.recovery.path = path
}

fn draft_tab(app &Desktop, live bool, destination string) DraftTab {
	mut selection := app.editor_selection
	mut range := app.visual.selection.range() or { ui.TextViewRange{} }
	mut preview_y := app.preview_y
	mut editor_y := app.editor_y
	if live {
		if app.mode == .source {
			$if macos {
				if native_text_view(app.editor_text_id()) != none {
					selection = desktop_text_selection(app.editor_text_id(), app.source)
				}
			}
			editor_y = ui.scroll_offset(ui.code_editor_scroll_id(app.editor_id()))
		} else {
			range = app.rendered_selection() or { range }
			preview_y = ui.scroll_offset(ui.text_view_scroll_id(preview_id))
		}
	}
	dirty := !app.review.tracking && app.source != app.original.text
	return DraftTab{
		path:            app.path
		destination:     if dirty { destination } else { '' }
		title:           app.imported_title
		untitled:        app.untitled_number
		dirty:           dirty
		baseline:        if dirty { app.original.text } else { '' }
		source:          if dirty { app.source } else { '' }
		mode:            app.mode
		read_only:       app.read_only
		selection:       selection
		passage:         range
		preview_y:       preview_y
		editor_y:        editor_y
		paged:           app.paged
		paper_options:   app.paper_options
		paper_zoom:      app.paper_zoom
		two_pages:       app.two_pages
		allow_orphans:   app.allow_orphans
		sidebar_visible: app.sidebar_visible
		sidebar_tab:     app.sidebar_tab
		show_ruler:      app.show_ruler
	}
}

fn (mut window DesktopWindow) checkpoint_drafts(destinations map[int]UntitledDestination, capture_active bool) {
	path := window.recovery.path
	if path == '' { return }
	if !window.documents.any(!it.review.tracking && it.source != it.original.text) {
		window.clear_draft_recovery()
		return
	}
	mut tabs := []DraftTab{cap: window.documents.len}
	live := capture_active && !window.about_open && !window.settings_open && !visual_has_marked_text()
	for index, app in window.documents {
		target := destinations[index] or { UntitledDestination{} }
		tabs << draft_tab(app, live && index == window.active, target.path)
	}
	next := DraftSession{ active: window.active, tabs: tabs }
	if next == window.recovery.last { return }
	write_draft_session(path, next) or {
		eprintln('Cannot checkpoint document drafts: ${err.msg()}')
		return
	}
	window.recovery.last = next
}

fn write_draft_session(path string, session DraftSession) ! {
	tmp := path + '.tmp'
	vmarkdown.create_file_exclusive(tmp, json2.encode(session).bytes())!
	defer { os.rm(tmp) or {} }
	os.rename(tmp, path)!
}

fn (mut window DesktopWindow) clear_draft_recovery() {
	if window.recovery.path == '' || window.recovery.last.tabs.len == 0 { return }
	os.rm(window.recovery.path) or {
		if os.exists(window.recovery.path) { return }
	}
	window.recovery.last = DraftSession{}
}

fn (mut window DesktopWindow) restore_draft_session(session DraftSession) ! {
	mut documents := []&Desktop{cap: session.tabs.len}
	mut active := -1
	mut bytes := 0
	mut untitled := 0
	for index, tab in session.tabs {
		if tab.source.len > desktop_document_bytes || tab.baseline.len > desktop_document_bytes {
			return error(tr(.document_size_limit))
		}
		app := recover_draft_tab(tab, 'file-${documents.len}') or { continue }
		bytes += app.source.len + if app.source != app.original.text {
			app.original.text.len
		} else {
			0
		}
		if bytes > desktop_open_text_bytes { return error(tr(.document_buffer_limit)) }
		if index == session.active { active = documents.len }
		untitled = math.max(untitled, app.untitled_number)
		documents << app
	}
	window.documents = documents
	window.active = if active >= 0 { active } else { documents.len - 1 }
	window.next_id = documents.len
	window.untitled = untitled
	for mut app in window.documents {
		if app.path != '' {
			window.load_review_entries(mut app) or {}
		}
	}
	window.trim_background_documents()
}

fn recover_draft_tab(tab DraftTab, id string) !&Desktop {
	mut path := tab.path
	mut original := vmarkdown.MarkdownFile{ text: tab.baseline }
	mut source := tab.source
	mut recovered_copy := false
	if path != '' {
		if disk := read_recovery_document(path) {
			if !tab.dirty || disk.text == tab.baseline || disk.text == tab.source {
				original = disk
				source = if tab.dirty { tab.source } else { disk.text }
			} else {
				recovered_copy = true
			}
		} else if tab.dirty {
			recovered_copy = true
		} else {
			return error('Document is unavailable')
		}
	} else if tab.dirty && tab.destination != '' {
		if disk := read_recovery_document(tab.destination) {
			if disk.text == tab.source {
				path = tab.destination
				original = disk
			}
		}
	}
	title := if recovered_copy {
		tr(.draft_recovered_copy).replace('{name}', os.file_name(path))
	} else {
		tab.title
	}
	if recovered_copy { path = '' }
	mut app := &Desktop{
		id:              id
		path:            path
		source:          source
		original:        original
		imported_title:  title
		untitled_number: tab.untitled
		mode:            if tab.mode == .source { .source } else { .edit }
		read_only:       tab.read_only
		preview_y:       math.max(0.0, tab.preview_y)
		editor_y:        math.max(0.0, tab.editor_y)
		paged:           tab.paged
		paper_options:   tab.paper_options
		paper_zoom:      tab.paper_zoom
		two_pages:       tab.two_pages
		allow_orphans:   tab.allow_orphans
		sidebar_visible: tab.sidebar_visible
		sidebar_tab:     tab.sidebar_tab
		show_ruler:      tab.show_ruler
	}
	app.update_preview() or {
		app.mode = .source
		app.preview_suspended = true
		app.sync_source_outline()
	}
	if native_path(path) { app.native_load()! }
	app.source_outline = app.preview.source_outline
	runes := source.len_utf8()
	app.editor_selection = ui.TextSelection{
		anchor: math.min(math.max(0, tab.selection.anchor), runes)
		caret:  math.min(math.max(0, tab.selection.caret), runes)
	}
	app.visual.initialized = true
	if tab.passage.start != tab.passage.end
		&& ui.text_view_valid_range(app.preview.doc.text, tab.passage.start, tab.passage.end) {
		app.visual.selection = VisualSelection{ anchor: tab.passage.start, end: tab.passage.end }
	}
	if app.dirty() { app.set_status(.draft_recovered, '') }
	return app
}

fn read_recovery_document(path string) !vmarkdown.MarkdownFile {
	if !os.is_abs_path(path) || os.is_link(path) || !os.is_file(path) {
		return error('Document is unavailable')
	}
	return read_desktop_document(path)
}
