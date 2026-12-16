#pragma once

// Let the Win32 auto-check button handle input, focus and accessibility.
// Paint the compact Fluent switch over its native checked state.
static void vmd_paint_track_switch(HWND button, HDC dc, bool dark) {
	RECT bounds;
	GetClientRect(button, &bounds);
	HIGHCONTRASTW contrast = { sizeof(contrast), 0, NULL };
	bool high_contrast = SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0)
		&& (contrast.dwFlags & HCF_HIGHCONTRASTON);
	bool enabled = IsWindowEnabled(button);
	bool on = SendMessageW(button, BM_GETCHECK, 0, 0) == BST_CHECKED;
	bool down = (SendMessageW(button, BM_GETSTATE, 0, 0) & BST_PUSHED) != 0;
	COLORREF surface = high_contrast ? GetSysColor(COLOR_WINDOW) :
		(dark ? RGB(39, 39, 39) : RGB(245, 245, 245));
	COLORREF ink = high_contrast ? GetSysColor(enabled ? COLOR_WINDOWTEXT : COLOR_GRAYTEXT) :
		(enabled ? (dark ? RGB(207, 207, 207) : RGB(71, 71, 71)) :
		(dark ? RGB(116, 116, 116) : RGB(136, 136, 136)));
	COLORREF fill = surface;
	COLORREF thumb = ink;
	if (on && enabled) {
		fill = high_contrast ? GetSysColor(COLOR_HIGHLIGHT) :
			(dark ? RGB(96, 205, 255) : RGB(0, 95, 184));
		thumb = high_contrast ? GetSysColor(COLOR_HIGHLIGHTTEXT) :
			(dark ? RGB(19, 37, 45) : RGB(255, 255, 255));
	}
	int saved = SaveDC(dc);
	if (saved == 0) return;
	SetBkColor(dc, surface);
	ExtTextOutW(dc, 0, 0, ETO_OPAQUE, &bounds, L"", 0, NULL);

	int width = bounds.right >= 44 ? 40 : bounds.right - 4;
	int height = 20;
	int left = bounds.right - width - 2;
	int top = (bounds.bottom - height) / 2;
	if (width >= height && bounds.bottom >= height) {
		SelectObject(dc, GetStockObject(DC_PEN));
		SelectObject(dc, GetStockObject(DC_BRUSH));
		SetDCPenColor(dc, on && enabled ? fill : ink);
		SetDCBrushColor(dc, fill);
		RoundRect(dc, left, top, left + width, top + height, height, height);
		int size = down ? 14 : 12;
		int center_x = on ? left + width - 10 : left + 10;
		int center_y = top + height / 2;
		SetDCPenColor(dc, thumb);
		SetDCBrushColor(dc, thumb);
		Ellipse(dc, center_x - size / 2, center_y - size / 2,
			center_x + size / 2, center_y + size / 2);
	}
	if (left > 10) {
		wchar_t label[64];
		int length = GetWindowTextW(button, label, 64);
		HFONT font = (HFONT)SendMessageW(button, WM_GETFONT, 0, 0);
		if (font != NULL) SelectObject(dc, font);
		SetTextColor(dc, ink);
		SetBkMode(dc, TRANSPARENT);
		RECT caption = { 2, 0, left - 7, bounds.bottom };
		DrawTextW(dc, label, length, &caption,
			DT_SINGLELINE | DT_VCENTER | DT_RIGHT | DT_NOPREFIX | DT_END_ELLIPSIS);
	}
	if (GetFocus() == button && !(SendMessageW(button, WM_QUERYUISTATE, 0, 0) & UISF_HIDEFOCUS)) {
		InflateRect(&bounds, -1, -1);
		DrawFocusRect(dc, &bounds);
	}
	RestoreDC(dc, saved);
}

static LRESULT CALLBACK vmd_track_switch_proc(HWND button, UINT message, WPARAM wparam,
		LPARAM lparam, UINT_PTR subclass, DWORD_PTR dark) {
	if (message == WM_PAINT || message == WM_PRINTCLIENT) {
		PAINTSTRUCT paint;
		HDC dc = message == WM_PAINT ? BeginPaint(button, &paint) : (HDC)wparam;
		if (dc != NULL) vmd_paint_track_switch(button, dc, dark != 0);
		if (message == WM_PAINT) EndPaint(button, &paint);
		return 0;
	}
	if (message == WM_ERASEBKGND) return 1;
	if (message == WM_NCDESTROY)
		RemoveWindowSubclass(button, vmd_track_switch_proc, subclass);
	LRESULT result = DefSubclassProc(button, message, wparam, lparam);
	switch (message) {
		case BM_SETCHECK: case BM_SETSTATE: case WM_ENABLE: case WM_SETTEXT:
		case WM_SETFOCUS: case WM_KILLFOCUS: case WM_UPDATEUISTATE:
			InvalidateRect(button, NULL, FALSE);
			break;
	}
	return result;
}

static inline void vmd_windows_track_switch(void *handle, bool dark) {
	HWND button = (HWND)handle;
	if (button == NULL) return;
	DWORD_PTR previous = 0;
	const UINT_PTR id = 0x564d54;
	if (GetWindowSubclass(button, vmd_track_switch_proc, id, &previous)
			&& previous == (DWORD_PTR)dark) return;
	if (SetWindowSubclass(button, vmd_track_switch_proc, id, (DWORD_PTR)dark))
		InvalidateRect(button, NULL, FALSE);
}
