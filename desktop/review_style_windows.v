module main

import ui

struct WindowsReviewPalette {
	card      u32
	hover     u32
	selected  u32
	border    u32
	recess    u32
	accent_fg u32
}

fn windows_review_palette(dark bool) WindowsReviewPalette {
	return if dark {
		WindowsReviewPalette{0x303030, 0x363636, 0x283b46, 0x474747, 0x242424, 0x13252d}
	} else {
		WindowsReviewPalette{0xffffff, 0xfcfcfc, 0xecf6fd, 0xdadada, 0xf5f5f5, 0xffffff}
	}
}

fn windows_panel_box(bg u32, border u32, radius f64) ui.BoxStyle {
	return ui.BoxStyle{
		bg:            bg
		radius:        radius
		border_color:  border
		border_left:   1
		border_top:    1
		border_right:  1
		border_bottom: 1
	}
}

// The Win32 button paints its label and focus indication over the parent surface.
fn windows_surface_button(button ui.Element, box ui.BoxStyle, color u32, selected bool) ui.Element {
	w := button.frame.width
	h := button.frame.height
	return ui.view(button.id + ':surface', button.frame, box, [
		ui.Element{
			...button
			frame:      ui.rect(0, 0, w, h)
			box:        ui.BoxStyle{ transparent: true }
			text_style: ui.TextStyle{ ...button.text_style, color: color, bold: selected }
		},
	])
}

fn windows_review_section(button ui.Element, selected bool, theme ui.ComponentTheme) ui.Element {
	palette := windows_review_palette(desktop_is_dark())
	return if selected {
		windows_surface_button(button, windows_panel_box(palette.selected, palette.border, 4),
			theme.foreground, true)
	} else {
		windows_surface_button(button, windows_panel_box(palette.card, palette.border, 4),
			theme.muted_foreground, false)
	}
}
