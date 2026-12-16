static inline void ui2_document_paint_scrollbars(void *window) {
	ui2_win_paint_dark_scrollbars((HWND)window);
}

static inline unsigned int ui2_win_canvas_dpi(void *window) {
	return GetDpiForWindow((HWND)window);
}

typedef int (*ui2_document_draw_fn)(void *, void *, int, int);

static inline void ui2_document_validate(void *window) {
	ValidateRect((HWND)window, NULL);
}

// Capture only the already-masked scene under the editor. A stock EDIT can
// clear its old glyphs with this brush while keeping inline code and marks.
static inline void ui2_document_edit_backdrop(HWND child, HDC target, HDC scene,
		const RECT *client, const RECT *bounds, unsigned int background) {
	int width = bounds->right - bounds->left;
	int height = bounds->bottom - bounds->top;
	if (width <= 0 || height <= 0 || width > client->right * 2 || height > client->bottom * 2)
		return;
	RECT visible;
	if (!IntersectRect(&visible, client, bounds)) return;
	HDC copy = CreateCompatibleDC(target);
	if (copy == NULL) return;
	HBITMAP bitmap = CreateCompatibleBitmap(target, width, height);
	if (bitmap != NULL) {
		HGDIOBJ old = SelectObject(copy, bitmap);
		if (old != NULL && old != HGDI_ERROR) {
			RECT area = {0, 0, width, height};
			ui2_win_fill_background(copy, &area, background, 0);
			BitBlt(copy, visible.left - bounds->left, visible.top - bounds->top,
				visible.right - visible.left, visible.bottom - visible.top,
				scene, visible.left, visible.top, SRCCOPY);
			SelectObject(copy, old);
			HBRUSH brush = CreatePatternBrush(bitmap);
			if (brush != NULL) {
				HANDLE previous = GetPropW(child, UI2_DOCUMENT_EDIT_BACKDROP);
				if (SetPropW(child, UI2_DOCUMENT_EDIT_BACKDROP, brush)) {
					if (previous != NULL) DeleteObject(previous);
				} else {
					DeleteObject(brush);
				}
			}
		}
		DeleteObject(bitmap);
	}
	DeleteDC(copy);
}

static inline intptr_t ui2_document_edit_colors(void *window, void *paint,
		unsigned int foreground, unsigned int background, void *fallback) {
	HDC dc = (HDC)paint;
	HANDLE brush = GetPropW((HWND)window, UI2_DOCUMENT_EDIT_BACKDROP);
	if (brush == NULL)
		return ui2_win_apply_control_colors(dc, foreground, background, 0, fallback);
	POINT origin = {0, 0};
	GetViewportOrgEx(dc, &origin);
	SetBrushOrgEx(dc, origin.x, origin.y, NULL);
	SetTextColor(dc, ui2_win_color(foreground));
	SetBkMode(dc, TRANSPARENT);
	return (intptr_t)brush;
}

static inline void ui2_document_paint(void *window, unsigned int background,
		unsigned long long revision, int document, ui2_document_draw_fn draw) {
	HWND hwnd = (HWND)window;
	PAINTSTRUCT paint;
	HDC target = BeginPaint(hwnd, &paint);
	if (target == NULL) return;
	RECT client;
	GetClientRect(hwnd, &client);
	if (client.right > 0 && client.bottom > 0) {
		HDC buffer = CreateCompatibleDC(target);
		HBITMAP bitmap = buffer != NULL ? CreateCompatibleBitmap(target, client.right, client.bottom) : NULL;
		HGDIOBJ old = bitmap != NULL ? SelectObject(buffer, bitmap) : NULL;
		int buffered = old != NULL && old != HGDI_ERROR;
		HDC dc = buffered ? buffer : target;
		SetBkMode(dc, TRANSPARENT);
		ui2_win_fill_background(dc, &client, background, 0);
		int document_offset = draw(window, dc, client.right, client.bottom);
		int presented = 0;
		if (buffered) {
			int saved = SaveDC(target);
			for (HWND child = GetWindow(hwnd, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT)) {
				wchar_t name[12];
				if (IsWindowVisible(child) && GetClassNameW(child, name, 12) &&
				    _wcsicmp(name, L"Edit") == 0) {
					RECT bounds;
					GetWindowRect(child, &bounds);
					MapWindowPoints(HWND_DESKTOP, hwnd, (POINT *)&bounds, 2);
					ui2_document_edit_backdrop(child, target, buffer, &client, &bounds, background);
					ExcludeClipRect(target, bounds.left, bounds.top, bounds.right, bounds.bottom);
				}
			}
			presented = BitBlt(target, 0, 0, client.right, client.bottom, buffer, 0, 0, SRCCOPY);
			if (saved != 0) RestoreDC(target, saved);
			SelectObject(buffer, old);
		}
		if (bitmap != NULL) DeleteObject(bitmap);
		if (buffer != NULL) DeleteDC(buffer);
		EndPaint(hwnd, &paint);
		ui2_win_paint_dark_scrollbars(hwnd);
		if (document && presented && document_offset >= 0) {
			SetPropW(hwnd, L"UI2DocumentPresentedOffset", (HANDLE)(INT_PTR)(document_offset + 1));
			SetPropW(hwnd, L"UI2DocumentPresentedScene", (HANDLE)(UINT_PTR)revision);
		}
		return;
	}
	EndPaint(hwnd, &paint);
}

static inline int ui2_document_push_clip(void *dc, int x, int y, int width, int height) {
	int saved = SaveDC((HDC)dc);
	if (saved != 0) IntersectClipRect((HDC)dc, x, y, x + width, y + height);
	return saved;
}

static inline void ui2_document_pop_clip(void *dc, int saved) {
	if (saved != 0) RestoreDC((HDC)dc, saved);
}

static inline void ui2_document_box(void *target, int x, int y, int width, int height,
		unsigned int background, double radius, int transparent, double opacity,
		unsigned int border, double left, double top, double right, double bottom,
		const ui2_win_shape *shape) {
	HDC dc = (HDC)target;
	RECT bounds = {x, y, x + width, y + height};
	if (!transparent) ui2_win_fill_box(dc, &bounds, background, radius, opacity, NULL, 0, NULL, 0);
	if (shape != NULL) {
		int saved = SaveDC(dc);
		if (saved != 0) {
			OffsetViewportOrgEx(dc, x, y, NULL);
			ui2_win_draw_shape(dc, shape);
			RestoreDC(dc, saved);
		}
	}
	ui2_win_draw_box_borders(dc, &bounds, border, left, top, right, bottom, radius);
}

static inline void ui2_document_label(void *target, void *font, const wchar_t *text,
		int x, int y, int width, int height, unsigned int foreground, unsigned int background,
		int align, int valign, int lines) {
	HDC dc = (HDC)target;
	HGDIOBJ old = SelectObject(dc, font != NULL ? font : ui2_win_system_font());
	RECT rect = {x, y, x + width, y + height};
	UINT format = DT_NOPREFIX | (align == 1 ? DT_CENTER : align == 2 ? DT_RIGHT : DT_LEFT);
	SetTextColor(dc, ui2_win_color(foreground));
	if (background != 0) {
		SetBkColor(dc, ui2_win_color(background));
		SetBkMode(dc, OPAQUE);
	}
	if (lines == 1) {
		format |= DT_SINGLELINE | (valign == 0 ? DT_TOP : valign == 2 ? DT_BOTTOM : DT_VCENTER);
	} else {
		format |= DT_WORDBREAK | DT_EDITCONTROL;
	}
	DrawTextW(dc, text, -1, &rect, format);
	if (background != 0) SetBkMode(dc, TRANSPARENT);
	if (old != NULL && old != HGDI_ERROR) SelectObject(dc, old);
}

static inline void *ui2_document_load_image(const wchar_t *path) {
	ui2_gdip_api *api = ui2_gdip();
	void *image = NULL;
	return api != NULL && api->load_bitmap(path, &image) == 0 ? image : NULL;
}

static inline void ui2_document_dispose_image(void *image) {
	if (image != NULL) ui2_gdip()->dispose_image(image);
}

static inline void ui2_document_image(void *dc, void *image, int x, int y, int width, int height) {
	if (image == NULL) return;
	ui2_gdip_api *api = ui2_gdip();
	void *graphics = NULL;
	if (api->from_hdc((HDC)dc, &graphics) != 0 || graphics == NULL) return;
	api->interpolation(graphics, 7);
	api->draw_image(graphics, image, x, y, width, height);
	api->delete_graphics(graphics);
}
