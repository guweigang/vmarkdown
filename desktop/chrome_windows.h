#pragma once

#include <windows.h>
#include <commctrl.h>
#include <dwmapi.h>
#include <wchar.h>
#include "menu_theme_windows.h"
#include "source_gutter_windows.h"
#include "track_switch_windows.h"

#define VMD_WINDOWS_PAINT_COMPLETE_FRAME (WM_APP + 220)

static inline void vmd_windows_request_frame_paint(void *handle) {
	if (handle != NULL) PostMessageW((HWND)handle, VMD_WINDOWS_PAINT_COMPLETE_FRAME, 0, 0);
}

static inline int vmd_windows_source_scroll_line(void *handle) {
	return handle != NULL ? (int)SendMessageW((HWND)handle, EM_GETFIRSTVISIBLELINE, 0, 0) : 0;
}

static inline void vmd_windows_source_scroll_to_line(void *handle, int line) {
	if (handle == NULL) return;
	int delta = line - vmd_windows_source_scroll_line(handle);
	if (delta != 0) SendMessageW((HWND)handle, EM_LINESCROLL, 0, delta);
}

static inline void vmd_windows_source_remove_edge(void *handle) {
	HWND window = (HWND)handle;
	if (window == NULL) return;
	LONG_PTR style = GetWindowLongPtrW(window, GWL_EXSTYLE);
	if (!(style & WS_EX_CLIENTEDGE)) return;
	SetWindowLongPtrW(window, GWL_EXSTYLE, style & ~WS_EX_CLIENTEDGE);
	SetWindowPos(window, NULL, 0, 0, 0, 0,
		SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

static inline void vmd_windows_reveal_source(void *handle) {
	if (handle != NULL) SendMessageW((HWND)handle, EM_SCROLLCARET, 0, 0);
}

static inline void vmd_windows_resize_guide(void *handle, int x, int top, int bottom) {
	static HWND guide;
	if (x < 0) {
		if (IsWindow(guide)) DestroyWindow(guide);
		guide = NULL;
		return;
	}
	HWND root = (HWND)handle;
	if (root == NULL) return;
	if (!IsWindow(guide)) {
		guide = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TRANSPARENT, L"STATIC", NULL,
			WS_CHILD | SS_GRAYRECT, 0, 0, 0, 0, root, NULL, GetModuleHandleW(NULL), NULL);
	}
	if (guide != NULL) SetWindowPos(guide, HWND_TOP, x, top, 2, bottom - top,
		SWP_NOACTIVATE | SWP_NOCOPYBITS | SWP_SHOWWINDOW);
}

typedef bool (*vmd_windows_confirm_close_fn)(void);
typedef void (*vmd_windows_theme_changed_fn)(void);

static vmd_windows_confirm_close_fn vmd_windows_confirm_close;
static vmd_windows_theme_changed_fn vmd_windows_theme_changed;
static void (*vmd_windows_memory_release)(void);
static const UINT_PTR VMD_WINDOWS_MEMORY_TIMER = 0x564d44;

static inline bool vmd_windows_input_is_idle(void) {
	LASTINPUTINFO input = { sizeof(LASTINPUTINFO), 0 };
	return GetLastInputInfo(&input) && GetTickCount() - input.dwTime >= 2000;
}

static inline void vmd_windows_defer_memory_release(void *handle, void (*release_memory)(void)) {
	if (handle != NULL && vmd_windows_memory_release == NULL &&
		SetTimer((HWND)handle, VMD_WINDOWS_MEMORY_TIMER, 2000, NULL)) {
		vmd_windows_memory_release = release_memory;
	}
}

static LRESULT CALLBACK vmd_windows_document_proc(HWND window, UINT message, WPARAM wparam,
		LPARAM lparam, UINT_PTR subclass, DWORD_PTR data) {
	(void)data;
	if (message == VMD_WINDOWS_PAINT_COMPLETE_FRAME) {
		RedrawWindow(window, NULL, NULL, RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_FRAME | RDW_UPDATENOW);
		return 0;
	}
	if (message == WM_CANCELMODE || message == WM_CAPTURECHANGED)
		vmd_windows_resize_guide(window, -1, 0, 0);
	if (message == WM_TIMER && wparam == VMD_WINDOWS_MEMORY_TIMER) {
		KillTimer(window, VMD_WINDOWS_MEMORY_TIMER);
		void (*release_memory)(void) = vmd_windows_memory_release;
		vmd_windows_memory_release = NULL;
		if (release_memory != NULL) release_memory();
		return 0;
	}
	if (message == WM_CLOSE) {
		static bool confirming;
		if (confirming) return 0;
		confirming = true;
		bool close = vmd_windows_confirm_close();
		confirming = false;
		if (!close) return 0;
	}
	if (message == WM_THEMECHANGED || (message == WM_SETTINGCHANGE && lparam != 0
		&& _wcsicmp((const wchar_t *)lparam, L"ImmersiveColorSet") == 0)) {
		vmd_windows_theme_changed();
	}
	if (message == WM_MEASUREITEM && vmd_measure_menu(window, (MEASUREITEMSTRUCT *)lparam)) return TRUE;
	if (message == WM_DRAWITEM && vmd_draw_menu((DRAWITEMSTRUCT *)lparam)) return TRUE;
	if (message == WM_NCPAINT && vmd_styled_menu != NULL) {
		LRESULT result = DefSubclassProc(window, message, wparam, lparam);
		vmd_paint_menu_bar_tail(window);
		return result;
	}
	if (message == WM_NCDESTROY) {
		KillTimer(window, VMD_WINDOWS_MEMORY_TIMER);
		vmd_windows_memory_release = NULL;
		vmd_clear_menu_rows();
		if (vmd_menu_background != NULL) DeleteObject(vmd_menu_background);
		vmd_menu_background = NULL;
		RemoveWindowSubclass(window, vmd_windows_document_proc, subclass);
	}
	return DefSubclassProc(window, message, wparam, lparam);
}

static inline void vmd_windows_observe_document_window(void *handle,
		vmd_windows_confirm_close_fn confirm_close, vmd_windows_theme_changed_fn theme_changed) {
	if (handle == NULL) return;
	vmd_windows_confirm_close = confirm_close;
	vmd_windows_theme_changed = theme_changed;
	SetWindowSubclass((HWND)handle, vmd_windows_document_proc, 1, 0);
}

static inline bool vmd_windows_confirm_discard(void *handle, const wchar_t *title, const wchar_t *text) {
	return MessageBoxW((HWND)handle, text, title, MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) == IDYES;
}

static inline void vmd_windows_title_bar(void *handle, bool dark) {
	HWND window = (HWND)handle;
	if (window == NULL) return;
	HIGHCONTRASTW contrast = { sizeof(contrast) };
	BOOL enabled = dark && (!SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0)
		|| (contrast.dwFlags & HCF_HIGHCONTRASTON) == 0);
	COLORREF caption = enabled ? RGB(32, 32, 32) : (COLORREF)0xffffffff;
	COLORREF text = enabled ? RGB(245, 245, 245) : (COLORREF)0xffffffff;
	if (FAILED(DwmSetWindowAttribute(window, 20, &enabled, sizeof(enabled)))) {
		DwmSetWindowAttribute(window, 19, &enabled, sizeof(enabled));
	}
	if (FAILED(DwmSetWindowAttribute(window, 35, &caption, sizeof(caption)))) {
		SetWindowPos(window, NULL, 0, 0, 0, 0,
			SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
		// Older DWM builds also cache the active and inactive caption surfaces.
		BOOL active = GetActiveWindow() == window;
		SendMessageW(window, WM_NCACTIVATE, !active, 0);
		SendMessageW(window, WM_NCACTIVATE, active, 0);
	}
	DwmSetWindowAttribute(window, 36, &text, sizeof(text)); /* Caption text */
	RedrawWindow(window, NULL, NULL, RDW_INVALIDATE | RDW_FRAME | RDW_UPDATENOW | RDW_NOCHILDREN);
}

static inline void vmd_windows_window_icon(void *handle) {
	HWND window = (HWND)handle;
	if (window == NULL) return;
	HINSTANCE module = GetModuleHandleW(NULL);
	HICON large = (HICON)LoadImageW(module, MAKEINTRESOURCEW(1), IMAGE_ICON,
		GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON), LR_SHARED);
	HICON small_icon = (HICON)LoadImageW(module, MAKEINTRESOURCEW(1), IMAGE_ICON,
		GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_SHARED);
	if (large != NULL) SendMessageW(window, WM_SETICON, ICON_BIG, (LPARAM)large);
	if (small_icon != NULL) SendMessageW(window, WM_SETICON, ICON_SMALL, (LPARAM)small_icon);
}
