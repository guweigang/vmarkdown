#include <windows.h>

static inline void *vmd_windows_focused_control(void) {
	return GetFocus();
}

// vlang/ui calls TranslateMessage before dispatching WM_KEYDOWN. Drop the
// character already queued for a keystroke handled by the editor.
static inline void vmd_windows_discard_char(void *control, unsigned int character) {
	MSG message;
	HWND window = (HWND)control;
	if (window != NULL && PeekMessageW(&message, window, WM_CHAR, WM_CHAR, PM_NOREMOVE)
		&& message.hwnd == window && message.message == WM_CHAR
		&& (message.wParam == character || (character >= 'A' && character <= 'Z'
			&& message.wParam == character + ('a' - 'A')))) {
		PeekMessageW(&message, window, WM_CHAR, WM_CHAR, PM_REMOVE);
	}
}
