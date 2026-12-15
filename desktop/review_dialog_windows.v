module main

import math
import ui

const reviewer_name_id = 'reviewer-name-input'

fn (mut window DesktopWindow) handle_windows_review_author(action string) bool {
	if !window.review_author_open {
		if action != 'review:author' || window.about_open {
			return false
		}
		mut app := window.current()
		app.capture_view()
		window.review_author_focus = ui.focused_id()
		window.review_author_open = true
		ui.refresh()
		ui.focus(reviewer_name_id)
		return true
	}
	if action !in ['reviewer-name-save', 'reviewer-name-cancel'] {
		return true
	}
	if action == 'reviewer-name-save' {
		name := ui.text(reviewer_name_id).trim_space()
		if name != '' {
			window.review_author = name
			window.preferences.review_author = name
			for mut document in window.documents {
				if document.review.tracking {
					document.review.author = name
				}
			}
			save_desktop_preferences(window.preferences)
		}
	}
	focus := window.review_author_focus
	window.review_author_open = false
	window.review_author_focus = ''
	ui.refresh()
	if focus != '' {
		ui.focus(focus)
	}
	return true
}

fn (window &DesktopWindow) windows_review_author_view(frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	width := math.min(364.0, frame.width)
	height := 144.0
	content := ui.view('', ui.rect(0, 0, width, height), ui.BoxStyle{ transparent: true }, [
		ui.label('', tr(.review_author), ui.rect(18, 14, width - 36, 24),
			ui.TextStyle{ color: theme.foreground, size: 16, bold: true }),
		ui.text_field(reviewer_name_id, '', window.author_name(), ui.rect(18, 48, width - 36, 30),
			ui.BoxStyle{ bg: theme.background }, ui.TextStyle{ color: theme.foreground, size: 14 }, 0),
		action_button('reviewer-name-cancel', tr(.cancel), ui.rect(width - 184, 96, 78, 30), false,
			theme),
		ui.with_native_style(action_button('reviewer-name-save', tr(.save),
			ui.rect(width - 96, 96, 78, 30), true, theme)),
	])
	return ui.modal_view(
		id:                'reviewer-name'
		frame:             frame
		open:              true
		dismiss_action_id: 'reviewer-name-cancel'
		content_width:     width
		content_height:    height
		overlay_box:       ui.BoxStyle{ bg: 0x000000, opacity: 0.35 }
		content_box:       ui.BoxStyle{ bg: theme.muted, radius: 9 }
		content:           content
	) or { content }
}
