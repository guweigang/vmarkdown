#include <assert.h>
#include "native_helpers_windows.h"

static int position_changes;
static int backdrop_paints;

static LRESULT CALLBACK probe_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
	if (message == WM_WINDOWPOSCHANGING) position_changes++;
	if (message == UI2_WM_PAINT_BACKGROUND) {
		backdrop_paints++;
		return 0;
	}
	return DefWindowProcW(window, message, wparam, lparam);
}

int main(void) {
	HINSTANCE instance = GetModuleHandleW(NULL);
	const wchar_t *name = L"VMarkdownRenderProbe";
	WNDCLASSW probe = {0};
	probe.lpfnWndProc = probe_proc;
	probe.hInstance = instance;
	probe.lpszClassName = name;
	assert(RegisterClassW(&probe) != 0);
	HWND root = CreateWindowW(name, L"", WS_OVERLAPPEDWINDOW, 10, 10, 200, 200,
		NULL, NULL, instance, NULL);
	assert(root != NULL);
	MSG message;
	for (int pass = 0; pass < 90; pass++) {
		ui2_win_post_refresh(root);
	}
	assert(PeekMessageW(&message, root, UI2_WM_REFRESH, UI2_WM_REFRESH, PM_REMOVE));
	assert(!PeekMessageW(&message, root, UI2_WM_REFRESH, UI2_WM_REFRESH, PM_REMOVE));
	ui2_win_begin_refresh();
	ui2_win_post_refresh(root);
	assert(PeekMessageW(&message, root, UI2_WM_REFRESH, UI2_WM_REFRESH, PM_REMOVE));
	ui2_win_begin_refresh();
	HWND back = CreateWindowW(name, L"", WS_CHILD | WS_VISIBLE, 4, 6, 80, 40,
		root, NULL, instance, NULL);
	HWND front = CreateWindowW(name, L"", WS_CHILD | WS_VISIBLE, 8, 9, 80, 40,
		root, NULL, instance, NULL);
	assert(back != NULL && front != NULL);
	ui2_win_place_after(front, NULL);
	ui2_win_place_after(back, front);
	assert(GetWindow(front, GW_HWNDNEXT) == back);

	position_changes = 0;
	for (int pass = 0; pass < 90; pass++) {
		ui2_win_set_widget_frame(front, UI2_WIN_VIEW, 8, 9, 80, 40);
		ui2_win_set_widget_frame(back, UI2_WIN_VIEW, 4, 6, 80, 40);
		ui2_win_place_after(front, NULL);
		ui2_win_place_after(back, front);
	}
	assert(position_changes == 0);
	ui2_win_set_widget_frame(back, UI2_WIN_VIEW, 5, 6, 80, 40);
	assert(position_changes > 0);
	ui2_win_place_after(back, NULL);
	ui2_win_place_after(front, back);
	assert(GetWindow(back, GW_HWNDNEXT) == front);

	HDC dc = CreateCompatibleDC(NULL);
	assert(dc != NULL);
	ui2_win_paint_background_into(front, dc, 0xabcdef, 0, 0, 0, 0, 0, 0, 0);
	assert(backdrop_paints == 0);
	ui2_win_paint_background_into(front, dc, 0xabcdef, 4, 0, 0, 0, 0, 0, 0);
	assert(backdrop_paints == 1);
	DeleteDC(dc);
	DestroyWindow(root);
	return 0;
}
