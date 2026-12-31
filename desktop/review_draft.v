module main

import math
import rand
import ui

struct ReviewDraft {
	entry_id string
	kind     ReviewKind
	section  ReviewSection = .comments
	anchor   ReviewAnchor
	quote    string
mut:
	online_request string
	text    string
	problem string
}

fn (draft ReviewDraft) ready() bool {
	return if draft.kind == .replacement {
		draft.text != draft.quote
	} else {
		draft.text.trim_space() != ''
	}
}

fn (app &Desktop) review_draft_input_id() string {
	return 'review:draft:input:${app.id}'
}

fn (mut window DesktopWindow) handle_review_draft(mut app Desktop, action string) ! {
	if app.path == '' {
		app.select_review_section(if action == 'review:suggest' { .revisions } else { .comments })
		return error(tr(.review_save_first))
	}
	match action {
		app.review_draft_input_id() {
			mut draft := app.review.draft or { return }
			was_ready := draft.ready()
			had_problem := draft.problem != ''
			draft.text = ui.text(app.review_draft_input_id())
			draft.online_request = ''
			draft.problem = ''
			app.review.draft = draft
			if had_problem || was_ready != draft.ready() {
				ui.refresh()
			}
			return
		}
		'review:draft:cancel' {
			app.cancel_review_draft()
			return
		}
		'review:draft:post' {
			draft := app.review.draft or { return }
			if !draft.ready() {
				return
			}
			$if macos {
                if draft.entry_id.starts_with('online-') {
                    mut sending := draft
                    if sending.online_request=='' {sending.online_request=review_digest(rand.uuid_v4())}
                    app.review.draft=sending
                    online_send(draft.entry_id,draft.text.trim_space(),sending.online_request,0)!
                    return
                }
            }
            id := window.store_review_draft(app, draft)!
			app.review.draft = none
			app.visual.selection = VisualSelection{}
			app.review.selected_id = id
			window.load_review_entries(mut app) or {
				app.set_status(.review_load_failed, err.msg())
				ui.refresh()
				return
			}
			if draft.kind == .replacement {
				app.refresh_revision_projection()
			}
			app.review.clear_filters()
			app.select_review_section(draft.section)
			reveal_review_view('review-card:' + id)
			return
		}
		else {}
	}
	if app.review.draft == none {
		if action in ['review:comment', 'review:suggest'] {
			kind := if action == 'review:suggest' { ReviewKind.replacement } else { .comment }
			if app.mode == .source {
				app.read_editor()
			}
			if app.dirty() {
				return error(tr(.review_save_first))
			}
			range := app.review_selection(kind)!
			anchor := app.anchor_review_selection(range)!
			quote := if rendered := app.rendered_selection() {
				app.preview.doc.text[rendered.start..rendered.end]
			} else {
				anchor.exact
			}
			if app.mode != .source {
				app.set_source_caret(range.end)
			}
			app.review.draft = ReviewDraft{
				kind:    kind
				section: kind.section()
				anchor:  anchor
				quote:   quote
				text:    if kind == .replacement { quote } else { '' }
			}
		} else if action.starts_with('review:reply:') {
			entry_id := action.all_after('review:reply:')
			entry := app.review.entries[review_index(app.review.entries, entry_id)!]
			if entry.kind.is_mark() || entry.resolved_by != '' {
				return error(tr(.review_unavailable))
			}
			app.review.draft = ReviewDraft{ entry_id: entry_id, section: entry.kind.section() }
		}
	}
	if draft := app.review.draft {
		if app.status == .review_draft_failed {
			app.set_status(.none, '')
		}
		app.select_review_section(draft.section)
		focus_review_draft(app.review_draft_input_id())
	}
}

fn (mut app Desktop) cancel_review_draft() {
	if app.review.draft == none {
		return
	}
	app.review.draft = none
	app.visual.selection = VisualSelection{}
	if app.status == .review_draft_failed {
		app.set_status(.none, '')
	}
	if app.mode == .edit {
		app.prepare_visual_editor()
	}
	ui.refresh()
	match app.mode {
		.edit { app.restore_visual_selection() }
		.source { app.apply_editor_selection() }
		.preview { focus_document_preview() }
	}
}

fn (window &DesktopWindow) store_review_draft(app &Desktop, draft ReviewDraft) !string {
	if !draft.ready() {
		return error(tr(.review_select))
	}
	body := draft.text.trim_space()
	id := rand.uuid_v4()
	author := window.author_name()
	if draft.entry_id != '' {
		add_review_reply(window.review_store, app.path, draft.entry_id, ReviewReply{
			id:     id
			author: author
			text:   body
		})!
		return draft.entry_id
	}
	if app.dirty() {
		return error(tr(.review_save_first))
	}
	current := read_desktop_document(app.path)!
	range := draft.anchor.locate(current.text) or { return error(tr(.review_unlocated)) }
	replacement := if draft.kind == .replacement {
		draft.replacement_for(current.text, range)!
	} else {
		''
	}
	mut snapshot := window.review_store.load(app.path)!
	snapshot.entries << ReviewEntry{
		id:          id
		author:      author
		kind:        draft.kind
		anchor:      draft.anchor
		message:     if draft.kind == .comment { body } else { '' }
		replacement: replacement
	}
	window.review_store.save(app.path, snapshot)!
	return id
}

fn (draft ReviewDraft) replacement_for(source string, range ui.TextViewRange) !string {
	preview := build_preview(source)!
	rendered := preview.doc.text
	selection := preview.review_rendered_range(range) or { return error(tr(.visual_edit_source)) }
	if rendered[selection.start..selection.end] != draft.quote {
		return error(tr(.review_conflict))
	}
	index := block_at_rendered(preview.visual_blocks, selection.start, selection.end) or {
		return error(tr(.visual_edit_source))
	}
	replacement := if preview.visual_blocks[index].kind == .code_block {
		draft.text
	} else {
		visual_literal(draft.text)
	}
	candidate := source[..range.start] + replacement + source[range.end..]
	expect := rendered[..selection.start] + draft.text + rendered[selection.end..]
	if build_preview(candidate)!.doc.text != expect {
		return error(tr(.visual_edit_source))
	}
	return replacement
}

fn (mut app Desktop) show_review_draft_error(message string) {
	if mut draft := app.review.draft {
		draft.problem = message
		app.review.draft = draft
	} else {
		app.set_status(.review_draft_failed, message)
	}
	ui.refresh()
}

fn (app &Desktop) review_composer(draft ReviewDraft, x f64, y f64, width f64, theme ui.ComponentTheme) ui.Element {
	is_reply := draft.entry_id != ''
	title := tr(if is_reply { .review_reply } else { draft.kind.title() })
	inner_width := math.max(0, width - 16)
	field_top := if is_reply { 8.0 } else { 54.0 }
	field_height := 92.0
	mut children := []ui.Element{}
	if !is_reply {
		children << ui.label('', title, ui.rect(8, 7, inner_width, 20),
			ui.TextStyle{ size: 13, bold: true, color: theme.foreground })
		children << ui.with_tooltip(ui.label('', draft.quote, ui.rect(8, 30, inner_width, 17),
			ui.TextStyle{ size: 11, color: theme.muted_foreground }), draft.quote)
	}
	field_box := $if windows {
		windows_panel_box(theme.background, theme.border, 4)
	} $else {
		ui.BoxStyle{ bg: theme.background, radius: 7 }
	}
	children << ui.Element{
		...ui.text_area(app.review_draft_input_id(), draft.text,
			ui.rect(8, field_top, inner_width, field_height),
			field_box,
			ui.TextStyle{ color: theme.foreground, size: 13, valign: .top })
		accessibility_label: title
	}
	mut actions_y := field_top + field_height + 7
	if draft.problem != '' {
		children << ui.with_tooltip(ui.label('', draft.problem, ui.rect(8, actions_y, inner_width, 31),
			ui.TextStyle{ size: 11, lines: 2, color: theme.danger }), draft.problem)
		actions_y += 35
	}
	button_width := math.min(64.0, math.max(0, (inner_width - 6) / 2))
	children << ui.button('review:draft:cancel', tr(.cancel),
		ui.rect(width - 14 - 2 * button_width, actions_y, button_width, 26),
		ui.BoxStyle{ transparent: true }, ui.TextStyle{ size: 12, color: theme.muted_foreground })
	post := ui.Element{
		...ui.button('review:draft:post', tr(.review_post),
			ui.rect(width - 8 - button_width, actions_y, button_width, 26),
			ui.BoxStyle{ bg: sidebar_selection_color(desktop_is_dark()), radius: 13 },
			ui.TextStyle{ size: 12, color: theme.foreground, bold: true })
		enabled: draft.ready()
	}
	height := actions_y + 34
	frame := ui.rect(x, y, width, height)
	$if windows {
		palette := windows_review_palette(desktop_is_dark())
		fill := if post.enabled { theme.primary } else { palette.recess }
		children << windows_surface_button(post, windows_panel_box(fill, fill, 4), palette.accent_fg, true)
		return ui.view('review-draft-composer', frame, windows_panel_box(palette.card, palette.border, 8),
			children)
	}
	children << primary_action_button(post, theme)
	return ui.view('review-draft-composer', frame, ui.BoxStyle{ bg: theme.muted, radius: 9 }, children)
}
