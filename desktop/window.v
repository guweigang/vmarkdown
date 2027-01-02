module main

import math
import ui

const header_height = $if macos {52.0} $else {54.0}
const tab_row_height = 40.0

fn (window &DesktopWindow) header_extent() f64 {
	$if macos {
		if window.documents.len > 1 { return header_height + tab_row_height }
	}
	return header_height
}

fn document_top() f64 {
	extent := (unsafe { desktop }).header_extent()
	$if macos { return extent + C.vmd_document_toolbar_inset(ui.native_window_handle()) }
	return extent
}
const footer_height = $if macos {38.0} $else {52.0}
const reader_padding = 26.0
const toolbar_control_size = 38.0
const toolbar_symbol_size = 23.0

fn desktop_is_dark() bool {
	window := unsafe { desktop }
	return window.preferences.dark()
}

fn desktop_theme() ui.ComponentTheme {
	dark := desktop_is_dark()
	base := ui.component_theme_default_set().theme(dark)
	$if windows {
		return windows_desktop_theme(base, dark)
	}
	return ui.ComponentTheme{
		...base
		background:       if dark { u32(0x202124) } else { u32(0xfdfdfd) }
		foreground:       if dark { u32(0xf0f0f1) } else { u32(0x202124) }
		muted:            if dark { u32(0x29292d) } else { u32(0xf4f3f6) }
		muted_foreground: if dark { u32(0xb1b2b6) } else { u32(0x626468) }
		border:           if dark { u32(0x38393d) } else { u32(0xe4e4e6) }
		primary:          if dark { u32(0x92bbfb) } else { u32(0x245b90) }
	}
}

fn (window &DesktopWindow) directory_width(width f64) f64 {
	return window.directory.width(window.directory_available_width(width))
}

fn (window &DesktopWindow) directory_available_width(width f64) f64 {
	app := window.current()
	if app.id == '' || !app.sidebar_visible { return width }
	$if macos {
		// Budget for the actual inspector, including a custom workspace width.
		minimum, _ := app.sidebar_width_limits(width)
		reserve := if app.sidebar_tab.workspace_panel() {
			width - app.document_width(width)
		} else { minimum }
		return width - reserve
	}
	return width - outline_min_width
}

fn (window &DesktopWindow) workspace_width(width f64) f64 {
	return width - window.left_width(width)
}

// The macOS status bar belongs to the window. Neither sidebar nor its
// resize target should extend under the switches. Welcome has no footer.
fn (app &Desktop) panel_height(height f64) f64 {
	mut available := height - document_top()
	$if macos {
		if app.id != '' { available -= footer_height }
	}
	return math.max(0.0, available)
}

fn workspace_left(width f64) f64 {
	window := unsafe { desktop }
	return window.left_width(width)
}

fn (app &Desktop) document_width(width f64) f64 {
	if !app.sidebar_visible { return width }
	$if macos {
		if app.sidebar_tab.workspace_panel() {
			target := if app.outline_resize.preferred > 0 {
				app.outline_resize.preferred
			} else {
				360.0
			}
			lo, hi := app.sidebar_width_limits(width)
			return width - math.clamp(target,lo,hi)
		}
	}
	low,high:=app.sidebar_width_limits(width)
	return width - math.clamp(app.outline_resize.outline_width(width),low,high)
}

fn reader_inset(width f64) f64 {
	return math.min(42.0, math.max(8.0, width * 0.05))
}

struct ReaderLayout {
	flow         ?SheetFlow
	width        f64
	exact        bool
	blank        bool
	blank_source string
	layout       ui.TextViewLayout
}

fn (mut app Desktop) preview_layout(width f64) ui.TextViewLayout {
	app.resolve_images()
	app.resolve_mermaid()
	$if macos { app.resolve_block_views() }
	blank := app.current_blank()
	active_preview := if current := blank { current.preview } else { app.preview }
	blank_source := if blank != none { active_preview.doc.source } else { '' }
	content_width := math.max(100.0, width - 2 * reader_inset(width))
	exact := ui.text_measurement_exact()
	recent := if blank != none { app.blank_reader_layout } else { app.reader_layout }
	if cached := recent {
		if cached.exact == exact && cached.blank_source == blank_source {
			if !app.paged && cached.flow == none && cached.width == content_width {
				return cached.layout
			}
			if app.paged {
				if prior := cached.flow {
					same_view := app.sheets.zoom == app.paper_zoom && (app.sheets.columns == 2) == app.spread()
					if same_view && cached.width == content_width && cached.blank == app.sheets.blank && app.sheets.available == content_width && prior.widows != app.allow_orphans && app.sheets.settings == app.paper_options {
						return cached.layout
					}
					sheet := app.screen_sheet(content_width, blank != none)
					if prior.height == sheet.print_height && prior.layout.width == sheet.print_width && !prior.layout.document.source.contains('<section class="footnotes">') {
						app.sheets = sheet
						flow := if prior.widows != app.allow_orphans {
							prior
						} else {
							publication_flow(prior.layout, prior.height, '', !app.allow_orphans,
								active_preview.anchors, ...active_preview.figure_captions)
						}
						return app.cache_sheet(flow, cached)
					}
				}
			}
		}
	}
	if !app.paged {
		if current := blank {
			if cached := app.reader_layout {
				if cached.width == content_width && cached.exact == exact {
					if patch := active_preview.layout_patch {
						if layout := patch.apply(cached.layout, active_preview.doc) {
							projected := current.project_layout(layout, app.preview.doc)
							app.blank_reader_layout = ReaderLayout{
								width:        content_width
								exact:        exact
								blank:        true
								blank_source: blank_source
								layout:       projected
							}
							return projected
						}
					}
				}
			}
		}
	}
	mut doc := if blank != none {
		root := mermaid_display_node(active_preview.empty_items.root, app.mermaid_images)
		ui.TextViewDocument{ ...active_preview.doc, root: root }
	} else if app.mermaid_images.len > 0 {
		app.mermaid_doc
	} else {
		ui.TextViewDocument{ ...app.preview.doc, root: app.preview.empty_items.root }
	}
	if app.cards.len > 0 { doc = ui.TextViewDocument{ ...doc, root: card_root(doc.root, app.cards) } }
	if app.images.len > 0 {
		if app.image_layout_doc.source != doc.source {
			app.image_layout_doc = ui.TextViewDocument{ ...doc, root: size_preview_images(doc.root, app.images) }
		}
		doc = app.image_layout_doc
	}
	mut config := app.reader_layout_config(content_width)
	if app.paged {
		app.sheets = app.screen_sheet(content_width, blank != none)
		doc = ui.TextViewDocument{ ...doc, root: sheet_root(doc, app.sheets.print_height) }
		config = ui.TextViewLayoutConfig{ ...config, width: app.sheets.print_width, code_header: false, style: paper_style(app.sheets.print_height) }
	}
	if doc.source.contains(format_prefix) || doc.source.contains(book_prefix) {
		config=ui.TextViewLayoutConfig{...config,paragraphs:paragraph_styles(doc)}
	}
	layout := ui.text_view_layout(doc, config)
	restored := active_preview.code_layout.restore(layout, active_preview.doc)
	placed := center_block_images(active_preview.empty_items.restore(restored), active_preview.center_images)
	projected := if current := blank {
		current.project_layout(placed, app.preview.doc)
	} else {
		placed
	}
	if app.paged {
		flow := publication_flow(projected,app.sheets.print_height,'',!app.allow_orphans,active_preview.anchors,...active_preview.figure_captions)
		return app.cache_sheet(flow, ReaderLayout{ exact: exact, blank: blank != none, blank_source: blank_source })
	}
	cached := ReaderLayout{
		width:        content_width
		exact:        exact
		blank:        blank != none
		blank_source: blank_source
		layout:       projected
	}
	if blank != none {
		app.blank_reader_layout = cached
	} else {
		app.reader_layout = cached
	}
	return projected
}

fn (app &Desktop) reader_layout_config(width f64) ui.TextViewLayoutConfig {
	images := app.images
	return ui.TextViewLayoutConfig{
		plugins: document_block_plugins(app.mermaid_images, app.cards, if app.paged {app.sheets.scale} else {1.0},ComponentLinks{blocks:app.binding_index.blocks})
		images:  fn [images] (url string, _ string) ui.TextViewImage {
			return ui.TextViewImage{ path: (images[url] or { ui.TextViewImage{} }).path }
		}
		width:   width
		style:   ui.TextViewStyle{
			font_size:      16
			line_height:    1.73
			block_gap:      1.18
			min_table_gap:  28
			heading_scales: [2.25, 1.65, 1.3, 1.14, 1.05, 1.0]
			padding:        reader_padding
			wrap_code:      true
		}
	}
}

fn (mut app Desktop) jump(range ui.TextViewRange) {
	lay := app.reader_layout_for_range(app.content_frame(ui.bounds()), range)
	if line := lay.range_rect(range.start, range.end) {
		app.reveal_sheet_x(lay, range.start, app.content_frame(ui.bounds()).width)
		app.preview_y = math.max(0.0, line.y - reader_padding)
		if app.uses_reader_pages() {
			app.reader_scroll = none
			ui.refresh()
		}
		ui.scroll_to_offset(ui.text_view_scroll_id(preview_id), app.preview_y)
	}
}

fn (mut app Desktop) toggle_sidebar() {
	app.capture_sidebar_scroll()
	bounds := ui.bounds()
	before := app.content_frame(bounds).width
	app.sidebar_visible = !app.sidebar_visible
	$if macos {
		app.compact_inspector = false
		app.compact_override = (bounds.width < 690 || (app.navigation != .none && bounds.width < 850)) && app.sidebar_visible
	}
	$if macos { (unsafe { desktop }).install_menus() }
	app.outline_resize.phase = .idle
	app.reflow_document(before, app.content_frame(bounds).width)
	app.restore_sidebar_scroll()
}

fn (mut app Desktop) reflow_document(before_width f64, after_width f64) {
	if app.mode == .source || before_width == after_width {
		ui.refresh()
		return
	}
	scroll_id := ui.text_view_scroll_id(preview_id)
	if app.uses_reader_pages() {
		app.prepare_reader_pages(after_width)
		ui.refresh()
		ui.scroll_to_offset(scroll_id, app.preview_y)
		return
	}
	before := app.preview_layout(before_width)
	offset := ui.scroll_offset(scroll_id)
	after := app.preview_layout(after_width)
	app.preview_y = reflow_offset(before, after, app.preview_y)
	for i, previous in app.returns {
		app.returns[i] = ReferencePosition{
			...previous
			scroll_y: reflow_offset(before, after, previous.scroll_y)
		}
	}
	ui.refresh()
	if app.mode != .source {
		ui.scroll_to_offset(scroll_id, reflow_offset(before, after, offset))
	}
}

fn reflow_offset(before ui.TextViewLayout, after ui.TextViewLayout, offset f64) f64 {
	if offset <= 0 {
		return 0
	}
	for line in before.lines {
		if line.container == -1 && line.rendered_start >= 0 && line.frame.y + line.frame.height > offset {
			if anchor := after.range_rect(line.rendered_start, line.rendered_end) {
				return math.max(0.0, anchor.y + offset - line.frame.y)
			}
		}
	}
	return offset
}

fn (mut app Desktop) document_view(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	if app.mode == .source {
		return app.source_view(frame) or {
			ui.label('', diagnostic(.editor_failed, err.msg()), frame, ui.TextStyle{ color: theme.foreground })
		}
	}
	old_height:=app.sheets.height
	old_columns:=app.sheets.columns
	app.nav_view_height=frame.height
	lay := app.reader_display_layout(frame)
	$if macos {
		if app.paged && old_height>0 && old_columns==app.sheets.columns && old_height!=app.sheets.height && app.preview_y>0 {
			app.preview_y=sheet_resize_offset(app.preview_y,old_height,app.sheets.height,lay.height,frame.height)
			if !app.resize_page_pending {
				app.resize_page_pending=true
				C.dispatch_async_f(C.dispatch_get_main_queue(),voidptr(app),restore_resized_page)
			}
		}
	}
	inset := reader_inset(frame.width)
	base_colors:=ui.text_view_colors(theme)
	accent:=if book:=rendered_book(app.preview.doc.source) {if book.neutral {base_colors.link}else{book.accent(desktop_is_dark())}}else{base_colors.link}
	colors := ui.TextViewColors{
		...base_colors
		link:accent
		quote_bar: theme.muted
		border:    theme.border
	}
	dark := desktop_is_dark()
	decorations := app.review_decorations()
	mut review_marks := review_highlights(decorations.filter(!it.simple), dark)
	if hit := app.search_highlight {
		if hit.start < hit.end {
			review_marks << ui.TextViewHighlight{
				start: hit.start
				end:   hit.end
				color: workspace_match_background(dark)
			}
		}
	}
	if target := app.review.target {
		if rendered := app.preview.review_rendered_range(target) {
			review_marks << ui.TextViewHighlight{ start: rendered.start, end: rendered.end }
		}
	}
	if draft := app.review.draft {
		if draft.entry_id == '' && app.sidebar_visible && app.sidebar_tab == .review && !app.dirty() {
			if target := app.review_entry_range(ReviewEntry{ anchor: draft.anchor }) {
				if rendered := app.preview.review_rendered_range(target) {
					review_marks << ui.TextViewHighlight{ start: rendered.start, end: rendered.end }
				}
			}
		}
	}
	if range := app.visual.selection.range() {
		review_marks << ui.TextViewHighlight{
			start: range.start
			end:   range.end
			color: if desktop_is_dark() { u32(0x304967) } else { u32(0xc9dfff) }
		}
	}
	// Mount the native controls around the scroll position.
	app.preview_mount_y = app.preview_y
	app.preview_mount_x = app.horizontal_offset()
	editor := app.visual_controls(lay, inset, frame, colors, decorations)
	$if macos {
		if editor.any(it.id == app.passage_input_id()) && native_text_view(app.passage_input_id()) == none {
			C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, focus_passage_input)
		}
	}
	native_edit := app.editing_surface() && editor.any(it.id == app.visual_id())
	mut active := ?ui.TextViewRange(none)
	if native_edit {
		if block := app.preview.visual_blocks[app.visual.active] {
			active = block.range
		}
	}
	task_controls := !app.read_only && app.current_blank() == none
	task_layout := if task_controls && !app.uses_reader_pages() {
		app.preview_task_layout(lay)
	} else {
		lay
	}
	viewport := reader_viewport(task_layout, app.preview_mount_y, frame.height, dark)
	if app.editing_surface() {
		app.table_regions = table_menu_regions(viewport, app.preview.visual_blocks, app.current_blank())
	}
	underline_overlay := $if macos { ?ui.TextViewRange(none) } $else { active }
	visible := underline_preview_layout(viewport, app.preview.underlines, underline_overlay, colors)
	copied_blocks := if copied := app.copied_code_block { [copied] } else { []int{} }
	text_config := ui.TextViewConfig{
		id:            preview_id
		frame:         ui.rect(inset, 0, lay.width, math.max(1.0, lay.height))
		layout:        visible
		plugins: document_block_plugins(app.mermaid_images, app.cards, if app.paged {app.sheets.scale} else {1.0},app.component_links())
		colors:        colors
		highlights:    review_marks
		copied_blocks: copied_blocks
	}
	mut content := ui.rich_text_view(text_config) or {
		return ui.label('', diagnostic(.preview_failed, err.msg()), frame, ui.TextStyle{ color: theme.foreground })
	}
	if task_controls {
		content = wire_preview_task_boxes(content, visible)
	}
	$if windows {
		if app.editing_surface() {
			content = windows_edit_link_hits(content)
		}
	}
	if native_edit {
		$if macos {
			C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, update_visual_caret_rows)
			app.queue_native_mode_focus()
		}
		if range := active {
			content = hide_visual_glyphs(content, visible, range, app.paged)
		}
	}
	mut layers := []ui.Element{}
	if app.paged { layers << app.sheet_layers(frame, inset, theme, false) }
	// Put a panel behind each top-level quote. Keep it inside the same scroll
	// view and in the same coordinate space as text ranges and footnote links.
	for item in visible.items {
		if item.kind == .fill && item.role == .quote_bar && item.container == -1
			&& item.frame.x == reader_padding {
			layers << ui.view('', ui.rect(inset + reader_padding, item.frame.y - 7,
				lay.width - reader_padding * 2, item.frame.height + 14),
				ui.BoxStyle{ bg: theme.muted, radius: 9 }, [])
		}
	}
	$if !windows {
		layers << ui.draggable_view(selection_hit_id, ui.rect(0, 0, frame.width,
			math.max(frame.height, lay.height)), ui.BoxStyle{ transparent: true }, [])
	}
	layers << highlight_code_view(content, lay, app.preview.code_syntax, app.preview_mount_y, frame.height,
		ui.code_editor_theme(desktop_is_dark()))
	$if macos {
		layers << draw_review_marks(decorations, visible, inset, colors, dark)
	} $else {
		if active != none {
			layers << draw_review_marks(decorations.filter(!it.deletion), visible, inset, colors, dark)
		} else {
			layers << draw_review_marks(decorations, visible, inset, colors, dark)
		}
	}
	table_axes := $if macos { app.table_focus_labels(lay, inset, theme, frame.height) } $else { []ui.Element{} }
	layers << table_axes.filter(it.kind == .view)
	layers << selection_targets(visible, inset, app.editing_surface())
	$if macos {
		if app.editing_surface() {
			layers << table_focus_targets(visible, inset, app.preview_mount_y - frame.height, frame.height * 3)
		}
	}
	$if windows {
		mut native := editor.clone()
		if active != none {
			native << draw_review_marks(decorations.filter(it.deletion), visible, inset, colors, dark)
		}
		return ui.windows_document_scroll(ui.text_view_scroll_id(preview_id), frame,
			theme.background, lay.height, app.preview_mount_y, selection_hit_id, layers, native)
	}
	$if macos {
		app.image_hover_frames.clear()
		app.image_hover = -1
		if app.editing_surface() && !app.review.tracking {
			for item in visible.items {
				if item.kind == .image && item.container < 0 && item.link < 0 && item.path != '' {
					r := item.frame
					app.image_hover_frames << ui.rect(inset + r.x, r.y, r.width, r.height)
				}
			}
			app.image_hover = app.hovered_picture(frame, (unsafe { desktop }).table_pointer)
			mut photo := -1
			for item in visible.items {
				if item.kind == .image && item.container < 0 && item.link < 0 && item.path != '' {
					if !(app.sidebar_visible && app.sidebar_tab==.properties && app.inspect_document) {
						r:=item.frame
						hit:=ui.button('inspector:select:'+image_control_id(item),'',ui.rect(inset+r.x,r.y,r.width,r.height),ui.BoxStyle{transparent:true},ui.TextStyle{})
						layers<<ui.Element{...hit,accessibility_label:if item.alt!='' {item.alt}else{property_title()}}
					}
					photo++
					if drag := app.image_move {
						if drag.action != image_move_prefix + image_control_id(item) { continue }
					} else if photo != app.image_hover || app.visual.selection.pressed {
						continue
					}
					// Body clicks already open Format. Offer an explicit switch only when
					// another workspace is pinned. Reserve the lower corner for resizing.
					if item.frame.width >= 64 && item.frame.height >= 30 && item.frame.height < 46 {
						if item.line < 0 { layers << image_move_handle(item, inset, theme) }
						continue
					}
					if item.frame.width < 34 || item.frame.height < 46 { continue }
					layers << image_control(item, inset, theme)
					move_handle := item.line < 0 && item.frame.width >= 64
					pinned := app.sidebar_visible && (app.sidebar_tab != .properties || app.inspect_document)
					if pinned && item.frame.width >= 68 && (!move_handle || item.frame.width >= 98) {
						layers << inspect_image_button(item, inset, theme)
					}
					if move_handle {
						layers << image_move_handle(item, inset, theme)
					}
				}
			}
		}
	}
	layers << editor
	$if macos {
		if !isnil(unsafe { desktop }) {
			if drop := (unsafe { desktop }).text_drop {
				if drop.active_id == app.id && drop.moving && drop.target >= 0 {
					r := passage_caret_rect(lay, drop.target, colors)
					layers << ui.view('text-drop-caret', ui.rect(inset+r.x,r.y,2.5,r.height),
						ui.BoxStyle{bg: if drop.copying { u32(0x20b460) } else { colors.link }}, [])
				}
			}
		}
	}
	if app.paged { layers << app.sheet_layers(frame, inset, theme, true) }
	$if macos {
		layers << table_axes.filter(it.kind != .view)
		layers << app.table_block_handles(lay, inset, frame.height, theme)
		layers << app.table_fill_handle(lay, inset, frame.height, theme)
		if app.editing_surface() && !app.review.tracking {
			if app.rendered_selection() == none && !app.visual.selection.pressed {
				layers << app.resize_controls(visible, inset, true)
			}
			app.table_insertions = app.table_insertion_targets(lay, inset, frame.height)
			layers << app.table_insertion_elements(visible, inset, app.table_insertion_viewport(frame), theme)
			layers << app.table_axis_drop_preview(lay, inset, frame.height, theme)
			layers << app.table_block_preview(lay, inset, frame.height, theme)
			layers << app.image_drop_indicator(inset, theme)
		} else {
			app.table_insertions = []
			app.table_insert_hover = ''
			app.table_insert_symbol = none
		}
	}
	$if !macos {
		if active != none {
			layers << draw_review_marks(decorations.filter(it.deletion), visible, inset, colors, dark)
		}
	}
	if app.paged {
		return ui.scroll_with_mode(ui.text_view_scroll_id(preview_id), frame, theme.muted, .both, layers)
	}
	return ui.scroll(ui.text_view_scroll_id(preview_id), frame, theme.background, layers)
}

// Keep filled actions separate from links, selected tabs and document colors.
fn primary_action_button(button ui.Element, theme ui.ComponentTheme) ui.Element {
	$if macos {
		return ui.Element{
			...button
			box: ui.BoxStyle{
				...button.box
				bg: if button.enabled { u32(0x007aff) } else { theme.border }
			}
			text_style: ui.TextStyle{
				...button.text_style
				color: if button.enabled { u32(0xffffff) } else { theme.muted_foreground }
			}
		}
	}
	return button
}

fn action_button(id string, label string, frame ui.Rect, selected bool, theme ui.ComponentTheme) ui.Element {
	return ui.button(id, label, frame,
		ui.BoxStyle{
			bg:     if selected { theme.background } else { theme.muted }
			radius: 13
		},
		ui.TextStyle{
			color: if selected { theme.foreground } else { theme.muted_foreground }
			size:  12
			bold:  selected
			align: .center
		})
}

fn navigation_back_button(id string, label string, accessible_label string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	mut button := action_button(id, label, frame, false, theme)
	$if macos && !ui_custom_rendering ? {
		icon_size := 12.0
		if label != '' {
			gap := 5.0
			text_width := math.min(math.ceil(ui.measure_text_width(label, button.text_style)) + 2,
				frame.width - icon_size - gap - 8)
			left := (frame.width - icon_size - gap - text_width) / 2
			icon := ui.Element{
				...ui.image('', 'symbol:arrow.left', ui.rect(left, (frame.height - icon_size) / 2, icon_size, icon_size))
				text_style: button.text_style
			}
			caption := ui.label('', label, ui.rect(left + icon_size + gap, 0, text_width,
				frame.height), button.text_style)
			button = ui.button_view(id, frame, button.box, [icon, caption])
		} else {
			button = ui.Element{ ...button, image_path: 'symbol:arrow.left', button_image_size: icon_size }
		}
	} $else {
		button = ui.Element{ ...button, text: if label == '' { '←' } else { '←  ${label}' } }
	}
	return ui.Element{ ...button, accessibility_label: accessible_label }
}

fn (app &Desktop) sidebar_toggle(x f64, theme ui.ComponentTheme) ui.Element {
	label := if app.sidebar_visible { tr(.hide_sidebar) } else { tr(.show_sidebar) }
	return toolbar_icon('toggle-sidebar', label, 'list.bullet', x, footer_height,
		app.sidebar_visible, theme)
}

fn copy_button(x f64, theme ui.ComponentTheme) ui.Element {
	return toolbar_icon('copy', tr(.copy_document), 'doc.on.doc', x, footer_height, false, theme)
}

fn toolbar_glass(id string, x f64, width f64, row_height f64) ui.Element {
	return ui.Element{...ui.view('toolbar-glass-' + id, ui.rect(x, (row_height - toolbar_control_size) / 2,
		width, toolbar_control_size), ui.BoxStyle{ transparent: true }, []),key:'material-'+id}
}

fn footer_glass(id string, x f64, width f64, theme ui.ComponentTheme) ui.Element {
	frame := ui.rect(x, (footer_height - toolbar_control_size) / 2, width, toolbar_control_size)
	$if macos {
		return ui.Element{...ui.view('footer-background-'+id,frame,ui.BoxStyle{bg:theme.muted,radius:frame.height/2},[]),key:'footer-background-'+id}
	}
	return control_glass(id, frame, theme)
}

fn control_glass(id string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	return ui.Element{...ui.view('toolbar-glass-' + id, frame, glass_material(theme, frame.height / 2), []),key:'material-'+id}
}

fn glass_material(theme ui.ComponentTheme, radius f64) ui.BoxStyle {
	$if macos {
		return ui.BoxStyle{ transparent: true }
	} $else $if windows {
		return ui.BoxStyle{ bg: theme.muted, border_top: 1, border_bottom: 1, border_color: theme.border, radius: 6 }
	} $else {
		return ui.BoxStyle{
			bg:            theme.muted
			gradient:      ui.linear_gradient(90, ui.gradient_stop(theme.background, 0),
				ui.gradient_stop(theme.muted, 1))
			border_top:    1
			border_bottom: 1
			border_color:  theme.border
			radius:        radius
		}
	}
}

fn toolbar_icon(id string, label string, symbol string, x f64, row_height f64, active bool, theme ui.ComponentTheme) ui.Element {
	size := toolbar_control_size
	return toolbar_icon_at(id, label, symbol, ui.rect(x, (row_height - size) / 2, size, size),
		toolbar_symbol_size, active, theme)
}

fn toolbar_icon_at(id string, label string, symbol string, frame ui.Rect, glyph f64, active bool, theme ui.ComponentTheme) ui.Element {
	$if windows {
		return windows_chrome_button(id, label, symbol, frame, active, theme)
	}
	size := frame.width
	// The share symbol carries more visual weight below its arrow.
	inset := (size - glyph) / 2
	icon_y := if id == 'chrome:share' { inset - 1 } else { inset }
	icon := ui.Element{
		...ui.image('', 'symbol:${symbol}', ui.rect(inset, icon_y, glyph, glyph))
		text_style: ui.TextStyle{ color: theme.foreground }
	}
	button := ui.button(id, '', ui.rect(0, 0, size, size), ui.BoxStyle{ transparent: true },
		ui.TextStyle{})
	mut layers := []ui.Element{}
	if active {
		layers << ui.view('', ui.rect(3, 3, size - 6, size - 6), ui.BoxStyle{
			bg:      theme.foreground
			opacity: 0.10
			radius:  (size - 6) / 2
		}, [])
	}
	layers << icon
	layers << ui.with_tooltip(ui.Element{ ...button, accessibility_label: label }, label)
	return ui.view('', frame, ui.BoxStyle{ transparent: true }, layers)
}

const footer_mode_height = 30.0
const footer_mode_label_size = 12.0
const footer_mode_gap = 4.0
const footer_switch_width = 38.0

fn footer_mode_frame(x f64, width f64) ui.Rect {
	return ui.rect(x, (toolbar_control_size - footer_mode_height) / 2, width, footer_mode_height)
}

fn footer_switch(id string, caption string, label string, tooltip string, frame ui.Rect, active bool,
	enabled bool, theme ui.ComponentTheme) ui.Element {
	track_y := (frame.height - 20) / 2
	track_x := frame.width - footer_switch_width + 2
	track_color := if active && enabled { theme.primary } else { theme.foreground }
	thumb_color := if enabled && (active || !desktop_is_dark()) { u32(0xffffff) } else { theme.foreground }
	track_opacity := if !enabled {
		if active { 0.36 } else { 0.12 }
	} else if active {
		0.94
	} else {
		0.18
	}
	mut children := [
		ui.view('', ui.rect(track_x, track_y, 34, 20),
			ui.BoxStyle{
				bg:      track_color
				radius:  10
				opacity: track_opacity
			}, []),
		ui.view('', ui.rect(track_x + if active { 17.0 } else { 3.0 }, track_y + 3, 14, 14),
			ui.BoxStyle{ bg: thumb_color, radius: 7, opacity: if enabled { 1.0 } else { 0.7 } }, []),
	]
	if caption != '' {
		children << ui.label('', caption, ui.rect(4, 0, frame.width - footer_switch_width - 4, frame.height),
			ui.TextStyle{
				size: footer_mode_label_size
				color: if active && enabled {
					theme.foreground
				} else {
					theme.muted_foreground
				}
				align: .left
			})
	}
	button := ui.button_view(id, frame, ui.BoxStyle{ transparent: true }, children)
	return ui.with_tooltip(ui.Element{
		...button
		enabled:             enabled
		accessibility_role:  'switch'
		accessibility_label: label
		accessibility_value: if active { 'on' } else { 'off' }
	}, tooltip)
}

fn footer_switch_label_width(label string) f64 {
	return math.ceil(ui.measure_text_width(label, ui.TextStyle{ size: footer_mode_label_size })) + 8
}

fn (app &Desktop) footer_modes(x f64, available f64, theme ui.ComponentTheme) ui.Element {
	read_label := tr(.read_only_mode)
	review_label := tr(.review_tracking_label)
	mut next_x := footer_mode_gap
	mut buttons := []ui.Element{cap:2}
	label_space := available - next_x - 2 * (footer_switch_width + footer_mode_gap)
	full_labels := footer_switch_label_width(read_label) + footer_switch_label_width(review_label) <= label_space
	read_caption := if full_labels { read_label } else { tr(.read_only_short) }
	review_caption := if full_labels { review_label } else { tr(.review_tracking_short) }
	read_extra := if footer_switch_label_width(read_caption) <= label_space {
		footer_switch_label_width(read_caption)
	} else { 0.0 }
	review_extra := if footer_switch_label_width(review_caption) <= label_space - read_extra {
		footer_switch_label_width(review_caption)
	} else { 0.0 }
	read_width := footer_switch_width + read_extra
	review_width := footer_switch_width + review_extra
	read_tooltip := $if macos { read_label + '  ⌘2' } $else { read_label }
	buttons << footer_switch('read-only', if read_extra > 0 { read_caption } else { '' }, read_label,
		read_tooltip, footer_mode_frame(next_x, read_width), app.read_only, true, theme)
	next_x += read_width + footer_mode_gap
	review_tooltip := if app.read_only { tr(.review_unlock_tracking) } else if app.path == '' {
		tr(.review_save_first)
	} else { review_label }
	buttons << footer_switch('review:track', if review_extra > 0 { review_caption } else { '' },
		review_label, review_tooltip, footer_mode_frame(next_x, review_width), app.review.tracking,
		app.path != '' && !app.read_only, theme)
	return ui.view('modes', ui.rect(x, (footer_height - toolbar_control_size) / 2,
		next_x + review_width + footer_mode_gap, toolbar_control_size),
		ui.BoxStyle{ transparent: true }, buttons)
}

fn (app &Desktop) footer_status() string {
	return if app.status != .none {
		app.status_text()
	} else if app.dirty() {
		tr(.unsaved)
	} else {
		tr(.character_count).replace('{count}', app.source.len_utf8().str())
	}
}

fn (app &Desktop) footer(x f64, y f64, width f64, theme ui.ComponentTheme) ui.Element {
	$if macos {return app.compact_status(x,y,width,theme)}
	window := unsafe { desktop }
	pane := &window.search
	root := window.directory.root
	status := app.footer_status()
	has_return := app.returns.len > 0 && app.mode != .source
	back_width := if width >= 520 { 91.0 } else { 29.0 }
	// Two open sidebars can leave much less than reader_min_width.
	// Prefer the mode switches and the affordance to close the inspector.
	room := width - if has_return { back_width + 8 } else { 0.0 }
	action_width := $if macos {
		if room < 278 { 40.0 } else if room < 318 { 92.0 } else { 132.0 }
	} $else { 132.0 }
	actions_x := width - action_width - 10
	can_save := app.can_save()
	right_start := if has_return { actions_x - back_width - 8 } else { actions_x }
	status_min_width := 78.0
	modes := app.footer_modes(12, right_start - 12 - 10 - 6 - status_min_width, theme)
	modes_end := modes.frame.x + modes.frame.width
	mut controls := [
		footer_glass('editor-controls', modes.frame.x, modes.frame.width, theme),
		modes,
		toolbar_glass('document-actions', actions_x, action_width, footer_height),
		ui.Element{
			...ui.button('save', tr(.save), ui.rect(actions_x + 2, (footer_height - toolbar_control_size) / 2,
				50, toolbar_control_size), ui.BoxStyle{ transparent: true }, ui.TextStyle{
				size:  13
				align: .center
				color: if can_save { theme.foreground } else { theme.muted_foreground }
			})
			enabled: can_save
		},
		copy_button(width - 89, theme),
		app.sidebar_toggle(width - 49, theme),
	]
	if action_width < 132 { controls = controls.filter(it.id != 'copy') }
	if action_width < 92 { controls = controls.filter(it.id != 'save') }
	$if windows {
		controls = controls.filter(!it.id.starts_with('toolbar-glass-'))
		controls = controls.map(if it.id == 'save' {
			ui.Element{
				...windows_chrome_button('save', tr(.save), '', it.frame, false, theme)
				enabled: can_save
			}
		} else {
			it
		})
	}
	if has_return {
		label := if width >= 520 { tr(.reference) } else { '' }
		controls << ui.with_tooltip(navigation_back_button('back', label, tr(.back_to_reference),
			ui.rect(right_start, 10, back_width, 28), theme), tr(.back_to_reference))
	}
	status_x := modes_end + 10
	mut status_width := right_start - status_x - 6
	$if macos {
		if app.paged && app.mode != .source && status_width >= 154 + status_min_width
			&& !pane.show_index_activity(root) {
			status_width -= 154
			controls << app.sheet_buttons(status_x + status_width + 4, theme)
		}
	}
	if status_width >= status_min_width && pane.show_index_activity(root) {
		controls << pane.index_activity(root, ui.rect(status_x, 10, status_width, 31), theme)
	} else if status_width >= status_min_width {
		status_frame := ui.rect(status_x, 13, status_width, 22)
		style := ui.TextStyle{ color: theme.muted_foreground, size: 12, align: .center }
		$if macos {
			if failure := app.active_grid_failure() {
				summary := [failure.issue.cell, failure.issue.function].filter(it != '').join(' · ')
				label := if summary != '' { summary } else { tr(.formula_diagnostics) }
				controls << ui.with_tooltip(ui.Element{
					...ui.button('grid:diagnostics', label, status_frame, ui.BoxStyle{ transparent: true },
						ui.TextStyle{ ...style, color: theme.danger })
					accessibility_label: tr(.formula_diagnostics) + ' ' + label
				}, failure.issue.msg())
			} else {
				controls << ui.with_tooltip(ui.label('status', status, status_frame, style), status)
			}
		} $else {
			controls << ui.with_tooltip(ui.label('status', status, status_frame, style), status)
		}
	}
	surface := $if windows { theme.muted } $else { theme.background }
	return ui.Element{...ui.view('document-footer', ui.rect(x, y, width, footer_height),
		ui.BoxStyle{ bg: surface, border_top: 1, border_color: theme.border }, controls),key:'document-footer'}
}

// Both the outline and inspector follow the active block, including keyboard navigation.
fn (app &Desktop) current_heading_index(headings []OutlineHeading) int {
	if app.mode != .edit { return app.selected }
	block := app.preview.visual_blocks[app.visual.active] or { return app.selected }
	mut lo, mut hi := 0, headings.len
	for lo < hi {
		mid := (lo + hi) / 2
		if headings[mid].range.start <= block.range.start {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo - 1
}

fn (app &Desktop) outline_content(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	headings := app.headings()
	selected_heading := $if macos { app.current_heading_index(headings) } $else { app.selected }
	first, end := outline_visible_rows(headings.len, height, app.sidebar_offsets[int(SidebarTab.outline)])
	mut rows := []ui.Element{cap: end - first + 1}
	for i in first .. end {
		heading := headings[i]
		indent := math.min(f64(heading.level - 1) * 11, width / 3)
		chosen := i == selected_heading
		row_width := width - 24
		color := if chosen {
			theme.primary
		} else if heading.level <= 2 {
			theme.foreground
		} else {
			theme.muted_foreground
		}
		$if windows {
			rows << windows_outline_row(i, heading.label, ui.rect(12, f64(i) * outline_row_height, row_width,
				27), indent, chosen, color, theme)
			continue
		}
		grip := $if macos {if app.editing_surface() && !app.review.tracking {22.0}else{0.0}} $else {0.0}
		row_button := ui.button('heading:${i}', '', ui.rect(0, 0, row_width-grip, 27),
			ui.BoxStyle{ transparent: true }, ui.TextStyle{})
		rows << ui.view('', ui.rect(12, f64(i) * outline_row_height, row_width, 27),
			ui.BoxStyle{ radius: 7, bg: if chosen { $if macos { sidebar_selection_color(desktop_is_dark()) } $else { theme.border } } else { theme.muted } }, [
				ui.label('', heading.label, ui.rect(9 + indent, 3, row_width - indent - 18 - grip, 21),
					ui.TextStyle{ size: 13, color: color, bold: heading.level <= 2, align: .left }),
				ui.Element{
					...row_button
					accessibility_label: heading.label
					tooltip:heading.label
				},
			])
		$if macos {
			if grip>0 {
				y:=f64(i)*outline_row_height
				rows<<ui.with_tooltip(ui.draggable_view('chapter:${i}',ui.rect(12+row_width-grip,y,grip,27),ui.BoxStyle{transparent:true},[
					ui.label('', '⠿',ui.rect(0,2,grip,22),ui.TextStyle{color:theme.muted_foreground,align:.center,size:15}),
				]),if (unsafe {desktop}).preferences.chinese() {'拖动调整同级章节顺序'}else{'Drag to reorder sibling chapters'})

			}
		}
	}
	if headings.len == 0 {
		rows << ui.label('', tr(.no_headings), ui.rect(21, 3, width - 42, 22),
			ui.TextStyle{ size: 12, color: theme.muted_foreground })
	} else {
		rows << ui.view('outline-extent', ui.rect(0, headings.len * outline_row_height - 1, 1, 1),
			ui.BoxStyle{ transparent: true }, [])
	}
	return ui.scroll(outline_scroll_id, ui.rect(0, 0, width, height), theme.muted, rows)
}

fn welcome_action(id string, label string, frame ui.Rect, theme ui.ComponentTheme) []ui.Element {
	$if windows {
		palette := windows_review_palette(desktop_is_dark())
		primary := id == 'open'
		fill := if primary { theme.primary } else { palette.card }
		border := if primary { theme.primary } else { palette.border }
		color := if primary { palette.accent_fg } else { theme.foreground }
		button := ui.button(id, label, frame, ui.BoxStyle{}, ui.TextStyle{ size: 14, align: .center })
		return [windows_surface_button(button, windows_panel_box(fill, border, 4), color, primary)]
	}
	return [
		control_glass(id, frame, theme),
		ui.button(id, label, frame, ui.BoxStyle{ transparent: true, radius: frame.height / 2 },
			ui.TextStyle{ color: theme.foreground, size: 15, bold: true, align: .center }),
	]
}

fn welcome_actions(left f64, y f64, width f64, theme ui.ComponentTheme) ui.Element {
	height := 46.0
	gap := 14.0
	button_width := math.min(152.0, (width - 32 - gap) / 2)
	start := (width - button_width * 2 - gap) / 2
	mut buttons := welcome_action('empty-new-tab', tr(.new_tab),
		ui.rect(start, 0, button_width, height), theme)
	buttons << welcome_action('open', tr(.open),
		ui.rect(start + button_width + gap, 0, button_width, height), theme)
	return ui.view('welcome-actions', ui.rect(left, y, width, height),
		ui.BoxStyle{ transparent: true }, buttons)
}

fn build() ui.Element {
	root := build_document_window()
	$if desktop_ui_test ? {
		ui.validate_element_tree(root) or { panic(err) }
		mut timer := unsafe { native_test_timer }
		timer.builds++
	}
	return root
}

fn build_document_window() ui.Element {
	$if windows {
		receive_windows_mermaid()
	}
	mut window_model := unsafe { desktop }
	mut app := window_model.current()
	$if macos {
		if !app.sidebar_visible || app.sidebar_tab != .agent || window_model.settings_open || window_model.about_open || app.id == '' {
			C.mdx_chat_unmount(ui.native_window_handle())
		}
		window_model.edit_chrome = EditChromeChanges{}
		C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, update_toolbar_glass)
		update_window_edited(app.id != '' && app.dirty())
	}
	window := ui.bounds()
	theme := desktop_theme()
	$if macos {
		window_model.render_studio_window(theme)
	}
	if window_model.settings_open {
		return ui.view('desktop', window, ui.BoxStyle{ bg: theme.background }, [window_model.semantic_settings_view(window, theme)])
	}
	if window_model.about_open {
		return ui.view('desktop', window, ui.BoxStyle{ bg: theme.background }, [window_model.about_view(window, theme)])
	}
	$if macos {
		if app.fit_format_sidebar(window.width) {
			C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, refresh_sidebar_menu)
		}
		if app.navigation==.pages && (!app.paged || app.mode==.source) {app.navigation=.outline}
		if window_model.tab_view_width != window.width {
			window_model.tab_view_width = window.width
			window_model.queue_tab_reveal()
		}
	}
	left := window_model.left_width(window.width)
	workspace := window_model.workspace_width(window.width)
	mut elements := [window_model.tab_header(window.width, theme)]
	if left > 0 && app.navigation == .none {
		elements << window_model.directory.panel(left, app.panel_height(window.height), theme)
		if handle := sidebar_resize_handle(directory_resize_id, left - 1, left, app.panel_height(window.height), .trailing,
			window_model.directory.resize.phase, tr(.resize_directory), theme) {
			elements << handle
		}
	}
	if app.id.len == 0 {
		y := math.max(95.0, window.height * 0.30)
		elements << ui.label('welcome', tr(.no_open_document), ui.rect(left + 16, y, workspace - 32, 28),
			ui.TextStyle{ color: theme.foreground, size: 17, bold: true, align: .center })
		elements << welcome_actions(left, y + 44, workspace, theme)
		if app.status != .none {
			elements << ui.label('empty-status', app.status_text(), ui.rect(left + 20, y + 102, workspace - 40, 42),
				ui.TextStyle{ color: theme.muted_foreground, size: 12, align: .center, lines: 2 })
		}
		elements << window_model.empty_index_activity(ui.rect(left, window.height - 42, workspace, 31), theme)
		if window_model.search.visible {
			elements << window_model.search.overlay(window_model.directory.root, window, theme)
		}
		$if windows {
			if window_model.review_author_open {
				elements << window_model.windows_review_author_view(window, theme)
			}
		}
		return ui.view('desktop', window, ui.BoxStyle{ bg: theme.background }, elements)
	}
	width := app.document_width(workspace)
	footer_y := math.max(document_top() + 72.0, window.height - footer_height)
	content := app.content_frame(window)
	$if windows && desktop_native_document ? {
		if view := windows_native_document_view(window_model, app, content, theme) {
			elements << view
		} else {
			elements << app.document_view(content, theme)
		}
	} $else {
		elements << app.document_view(content, theme)
	}
	$if macos {
		if app.ruler_visible() {
			app.ruler_offset = app.horizontal_offset()
			elements << app.layout_ruler(content, theme)
		}
		if failure := app.plugin_failure {
			elements << plugin_failure_bar(failure, ui.rect(left, content.y + content.height, width,
				plugin_error_bar_height), theme)
		}
	}
	if left>0 && app.navigation!=.none {
		elements << app.navigation_panel(left,app.panel_height(window.height),theme)
	}
	$if macos {
		elements << app.footer(0, footer_y, window.width, theme)
	} $else {
		elements << app.footer(left, footer_y, width, theme)
	}
	if app.sidebar_visible {
		divider := left + width
		elements << app.sidebar(divider, window.width - divider, app.panel_height(window.height), theme)
		if handle := sidebar_resize_handle(outline_resize_id, divider, window.width - divider, app.panel_height(window.height),
			.leading, app.outline_resize.phase, tr(.resize_sidebar), theme) {
			elements << handle
		}
	}
	if window_model.search.visible {
		elements << window_model.search.overlay(window_model.directory.root, window, theme)
	} else if menu := app.slash_overlay(app.content_frame(window), theme) {
		elements << menu
	} else if actions := app.selection_actions(app.content_frame(window), theme) {
		if window_model.text_drop == none { elements << actions }
	} else {
		elements << app.table_menu_elements(app.content_frame(window), window, theme, window_model.table_pointer)
	}
	$if windows {
		if window_model.review_author_open {
			elements << window_model.windows_review_author_view(window, theme)
		}
	}
	return ui.view('desktop', window, ui.BoxStyle{ bg: theme.background }, elements)
}

fn (app &Desktop) content_frame(window ui.Rect) ui.Rect {
	left := workspace_left(window.width)
	error_height := $if macos {
		if app.plugin_failure != none { plugin_error_bar_height } else { 0.0 }
	} $else {
		0.0
	}
	top:=document_top()+if app.ruler_visible() {ruler_height}else{0.0}
	return ui.rect(left, top, app.document_width(window.width - left),
		math.max(72.0, window.height - footer_height - error_height - top))
}
