#pragma once

#include <windows.h>
#include <dwmapi.h>

static inline void vmd_windows_title_bar(void *handle, bool dark) {
	HWND window = (HWND)handle;
	BOOL enabled = dark ? TRUE : FALSE;
	if (window != NULL) {
		/* DWMWA_USE_IMMERSIVE_DARK_MODE, including SDKs without the enum. */
		DwmSetWindowAttribute(window, 20, &enabled, sizeof(enabled));
	}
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
