module main

import math
import ui

const header_height = 54.0
const footer_height = 52.0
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
	reserve := if app.id != '' && app.sidebar_visible { outline_min_width } else { 0.0 }
	return width - reserve
}

fn (window &DesktopWindow) workspace_width(width f64) f64 {
	return width - window.directory_width(width)
}

fn workspace_left(width f64) f64 {
	window := unsafe { desktop }
	return window.directory_width(width)
}

fn (app &Desktop) document_width(width f64) f64 {
	return if app.sidebar_visible { width - app.outline_resize.outline_width(width) } else { width }
}

fn reader_inset(width f64) f64 {
	return math.min(42.0, math.max(8.0, width * 0.05))
}

struct ReaderLayout {
	width        f64
	exact        bool
	blank        bool
	blank_source string
	layout       ui.TextViewLayout
}

fn (mut app Desktop) preview_layout(width f64) ui.TextViewLayout {
	app.resolve_images()
	app.resolve_mermaid()
	blank := app.current_blank()
	active_preview := if current := blank { current.preview } else { app.preview }
	blank_source := if blank != none { active_preview.doc.source } else { '' }
	content_width := math.max(100.0, width - 2 * reader_inset(width))
	exact := ui.text_measurement_exact()
	recent := if blank != none { app.blank_reader_layout } else { app.reader_layout }
	if cached := recent {
		if cached.width == content_width && cached.exact == exact && cached.blank_source == blank_source {
			return cached.layout
		}
	}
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
	mut doc := if blank != none {
		root := mermaid_display_node(active_preview.empty_items.root, app.mermaid_images)
		ui.TextViewDocument{ ...active_preview.doc, root: root }
	} else if app.mermaid_images.len > 0 {
		app.mermaid_doc
	} else {
		ui.TextViewDocument{ ...app.preview.doc, root: app.preview.empty_items.root }
	}
	if app.images.len > 0 {
		if app.image_layout_doc.source != doc.source {
			app.image_layout_doc = ui.TextViewDocument{ ...doc, root: size_preview_images(doc.root, app.images) }
		}
		doc = app.image_layout_doc
	}
	layout := ui.text_view_layout(doc, app.reader_layout_config(content_width))
	restored := active_preview.code_layout.restore(layout, active_preview.doc)
	placed := center_block_images(active_preview.empty_items.restore(restored), active_preview.center_images)
	projected := if current := blank {
		current.project_layout(placed, app.preview.doc)
	} else {
		placed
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
		plugins: if app.mermaid_images.len > 0 {
			[mermaid_plugin(app.mermaid_images)]
		} else {
			[]ui.TextViewBlockPlugin{}
		}
		images:  fn [images] (url string, _ string) ui.TextViewImage {
			return ui.TextViewImage{ path: (images[url] or { ui.TextViewImage{} }).path }
		}
		width:   width
		style:   ui.TextViewStyle{
			font_size:      16
			line_height:    1.73
			block_gap:      1.18
			heading_scales: [2.25, 1.65, 1.3, 1.14, 1.05, 1.0]
			padding:        reader_padding
			wrap_code:      true
		}
	}
}

fn (mut app Desktop) jump(range ui.TextViewRange) {
	lay := app.reader_layout_for_range(app.content_frame(ui.bounds()), range)
	if line := lay.range_rect(range.start, range.end) {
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
	app.outline_resize.phase = .idle
	app.reflow_document(before, app.content_frame(bounds).width)
	app.restore_sidebar_scroll()
}

fn (mut app Desktop) reflow_document(before_width f64, after_width f64) {
	if before_width == after_width {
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
	lay := app.reader_display_layout(frame)
	inset := reader_inset(frame.width)
	colors := ui.TextViewColors{
		...ui.text_view_colors(theme)
		quote_bar: theme.muted
		border:    theme.border
	}
	dark := desktop_is_dark()
	decorations := app.review_decorations()
	mut review_marks := review_highlights(decorations, dark)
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
	editor := app.visual_controls(lay, inset, frame, colors, decorations)
	mut native_edit := app.mode == .edit && editor.any(it.id == app.visual_id())
	$if windows {
		// The live field stays mounted during a drag, but the canvas paints
		// its text so the two surfaces cannot present different frames.
		native_edit = native_edit && !ui.windows_document_thumb_tracking(ui.text_view_scroll_id(preview_id))
	}
	mut active := ?ui.TextViewRange(none)
	if native_edit {
		if block := app.preview.visual_blocks[app.visual.active] {
			active = block.range
		}
	}
	task_layout := if app.mode == .preview && !app.uses_reader_pages() {
		app.preview_task_layout(lay)
	} else {
		lay
	}
	viewport := reader_viewport(task_layout, app.preview_mount_y, frame.height)
	if app.mode == .edit {
		app.table_regions = table_menu_regions(viewport, app.preview.visual_blocks, app.current_blank())
	}
	visible := underline_preview_layout(viewport, app.preview.underlines, active, colors)
	copied_blocks := if copied := app.copied_code_block { [copied] } else { []int{} }
	mut text_config := ui.TextViewConfig{
		id:            preview_id
		frame:         ui.rect(inset, 0, lay.width, math.max(1.0, lay.height))
		layout:        visible
		plugins:       if app.mermaid_images.len > 0 {
			[mermaid_plugin(app.mermaid_images)]
		} else {
			[]ui.TextViewBlockPlugin{}
		}
		colors:        colors
		highlights:    review_marks
		copied_blocks: copied_blocks
	}
	$if macos {
		text_config = ui.TextViewConfig{ ...text_config, align_line_baselines: app.mode == .edit }
	} $else $if windows {
		text_config = ui.TextViewConfig{ ...text_config, native_editor_range: active }
	}
	mut content := ui.rich_text_view(text_config) or {
		return ui.label('', diagnostic(.preview_failed, err.msg()), frame, ui.TextStyle{ color: theme.foreground })
	}
	if app.mode == .preview {
		content = wire_preview_task_boxes(content, visible)
	}
	$if windows {
		content = windows_code_copy_icons(content, theme)
		if app.mode == .edit {
			content = windows_edit_link_hits(content)
		}
	}
	if native_edit {
		$if macos {
			C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, update_visual_caret_rows)
			app.queue_native_mode_focus()
		}
		$if !windows {
			if range := active {
				content = hide_visual_glyphs(content, visible, range)
			}
		}
	}
	mut layers := []ui.Element{}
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
	layers << highlight_code_view(content, lay, app.preview.code_syntax, app.preview_mount_y,
		frame.height, ui.code_editor_theme(desktop_is_dark()))
	if range := active {
		$if macos {
			layers << draw_review_marks(decorations, visible, inset, colors, dark, range)
		} $else {
			layers << draw_review_marks(decorations.filter(!it.deletion), visible, inset, colors, dark)
		}
	} else {
		layers << draw_review_marks(decorations, visible, inset, colors, dark)
	}
	layers << selection_targets(visible, inset, app.mode == .edit)
	$if windows {
		mut native := editor.clone()
		if active != none {
			native << draw_review_marks(decorations.filter(it.deletion), visible, inset, colors, dark)
		}
		return ui.windows_document_scroll(ui.text_view_scroll_id(preview_id), frame,
			theme.background, lay.height, app.preview_mount_y, selection_hit_id, layers, native)
	}
	layers << editor
	$if !macos {
		if active != none {
			layers << draw_review_marks(decorations.filter(it.deletion), visible, inset, colors, dark)
		}
	}
	return ui.scroll(ui.text_view_scroll_id(preview_id), frame, theme.background, layers)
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

fn (app &Desktop) sidebar_toggle(x f64, theme ui.ComponentTheme) ui.Element {
	label := if app.sidebar_visible { tr(.hide_sidebar) } else { tr(.show_sidebar) }
	return toolbar_icon('toggle-sidebar', label, 'list.bullet', x, footer_height,
		app.sidebar_visible, theme)
}

fn copy_button(x f64, theme ui.ComponentTheme) ui.Element {
	return toolbar_icon('copy', tr(.copy_document), 'doc.on.doc', x, footer_height, false, theme)
}

fn toolbar_glass(id string, x f64, width f64, row_height f64) ui.Element {
	return ui.view('toolbar-glass-' + id, ui.rect(x, (row_height - toolbar_control_size) / 2,
		width, toolbar_control_size), ui.BoxStyle{ transparent: true }, [])
}

fn footer_glass(id string, x f64, width f64, theme ui.ComponentTheme) ui.Element {
	frame := ui.rect(x, (footer_height - toolbar_control_size) / 2, width, toolbar_control_size)
	return control_glass(id, frame, theme)
}

fn control_glass(id string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	return ui.view('toolbar-glass-' + id, frame, glass_material(theme, frame.height / 2), [])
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

fn footer_mode_button(id string, label string, x f64, width f64, selected bool, theme ui.ComponentTheme) ui.Element {
	$if windows {
		return windows_chrome_button(id, label, '', ui.rect(x, 4, width, toolbar_control_size - 8),
			selected, theme)
	}
	return ui.button(id, label, ui.rect(x, 4, width, toolbar_control_size - 8), ui.BoxStyle{
		bg:          theme.foreground
		opacity:     0.12
		transparent: !selected
		radius:      (toolbar_control_size - 8) / 2
	}, ui.TextStyle{
		color: if selected { theme.foreground } else { theme.muted_foreground }
		size:  12
		bold:  selected
		align: .center
	})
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
	inset := (size - glyph) / 2
	icon := ui.Element{
		...ui.image('', 'symbol:${symbol}', ui.rect(inset, inset, glyph, glyph))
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

const review_switch_width = $if windows { 44.0 } $else { 40.0 }
const review_labeled_switch_width = $if windows { 148.0 } $else { 130.0 }

fn (app &Desktop) review_track_control(x f64, width f64, theme ui.ComponentTheme) ui.Element {
	label := tr(.review_tracking_label)
	enabled := app.path != ''
	active := app.review.tracking
	height := toolbar_control_size
	$if windows {
		control := ui.switch_control(ui.SwitchConfig{
			id:                  'review:track'
			frame:               ui.rect(x, (footer_height - height) / 2, width, height)
			active:              active
			enabled:             enabled
			accessibility_label: label
		})
		return ui.with_tooltip(ui.Element{
			...control
			text:       label
			text_style: ui.TextStyle{ font_family: 'Segoe UI', size: 12 }
		}, if enabled { label } else { tr(.review_save_first) })
	}
	track_y := (height - 20) / 2
	track_x := width - review_switch_width + 3
	track_color := if active { theme.primary } else { theme.foreground }
	thumb_color := if active || !desktop_is_dark() { u32(0xffffff) } else { theme.foreground }
	mut children := [
		ui.view('', ui.rect(track_x, track_y, 34, 20),
			ui.BoxStyle{
				bg:      track_color
				radius:  10
				opacity: if active {
					0.94
				} else if enabled {
					0.18
				} else {
					0.10
				}
			}, []),
		ui.view('', ui.rect(track_x + if active { 17.0 } else { 3.0 }, track_y + 3, 14, 14),
			ui.BoxStyle{ bg: thumb_color, radius: 7, opacity: if enabled { 1.0 } else { 0.7 } }, []),
	]
	if width > review_switch_width {
		children << ui.label('', label, ui.rect(6, 0, width - review_switch_width - 12, height),
			ui.TextStyle{
				size:  12
				color: if active {
					theme.foreground
				} else {
					theme.muted_foreground
				}
				align: .right
			})
	}
	button := ui.button_view('review:track', ui.rect(x, (footer_height - height) / 2, width, height),
		ui.BoxStyle{ transparent: true }, children)
	return ui.with_tooltip(ui.Element{
		...button
		enabled:             enabled
		accessibility_role:  'switch'
		accessibility_label: label
		accessibility_value: if active { 'on' } else { 'off' }
	}, if enabled { label } else { tr(.review_save_first) })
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
	status := app.footer_status()
	has_return := app.returns.len > 0 && app.mode == .preview
	back_width := if width >= 520 { 91.0 } else { 29.0 }
	actions_x := width - 142
	can_save := app.can_save()
	right_start := if has_return { actions_x - back_width - 8 } else { actions_x }
	mode_width := math.min(187.0, math.max(100.0, right_start - 12 - review_switch_width - 16))
	preview_width := math.min(68.0, mode_width * 0.36)
	side_width := (mode_width - preview_width - 12) / 2
	track_x := 20 + mode_width
	label_width := math.ceil(ui.measure_text_width(tr(.review_tracking_label), ui.TextStyle{ size: 12 }))
	labeled := math.min(review_labeled_switch_width, label_width + review_switch_width + 16)
	track_width := if right_start - track_x - 8 >= labeled { labeled } else { review_switch_width }
	mut controls := [
		footer_glass('editor-controls', 12, track_x + track_width - 12, theme),
		ui.view('modes', ui.rect(12, (footer_height - toolbar_control_size) / 2, mode_width, toolbar_control_size), ui.BoxStyle{ transparent: true }, [
			footer_mode_button('edit', tr(.edit), 3, side_width, app.mode == .edit, theme),
			footer_mode_button('preview', tr(.read_mode), 6 + side_width, preview_width, app.mode == .preview, theme),
			footer_mode_button('source', tr(.source), 9 + side_width + preview_width, side_width, app.mode == .source, theme),
		]),
		app.review_track_control(track_x, track_width, theme),
		toolbar_glass('document-actions', actions_x, 132, footer_height),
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
		controls << ui.with_tooltip(action_button('back', if width >= 520 {
			tr(.reference)
		} else {
			'↶'
		},
			ui.rect(right_start, 10, back_width, 28), false, theme), tr(.back_to_reference))
	}
	status_x := track_x + track_width + 10
	status_width := right_start - status_x - 6
	if status_width >= 78 {
		controls << ui.with_tooltip(ui.label('status', status, ui.rect(status_x, 13, status_width, 22),
			ui.TextStyle{ color: theme.muted_foreground, size: 12, align: .center }), status)
	}
	surface := $if windows { theme.muted } $else { theme.background }
	return ui.view('document-footer', ui.rect(x, y, width, footer_height),
		ui.BoxStyle{ bg: surface, border_top: 1, border_color: theme.border }, controls)
}

fn (app &Desktop) outline_content(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	headings := app.headings()
	first, end := outline_visible_rows(headings.len, height, app.sidebar_offsets[int(SidebarTab.outline)])
	mut rows := []ui.Element{cap: end - first + 1}
	for i in first .. end {
		heading := headings[i]
		indent := math.min(f64(heading.level - 1) * 11, width / 3)
		chosen := i == app.selected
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
		row_button := ui.button('heading:${i}', '', ui.rect(0, 0, row_width, 27),
			ui.BoxStyle{ transparent: true }, ui.TextStyle{})
		rows << ui.view('', ui.rect(12, f64(i) * outline_row_height, row_width, 27),
			ui.BoxStyle{ radius: 5, bg: if chosen { theme.border } else { theme.muted } }, [
				ui.label('', heading.label, ui.rect(9 + indent, 3, row_width - indent - 18, 21),
					ui.TextStyle{ size: 13, color: color, bold: heading.level <= 2, align: .left }),
				ui.Element{
					...row_button
					accessibility_label: heading.label
				},
			])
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
	$if windows {
		receive_windows_mermaid()
	}
	mut window_model := unsafe { desktop }
	mut app := window_model.current()
	$if macos {
		window_model.edit_chrome = EditChromeChanges{}
		C.dispatch_async_f(C.dispatch_get_main_queue(), unsafe { nil }, update_toolbar_glass)
		update_window_edited(app.id != '' && app.dirty())
	}
	window := ui.bounds()
	theme := desktop_theme()
	if window_model.about_open {
		return ui.view('desktop', window, ui.BoxStyle{ bg: theme.background }, [window_model.about_view(window, theme)])
	}
	left := window_model.directory_width(window.width)
	workspace := window_model.workspace_width(window.width)
	mut elements := [window_model.tab_header(window.width, theme)]
	if left > 0 {
		elements << window_model.directory.panel(left, math.max(0, window.height - header_height), theme)
		if handle := sidebar_resize_handle(directory_resize_id, left - 1, left, window, .trailing,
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
	footer_y := math.max(header_height + 72.0, window.height - footer_height)
	$if windows && desktop_native_document ? {
		if view := windows_native_document_view(window_model, app, app.content_frame(window), theme) {
			elements << view
		} else {
			elements << app.document_view(app.content_frame(window), theme)
		}
	} $else {
		elements << app.document_view(app.content_frame(window), theme)
	}
	elements << app.footer(left, footer_y, width, theme)
	if app.sidebar_visible {
		divider := left + width
		elements << app.sidebar(divider, window.width - divider, window.height - header_height, theme)
		if handle := sidebar_resize_handle(outline_resize_id, divider, window.width - divider, window,
			.leading, app.outline_resize.phase, tr(.resize_sidebar), theme) {
			elements << handle
		}
	}
	if window_model.search.visible {
		elements << window_model.search.overlay(window_model.directory.root, window, theme)
	} else if menu := app.slash_overlay(app.content_frame(window), theme) {
		elements << menu
	} else if actions := app.selection_actions(app.content_frame(window), theme) {
		elements << actions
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
	return ui.rect(left, header_height, app.document_width(window.width - left),
		math.max(72.0, window.height - footer_height - header_height))
}
