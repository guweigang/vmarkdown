module main

import math
import ui

enum DocumentNavigation {
	none
	outline
	pages
}

const thumbnail_id = 'page-thumbnails'
const thumbnail_step = 166.0
const nav_header = 46.0

fn (app &Desktop) navigation_width(width f64) f64 {
	if app.navigation == .none || app.id == '' { return 0 }
	if width < 850 && app.sidebar_visible { return 0 }
	return math.min(210.0, math.max(150.0, width - 400))
}

fn (window &DesktopWindow) left_width(width f64) f64 {
	if window.current().navigation != .none { return window.current().navigation_width(width) }
	return window.directory_width(width)
}

fn (app &Desktop) current_sheet() int {
	s := app.sheets
	if !app.paged || s.count <= 0 { return 0 }
	stride := math.ceil(s.height) + sheet_gap
	// Select a row by its visible body, including the last page when its
	// top cannot be scrolled all the way to the top of the viewport.
	row := int((app.preview_y + math.min(stride * 0.45, app.nav_view_height * 0.45)) / stride)
	col := if s.columns == 2 && app.nav_page % 2 == 1 { 1 } else { 0 }
	return math.min(s.count - 1, math.max(0, row * s.columns + col))
}

// Keep each segment independently addressable by AppKit and keyboard actions.
fn panel_segments(id string, ids []string, labels []string, selected int, frame ui.Rect, theme ui.ComponentTheme) []ui.Element {
	mut items := [ui.view(id, frame, ui.BoxStyle{ bg: theme.border, radius: 9 }, [])]
	step := (frame.width - 4) / ids.len
	for i, key in ids {
		active := selected == i
		btn := ui.button(key, labels[i], ui.rect(frame.x + 2 + i * step, frame.y + 2, step, frame.height - 4),
			ui.BoxStyle{ transparent: !active, bg: theme.background, radius: 7 },
			ui.TextStyle{ size: 12, bold: active, color: if active { theme.foreground } else { theme.muted_foreground }, align: .center })
		items << ui.Element{ ...btn, accessibility_label: labels[i], tooltip: labels[i] }
	}
	return items
}

fn (app &Desktop) navigation_panel(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	pages := app.navigation == .pages
	zh := (unsafe { desktop }).preferences.chinese()
	w := (width - 46) / 2
	// Keep the scroll background inside the divider and give the first
	// outline row the same breathing room as the segmented control.
	gap := if pages { 0.0 } else { 8.0 }
	h := math.max(1, height - nav_header - gap)
	body_width := width - 1
	content := if pages {
		app.thumbnails(body_width, h, theme)
	} else {
		app.outline_content(body_width, h, theme)
	}
	mut children := panel_segments('nav-selection', ['chrome:outline', 'chrome:pages'],
		[tr(.outline), if zh { '页面' } else { 'Pages' }], if pages { 1 } else { 0 },
		ui.rect(9, 8, 2 * w, 30), theme)
	children << toolbar_icon_at('chrome:hide-nav', if zh {
		'隐藏导航'
	} else {
		'Hide Navigation'
	}, 'xmark', ui.rect(width - 33, 9, 28, 28), 13, false, theme)
	children << ui.view('', ui.rect(0, nav_header - 1, width - 1, 1), ui.BoxStyle{ bg: theme.border }, [])
	children << ui.view('navigation-content', ui.rect(0, nav_header + gap, body_width, h), ui.BoxStyle{ transparent: true }, [content])
	children << ui.view('navigation-divider', ui.rect(body_width, 0, 1, height), ui.BoxStyle{ bg: theme.border }, [])
	return ui.view('document-navigation', ui.rect(0, document_top(), width, height), ui.BoxStyle{ bg: theme.muted }, children)
}

fn (app &Desktop) thumbnails(width f64, height f64, theme ui.ComponentTheme) ui.Element {
	s := app.sheets
	mut controls := []ui.Element{}
	active := app.current_sheet()
	limit := math.max(0, s.count * thumbnail_step - height)
	first := math.max(0, int(math.min(limit, app.thumbnail_offset) / thumbnail_step) - 1)
	end := math.min(s.count, first + int(height / thumbnail_step) + 4)
	if s.height > 0 && s.width > 0 {
		scale := math.min((width - 38) / s.width, 131 / s.height)
		w, h := s.width * scale, s.height * scale
		for i in first .. end {
			y := i * thumbnail_step + 6
			chosen := i == active
			x := (width - w) / 2
			mut layers := [
				ui.view('', ui.rect(x - 2, 0, w + 4, h + 4), ui.BoxStyle{
					bg:     if chosen {
						u32(0x147aff)
					} else {
						theme.border
					}
					radius: 3
				}, []),
				ui.view('', ui.rect(x, 2, w, h), ui.BoxStyle{ bg: theme.background }, []),
			]
			$if macos {
				path := app.page_image(i, theme)
				if path != '' { layers << ui.image('',path,ui.rect(x,2,w,h)) }
			}
			layers << ui.label('', (i + 1).str(), ui.rect(0, h + 6, width, 19), ui.TextStyle{
				size:  12
				bold:  chosen
				align: .center
				color: if chosen {
					theme.primary
				} else {
					theme.foreground
				}
			})
			label := if (unsafe { desktop }).preferences.chinese() {
				'第 ${i + 1} 页'
			} else {
				'Page ${i + 1}'
			}
			layers << ui.Element{ ...ui.button('chrome:page:${i}', '', ui.rect(4, 0, width - 8, h + 26), ui.BoxStyle{ transparent: true }, ui.TextStyle{}), accessibility_label: label }
			controls << ui.view('thumbnail-${i}', ui.rect(0, y, width, h + 26), ui.BoxStyle{ transparent: true }, layers)
		}
	}
	controls << ui.view('thumb-extent', ui.rect(0, math.max(0, s.count * thumbnail_step - 1), 1, 1), ui.BoxStyle{ transparent: true }, [])
	return ui.scroll(thumbnail_id, ui.rect(0, 0, width, height), theme.muted, controls)
}
