#ifndef VMD_TEXT_GEOMETRY_DARWIN_H
#define VMD_TEXT_GEOMETRY_DARWIN_H

#include <CoreGraphics/CGGeometry.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stddef.h>

static inline double vmd_font_line_height(void *layout, void *font) {
	return ((double (*)(void *, SEL, void *))objc_msgSend)(
		layout, sel_registerName("defaultLineHeightForFont:"), font);
}

static inline double vmd_first_glyph_baseline(void *layout) {
	CGPoint location = ((CGPoint (*)(void *, SEL, size_t))objc_msgSend)(
		layout, sel_registerName("locationForGlyphAtIndex:"), 0);
	return location.y;
}

static inline double vmd_character_line_y(void *layout, size_t character) {
	size_t glyph = ((size_t (*)(void *, SEL, size_t))objc_msgSend)(
		layout, sel_registerName("glyphIndexForCharacterAtIndex:"), character);
	SEL selector = sel_registerName("lineFragmentRectForGlyphAtIndex:effectiveRange:");
#if defined(__x86_64__)
	CGRect rect;
	((void (*)(CGRect *, void *, SEL, size_t, void *))objc_msgSend_stret)(
		&rect, layout, selector, glyph, NULL);
#else
	CGRect rect = ((CGRect (*)(void *, SEL, size_t, void *))objc_msgSend)(
		layout, selector, glyph, NULL);
#endif
	return rect.origin.y;
}

#endif
