module main

import os
import ui

fn mark_fixture_anchor(source string, quote string) !ReviewAnchor {
	start := source.index(quote) or { return error('missing fixture quote') }
	return make_review_anchor(source, ui.TextViewRange{ start: start, end: start + quote.len })
}

fn test_review_marks_round_trip_without_modifying_markdown() {
	base := os.join_path(os.temp_dir(), 'vmd-review-marks-${os.getpid()}')
	os.mkdir_all(base)!
	defer { os.rmdir_all(base) or {} }
	path := os.join_path(base, 'review.md')
	source := '# Title\n\nFirst **中文🙂重点** paragraph.\n\nLast paragraph.\n'
	os.write_file(path, source)!
	mut window := DesktopWindow{}
	window.open_tab(path)!
	mut app := window.current()
	rendered := app.preview.doc.text
	at := rendered.index('中文🙂') or { panic('missing fixture text') }
	selection := VisualSelection{ anchor: at, end: at + '中文🙂'.len }
	app.visual.selection = selection
	window.add_review_mark(mut app, .underline)!
	app.visual.selection = selection
	window.add_review_mark(mut app, .block_mark)!
	app.visual.selection = selection
	window.add_review_mark(mut app, .underline)!
	assert os.read_file(path)! == source

	mut reopened := DesktopWindow{}
	reopened.open_tab(path)!
	doc := reopened.current()
	assert doc.review.entries.len == 2
	assert doc.review.entries[0].kind == .underline
	assert doc.review.entries[0].anchor.exact == '中文🙂'
	assert doc.review.entries[1].kind == .block_mark
	assert doc.review.entries[1].anchor.exact == 'First **中文🙂重点** paragraph.'
	marks := doc.review_decorations()
	assert marks.len == 2
	assert rendered[marks[0].range.start..marks[0].range.end] == '中文🙂'
	assert rendered[marks[1].range.start..marks[1].range.end] == 'First 中文🙂重点 paragraph.'
}

fn test_review_block_mark_covers_all_touched_blocks() {
	mut app := Desktop{ source: 'First paragraph.\n\nSecond paragraph.\n\nThird paragraph.' }
	app.update_preview()!
	rendered := app.preview.doc.text
	end := rendered.index('Second') or { panic('missing paragraph') }
	app.visual.selection = VisualSelection{ anchor: 4, end: end + 4 }
	range := app.review_selection(.block_mark)!
	assert app.source[range.start..range.end] == 'First paragraph.\n\nSecond paragraph.'
	mapped := app.preview.review_rendered_range(range) or { panic('missing rendered range') }
	assert rendered[mapped.start..mapped.end] == 'First paragraph.\nSecond paragraph.'
}

fn test_edit_underline_runs_preserve_unicode_and_existing_style() {
	text := 'first 中文🙂 last'
	underlines := [ui.TextViewRange{ start: 6, end: 6 + '中文🙂'.len }]
	runs := underlined_text_runs(text, 0, text.len, ui.TextStyle{ bold: true }, underlines)
	assert runs.map(it.text) == ['first ', '中文🙂', ' last']
	assert runs.map(it.style.underline) == [false, true, false]
	assert runs.all(it.style.bold)
}

fn test_comment_and_pending_replacement_mark_the_same_rendered_text() {
	source := 'Review **中文🙂** before release.'
	mut app := Desktop{ source: source, mode: .edit }
	app.update_preview()!
	anchor := mark_fixture_anchor(source, '中文🙂')!
	app.review.entries = [
		ReviewEntry{ kind: .comment, anchor: anchor },
		ReviewEntry{ kind: .replacement, anchor: anchor, replacement: 'New text' },
		ReviewEntry{ kind: .replacement, state: .accepted, anchor: anchor },
	]
	marks := app.review_decorations()
	assert marks.map(it.kind) == [.comment, .replacement]
	for dark in [false, true] {
		highlights := review_highlights(marks, dark)
		assert highlights.len == 2
		assert highlights[0].color == review_tint(.replacement, dark)
		assert highlights[1].color == review_tint(.comment, dark)
		assert app.preview.doc.text[highlights[1].start..highlights[1].end] == '中文🙂'
		layout := app.preview_layout(650)
		underlines := draw_review_marks(marks, layout, 0, ui.text_view_colors(desktop_theme()), dark)
		assert underlines.len == 2
		assert underlines.all(it.box.bg == review_accent(.replacement, dark))
		assert underlines[0].frame.y < underlines[1].frame.y
	}
}

fn test_review_sections_fit_localized_titles_or_use_icons_for_every_tab() {
	theme := desktop_theme()
	for chinese in [false, true] {
		captions := [
			translated(.review_section_revisions, chinese),
			translated(.review_section_comments, chinese),
			translated(.review_section_marks, chinese),
		]
		mut saw_compact := false
		mut saw_titles := false
		// Review content is one point narrower than the sidebar divider.
		for width in int(outline_min_width - 1) .. 281 {
			config := review_section_tabs(width, .revisions, theme, chinese)
			layout := ui.tab_bar_layout(config) or { panic(err) }
			assert !layout.scrolls
			assert config.state.selected == 'revisions'
			assert config.items.map(it.accessibility_label) == captions
			assert config.items.map(it.action_id) == ['review:section:revisions',
				'review:section:comments', 'review:section:marks']
			if config.items[0].label == '' {
				assert !saw_titles
				saw_compact = true
				assert config.items.all(it.label == '' && it.icon != '')
				assert config.items.map(it.tooltip) == captions
			} else {
				saw_titles = true
				assert config.items.map(it.label) == captions
			}
		}
		assert saw_titles
		if !chinese {
			assert saw_compact
		}
	}
}

fn test_review_toolbar_stays_aligned_in_a_narrow_sidebar() {
	$if macos {
		mut app := Desktop{ path: 'review.md' }
		app.review.author_filter = 'A long author name'
		for zh in [false, true] {
			for width in [outline_min_width - 1, 265.0, 360.0] {
				theme := desktop_theme()
				tools := app.review_tools([], width, 0, theme, zh)
				filter := tools[3]
				display := tools[4]
				assert filter.frame.y == display.frame.y && filter.frame.width == display.frame.width
				assert filter.accessibility_label.contains('A long author name')
				assert tools.all(it.frame.x >= 0 && it.frame.x + it.frame.width <= width)
				assert ui.measure_text_width(filter.text, filter.text_style) <= filter.frame.width
				assert ui.measure_text_width(display.text, display.text_style) <= display.frame.width
				decisions := app.decision_tools(width, review_tools_height, theme)
				assert !decisions[2].enabled && !decisions[3].enabled
				assert decisions[2].frame.x == tools[1].frame.x && decisions[3].frame.x == tools[2].frame.x
				assert decisions[1].frame.x + decisions[1].frame.width < decisions[2].frame.x
			}
		}
	}
}

fn test_review_cards_show_distinct_icons_and_fit_actions_in_a_narrow_sidebar() {
	source := 'Review this sentence.'
	mut app := Desktop{ source: source, path: 'review.md' }
	anchor := mark_fixture_anchor(source, 'this sentence')!
	for kind in [ReviewKind.underline, .block_mark, .comment, .replacement] {
		app.review.entries << ReviewEntry{ id: kind.str(), kind: kind, anchor: anchor }
	}
	for section in [ReviewSection.marks, .comments, .revisions] {
		app.review.section = section
		panel := app.review_content(outline_min_width, 600, desktop_theme())
		assert !panel.children.any(it.id == 'review:reload')
		assert !panel.children.any(it.id == 'review:track')
		cards := panel.children.last().children
		icons := match section {
			.marks { ['symbol:underline', 'symbol:bookmark'] }
			.comments { ['symbol:text.bubble'] }
			.revisions { ['symbol:arrow.2.squarepath'] }
		}
		assert cards.map(it.children.filter(it.image_path != '')[0].image_path) == icons
		for card in cards {
			mut actions := card.children.filter(it.id.starts_with('review:'))
			$if windows {
				palette := windows_review_palette(desktop_is_dark())
				assert !card.box.transparent
				assert card.box.bg == palette.card
				assert card.box.border_top == 1
				assert card.box.radius == 8
				assert card.children[0].id == 'review-icon-background'
				actions = actions.map(if it.id.ends_with(':surface') {
					ui.Element{ ...it.children[0], frame: it.frame }
				} else {
					it
				})
			} $else {
				assert card.children[0].id.starts_with('review-card-glass:')
				assert card.children[0].frame == ui.rect(0, 0, card.frame.width, card.frame.height)
				assert card.box.radius == 12
			}
			locate := actions.filter(it.id.starts_with('review:locate:'))[0]
			assert locate.frame.y == 5
			assert locate.box.transparent
			assert locate.frame.x > card.frame.width / 2
			footer := actions.filter(!it.id.starts_with('review:locate:'))
			assert footer.all(it.frame.y == footer[0].frame.y)
			if section == .revisions {
				assert footer.map(it.id.all_before_last(':')) == ['review:reply', 'review:reject',
					'review:accept']
			}
			assert actions.any(it.id.starts_with('review:reply:')) == (section != .marks)
			assert actions.any(it.id.starts_with('review:delete:') || it.id.starts_with('review:reject:'))
			for i, action in actions {
				assert action.frame.x + action.frame.width <= card.frame.width
				assert action.frame.y + action.frame.height <= card.frame.height
				for other in actions[i + 1..] {
					assert action.frame.x + action.frame.width <= other.frame.x
						|| action.frame.y + action.frame.height <= other.frame.y
				}
			}
		}
	}
}

fn test_replacement_card_shows_whole_words_for_a_partial_patch() {
	source := 'The panel lists the proposed changes.'
	entry := ReviewEntry{
		kind:        .replacement
		anchor:      mark_fixture_anchor(source, 'roposed')!
		replacement: 'ending'
	}
	before, after := review_replacement_caption(entry)
	assert before == 'proposed'
	assert after == 'pending'
}

fn test_track_changes_lives_next_to_document_modes_with_room_for_reference_return() {
	mut app := Desktop{ path: 'example.md', mode: .preview, returns: [ReferencePosition{}] }
	theme := desktop_theme()
	for width in [reader_min_width, 448.0, 449.0, 470.0, 495.0, 600.0, 820.0] {
		controls := app.footer(0, 0, width, theme).children
		modes := controls.filter(it.id == 'modes')[0]
		track := modes.children.last()
		$if windows {
			assert controls.all(!it.id.starts_with('toolbar-glass-'))
		} $else {
			background_id := $if macos { 'footer-background-editor-controls' } $else { 'toolbar-glass-editor-controls' }
			background := controls.filter(it.id == background_id)[0]
			$if macos {
				assert controls.all(it.id != 'toolbar-glass-editor-controls')
				assert background.key == background_id && !background.box.transparent
				assert controls[0].id == background_id
				assert controls.filter(it.id.starts_with('toolbar-glass-')).map(it.id) == ['toolbar-glass-document-actions']
			} $else {
				assert controls.filter(it.id.starts_with('toolbar-glass-')).len == 2
			}
			assert background.frame.x == modes.frame.x
			assert background.frame.y == modes.frame.y
			assert background.frame.height == modes.frame.height
			assert background.frame.width == modes.frame.width
		}
		$if macos {
			assert modes.children.map(it.id) == ['paper:toggle', 'read-only', 'review:track']
			assert modes.children[0].box.transparent
			assert modes.children[0].text_style.size == footer_mode_label_size
		} $else {
			assert modes.children.map(it.id) == ['read-only', 'review:track']
		}
		mut edge := 0.0
		for button in modes.children {
			assert button.frame.x - edge == footer_mode_gap && button.frame.width >= 31
			assert button.frame.height == footer_mode_height && button.frame.y == track.frame.y
			edge = button.frame.x + button.frame.width
		}
		assert edge <= modes.frame.width
		assert track.accessibility_role == 'switch'
		assert track.children.all(it.frame.x >= 0 && it.frame.x + it.frame.width <= track.frame.width)
		back := controls.filter(it.id == 'back')[0]
		assert modes.frame.x + modes.frame.width <= back.frame.x
	}
	before := app.footer_modes(12, 610, theme).children.last()
	assert before.children[2].text == tr(.review_tracking_label)
	assert before.enabled && before.accessibility_value == 'off'
	app.read_only = true
	locked_off := app.footer_modes(12, 610, theme).children.last()
	assert !locked_off.enabled && locked_off.accessibility_value == 'off'
	assert locked_off.children[1].frame == before.children[1].frame
	app.review.tracking = true
	app.paged = true
	toggles := app.footer_modes(12, 610, theme).children
	locked_on := toggles.last()
	read_only := toggles[toggles.len - 2]
	assert !locked_on.enabled && locked_on.accessibility_value == 'on'
	assert locked_on.children[0].box.bg == locked_off.children[0].box.bg
	assert locked_on.children[0].box.opacity > locked_off.children[0].box.opacity
	assert locked_on.children[1].frame.x > locked_off.children[1].frame.x
	assert read_only.accessibility_role == 'switch' && read_only.accessibility_value == 'on'
	assert read_only.children[1].frame.width == locked_on.children[1].frame.width
	assert read_only.children[2].text_style.size == locked_on.children[2].text_style.size
	$if macos {
		assert toggles[0].kind == .button && !toggles[0].box.transparent
		assert toggles[0].frame.height == read_only.frame.height
	}
	untitled := Desktop{}.footer_modes(12, 610, theme).children.last()
	assert !untitled.enabled
}

fn test_review_click_selects_the_passage_and_cycles_overlapping_marks() {
	mut app := Desktop{ source: 'The **shared text** can be reviewed.\n\nA second paragraph.' }
	app.update_preview()!
	for entry in [
		ReviewEntry{ id: 'block', kind: .block_mark, anchor: mark_fixture_anchor(app.source, 'The **shared text** can be reviewed.')! },
		ReviewEntry{ id: 'comment', kind: .comment, anchor: mark_fixture_anchor(app.source, 'shared text')! },
		ReviewEntry{ id: 'change', kind: .replacement, anchor: mark_fixture_anchor(app.source, 'shared')!, replacement: 'local' },
	] {
		app.review.entries << entry
	}
	layout := app.preview_layout(700)
	colors := ui.text_view_colors(desktop_theme())
	marks := app.review_decorations()
	assert marks.map(it.id) == ['block', 'comment', 'change']
	item := layout.items.filter(it.text == 'shared text')[0]
	y := item.frame.y + item.frame.height / 2
	x := item.text_x + 5
	assert review_card_at(marks, layout, x, y, colors, '')?.id == 'change'
	assert review_card_at(marks, layout, x, y, colors, 'change')?.id == 'comment'
	assert review_card_at(marks, layout, x, y, colors, 'comment')?.id == 'block'
	assert review_card_at(marks, layout, x, y, colors, 'block')?.id == 'change'
	assert review_card_at(marks, layout, layout.width - 2, y, colors, '') == none
	rail := review_block_rail(marks[0].range, layout, 0, colors.link)?
	assert review_card_at(marks, layout, rail.frame.x + 1, y, colors, '')?.id == 'block'
}

fn test_review_hover_follows_the_current_card_without_changing_selection() {
	mut pane := ReviewPane{ selected_id: 'existing-selection' }
	assert pane.update_card_hover('pointer:enter:review-card:first:20:50')
	assert pane.hovered_card == 'review-card:first'
	assert !pane.update_card_hover('pointer:enter:review:locate:first:20:50')
	assert !pane.update_card_hover('pointer:enter:review-card:first:20:51')
	assert pane.update_card_hover('pointer:enter:review-card:second:20:150')
	assert !pane.update_card_hover('pointer:leave:review-card:first:20:150')
	assert pane.hovered_card == 'review-card:second'
	assert pane.update_card_hover('pointer:leave:review-card:second:20:250')
	assert pane.hovered_card == ''
	assert pane.selected_id == 'existing-selection'
}
