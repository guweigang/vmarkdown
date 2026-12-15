#pragma once

#include <windows.h>
#include <richedit.h>
#include <dwmapi.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>

static HWND vmd_rich_window, vmd_rich_source, vmd_rich_rendered;
static HMODULE vmd_rich_library;

static void vmd_rich_close(void) {
	if (vmd_rich_window) DestroyWindow(vmd_rich_window);
	if (vmd_rich_library) FreeLibrary(vmd_rich_library);
}

static int vmd_rich_open(void) {
	vmd_rich_library = LoadLibraryW(L"Msftedit.dll");
	if (!vmd_rich_library) return 0;
	vmd_rich_window = CreateWindowExW(0, L"STATIC", L"VMarkdown RichEdit experiment",
		WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, 30, 30, 840, 660,
		NULL, NULL, GetModuleHandleW(NULL), NULL);
	if (!vmd_rich_window) return 0;
	DWORD style = WS_CHILD | WS_VSCROLL | WS_TABSTOP | ES_MULTILINE |
		ES_AUTOVSCROLL | ES_WANTRETURN;
	vmd_rich_source = CreateWindowExW(0, MSFTEDIT_CLASS, L"", style,
		0, 0, 800, 595, vmd_rich_window, NULL, NULL, NULL);
	vmd_rich_rendered = CreateWindowExW(0, MSFTEDIT_CLASS, L"", style,
		0, 0, 800, 595, vmd_rich_window, NULL, NULL, NULL);
	if (!vmd_rich_source || !vmd_rich_rendered) return 0;
	SendMessageW(vmd_rich_source, EM_EXLIMITTEXT, 0, 0x7fffffff);
	SendMessageW(vmd_rich_rendered, EM_EXLIMITTEXT, 0, 0x7fffffff);
	ShowWindow(vmd_rich_window, SW_SHOWNORMAL);
	return 1;
}

// The source control keeps its document and native undo stack on mode changes.
static void vmd_rich_mode(int mode) {
	HWND editor = mode == 2 ? vmd_rich_source : vmd_rich_rendered;
	HWND hidden = mode == 2 ? vmd_rich_rendered : vmd_rich_source;
	SendMessageW(vmd_rich_rendered, EM_SETREADONLY, mode == 1, 0);
	ShowWindow(hidden, SW_HIDE);
	ShowWindow(editor, SW_SHOW);
	SetFocus(editor);
	UpdateWindow(editor);
}

static HWND vmd_rich_view(int source) {
	return source ? vmd_rich_source : vmd_rich_rendered;
}

static void vmd_rich_source_text(const wchar_t *text) {
	SendMessageW(vmd_rich_source, WM_SETTEXT, 0, (LPARAM)text);
}

typedef struct {
	const char *data;
	size_t remaining;
} VmdRichStream;

static DWORD CALLBACK vmd_rich_stream_callback(DWORD_PTR cookie, LPBYTE buffer, LONG capacity, LONG *read) {
	VmdRichStream *stream = (VmdRichStream *)cookie;
	size_t size = stream->remaining < (size_t)capacity ? stream->remaining : (size_t)capacity;
	memcpy(buffer, stream->data, size);
	stream->data += size;
	stream->remaining -= size;
	*read = (LONG)size;
	return 0;
}

static int vmd_rich_load(const char *rtf) {
	VmdRichStream input = { rtf, strlen(rtf) };
	EDITSTREAM stream = { (DWORD_PTR)&input, 0, vmd_rich_stream_callback };
	SendMessageW(vmd_rich_rendered, EM_STREAMIN, SF_RTF, (LPARAM)&stream);
	return stream.dwError == 0 && input.remaining == 0;
}

static int vmd_rich_find(int source, const wchar_t *text) {
	FINDTEXTEXW query = { { 0, -1 }, text, { -1, -1 } };
	return (int)SendMessageW(vmd_rich_view(source), EM_FINDTEXTEXW, FR_DOWN | FR_MATCHCASE, (LPARAM)&query);
}

static void vmd_rich_select(int source, int start, int end) {
	CHARRANGE range = { start, end };
	SendMessageW(vmd_rich_view(source), EM_EXSETSEL, 0, (LPARAM)&range);
}

static int vmd_rich_caret(int source) {
	CHARRANGE range = { 0, 0 };
	SendMessageW(vmd_rich_view(source), EM_EXGETSEL, 0, (LPARAM)&range);
	return range.cpMax;
}

static void vmd_rich_replace(const wchar_t *text) {
	SendMessageW(vmd_rich_rendered, EM_REPLACESEL, TRUE, (LPARAM)text);
}

static void vmd_rich_undo(int source) {
	SendMessageW(vmd_rich_view(source), EM_UNDO, 0, 0);
}

static void vmd_rich_char(int source, int code) {
	SendMessageW(vmd_rich_view(source), WM_CHAR, (WPARAM)code, 1);
}

static void vmd_rich_format(int source, int color, int strike) {
	CHARFORMAT2W format = {0};
	format.cbSize = sizeof(format);
	format.dwMask = CFM_COLOR | (strike ? CFM_STRIKEOUT : 0);
	format.dwEffects = strike ? CFE_STRIKEOUT : 0;
	format.crTextColor = RGB((color >> 16) & 255, (color >> 8) & 255, color & 255);
	SendMessageW(vmd_rich_view(source), EM_SETCHARFORMAT, SCF_SELECTION, (LPARAM)&format);
}

static int vmd_rich_strike_color(int color) {
	CHARFORMAT2W format = {0};
	format.cbSize = sizeof(format);
	SendMessageW(vmd_rich_rendered, EM_GETCHARFORMAT, SCF_SELECTION, (LPARAM)&format);
	return (format.dwEffects & CFE_STRIKEOUT) != 0 &&
		format.crTextColor == RGB((color >> 16) & 255, (color >> 8) & 255, color & 255);
}

static void vmd_rich_range(int start, int end, wchar_t *buffer) {
	TEXTRANGEW range = { { start, end }, buffer };
	SendMessageW(vmd_rich_rendered, EM_GETTEXTRANGE, 0, (LPARAM)&range);
}

static int vmd_rich_in_table(void) {
	PARAFORMAT2 format = {0};
	format.cbSize = sizeof(format);
	SendMessageW(vmd_rich_rendered, EM_GETPARAFORMAT, 0, (LPARAM)&format);
	return (format.wEffects & 0x4000) != 0; // PFE_TABLE
}

static int vmd_rich_scroll(int source) {
	HWND editor = vmd_rich_view(source);
	SendMessageW(editor, WM_VSCROLL, SB_TOP, 0);
	int before = (int)SendMessageW(editor, EM_GETFIRSTVISIBLELINE, 0, 0);
	SendMessageW(editor, WM_VSCROLL, SB_PAGEDOWN, 0);
	UpdateWindow(editor);
	return (int)SendMessageW(editor, EM_GETFIRSTVISIBLELINE, 0, 0) - before;
}

typedef struct {
	POINT thumb;
	int delta;
} VmdRichDrag;

static DWORD WINAPI vmd_rich_move_pointer(LPVOID data) {
	const VmdRichDrag *drag = (const VmdRichDrag *)data;
	if (!SetCursorPos(drag->thumb.x, drag->thumb.y)) return 1;
	mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0);
	Sleep(100);
	for (int part = 1; part <= 8; part++) {
		SetCursorPos(drag->thumb.x, drag->thumb.y + drag->delta * part / 8);
		Sleep(32);
	}
	mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0);
	return 0;
}

static int vmd_rich_drag_scrollbar(int source) {
	HWND editor = vmd_rich_view(source);
	SendMessageW(editor, WM_VSCROLL, SB_TOP, 0);
	UpdateWindow(editor);
	SetForegroundWindow(vmd_rich_window);
	SCROLLBARINFO bar = {0};
	bar.cbSize = sizeof(bar);
	if (!GetScrollBarInfo(editor, OBJID_VSCROLL, &bar)
		|| bar.xyThumbBottom <= bar.xyThumbTop) return 0;
	int before = (int)SendMessageW(editor, EM_GETFIRSTVISIBLELINE, 0, 0);
	VmdRichDrag drag = {
		{ (bar.rcScrollBar.left + bar.rcScrollBar.right) / 2,
		  bar.rcScrollBar.top + (bar.xyThumbTop + bar.xyThumbBottom) / 2 },
		(bar.rcScrollBar.bottom - bar.rcScrollBar.top) / 3
	};
	POINT original;
	GetCursorPos(&original);
	HANDLE worker = CreateThread(NULL, 0, vmd_rich_move_pointer, &drag, 0, NULL);
	if (!worker) return 0;
	MSG message;
	do {
		while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) {
			TranslateMessage(&message);
			DispatchMessageW(&message);
		}
	} while (MsgWaitForMultipleObjects(1, &worker, FALSE, INFINITE, QS_ALLINPUT) != WAIT_OBJECT_0);
	CloseHandle(worker);
	while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) {
		TranslateMessage(&message);
		DispatchMessageW(&message);
	}
	SetCursorPos(original.x, original.y);
	UpdateWindow(editor);
	return (int)SendMessageW(editor, EM_GETFIRSTVISIBLELINE, 0, 0) - before;
}

static double vmd_rich_timed_character(int source, wchar_t key) {
	LARGE_INTEGER start, end, frequency;
	QueryPerformanceFrequency(&frequency);
	QueryPerformanceCounter(&start);
	vmd_rich_char(source, key);
	UpdateWindow(vmd_rich_view(source));
	GdiFlush();
	DwmFlush();
	QueryPerformanceCounter(&end);
	return 1000.0 * (end.QuadPart - start.QuadPart) / frequency.QuadPart;
}
