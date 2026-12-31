module main

import os
import ui

fn test_directory_splitter_resizes_and_preserves_the_reader_width() {
	mut window := DesktopWindow{}
	window.new_tab()
	window.directory = DirectoryPane{ root: '/project', shown: true }
	available := window.directory_available_width(900)
	initial := window.directory_width(900)
	maximum := directory_width_limit(available)
	window.directory.resize.pointer(ui.PointerEvent{ phase: 'down', x: initial, y: 160 },
		initial, directory_min_width, maximum, .trailing, 1000)
	window.directory.resize.pointer(ui.PointerEvent{ phase: 'up', x: initial + 500, y: 160 },
		initial, directory_min_width, maximum, .trailing, 1100)
	assert window.directory_width(900) == maximum
	assert window.current().document_width(window.workspace_width(900)) == reader_min_width
	assert window.directory_width(750) < maximum
	assert window.directory_width(900) == maximum
	window.directory.shown = false
	assert window.directory_width(900) == 0
	window.directory.shown = true
	assert window.directory_width(900) == maximum

	for time in [1300, 1500] {
		window.directory.resize.pointer(ui.PointerEvent{ phase: 'down', x: maximum, y: 160 },
			maximum, directory_min_width, maximum, .trailing, time)
		window.directory.resize.pointer(ui.PointerEvent{ phase: 'up', x: maximum, y: 160 },
			maximum, directory_min_width, maximum, .trailing, time + 50)
	}
	assert window.directory_width(900) == directory_default_width
}

fn test_directory_tree_loads_on_expand_and_opens_a_document_once() {
	root := os.join_path(os.temp_dir(), 'vmd-directory-test-${os.getpid()}')
	os.mkdir(root)!
	defer { os.rmdir_all(root) or {} }
	folder := os.join_path(root, 'Notes')
	os.mkdir(folder)!
	nested := os.join_path(folder, '设计.MD')
	os.write_file(nested, '# Design')!
	os.write_file(os.join_path(root, 'Readme.md'), '# Readme')!
	os.write_file(os.join_path(root, 'Readme.md.review.json'), '{}')!
	os.write_file(os.join_path(root, 'settings.json'), '{}')!
	os.write_file(os.join_path(root, 'asset.png'), 'fixture')!
	os.write_file(os.join_path(root, '.hidden.md'), '# Hidden')!

	mut window := DesktopWindow{}
	window.directory.open(root)!
	assert window.directory.nodes.map(it.text) == ['Notes', 'asset.png', 'Readme.md', 'settings.json']
	theme := desktop_theme()
	config := window.directory.tree_config(228, 620, theme)
	assert ui.tree_view(config)!.children.len > 0
	node := config.nodes[0]
	assert node.has_children && node.children.len == 0
	assert !config.nodes[1].enabled
	step := ui.tree_view_update(config, ui.tree_view_row_action(directory_tree_id, node.id),
		ui.ListModifiers{}) or { panic('folder action did not reach the tree') }
	assert step.load == node.id
	window.directory.apply(step)!
	expanded := window.directory.nodes[0]
	assert expanded.expanded && expanded.children.len == 1
	file := expanded.children[0]
	assert file.enabled && file.id == os.real_path(nested)

	open := ui.tree_view_update(window.directory.tree_config(228, 620, theme),
		ui.tree_view_row_action(directory_tree_id, file.id), ui.ListModifiers{}) or { panic('file action did not reach the tree') }
	assert open.confirmed && open.node.id == file.id
	window.open_tab(open.node.id)!
	mut doc := window.current()
	doc.source = '# Unsaved draft'
	window.open_tab(open.node.id)!
	assert window.documents.len == 1
	assert window.current().source == '# Unsaved draft'

	added := os.join_path(folder, 'New.md')
	os.write_file(added, '# New')!
	window.directory.refresh_parent(os.real_path(added))
	assert window.directory.nodes[0].expanded
	assert window.directory.nodes[0].children.len == 2
}

fn test_narrow_workspace_can_reveal_file_tree() {
	mut window := DesktopWindow{}
	window.new_tab()
	window.directory = DirectoryPane{
		root:  '/project'
		shown: true
	}
	assert window.directory_width(560) == 0
	mut app := window.current()
	window.make_room_for_directory(mut app, 560)
	assert !app.sidebar_visible
	assert window.directory_width(560) > 0
	assert window.workspace_width(560) >= 380
	app.sidebar_visible = true
	assert window.directory_width(910) > 0
}

fn test_file_tree_reveals_document_in_unloaded_nested_folders() {
	root := os.join_path(os.temp_dir(), 'vmd-directory-nested-test-${os.getpid()}')
	nested := os.join_path(root, 'Projects', '2026', 'Notes')
	os.mkdir_all(nested)!
	defer { os.rmdir_all(root) or {} }
	document := os.join_path(nested, 'Design.md')
	os.write_file(document, '# Design')!
	os.mkdir(os.join_path(root, 'Unrelated'))!

	mut pane := DirectoryPane{}
	pane.open(root)!
	pane.select_file(os.real_path(document))
	rows := ui.tree_view_rows(pane.tree_config(228, 500, desktop_theme()))!
	assert rows.map(it.node.text) == ['Projects', '2026', 'Notes', 'Design.md', 'Unrelated']
	assert rows.map(it.depth) == [0, 1, 2, 3, 0]
	assert rows[3].node.selected
	assert !rows[4].node.expanded
}

fn test_directory_follows_standalone_files_but_keeps_an_explicit_workspace() {
	root := os.join_path(os.temp_dir(), 'vmd-directory-follow-test-${os.getpid()}')
	workspace := os.join_path(root, 'Workspace')
	external := os.join_path(root, 'Workspace outside')
	os.mkdir_all(workspace)!
	os.mkdir_all(external)!
	defer { os.rmdir_all(root) or {} }
	inside := os.join_path(os.real_path(workspace), 'Readme.md')
	outside := os.join_path(os.real_path(external), 'Notes.md')
	os.write_file(inside, '# Readme')!
	os.write_file(outside, '# Notes')!
	mut pane := DirectoryPane{}
	pane.follow_file(inside)
	assert pane.root == os.dir(inside) && pane.shown == !desktop_uses_appkit && !pane.workspace
	assert pane.state.active == inside
	assert ui.tree_view_selected_ids(pane.nodes) == [inside]
	pane.shown = false
	pane.follow_file(outside)
	assert pane.root == os.dir(outside) && !pane.shown
	assert ui.tree_view_selected_ids(pane.nodes) == [outside]

	pane.open(workspace)!
	pane.follow_file(inside)
	pane.follow_file(outside)
	assert pane.root == os.dir(inside) && pane.workspace
	assert pane.relative_file(outside) == none
	assert pane.state.active == ''
	assert ui.tree_view_selected_ids(pane.nodes).len == 0
	pane.follow_file(inside)
	assert ui.tree_view_selected_ids(pane.nodes) == [inside]
}

fn test_directory_reveals_files_added_after_a_folder_is_loaded() {
	root := os.join_path(os.temp_dir(), 'vmd-directory-refresh-test-${os.getpid()}')
	folder := os.join_path(root, 'Notes')
	os.mkdir_all(folder)!
	defer { os.rmdir_all(root) or {} }
	known := os.join_path(os.real_path(folder), 'Known.md')
	os.write_file(known, '# Known')!
	mut pane := DirectoryPane{}
	pane.open(root)!
	pane.follow_file(known)
	nested := os.join_path(os.real_path(folder), 'New')
	os.mkdir(nested)!
	added := os.join_path(nested, 'Added.md')
	os.write_file(added, '# Added')!
	pane.follow_file(added)
	assert ui.tree_view_selected_ids(pane.nodes) == [added]
	assert ui.tree_view_find(pane.nodes, nested)?.expanded
}

fn test_directory_selection_has_a_neutral_rounded_background() {
	pane := DirectoryPane{
		nodes: [ui.TreeViewNode{ id: '/design.md', text: 'Design.md', icon: 'doc.text.fill', selected: true }]
	}
	tree := ui.tree_view(pane.tree_config(228, 500, desktop_theme()))!
	for dark in [false, true] {
		styled := directory_tree_style(tree, dark)
		row := styled.children[0].children.filter(it.accessibility_role == 'treeitem')[0]
		assert row.id == ui.tree_view_row_action(directory_tree_id, '/design.md')
		$if windows {
			assert row.box.bg == windows_navigation_selection(dark)
			assert row.box.radius == 4
			assert row.children.last().frame.height == 16
		} $else {
			assert row.box.bg == if dark { u32(0x424145) } else { u32(0xe5e4e8) }
			assert row.box.radius == 8
		}
	}
}

fn test_standalone_tree_keeps_its_root_when_following_a_descendant() {
	base := os.join_path(os.temp_dir(), 'vmd-directory-descendant-test-${os.getpid()}')
	nested := os.join_path(base, 'Notes', 'Subfolder')
	os.mkdir_all(nested)!
	defer { os.rmdir_all(base) or {} }
	root := os.real_path(base)
	first := os.join_path(root, 'Root.md')
	child := os.join_path(root, 'Notes', 'Subfolder', 'Nested.md')
	os.write_file(first, '# Root')!
	os.write_file(child, '# Nested')!

	mut pane := DirectoryPane{}
	pane.follow_file(first)
	pane.follow_file(child)
	assert pane.root == root && !pane.workspace
	assert ui.tree_view_selected_ids(pane.nodes) == [child]
	assert ui.tree_view_find(pane.nodes, os.dir(child))?.expanded
	pane.follow_file(first)
	assert pane.root == root
	assert ui.tree_view_selected_ids(pane.nodes) == [first]
}

fn test_directory_and_inspector_share_width_budget() {
	$if macos {
		mut window := DesktopWindow{}
		window.new_tab()
		window.directory = DirectoryPane{ root: '/project', shown: true }
		window.directory.resize.preferred = directory_max_width
		mut app := window.current()
		for tab in [SidebarTab.properties, .styles, .review, .versions, .agent] {
			app.sidebar_tab = tab
			for width in [900.0, 1040.0, 1280.0] {
				assert app.document_width(window.workspace_width(width)) >= reader_min_width
			}
		}
		app.sidebar_visible = false
		assert window.directory_width(900) == directory_max_width
	}
}
