#pragma once

#include <windows.h>
#include <oleacc.h>
#include <stdlib.h>
#include <wchar.h>

typedef struct vmd_menu_row {
	MSAAMENUINFO accessible;
	struct vmd_menu_row *next;
	int bar, submenu, separator;
	wchar_t title[512];
} vmd_menu_row;

static HMENU vmd_styled_menu;
static HBRUSH vmd_menu_background;
static vmd_menu_row *vmd_menu_rows;

static inline void vmd_clear_menu_rows(void) {
	while (vmd_menu_rows != NULL) {
		vmd_menu_row *next = vmd_menu_rows->next;
		free(vmd_menu_rows);
		vmd_menu_rows = next;
	}
	vmd_styled_menu = NULL;
}

static inline void vmd_style_menu_rows(HMENU menu, int bar) {
	if (vmd_menu_background == NULL) vmd_menu_background = CreateSolidBrush(RGB(39, 39, 39));
	MENUINFO colors = {0};
	colors.cbSize = sizeof(colors);
	colors.fMask = MIM_BACKGROUND;
	colors.hbrBack = vmd_menu_background;
	SetMenuInfo(menu, &colors);
	int count = GetMenuItemCount(menu);
	for (int i = 0; i < count; i++) {
		vmd_menu_row *row = (vmd_menu_row *)calloc(1, sizeof(*row));
		if (row == NULL) return;
		MENUITEMINFOW item = {0};
		item.cbSize = sizeof(item);
		item.fMask = MIIM_FTYPE | MIIM_SUBMENU | MIIM_STRING;
		item.dwTypeData = row->title;
		item.cch = (UINT)(sizeof(row->title) / sizeof(row->title[0]) - 1);
		if (!GetMenuItemInfoW(menu, i, TRUE, &item)) {
			free(row);
			continue;
		}
		row->bar = bar;
		row->submenu = item.hSubMenu != NULL;
		row->separator = (item.fType & MFT_SEPARATOR) != 0;
		row->accessible.dwMSAASignature = MSAA_MENU_SIG;
		row->accessible.pszWText = row->title;
		row->accessible.cchWText = (DWORD)wcslen(row->title);
		if (row->submenu) vmd_style_menu_rows(item.hSubMenu, 0);
		item.fMask = MIIM_FTYPE | MIIM_DATA;
		item.fType |= MFT_OWNERDRAW;
		item.dwItemData = (ULONG_PTR)row;
		if (!SetMenuItemInfoW(menu, i, TRUE, &item)) {
			free(row);
			continue;
		}
		row->next = vmd_menu_rows;
		vmd_menu_rows = row;
	}
}

static inline void vmd_windows_style_menu(void *handle, bool dark) {
	HWND window = (HWND)handle;
	if (window == NULL) return;
	HMENU menu = GetMenu(window);
	if (menu == vmd_styled_menu) return;
	vmd_clear_menu_rows();
	HIGHCONTRASTW contrast = {0};
	contrast.cbSize = sizeof(contrast);
	if (dark && SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0)
		&& (contrast.dwFlags & HCF_HIGHCONTRASTON) != 0) dark = false;
	if (menu != NULL && dark) {
		vmd_styled_menu = menu;
		vmd_style_menu_rows(menu, 1);
		DrawMenuBar(window);
	}
}

static inline HFONT vmd_menu_font(void) {
	NONCLIENTMETRICSW metrics = {0};
	metrics.cbSize = sizeof(metrics);
	if (SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(metrics), &metrics, 0))
		return CreateFontIndirectW(&metrics.lfMenuFont);
	return NULL;
}

static inline bool vmd_measure_menu(HWND window, MEASUREITEMSTRUCT *item) {
	if (item == NULL || item->CtlType != ODT_MENU || item->itemData == 0) return false;
	const vmd_menu_row *row = (const vmd_menu_row *)item->itemData;
	if (row->separator) {
		item->itemHeight = 8;
		item->itemWidth = 1;
		return true;
	}
	HDC dc = GetDC(window);
	if (dc == NULL) return false;
	HFONT font = vmd_menu_font();
	HGDIOBJ previous = font != NULL ? SelectObject(dc, font) : NULL;
	SIZE size = {0};
	GetTextExtentPoint32W(dc, row->title, (int)row->accessible.cchWText, &size);
	if (previous != NULL) SelectObject(dc, previous);
	if (font != NULL) DeleteObject(font);
	ReleaseDC(window, dc);
	item->itemHeight = size.cy + (row->bar ? 5 : 9);
	item->itemWidth = size.cx + (row->bar ? 10 : 54);
	if (!row->bar && wcschr(row->title, L'	') != NULL) item->itemWidth += 24;
	return true;
}

static inline bool vmd_draw_menu(DRAWITEMSTRUCT *item) {
	if (item == NULL || item->CtlType != ODT_MENU || item->itemData == 0) return false;
	const vmd_menu_row *row = (const vmd_menu_row *)item->itemData;
	bool selected = (item->itemState & (ODS_SELECTED | ODS_HOTLIGHT)) != 0;
	HBRUSH background = selected ? CreateSolidBrush(RGB(62, 62, 62)) : vmd_menu_background;
	FillRect(item->hDC, &item->rcItem, background);
	if (selected) DeleteObject(background);
	if (row->separator) {
		RECT line = item->rcItem;
		line.top = (line.top + line.bottom) / 2;
		line.bottom = line.top + 1;
		InflateRect(&line, -8, 0);
		HBRUSH brush = CreateSolidBrush(RGB(79, 79, 79));
		FillRect(item->hDC, &line, brush);
		DeleteObject(brush);
		return true;
	}
	int saved = SaveDC(item->hDC);
	HFONT font = vmd_menu_font();
	if (font != NULL) SelectObject(item->hDC, font);
	SetBkMode(item->hDC, TRANSPARENT);
	SetTextColor(item->hDC, item->itemState & (ODS_DISABLED | ODS_GRAYED)
		? RGB(156, 156, 156) : RGB(245, 245, 245));
	RECT caption = item->rcItem;
	caption.left += row->bar ? 6 : 26;
	caption.right -= row->bar ? 6 : 23;
	UINT flags = DT_SINGLELINE | DT_VCENTER | DT_NOPREFIX;
	const wchar_t *shortcut = wcschr(row->title, L'	');
	DrawTextW(item->hDC, row->title, shortcut != NULL ? (int)(shortcut - row->title) : -1,
		&caption, flags);
	if (shortcut != NULL) DrawTextW(item->hDC, shortcut + 1, -1, &caption, flags | DT_RIGHT);
	if (item->itemState & ODS_CHECKED) {
		RECT check = item->rcItem;
		check.left += 6;
		DrawTextW(item->hDC, L"\x2713", 1, &check, flags);
	}
	if (row->submenu && !row->bar) {
		RECT indicator = item->rcItem;
		indicator.right -= 8;
		DrawTextW(item->hDC, L"\x203a", 1, &indicator, flags | DT_RIGHT);
	}
	if (saved != 0) RestoreDC(item->hDC, saved);
	if (font != NULL) DeleteObject(font);
	return true;
}

static inline void vmd_paint_menu_bar_tail(HWND window) {
	if (vmd_styled_menu == NULL || GetMenu(window) != vmd_styled_menu) return;
	int count = GetMenuItemCount(vmd_styled_menu);
	MENUBARINFO bar = {0};
	bar.cbSize = sizeof(bar);
	RECT tail, last, bounds;
	if (count <= 0 || !GetMenuBarInfo(window, OBJID_MENU, 0, &bar)
		|| !GetMenuItemRect(window, vmd_styled_menu, count - 1, &last)
		|| !GetWindowRect(window, &bounds)) return;
	tail = bar.rcBar;
	tail.left = last.right;
	OffsetRect(&tail, -bounds.left, -bounds.top);
	HDC dc = GetWindowDC(window);
	if (dc != NULL) {
		FillRect(dc, &tail, vmd_menu_background);
		ReleaseDC(window, dc);
	}
}
