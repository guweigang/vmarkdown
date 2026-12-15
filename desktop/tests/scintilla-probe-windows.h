#pragma once

#include "richedit-probe-windows.h"
#include <richole.h>
#include <tom.h>
#include "Scintilla.h"

static HMODULE vmd_sci_library;
static HWND vmd_sci_view;
static ITextDocument *vmd_rich_tom;

static void vmd_sci_close(void) {
	if (vmd_rich_tom) vmd_rich_tom->lpVtbl->Release(vmd_rich_tom);
	if (vmd_sci_view) DestroyWindow(vmd_sci_view);
	if (vmd_sci_library) FreeLibrary(vmd_sci_library);
}

static LRESULT vmd_sci(UINT message, WPARAM first, LPARAM second) {
	return SendMessageW(vmd_sci_view, message, first, second);
}

static int vmd_sci_open(const wchar_t *path) {
	// Use the exact DLL staged by the experiment, with safe dependency lookup.
	vmd_sci_library = LoadLibraryExW(path, NULL,
		LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
	if (!vmd_sci_library) return 0;
	vmd_sci_view = CreateWindowExW(0, L"Scintilla", L"", WS_CHILD | WS_TABSTOP,
		0, 0, 800, 595, vmd_rich_window, NULL, GetModuleHandleW(NULL), NULL);
	if (!vmd_sci_view) return 0;
	vmd_sci(SCI_SETCODEPAGE, SC_CP_UTF8, 0);
	vmd_sci(SCI_SETTECHNOLOGY, SC_TECHNOLOGY_DIRECTWRITE, 0);
	vmd_sci(SCI_SETIMEINTERACTION, SC_IME_INLINE, 0);
	vmd_sci(SCI_SETWRAPMODE, SC_WRAP_WORD, 0);
	for (int i = 0; i < 5; i++) vmd_sci(SCI_SETMARGINWIDTHN, i, 0);
	vmd_sci(SCI_STYLESETFONT, STYLE_DEFAULT, (LPARAM)"Consolas");
	vmd_sci(SCI_STYLESETSIZE, STYLE_DEFAULT, 11);
	vmd_sci(SCI_STYLECLEARALL, 0, 0);

	IRichEditOle *ole = NULL;
	static const GUID text_document = {0x8cc497c0,0xa1df,0x11ce,
		{0x80,0x98,0x00,0xaa,0x00,0x47,0xbe,0x5d}};
	if (!SendMessageW(vmd_rich_source, EM_GETOLEINTERFACE, 0, (LPARAM)&ole) || !ole) return 0;
	HRESULT result = ole->lpVtbl->QueryInterface(ole, &text_document, (void **)&vmd_rich_tom);
	ole->lpVtbl->Release(ole);
	if (FAILED(result) || !vmd_rich_tom) return 0;

	CHARFORMAT2W style = {0};
	style.cbSize = sizeof(style);
	style.dwMask = CFM_FACE | CFM_SIZE;
	style.yHeight = 220;
	wcscpy_s(style.szFaceName, LF_FACESIZE, L"Consolas");
	SendMessageW(vmd_rich_source, EM_SETCHARFORMAT, 0, (LPARAM)&style);
	return vmd_sci(SCI_GETTECHNOLOGY, 0, 0) == SC_TECHNOLOGY_DIRECTWRITE;
}

static HWND vmd_comparison_view(int scintilla) {
	return scintilla ? vmd_sci_view : vmd_rich_source;
}

static void vmd_comparison_show(int scintilla) {
	ShowWindow(vmd_rich_rendered, SW_HIDE);
	ShowWindow(vmd_comparison_view(!scintilla), SW_HIDE);
	HWND editor = vmd_comparison_view(scintilla);
	ShowWindow(editor, SW_SHOW);
	SetFocus(editor);
	UpdateWindow(editor);
}

static void vmd_sci_hide(void) {
	ShowWindow(vmd_sci_view, SW_HIDE);
}

static void vmd_sci_text(const char *text) {
	vmd_sci(SCI_SETTEXT, 0, (LPARAM)text);
	vmd_sci(SCI_EMPTYUNDOBUFFER, 0, 0);
}

static void vmd_sci_replace(const char *text) {
	vmd_sci(SCI_REPLACESEL, 0, (LPARAM)text);
}

static void vmd_sci_undo(void) {
	vmd_sci(SCI_UNDO, 0, 0);
}

static int vmd_sci_length(void) {
	return (int)vmd_sci(SCI_GETLENGTH, 0, 0);
}

static void vmd_sci_get_text(int capacity, char *text) {
	vmd_sci(SCI_GETTEXT, capacity, (LPARAM)text);
}

static void vmd_sci_caret_to(int position) {
	vmd_sci(SCI_SETSEL, position, position);
}

static int vmd_sci_caret(void) {
	return (int)vmd_sci(SCI_GETCURRENTPOS, 0, 0);
}

static int vmd_sci_next(void) {
	return (int)vmd_sci(SCI_POSITIONAFTER, vmd_sci_caret(), 0);
}

static void vmd_comparison_begin_style(int scintilla) {
	if (scintilla) return;
	vmd_rich_tom->lpVtbl->Undo(vmd_rich_tom, tomSuspend, NULL);
}

static void vmd_comparison_end_style(int scintilla) {
	if (scintilla) return;
	vmd_rich_tom->lpVtbl->Undo(vmd_rich_tom, tomResume, NULL);
}

static void vmd_sci_color(int style, int color) {
	vmd_sci(SCI_STYLESETFORE, style, RGB((color >> 16) & 255, (color >> 8) & 255, color & 255));
}

static void vmd_sci_style(int start, int length, int style) {
	vmd_sci(SCI_STARTSTYLING, start, 0);
	vmd_sci(SCI_SETSTYLING, length, style);
}

static int vmd_sci_style_at(int position) {
	return (int)vmd_sci(SCI_GETSTYLEINDEXAT, position, 0);
}

static int vmd_rich_source_color(void) {
	CHARFORMAT2W format = {0};
	format.cbSize = sizeof(format);
	SendMessageW(vmd_rich_source, EM_GETCHARFORMAT, SCF_SELECTION, (LPARAM)&format);
	return (GetRValue(format.crTextColor) << 16) | (GetGValue(format.crTextColor) << 8) |
		GetBValue(format.crTextColor);
}

static void vmd_comparison_freeze(int scintilla, int freeze) {
	HWND editor = vmd_comparison_view(scintilla);
	SendMessageW(editor, WM_SETREDRAW, !freeze, 0);
	if (!freeze) RedrawWindow(editor, NULL, NULL, RDW_INVALIDATE | RDW_ERASE | RDW_FRAME);
}

static int vmd_comparison_wrap_count(int scintilla) {
	HWND editor = vmd_comparison_view(scintilla);
	UpdateWindow(editor);
	return scintilla ? (int)vmd_sci(SCI_WRAPCOUNT, 0, 0) :
		(int)SendMessageW(editor, EM_GETLINECOUNT, 0, 0);
}

static void vmd_comparison_char(int scintilla, int key) {
	SendMessageW(vmd_comparison_view(scintilla), WM_CHAR, (WPARAM)key, 1);
}

static int vmd_comparison_present(int scintilla) {
	UpdateWindow(vmd_comparison_view(scintilla));
	GdiFlush();
	return SUCCEEDED(DwmFlush());
}
