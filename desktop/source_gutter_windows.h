#pragma once

#include <stdlib.h>
#include <wchar.h>

typedef struct {
	COLORREF foreground;
	COLORREF background;
	int *line_starts;
	int line_count;
	int margin;
	bool dirty;
} VmdSourceGutter;

static const UINT_PTR VMD_SOURCE_GUTTER_SUBCLASS = 0x564d47;

static RECT vmd_source_gutter_bounds(HWND edit) {
	RECT gutter;
	GetClientRect(edit, &gutter);
	int margin = LOWORD(SendMessageW(edit, EM_GETMARGINS, 0, 0));
	if (margin < gutter.right) gutter.right = margin;
	return gutter;
}

static void vmd_source_restore_margin(HWND edit, int margin) {
	if (LOWORD(SendMessageW(edit, EM_GETMARGINS, 0, 0)) != margin)
		SendMessageW(edit, EM_SETMARGINS, EC_LEFTMARGIN, MAKELPARAM(margin, 0));
}

static void vmd_source_index_lines(HWND edit, VmdSourceGutter *gutter) {
	int length = GetWindowTextLengthW(edit);
	wchar_t *text = malloc(((size_t)length + 1) * sizeof(*text));
	if (text == NULL) return;
	length = GetWindowTextW(edit, text, length + 1);
	int count = 1;
	for (int i = 0; i < length; ++i)
		if (text[i] == L'\n') ++count;
	int *starts = realloc(gutter->line_starts, (size_t)count * sizeof(*starts));
	if (starts != NULL) {
		starts[0] = 0;
		int line = 1;
		for (int i = 0; i < length; ++i)
			if (text[i] == L'\n') starts[line++] = i + 1;
		gutter->line_starts = starts;
		gutter->line_count = count;
		gutter->dirty = false;
	}
	free(text);
}

static void vmd_source_paint_gutter(HWND edit, HDC dc, VmdSourceGutter *gutter) {
	RECT bounds = vmd_source_gutter_bounds(edit);
	if (bounds.right <= 10 || dc == NULL) return;
	int saved = SaveDC(dc);
	if (saved == 0) return;
	IntersectClipRect(dc, 0, 0, bounds.right, bounds.bottom);
	SetBkColor(dc, gutter->background);
	ExtTextOutW(dc, 0, 0, ETO_OPAQUE, &bounds, L"", 0, NULL);
	if (gutter->dirty) vmd_source_index_lines(edit, gutter);

	HFONT font = (HFONT)SendMessageW(edit, WM_GETFONT, 0, 0);
	if (font != NULL) SelectObject(dc, font);
	TEXTMETRICW metrics;
	RECT text_rect;
	SendMessageW(edit, EM_GETRECT, 0, (LPARAM)&text_rect);
	int row = (int)SendMessageW(edit, EM_GETFIRSTVISIBLELINE, 0, 0);
	int start = (int)SendMessageW(edit, EM_LINEINDEX, row, 0);
	if (!gutter->dirty && start >= 0 && GetTextMetricsW(dc, &metrics) && metrics.tmHeight > 0) {
		SetBkMode(dc, TRANSPARENT);
		SetTextColor(dc, gutter->foreground);
		int low = 0;
		int high = gutter->line_count;
		while (low < high) {
			int middle = low + (high - low) / 2;
			if (gutter->line_starts[middle] < start) low = middle + 1;
			else high = middle;
		}
		int line_height = metrics.tmHeight;
		int visible_bottom = text_rect.bottom < bounds.bottom ? text_rect.bottom : bounds.bottom;
		// EDIT reports wrapped rows. Only the rows starting at a real newline
		// boundary get numbers, with offsets measured in the same UTF-16 units.
		for (int y = text_rect.top; y < visible_bottom && start >= 0 &&
				low < gutter->line_count; y += line_height) {
			if (gutter->line_starts[low] == start) {
				wchar_t number[16];
				int length = swprintf(number, 16, L"%d", ++low);
				RECT label = { 0, y, bounds.right - 10, y + line_height };
				DrawTextW(dc, number, length, &label, DT_RIGHT | DT_SINGLELINE | DT_NOPREFIX);
			}
			start = (int)SendMessageW(edit, EM_LINEINDEX, ++row, 0);
		}
	}
	RestoreDC(dc, saved);
}

static LRESULT CALLBACK vmd_source_gutter_proc(HWND edit, UINT message, WPARAM wparam,
		LPARAM lparam, UINT_PTR subclass, DWORD_PTR data) {
	VmdSourceGutter *gutter = (VmdSourceGutter *)data;
	if (message == WM_NCDESTROY) {
		RemoveWindowSubclass(edit, vmd_source_gutter_proc, subclass);
		free(gutter->line_starts);
		free(gutter);
		return DefSubclassProc(edit, message, wparam, lparam);
	}

	switch (message) {
		case WM_SETTEXT: case EM_REPLACESEL: case WM_CHAR: case WM_CLEAR:
		case WM_CUT: case WM_PASTE: case WM_UNDO: case EM_UNDO:
		case WM_IME_COMPOSITION:
			gutter->dirty = true;
			break;
		case WM_KEYDOWN:
			if (wparam == VK_DELETE) gutter->dirty = true;
			break;
	}

	LRESULT result = DefSubclassProc(edit, message, wparam, lparam);
	if (!IsWindow(edit)) return result;
	// EDIT resets its margins to the new font's defaults on WM_SETFONT.
	if (message == WM_SETFONT || message == WM_SIZE)
		vmd_source_restore_margin(edit, gutter->margin);
	switch (message) {
		case WM_PAINT: {
			HDC dc = GetDC(edit);
			if (dc != NULL) {
				vmd_source_paint_gutter(edit, dc, gutter);
				ReleaseDC(edit, dc);
			}
			break;
		}
		case WM_PRINTCLIENT:
			vmd_source_paint_gutter(edit, (HDC)wparam, gutter);
			break;
		case WM_VSCROLL: case WM_MOUSEWHEEL: case EM_SCROLL: case EM_LINESCROLL:
		case EM_SCROLLCARET: case WM_SIZE: case WM_SETFONT: case WM_KEYDOWN:
		case WM_CHAR: case WM_CLEAR: case WM_CUT: case WM_PASTE: case WM_UNDO:
		case EM_UNDO: case WM_SETTEXT: case EM_REPLACESEL: case WM_IME_COMPOSITION:
		case WM_LBUTTONDOWN: case WM_LBUTTONUP: case WM_TIMER: {
			RECT bounds = vmd_source_gutter_bounds(edit);
			InvalidateRect(edit, &bounds, FALSE);
			break;
		}
	}
	return result;
}

static inline void vmd_windows_source_gutter(void *handle, int margin,
		unsigned int foreground, unsigned int background) {
	HWND edit = (HWND)handle;
	if (edit == NULL) return;
	COLORREF ink = RGB(foreground >> 16, foreground >> 8, foreground);
	COLORREF paper = RGB(background >> 16, background >> 8, background);
	DWORD_PTR data = 0;
	VmdSourceGutter *gutter;
	if (GetWindowSubclass(edit, vmd_source_gutter_proc, VMD_SOURCE_GUTTER_SUBCLASS, &data)) {
		gutter = (VmdSourceGutter *)data;
		if (gutter->margin == margin && gutter->foreground == ink && gutter->background == paper) {
			vmd_source_restore_margin(edit, margin);
			return;
		}
	} else {
		gutter = calloc(1, sizeof(*gutter));
		if (gutter == NULL) return;
		gutter->dirty = true;
		if (!SetWindowSubclass(edit, vmd_source_gutter_proc, VMD_SOURCE_GUTTER_SUBCLASS, (DWORD_PTR)gutter)) {
			free(gutter);
			return;
		}
	}
	gutter->margin = margin;
	gutter->foreground = ink;
	gutter->background = paper;
	vmd_source_restore_margin(edit, margin);
	RECT bounds = vmd_source_gutter_bounds(edit);
	InvalidateRect(edit, &bounds, FALSE);
}
