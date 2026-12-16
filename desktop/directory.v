module main

import math
import os
import time
import ui

const directory_tree_id = 'directory-tree'
const directory_resize_id = 'directory-resize'
const directory_min_width = 140.0
const directory_default_width = 228.0
const directory_max_width = 480.0
const directory_entry_limit = 512
const directory_scan_limit = 4096
const directory_branch_limit = 24
const markdown_extensions = ['md', 'markdown', 'mdown', 'mkd', 'txt']

struct DirectoryPane {
mut:
	root            string
	workspace       bool
	shown           bool
	nodes           []ui.TreeViewNode
	loaded_branches []string
	state           ui.TreeViewState
	offset          f64
	pending_file    string
	resize          SidebarResize
}

fn directory_entries(path string, required ...string) ![]ui.TreeViewNode {
	pinned := required[0] or { '' }
	mut pinned_node := ?ui.TreeViewNode(none)
	mut total := 0
	mut names, truncated := bounded_directory_names(path, directory_scan_limit)!
	if pinned != '' && os.dir(pinned) == path {
		name := os.file_name(pinned)
		if name !in names {
			names << name
		}
	}
	names.sort(a.to_lower() < b.to_lower())
	mut folders := []ui.TreeViewNode{}
	mut files := []ui.TreeViewNode{}
	for name in names {
		if name.starts_with('.') {
			continue
		}
		if name.ends_with(review_sidecar_suffix) {
			document := name[..name.len - review_sidecar_suffix.len]
			if os.file_ext(document).to_lower().trim_left('.') in markdown_extensions
				&& os.is_file(os.join_path(path, document)) {
				continue
			}
		}
		child := os.join_path(path, name)
		if os.is_dir(child) {
			// Keep symlink directories visible, without recursing through cycles.
			symlink := os.is_link(child)
			node := ui.TreeViewNode{
				id:           child
				text:         name
				icon:         'folder'
				has_children: !symlink
				enabled:      !symlink
			}
			total++
			if child == pinned {
				pinned_node = node
			}
			if folders.len < directory_entry_limit {
				folders << node
			}
		} else if os.is_file(child) {
			editable := os.file_ext(name).to_lower().trim_left('.') in markdown_extensions
			node := ui.TreeViewNode{
				id:      child
				text:    name
				icon:    if editable { 'doc.text.fill' } else { 'doc' }
				enabled: editable
			}
			total++
			if child == pinned {
				pinned_node = node
			}
			if files.len < directory_entry_limit {
				files << node
			}
		}
	}
	folders << files[..int(math.min(files.len, directory_entry_limit - folders.len))]
	if total > directory_entry_limit || truncated {
		if node := pinned_node {
			if !folders.any(it.id == pinned) {
				folders[folders.len - 1] = node
			}
		}
		folders << ui.TreeViewNode{
			id:      os.join_path(path, '.') + os.path_separator + '__vmd_more__'
			text:    tr(.directory_entry_limit)
			enabled: false
		}
	}
	return folders
}

fn (mut pane DirectoryPane) open(path string) ! {
	pane.set_root(path)!
	pane.workspace = true
	pane.shown = true
}

fn (mut pane DirectoryPane) set_root(path string) ! {
	root := os.real_path(path)
	nodes := directory_entries(root)!
	pane.root = root
	pane.nodes = nodes
	pane.loaded_branches = []
	pane.state = ui.TreeViewState{}
	pane.offset = 0
	pane.pending_file = ''
	pane.resize.phase = .idle
	pane.resize.last_click = ui.TitleBarClick{}
}

fn (pane &DirectoryPane) relative_file(path string) ?string {
	if pane.root == '' {
		return none
	}
	prefix := pane.root.trim_right(os.path_separator) + os.path_separator
	if path.len <= prefix.len || !path.starts_with(prefix) {
		return none
	}
	return path[prefix.len..]
}

fn (mut pane DirectoryPane) follow_file(path string) {
	if !pane.workspace && path != '' && pane.relative_file(path) == none {
		first := pane.root == ''
		pane.set_root(os.dir(path)) or {
			pane.select_file(path)
			return
		}
		pane.shown = first || pane.shown
	}
	pane.select_file(path)
}

fn (pane &DirectoryPane) width(window_width f64) f64 {
	if !pane.shown || pane.root == '' {
		return 0
	}
	maximum := directory_width_limit(window_width)
	if maximum < directory_min_width {
		return 0
	}
	desired := if pane.resize.preferred > 0 {
		pane.resize.preferred
	} else {
		directory_default_width
	}
	return math.max(directory_min_width, math.min(desired, maximum))
}

fn directory_width_limit(window_width f64) f64 {
	return math.min(directory_max_width, window_width - reader_min_width)
}

fn (mut window DesktopWindow) handle_directory_resize(action string) bool {
	event := ui.parse_pointer_event(action) or { return false }
	if event.action != directory_resize_id {
		return false
	}
	bounds := ui.bounds()
	available := window.directory_available_width(bounds.width)
	left := window.directory.width(available)
	if left <= 0 {
		return true
	}
	mut app := window.current()
	before := app.document_width(bounds.width - left)
	moved := window.directory.resize.drag_pointer(event, left, directory_min_width,
		directory_width_limit(available), .trailing, time.ticks())
	$if windows {
		windows_resize_guide(window.directory.resize, window.directory.resize.drag_width, bounds)
		if !moved || window.directory.resize.phase == .dragging {
			return true
		}
	}
	if app.id == '' {
		ui.refresh()
	} else {
		app.reflow_document(before, app.document_width(window.workspace_width(bounds.width)))
	}
	return true
}

fn (pane &DirectoryPane) tree_config(width f64, height f64, theme ui.ComponentTheme) ui.TreeViewConfig {
	return ui.TreeViewConfig{
		id:                  directory_tree_id
		frame:               ui.rect(8, 44, math.max(0, width - 16), math.max(0, height - 50))
		theme:               ui.ComponentTheme{ ...theme, background: theme.muted, muted: theme.border }
		nodes:               pane.nodes
		state:               pane.state
		size:                .medium
		offset:              pane.offset
		virtualize:          true
		guides:              false
		bordered:            false
		empty_title:         tr(.empty_directory)
		accessibility_label: tr(.directory_tree)
		row_content:         directory_row_content
	}
}

fn directory_row_content(node ui.TreeViewNode, frame ui.Rect, selected bool) []ui.Element {
	theme := desktop_theme()
	style := ui.TextStyle{
		size:  13
		bold:  selected
		color: if node.enabled { theme.foreground } else { theme.muted_foreground }
	}
	width := math.max(0, frame.width - 24)
	caption := $if windows { windows_single_line(node.text, width, style) } $else { node.text }
	icon_color := if node.icon == 'folder' || selected {
		theme.foreground
	} else {
		theme.muted_foreground
	}
	return [
		ui.Element{
			...ui.image('', 'symbol:${node.icon}', ui.rect(0, (frame.height - 17) / 2, 17, 17))
			text_style: ui.TextStyle{ color: icon_color }
		},
		ui.label('', caption, ui.rect(24, 0, width, frame.height), style),
	]
}

fn directory_tree_style(tree ui.Element, theme ui.ComponentTheme, dark bool) ui.Element {
	mut groups := []ui.Element{cap: tree.children.len}
	for group in tree.children {
		mut rows := []ui.Element{cap: group.children.len}
		for row in group.children {
			if row.accessibility_role != 'treeitem'
				|| !row.accessibility_value.split(', ').contains('selected') {
				rows << row
				continue
			}
			$if windows {
				mut children := row.children.clone()
				children << windows_navigation_indicator(row.frame.height, theme.primary)
				rows << ui.Element{
					...row
					box:      ui.BoxStyle{ bg: windows_navigation_selection(dark), radius: 4 }
					children: children
				}
			} $else {
				rows << ui.Element{
					...row
					box: ui.BoxStyle{ bg: sidebar_selection_color(dark), radius: 8 }
				}
			}
		}
		$if windows {
			groups << ui.Element{ ...group, box: ui.BoxStyle{ bg: theme.muted }, children: rows }
		} $else {
			groups << ui.Element{ ...group, children: rows }
		}
	}
	$if windows {
		return ui.Element{ ...tree, box: ui.BoxStyle{ bg: theme.muted }, children: groups }
	} $else {
		return ui.Element{ ...tree, children: groups }
	}
}

fn (pane &DirectoryPane) panel(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	name := os.file_name(pane.root)
	title := if name == '' { pane.root } else { name }
	mut contents := [
		ui.with_tooltip(ui.label('directory-title', title, ui.rect(14, 10, width - 28, 24),
			ui.TextStyle{ color: theme.foreground, size: 13, bold: true }), pane.root),
		ui.view('', ui.rect(12, 40, width - 24, 1), ui.BoxStyle{ bg: theme.border }, []),
	]
	tree := ui.tree_view(pane.tree_config(width, height, theme)) or {
		ui.with_tooltip(ui.label('directory-error', tr(.directory_failed),
			ui.rect(14, 48, width - 28, 24), ui.TextStyle{ color: theme.muted_foreground, size: 12 }),
			err.msg())
	}
	contents << directory_tree_style(tree, theme, desktop_is_dark())
	return ui.view('directory-panel', ui.rect(0, header_height, width, height),
		ui.BoxStyle{ bg: theme.muted, border_right: 1, border_color: theme.border }, contents)
}

fn (mut pane DirectoryPane) apply(step ui.TreeViewStep) ! {
	if step.load != '' {
		if relative := pane.relative_file(step.load) {
			if relative.count(os.path_separator) >= directory_branch_limit {
				return error(tr(.directory_depth_limit))
			}
		}
	}
	children := if step.load != '' { directory_entries(step.load)! } else { []ui.TreeViewNode{} }
	pane.state = step.state
	if step.selection || step.expand != '' || step.collapse != '' {
		pane.nodes = ui.tree_view_apply(pane.nodes, step)
	}
	if step.load != '' {
		pane.nodes = ui.tree_view_with_children(pane.nodes, step.load, children)
		pane.touch_directory_branch(step.load)
	}
	if step.collapse != '' {
		pane.forget_directory_branch(step.collapse)
	}
	if step.expand != '' {
		pane.touch_directory_branch(step.expand)
		pane.trim_directory_branches(step.expand)
	}
}

fn (mut pane DirectoryPane) select_file(path string) {
	pane.load_parents(path)
	if pane.relative_file(path) != none && ui.tree_view_find(pane.nodes, path) == none {
		pane.refresh_parent(path)
	}
	if node := ui.tree_view_find(pane.nodes, path) {
		pane.nodes = ui.tree_view_reveal(pane.nodes, path)
		if !node.selected {
			pane.nodes = ui.tree_view_apply(pane.nodes, ui.TreeViewStep{ selection: true, selected: [path] })
		}
		pane.state = ui.TreeViewState{ active: path, anchor: path }
	} else {
		if ui.tree_view_selected_ids(pane.nodes).len > 0 {
			pane.nodes = ui.tree_view_apply(pane.nodes, ui.TreeViewStep{ selection: true })
		}
		pane.state = ui.TreeViewState{}
	}
}

fn (mut pane DirectoryPane) touch_directory_branch(path string) {
	node := ui.tree_view_find(pane.nodes, path) or { return }
	if node.children.len == 0 {
		return
	}
	pane.loaded_branches = pane.loaded_branches.filter(it != path)
	pane.loaded_branches << path
}

fn directory_is_within(path string, folder string) bool {
	return path == folder || path.starts_with(folder.trim_right(os.path_separator) + os.path_separator)
}

// Keep the disclosure control when dropping a branch so it can reload from disk.
fn directory_forget_children(nodes []ui.TreeViewNode, folder string) []ui.TreeViewNode {
	mut updated := nodes.clone()
	for i, node in nodes {
		if node.id == folder {
			updated[i] = ui.TreeViewNode{ ...node, children: [], expanded: false, loading: false, has_children: true }
			break
		}
		if node.children.len > 0 && directory_is_within(folder, node.id) {
			updated[i] = ui.TreeViewNode{ ...node, children: directory_forget_children(node.children, folder) }
			break
		}
	}
	return updated
}

fn (mut pane DirectoryPane) forget_directory_branch(folder string) {
	node := ui.tree_view_find(pane.nodes, folder) or { return }
	if node.children.len > 0 {
		pane.nodes = directory_forget_children(pane.nodes, folder)
	}
	pane.loaded_branches = pane.loaded_branches.filter(!directory_is_within(it, folder))
}

fn (mut pane DirectoryPane) trim_directory_branches(protected_path string) {
	for pane.loaded_branches.len > directory_branch_limit {
		victim := pane.loaded_branches.filter(!directory_is_within(protected_path, it))[0] or { break }
		pane.forget_directory_branch(victim)
	}
}

fn (mut pane DirectoryPane) load_parents(path string) {
	relative := pane.relative_file(path) or { return }
	parts := relative.split(os.path_separator)
	mut parent := pane.root
	for depth, part in parts[..parts.len - 1] {
		if depth >= directory_branch_limit {
			break
		}
		parent = os.join_path(parent, part)
		if ui.tree_view_find(pane.nodes, parent) == none {
			pane.refresh_parent(parent)
		}
		node := ui.tree_view_find(pane.nodes, parent) or { return }
		if !node.enabled {
			return
		}
		if node.has_children && node.children.len == 0 {
			required := os.join_path(parent, parts[depth + 1])
			children := directory_entries(parent, required) or { return }
			pane.nodes = ui.tree_view_with_children(pane.nodes, parent, children)
		}
		pane.touch_directory_branch(parent)
		pane.trim_directory_branches(parent)
	}
}

fn (mut window DesktopWindow) reveal_directory_selection() {
	bounds := ui.bounds()
	width := window.directory_width(bounds.width)
	if width <= 0 {
		return
	}
	config := window.directory.tree_config(width, bounds.height - header_height, desktop_theme())
	offset := ui.tree_view_reveal_offset(config, window.directory.file_location(window.current())) or { window.directory.offset }
	if offset != window.directory.offset {
		window.directory.offset = offset
		ui.refresh()
	}
	if ui.scroll_offset(ui.tree_view_scroll_id(directory_tree_id)) != offset {
		ui.scroll_to_offset(ui.tree_view_scroll_id(directory_tree_id), offset)
	}
}

fn (mut pane DirectoryPane) refresh_parent(path string) {
	parent := os.dir(path)
	old := if pane.root == parent {
		pane.nodes
	} else {
		node := ui.tree_view_find(pane.nodes, parent) or { return }
		if !node.expanded && node.has_children && node.children.len == 0 {
			return
		}
		node.children
	}
	fresh := directory_entries(parent, path) or { return }
	mut indexed := map[string]ui.TreeViewNode{}
	for entry in old {
		indexed[entry.id] = entry
	}
	mut merged := []ui.TreeViewNode{cap: fresh.len}
	for entry in fresh {
		previous := indexed[entry.id] or { entry }
		merged << previous
	}
	if parent == pane.root {
		pane.nodes = merged
	} else {
		pane.nodes = ui.tree_view_with_children(pane.nodes, parent, merged)
	}
	for id in pane.loaded_branches.clone() {
		if ui.tree_view_find(pane.nodes, id) == none {
			pane.loaded_branches = pane.loaded_branches.filter(it != id)
		}
	}
}

fn (mut window DesktopWindow) choose_directory() {
	app := window.current()
	initial := if window.directory.root != '' {
		window.directory.root
	} else if app.path != '' {
		os.dir(app.path)
	} else {
		''
	}
	paths := ui.open_folder_dialog(title: tr(.open_directory), directory: initial)
	path := paths[0] or { return }
	window.show_directory(path) or { ui.alert(tr(.directory_failed), err.msg()) }
}

fn (mut window DesktopWindow) show_directory(path string) ! {
	mut app := window.current()
	width := ui.bounds().width
	before := app.document_width(window.workspace_width(width))
	window.directory.open(path)!
	window.make_room_for_directory(mut app, width)
	window.directory.select_file(window.directory.file_location(app))
	window.install_menus()
	app.reflow_document(before, app.document_width(window.workspace_width(width)))
	ui.scroll_to_offset(ui.tree_view_scroll_id(directory_tree_id), 0)
	window.reveal_directory_selection()
}

fn (window &DesktopWindow) can_show_file_in_tree(app &Desktop) bool {
	path := window.directory.file_location(app)
	return path != '' && (window.directory.relative_file(path) == none || !window.directory.shown)
}

fn (mut window DesktopWindow) show_file_in_tree() {
	path := window.directory.file_location(window.current())
	if path == '' {
		return
	}
	if window.directory.relative_file(path) != none {
		if !window.directory.shown {
			window.toggle_directory()
		} else {
			window.directory.select_file(path)
			ui.refresh()
			window.reveal_directory_selection()
		}
		return
	}
	window.show_directory(os.dir(path)) or { ui.alert(tr(.directory_failed), err.msg()) }
}

fn (mut window DesktopWindow) toggle_directory() {
	if window.directory.root == '' {
		window.choose_directory()
		return
	}
	mut app := window.current()
	width := ui.bounds().width
	before := app.document_width(window.workspace_width(width))
	window.directory.shown = window.directory_width(width) == 0
	window.directory.resize.phase = .idle
	window.directory.resize.last_click = ui.TitleBarClick{}
	if window.directory.shown {
		window.make_room_for_directory(mut app, width)
		window.directory.select_file(window.directory.file_location(app))
	}
	window.install_menus()
	app.reflow_document(before, app.document_width(window.workspace_width(width)))
	if window.directory.shown {
		window.reveal_directory_selection()
	}
}

fn (window &DesktopWindow) make_room_for_directory(mut app Desktop, width f64) {
	if app.sidebar_visible && window.directory_width(width) == 0 && window.directory.width(width) > 0 {
		app.capture_sidebar_scroll()
		app.sidebar_visible = false
	}
}

fn (mut window DesktopWindow) handle_directory_action(action string) bool {
	bounds := ui.bounds()
	width := window.directory_width(bounds.width)
	if width == 0 || !action.contains(directory_tree_id + ':component:') {
		return false
	}
	config := window.directory.tree_config(width, bounds.height - header_height, desktop_theme())
	step := ui.tree_view_update(config, action, ui.ListModifiers{}) or { return true }
	window.directory.apply(step) or {
		ui.alert(tr(.directory_failed), err.msg())
		ui.request_refresh()
		return true
	}
	if step.confirmed && !ui.tree_view_is_folder(step.node) && os.is_file(step.node.id) {
		// Leave native mouse tracking before changing tabs or reconciling
		// the tree view that delivered the click.
		if window.directory.pending_file == '' {
			$if macos {
				C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, fn (_ voidptr) {
					open_pending_directory_file()
				})
			} $else {
				ui.after(0, open_pending_directory_file)
			}
		}
		window.directory.pending_file = step.node.id
	} else {
		ui.request_refresh()
	}
	return true
}

fn open_pending_directory_file() {
	mut window := unsafe { desktop }
	path := window.directory.pending_file
	window.directory.pending_file = ''
	if path == '' || !window.directory.shown || window.directory.relative_file(path) == none {
		return
	}
	absolute := os.real_path(path)
	mut current := window.current()
	if current.path == absolute {
		current.directory_entry = if path == absolute { '' } else { path }
		window.directory.select_file(path)
		ui.request_refresh()
		return
	}
	current.capture_view()
	window.open_tab(absolute) or {
		ui.alert(tr(.open_failed), err.msg())
		ui.request_refresh()
		return
	}
	mut opened := window.current()
	opened.directory_entry = if path == absolute { '' } else { path }
	window.restore_active()
}

fn (pane &DirectoryPane) file_location(app &Desktop) string {
	if app.directory_entry != '' && pane.relative_file(app.directory_entry) != none {
		return app.directory_entry
	}
	return app.path
}

fn handle_directory_scroll(id string) {
	if id != ui.tree_view_scroll_id(directory_tree_id) {
		return
	}
	mut window := unsafe { desktop }
	if !window.directory.shown {
		return
	}
	offset := ui.scroll_offset(id)
	if offset != window.directory.offset {
		window.directory.offset = offset
		ui.request_refresh()
	}
}
