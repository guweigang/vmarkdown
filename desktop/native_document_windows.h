#pragma once

#include <windows.h>
#include <commctrl.h>
#include <stdlib.h>
#include <string.h>
#ifdef VMD_SCINTILLA_SOURCE
#include "Scintilla.h"
#endif
#ifdef VMD_RICHEDIT
#include <richedit.h>
#endif

#define VMD_DOCUMENT_EVENT (WM_APP + 218)
#define VMD_DOCUMENT_MOUNT (WM_APP + 219)

typedef void (*VmdNativeDocumentEvent)(int);
typedef bool (*VmdNativeDocumentKey)(int, bool, bool, bool);
static VmdNativeDocumentEvent vmd_document_event;
static VmdNativeDocumentKey vmd_document_key;
static void (*vmd_document_paint_scrollbars)(void *);
static HWND vmd_document_host, vmd_document_source, vmd_document_rich, vmd_document_active;
static HMODULE vmd_scintilla_module, vmd_richedit_module;
static int vmd_document_quiet, vmd_document_composing, vmd_document_pending;
static WPARAM vmd_document_suppress_char;
static HWND vmd_document_root;
static void (*vmd_document_mount)(void);
static bool vmd_document_mount_pending;

static LRESULT CALLBACK vmd_native_document_root_proc(HWND window, UINT message, WPARAM wparam,
		LPARAM lparam, UINT_PTR id, DWORD_PTR data) {
	(void)data;
	if (message == VMD_DOCUMENT_MOUNT) {
		vmd_document_mount_pending = false;
		vmd_document_mount();
		return 0;
	}
	if (message == WM_NCDESTROY && vmd_document_root == window) {
		vmd_document_root = NULL;
		vmd_document_mount_pending = false;
		RemoveWindowSubclass(window, vmd_native_document_root_proc, id);
	}
	return DefSubclassProc(window, message, wparam, lparam);
}

static inline void vmd_native_document_schedule(void *root, void (*mount)(void)) {
	HWND window = (HWND)root;
	if (!window || vmd_document_mount_pending) return;
	if (vmd_document_root != window) {
		if (!SetWindowSubclass(window, vmd_native_document_root_proc, 34, 0)) return;
		vmd_document_root = window;
	}
	vmd_document_mount = mount;
	vmd_document_mount_pending = PostMessageW(window, VMD_DOCUMENT_MOUNT, 0, 0) != 0;
}

#ifdef VMD_SCINTILLA_SOURCE
static inline LRESULT vmd_scintilla(UINT message, WPARAM first, LPARAM second) {
	return SendMessageW(vmd_document_source, message, first, second);
}

#endif

static void vmd_native_document_queue(int event) {
	if (vmd_document_quiet || vmd_document_composing) return;
	if (!vmd_document_pending) PostMessageW(vmd_document_host, VMD_DOCUMENT_EVENT, 0, 0);
	if (event > vmd_document_pending) vmd_document_pending = event;
}

static LRESULT CALLBACK vmd_native_document_host_proc(HWND window, UINT message, WPARAM wparam,
		LPARAM lparam, UINT_PTR id, DWORD_PTR data) {
	(void)data;
	if (message == WM_NOTIFY && lparam && ((NMHDR *)lparam)->hwndFrom == vmd_document_active) {
		UINT code = ((NMHDR *)lparam)->code;
#ifdef VMD_SCINTILLA_SOURCE
		if (code == SCN_UPDATEUI)
			vmd_native_document_queue(1);
		if (code == SCN_MODIFIED &&
			(((SCNotification *)lparam)->modificationType & (SC_MOD_INSERTTEXT | SC_MOD_DELETETEXT)))
			vmd_native_document_queue(2);
#endif
#ifdef VMD_RICHEDIT
		if (code == EN_SELCHANGE)
			vmd_native_document_queue(1);
#endif
	}
#ifdef VMD_RICHEDIT
	if (message == WM_COMMAND && (HWND)lparam == vmd_document_active && HIWORD(wparam) == EN_CHANGE)
		vmd_native_document_queue(2);
#endif
	if (message == VMD_DOCUMENT_EVENT) {
		int event = vmd_document_pending;
		vmd_document_pending = 0;
		if (event && !vmd_document_composing) vmd_document_event(event);
		return 0;
	}
	if (message == WM_NCDESTROY && vmd_document_host == window) {
		vmd_document_host = vmd_document_source = vmd_document_rich = vmd_document_active = NULL;
		vmd_document_pending = vmd_document_composing = 0;
		RemoveWindowSubclass(window, vmd_native_document_host_proc, id);
	}
	return DefSubclassProc(window, message, wparam, lparam);
}

static LRESULT CALLBACK vmd_native_document_editor_proc(HWND window, UINT message, WPARAM wparam,
		LPARAM lparam, UINT_PTR id, DWORD_PTR data) {
	(void)id;
	(void)data;
	if (message == WM_PAINT || message == WM_NCPAINT || message == WM_VSCROLL ||
		message == WM_HSCROLL || message == WM_MOUSEWHEEL || message == WM_MOUSEHWHEEL ||
		message == WM_NCMOUSEMOVE || message == WM_NCMOUSELEAVE ||
		message == WM_NCLBUTTONDOWN || message == WM_NCLBUTTONUP ||
		message == WM_WINDOWPOSCHANGED || message == WM_SHOWWINDOW ||
		message == WM_CAPTURECHANGED || message == WM_CANCELMODE) {
		if (message == WM_NCMOUSEMOVE) {
			TRACKMOUSEEVENT track = {sizeof(track), TME_LEAVE | TME_NONCLIENT, window, 0};
			TrackMouseEvent(&track);
		}
		LRESULT result = DefSubclassProc(window, message, wparam, lparam);
		if (IsWindow(window)) vmd_document_paint_scrollbars(window);
		return result;
	}
	if (message == WM_IME_STARTCOMPOSITION) vmd_document_composing = 1;
	if (message == WM_IME_ENDCOMPOSITION) {
		LRESULT result = DefSubclassProc(window, message, wparam, lparam);
		vmd_document_composing = 0;
		vmd_native_document_queue(2);
		return result;
	}
	if (message == WM_CHAR && vmd_document_suppress_char) {
		WPARAM suppressed = vmd_document_suppress_char;
		vmd_document_suppress_char = 0;
		if (wparam == suppressed) return 0;
	}
	if (message == WM_KEYDOWN && !vmd_document_composing) {
		vmd_document_suppress_char = 0;
		bool control = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
		bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
		bool alt = (GetKeyState(VK_MENU) & 0x8000) != 0;
		if (vmd_document_key((int)wparam, control, shift, alt)) {
			if (control && wparam >= 'A' && wparam <= 'Z') vmd_document_suppress_char = wparam & 31;
			if (wparam == VK_TAB || wparam == VK_RETURN) vmd_document_suppress_char = wparam;
			if (!IsWindow(window)) vmd_document_suppress_char = 0;
			return 0;
		}
	}
	return DefSubclassProc(window, message, wparam, lparam);
}

static inline bool vmd_native_document_initialize(const wchar_t *dll,
		VmdNativeDocumentEvent event, VmdNativeDocumentKey key, void (*paint_scrollbars)(void *)) {
#ifdef VMD_SCINTILLA_SOURCE
	vmd_scintilla_module = LoadLibraryExW(dll, NULL,
		LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
#else
	(void)dll;
#endif
#ifdef VMD_RICHEDIT
	vmd_richedit_module = LoadLibraryW(L"Msftedit.dll");
#endif
	vmd_document_event = event;
	vmd_document_key = key;
	vmd_document_paint_scrollbars = paint_scrollbars;
	return vmd_scintilla_module || vmd_richedit_module;
}

static inline bool vmd_native_document_available(bool source) {
	return (source ? vmd_scintilla_module : vmd_richedit_module) != NULL;
}

static inline bool vmd_native_document_bind(void *host, int mode, bool read_only,
		int foreground, int background) {
	HWND window = (HWND)host;
	if (!window || !vmd_native_document_available(mode == 0)) return false;
	vmd_document_quiet++;
	if (vmd_document_host != window) {
		if (!SetWindowSubclass(window, vmd_native_document_host_proc, 32, 0)) {
			vmd_document_quiet--;
			return false;
		}
		HWND old_host = vmd_document_host;
		if (old_host && IsWindow(old_host))
			RemoveWindowSubclass(old_host, vmd_native_document_host_proc, 32);
		vmd_document_host = window;
		if (IsWindow(vmd_document_source)) SetParent(vmd_document_source, window);
		if (IsWindow(vmd_document_rich)) SetParent(vmd_document_rich, window);
	}
#ifdef VMD_SCINTILLA_SOURCE
	if (mode == 0 && !IsWindow(vmd_document_source)) {
		vmd_document_source = CreateWindowExW(0, L"Scintilla", L"Markdown source",
			WS_CHILD | WS_TABSTOP, 0, 0, 0, 0, window, NULL, GetModuleHandleW(NULL), NULL);
		if (vmd_document_source &&
			!SetWindowSubclass(vmd_document_source, vmd_native_document_editor_proc, 33, 0)) {
			DestroyWindow(vmd_document_source);
			vmd_document_source = NULL;
		}
		if (vmd_document_source) {
			vmd_scintilla(SCI_SETCODEPAGE, SC_CP_UTF8, 0);
			vmd_scintilla(SCI_SETTECHNOLOGY, SC_TECHNOLOGY_DIRECTWRITE, 0);
			vmd_scintilla(SCI_SETIMEINTERACTION, SC_IME_INLINE, 0);
			vmd_scintilla(SCI_SETWRAPMODE, SC_WRAP_WORD, 0);
			vmd_scintilla(SCI_STYLESETFONT, STYLE_DEFAULT, (LPARAM)"Consolas");
			vmd_scintilla(SCI_STYLESETSIZE, STYLE_DEFAULT, 11);
			vmd_scintilla(SCI_SETMARGINWIDTHN, 0, 42);
		}
	}
#endif
#ifdef VMD_RICHEDIT
	if (mode != 0 && !IsWindow(vmd_document_rich)) {
		vmd_document_rich = CreateWindowExW(0, MSFTEDIT_CLASS, L"Markdown document",
			WS_CHILD | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN,
			0, 0, 0, 0, window, NULL, NULL, NULL);
		if (vmd_document_rich &&
			!SetWindowSubclass(vmd_document_rich, vmd_native_document_editor_proc, 33, 0)) {
			DestroyWindow(vmd_document_rich);
			vmd_document_rich = NULL;
		}
		if (vmd_document_rich) {
			SendMessageW(vmd_document_rich, EM_EXLIMITTEXT, 0, 0x7fffffff);
			SendMessageW(vmd_document_rich, EM_SETEVENTMASK, 0, ENM_CHANGE | ENM_SELCHANGE);
		}
	}
#endif
	HWND target = mode == 0 ? vmd_document_source : vmd_document_rich;
	HWND other = mode == 0 ? vmd_document_rich : vmd_document_source;
	if (!target) {
		vmd_document_quiet--;
		return false;
	}
	vmd_document_active = target;
#ifdef VMD_SCINTILLA_SOURCE
	if (mode == 0) {
		vmd_scintilla(SCI_SETREADONLY, read_only, 0);
		vmd_scintilla(SCI_STYLESETFORE, STYLE_DEFAULT, foreground);
		vmd_scintilla(SCI_STYLESETBACK, STYLE_DEFAULT, background);
		vmd_scintilla(SCI_STYLESETFORE, STYLE_LINENUMBER, foreground);
		vmd_scintilla(SCI_STYLESETBACK, STYLE_LINENUMBER, background);
		vmd_scintilla(SCI_SETCARETFORE, foreground, 0);
		vmd_scintilla(SCI_SETMARGINTYPEN, 0, SC_MARGIN_NUMBER);
	}
#else
	(void)read_only;
	(void)foreground;
#endif
#ifdef VMD_RICHEDIT
	if (mode != 0) {
		SendMessageW(vmd_document_rich, EM_SETREADONLY, mode == 2, 0);
		SendMessageW(vmd_document_rich, EM_SETBKGNDCOLOR, 0, background);
	}
#endif
	RECT client, current;
	GetClientRect(window, &client);
	if (IsWindowVisible(other)) ShowWindow(other, SW_HIDE);
	if (!IsWindowVisible(target) || !GetWindowRect(target, &current)
		|| current.right - current.left != client.right
		|| current.bottom - current.top != client.bottom) {
		SetWindowPos(target, NULL, 0, 0, client.right, client.bottom,
			SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW);
		InvalidateRect(window, NULL, TRUE);
		vmd_document_paint_scrollbars(target);
	}
	vmd_document_quiet--;
	return true;
}

static inline void vmd_native_document_suspend(void) {
	vmd_document_quiet++;
	if (IsWindowVisible(vmd_document_source)) ShowWindow(vmd_document_source, SW_HIDE);
	if (IsWindowVisible(vmd_document_rich)) ShowWindow(vmd_document_rich, SW_HIDE);
	vmd_document_active = NULL;
	vmd_document_quiet--;
}

static inline void vmd_native_document_release_views(void) {
	vmd_document_quiet++;
	vmd_document_active = NULL;
	if (IsWindow(vmd_document_source)) DestroyWindow(vmd_document_source);
	if (IsWindow(vmd_document_rich)) DestroyWindow(vmd_document_rich);
	vmd_document_source = vmd_document_rich = NULL;
	vmd_document_pending = vmd_document_composing = 0;
	vmd_document_quiet--;
}

static inline void vmd_native_document_focus(void) {
	if (vmd_document_active && IsWindowVisible(vmd_document_active)) SetFocus(vmd_document_active);
}

static inline bool vmd_native_document_is_composing(void) {
	return vmd_document_composing != 0;
}

#ifdef VMD_SCINTILLA_SOURCE
static inline void vmd_native_source_set(const char *text, bool read_only) {
	vmd_document_quiet++;
	vmd_scintilla(SCI_SETREADONLY, 0, 0);
	vmd_scintilla(SCI_SETEOLMODE, strstr(text, "\r\n") ? SC_EOL_CRLF : SC_EOL_LF, 0);
	vmd_scintilla(SCI_SETTEXT, 0, (LPARAM)text);
	vmd_scintilla(SCI_EMPTYUNDOBUFFER, 0, 0);
	vmd_scintilla(SCI_SETREADONLY, read_only, 0);
	vmd_document_quiet--;
}

static inline int vmd_native_source_length(void) {
	return (int)vmd_scintilla(SCI_GETLENGTH, 0, 0);
}

static inline void vmd_native_source_text(int capacity, char *buffer) {
	vmd_scintilla(SCI_GETTEXT, capacity, (LPARAM)buffer);
}

static inline void vmd_native_source_color(int style, int color, int background) {
	vmd_scintilla(SCI_STYLESETFONT, style, (LPARAM)"Consolas");
	vmd_scintilla(SCI_STYLESETSIZE, style, 11);
	vmd_scintilla(SCI_STYLESETFORE, style, color);
	vmd_scintilla(SCI_STYLESETBACK, style, background);
}

static inline void vmd_native_source_style(int start, int length, int style) {
	vmd_scintilla(SCI_STARTSTYLING, start, 0);
	vmd_scintilla(SCI_SETSTYLING, length, style);
}

#endif

#ifdef VMD_RICHEDIT
typedef struct {
	const char *cursor;
	size_t remaining;
} VmdDocumentStream;

static DWORD CALLBACK vmd_native_document_stream(DWORD_PTR cookie, LPBYTE buffer, LONG capacity, LONG *read) {
	VmdDocumentStream *input = (VmdDocumentStream *)cookie;
	size_t size = input->remaining < (size_t)capacity ? input->remaining : (size_t)capacity;
	memcpy(buffer, input->cursor, size);
	input->cursor += size;
	input->remaining -= size;
	*read = (LONG)size;
	return 0;
}

static inline bool vmd_native_rich_set(const char *rtf, bool read_only) {
	VmdDocumentStream input = { rtf, strlen(rtf) };
	EDITSTREAM stream = { (DWORD_PTR)&input, 0, vmd_native_document_stream };
	vmd_document_quiet++;
	SendMessageW(vmd_document_rich, EM_SETREADONLY, 0, 0);
	SendMessageW(vmd_document_rich, EM_STREAMIN, SF_RTF, (LPARAM)&stream);
	SendMessageW(vmd_document_rich, EM_EMPTYUNDOBUFFER, 0, 0);
	SendMessageW(vmd_document_rich, EM_SETREADONLY, read_only, 0);
	vmd_document_quiet--;
	return stream.dwError == 0 && input.remaining == 0;
}

static inline int vmd_native_rich_length(void) {
	GETTEXTLENGTHEX length = { GTL_PRECISE | GTL_NUMBYTES, 1200 };
	return (int)SendMessageW(vmd_document_rich, EM_GETTEXTLENGTHEX, (WPARAM)&length, 0) / 2;
}

static inline void vmd_native_rich_text(int capacity, wchar_t *buffer) {
	GETTEXTEX text = { capacity * sizeof(wchar_t), GT_RAWTEXT, 1200, NULL, NULL };
	SendMessageW(vmd_document_rich, EM_GETTEXTEX, (WPARAM)&text, (LPARAM)buffer);
}

#endif

static inline void vmd_native_document_selection(bool source, int *anchor, int *caret) {
	if (source) {
#ifdef VMD_SCINTILLA_SOURCE
		*anchor = (int)vmd_scintilla(SCI_GETANCHOR, 0, 0);
		*caret = (int)vmd_scintilla(SCI_GETCURRENTPOS, 0, 0);
#endif
	} else {
#ifdef VMD_RICHEDIT
		CHARRANGE range = {0};
		SendMessageW(vmd_document_rich, EM_EXGETSEL, 0, (LPARAM)&range);
		*anchor = range.cpMin;
		*caret = range.cpMax;
#endif
	}
}

static inline void vmd_native_document_select(bool source, int anchor, int caret) {
	vmd_document_quiet++;
	if (source) {
#ifdef VMD_SCINTILLA_SOURCE
		vmd_scintilla(SCI_SETSEL, anchor, caret);
#endif
	} else {
#ifdef VMD_RICHEDIT
		CHARRANGE range = { anchor, caret };
		SendMessageW(vmd_document_rich, EM_EXSETSEL, 0, (LPARAM)&range);
		SendMessageW(vmd_document_rich, EM_SCROLLCARET, 0, 0);
#endif
	}
	vmd_document_quiet--;
}
