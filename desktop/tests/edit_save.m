static void vmd_test_after(double delay, void (*callback)(void)) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        callback();
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

static bool vmd_test_insert_text(void *handle, void *target, const char *text) {
    NSWindow *window = handle;
    NSTextView *view = target;
    if (![view isKindOfClass:[NSTextView class]] || ![window makeFirstResponder:view]) {
        fprintf(stderr, "Could not focus the native document editor.\n");
        return false;
    }
    [view insertText:[NSString stringWithUTF8String:text] replacementRange:NSMakeRange(NSNotFound, 0)];
    return true;
}

static bool vmd_test_mark_text(void *target, const char *text) {
    NSTextView *view = target;
    NSString *value = [NSString stringWithUTF8String:text];
    [view setMarkedText:value selectedRange:NSMakeRange(value.length, 0)
        replacementRange:NSMakeRange(NSNotFound, 0)];
    return view.hasMarkedText;
}

static void vmd_test_press_text_key(void *handle, const char *keyText, unsigned short keyCode, bool shift) {
    NSWindow *window = handle;
    NSString *characters = [NSString stringWithUTF8String:keyText];
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:shift ? NSEventModifierFlagShift : 0 timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:window.windowNumber context:nil characters:characters
        charactersIgnoringModifiers:characters isARepeat:NO keyCode:keyCode];
    [NSApp sendEvent:key];
}

static void vmd_test_search_shortcut(void *handle) {
    NSWindow *window = handle;
    [window makeKeyAndOrderFront:nil];
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagCommand | NSEventModifierFlagShift
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil characters:@"F" charactersIgnoringModifiers:@"F" isARepeat:NO keyCode:3];
    [NSApp sendEvent:key];
}

static bool vmd_test_type_search(void *handle, const char *text) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, @"workspace-search-query");
    if (![view isKindOfClass:[NSTextField class]] || ![window makeFirstResponder:view]) return false;
    NSText *editor = [(NSTextField *)view currentEditor];
    if (![editor isKindOfClass:[NSTextView class]]) return false;
    [(NSTextView *)editor insertText:[NSString stringWithUTF8String:text]
        replacementRange:NSMakeRange(0, editor.string.length)];
    return true;
}

static bool vmd_test_has_struck_text(void *target, const char *text, unsigned int rgb) {
    NSTextView *view = target;
    NSRange range = [view.string rangeOfString:[NSString stringWithUTF8String:text]];
    if (range.location == NSNotFound || range.length == 0 || NSIsEmptyRect(view.visibleRect)) {
        return false;
    }
    NSDictionary *attributes = [view.textStorage attributesAtIndex:range.location effectiveRange:NULL];
    NSColor *color = [attributes[NSForegroundColorAttributeName] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return [attributes[NSStrikethroughStyleAttributeName] integerValue] != 0 && color
        && fabs(color.redComponent - ((rgb >> 16) & 255) / 255.0) < 0.015
        && fabs(color.greenComponent - ((rgb >> 8) & 255) / 255.0) < 0.015
        && fabs(color.blueComponent - (rgb & 255) / 255.0) < 0.015;
}

static bool vmd_test_press_search_result(void *handle, const char *identifier) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, [NSString stringWithUTF8String:identifier]);
    if ([view isKindOfClass:[NSButton class]]) {
        NSButton *button = (NSButton *)view;
        if (!button.isEnabled) return false;
        [button performClick:nil];
        return true;
    }
    return view && [view accessibilityPerformPress];
}

static bool vmd_test_search_chrome(void *handle) {
    NSWindow *window = handle;
    NSView *input = vmd_test_view(window.contentView, @"workspace-search-query");
    NSView *material = vmd_test_view(window.contentView, @"toolbar-glass-workspace-search-close");
    if (![input isKindOfClass:[NSTextField class]] || !material.subviews.count) return false;
    NSTextField *field = (NSTextField *)input;
    NSRect text = [field.cell drawingRectForBounds:field.bounds];
    return !field.isBezeled && field.font.pointSize >= 16 &&
        fabs(NSMidY(text) - NSMidY(field.bounds)) <= 1.5;
}

static bool vmd_test_search_result_has_no_tooltip(void *handle) {
    NSWindow *window = handle;
    NSView *row = vmd_test_view(window.contentView, @"workspace-search-hit:0");
    return row && row.toolTip.length == 0;
}

static bool vmd_test_search_highlights(void *handle, unsigned int rgb) {
    NSWindow *window = handle;
    NSView *row = vmd_test_view(window.contentView, @"workspace-search-hit:0");
    CGColorRef expected = [NSColor colorWithSRGBRed:((rgb >> 16) & 0xff) / 255.0
        green:((rgb >> 8) & 0xff) / 255.0 blue:(rgb & 0xff) / 255.0 alpha:1.0].CGColor;
    NSUInteger matches = 0;
    for (NSView *chip in row.subviews) {
        CGColorRef fill = chip.layer.backgroundColor;
        if (!fill || !CGColorEqualToColor(fill, expected)) continue;
        for (NSView *child in chip.subviews) {
            if ([child isKindOfClass:[NSTextField class]] &&
                [[(NSTextField *)child stringValue] isEqualToString:@"匹配"]) {
                matches++;
            }
        }
    }
    return matches == 2;
}

static bool vmd_test_double_click_tree_row(void *handle, const char *identifier) {
    NSWindow *window = handle;
    NSView *row = vmd_test_view(window.contentView, [NSString stringWithUTF8String:identifier]);
    if (!row || NSIsEmptyRect(row.visibleRect)) return false;
    [window makeKeyAndOrderFront:nil];
    NSRect rect = row.visibleRect;
    NSPoint center = [row convertPoint:NSMakePoint(NSMidX(rect), NSMidY(rect)) toView:nil];
    NSTimeInterval time = NSProcessInfo.processInfo.systemUptime;
    for (NSInteger click = 1; click <= 2; click++) {
        for (NSInteger release = 0; release <= 1; release++) {
            NSEvent *event = [NSEvent mouseEventWithType:release ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
                location:center modifierFlags:0 timestamp:time + (click - 1) * 0.08 + release * 0.01
                windowNumber:window.windowNumber context:nil eventNumber:click * 2 + release
                clickCount:click pressure:release ? 0.0 : 1.0];
            [NSApp postEvent:event atStart:NO];
        }
    }
    return true;
}

static void vmd_test_click_document_point(void *handle, double x, double y) {
    NSWindow *window = handle;
    [window makeKeyAndOrderFront:nil];
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                     toView:nil];
    for (NSInteger up = 0; up < 2; up++) {
        NSEvent *event = [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
            location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime + up * 0.01
            windowNumber:window.windowNumber context:nil eventNumber:up + 1
            clickCount:1 pressure:up ? 0.0 : 1.0];
        [NSApp sendEvent:event];
    }
}

static bool vmd_test_click_rendered_glyph(void *object, double x, double y, NSUInteger index) {
    NSTextView *editor = object;
    NSPoint point = NSMakePoint(x, y);
    if ([editor characterIndexForInsertionAtPoint:point] != index) return false;
    NSPoint inWindow = [editor convertPoint:point toView:nil];
    NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:inWindow
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:editor.window.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:1];
    NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:inWindow
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:editor.window.windowNumber
        context:nil eventNumber:2 clickCount:1 pressure:0];
    // NSTextView tracks synchronously inside mouseDown. Queue the matching
    // mouse-up first so the test does not depend on external mouse state.
    [NSApp postEvent:up atStart:YES];
    [editor mouseDown:down];
    return true;
}

static bool vmd_test_check_rendered_glyph(void *object, double x, double y, NSUInteger index) {
    NSTextView *editor = object;
    if (!NSEqualRanges(editor.selectedRange, NSMakeRange(index, 0))) {
        fprintf(stderr, "Click at %.2f, %.2f: expected %lu, selected %lu:%lu.\n", x, y, index,
                editor.selectedRange.location, editor.selectedRange.length);
        return false;
    }
    NSWindow *window = editor.window;
    NSRect screen = [editor firstRectForCharacterRange:editor.selectedRange actualRange:NULL];
    NSRect caret = [editor convertRect:[window convertRectFromScreen:screen] fromView:nil];
    bool aligned = fabs(NSMinX(caret) - x) <= 1.0 && NSMinY(caret) <= y && NSMaxY(caret) >= y;
    if (!aligned) {
        fprintf(stderr, "Caret at %lu: expected %.2f, %.2f; got %.2f, %.2f through %.2f.\n",
                index, x, y, NSMinX(caret), NSMinY(caret), NSMaxY(caret));
    }
    return aligned;
}

static void vmd_test_find_text_labels(NSView *view, NSString *text, NSMutableArray<NSTextField *> *matches) {
    if ([view isKindOfClass:[NSTextField class]] &&
        [[(NSTextField *)view stringValue] isEqualToString:text] &&
        !NSIsEmptyRect(view.visibleRect)) {
        [matches addObject:(NSTextField *)view];
    }
    for (NSView *child in view.subviews) {
        vmd_test_find_text_labels(child, text, matches);
    }
}

// Compare painted glyphs. NSTextField's reported alignment baseline can
// agree even when the window's raster places two fonts at different heights.
static double vmd_test_ink_bottom(NSBitmapImageRep *bitmap, NSView *content, NSTextField *field,
                                  double width) {
    NSRect body = [content convertRect:content.bounds toView:nil];
    NSRect frame = [field convertRect:field.bounds toView:nil];
    double scale = bitmap.pixelsHigh / body.size.height;
    NSColor *ink = [field.textColor colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
    if (!ink) return INFINITY;
    NSInteger left = MAX(0, (NSInteger)floor((NSMinX(frame) - NSMinX(body) + 1) * scale));
    double rightEdge = width > 0 ? NSMinX(frame) + width : NSMaxX(frame) - 1;
    NSInteger right = MIN(bitmap.pixelsWide, (NSInteger)ceil((rightEdge - NSMinX(body)) * scale));
    NSInteger top = MAX(0, (NSInteger)floor((NSMaxY(body) - NSMaxY(frame) - 8) * scale));
    NSInteger bottom = MIN(bitmap.pixelsHigh, (NSInteger)ceil((NSMaxY(body) - NSMinY(frame) + 2) * scale));
    for (NSInteger y = bottom - 1; y >= top; y--) {
        for (NSInteger x = left; x < right; x++) {
            NSColor *pixel = [[bitmap colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
            if (pixel && fabs(pixel.redComponent - ink.redComponent) < 0.2 &&
                fabs(pixel.greenComponent - ink.greenComponent) < 0.2 &&
                fabs(pixel.blueComponent - ink.blueComponent) < 0.2) return y / scale;
        }
    }
    return INFINITY;
}

static NSRect vmd_test_activation_region;
static NSData *vmd_test_activation_pixels;

static int vmd_test_activation_pixel_changes(void *handle, const char *labelText, bool before,
                                             double x, double y, double width, double height) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    if (before) {
        NSRect region = NSMakeRect(x, content.isFlipped ? y : NSMaxY(content.bounds) - y - height,
                                   width, height);
        vmd_test_activation_region = [content convertRect:region toView:nil];
    }
    NSRect body = [content convertRect:content.bounds toView:nil];
    NSBitmapImageRep *bitmap = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
    NSMutableArray<NSView *> *indicators = [NSMutableArray array];
    if (@available(macOS 14.0, *)) {
        NSResponder *responder = window.firstResponder;
        if ([responder isKindOfClass:[NSTextView class]]) {
            for (NSView *child in [(NSTextView *)responder subviews]) {
                if ([child isKindOfClass:[NSTextInsertionIndicator class]] && !child.hidden) {
                    [indicators addObject:child];
                    child.hidden = YES;
                }
            }
        }
    }
    [content cacheDisplayInRect:content.bounds toBitmapImageRep:bitmap];
    for (NSView *indicator in indicators) {
        indicator.hidden = NO;
    }
    NSRect region = vmd_test_activation_region;
    double scale = bitmap.pixelsHigh / body.size.height;
    NSInteger left = MAX(0, (NSInteger)floor((NSMinX(region) - NSMinX(body)) * scale));
    NSInteger right = MIN(bitmap.pixelsWide, (NSInteger)ceil((NSMaxX(region) - NSMinX(body)) * scale));
    NSInteger top = MAX(0, (NSInteger)floor((NSMaxY(body) - NSMaxY(region)) * scale));
    NSInteger bottom = MIN(bitmap.pixelsHigh, (NSInteger)ceil((NSMaxY(body) - NSMinY(region)) * scale));
    if (right <= left || bottom <= top) return -1;
    NSMutableData *pixels = [NSMutableData dataWithLength:(right - left) * (bottom - top) * 3];
    uint8_t *colors = pixels.mutableBytes;
    for (NSInteger y = top; y < bottom; y++) {
        for (NSInteger x = left; x < right; x++) {
            NSColor *pixel = [[bitmap colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
            if (!pixel) return -1;
            *colors++ = lround(pixel.redComponent * 255);
            *colors++ = lround(pixel.greenComponent * 255);
            *colors++ = lround(pixel.blueComponent * 255);
        }
    }
    if (before) {
        // A comparison of two blank screenshots would otherwise pass.
        const uint8_t *sample = pixels.bytes;
        BOOL hasInk = NO;
        for (NSUInteger i = 3; i < pixels.length; i += 3) {
            if (abs(sample[i] - sample[0]) >= 60) {
                hasInk = YES;
                break;
            }
        }
        if (!hasInk) return -1;
        [vmd_test_activation_pixels release];
        vmd_test_activation_pixels = [pixels copy];
        return 0;
    }
    if (pixels.length != vmd_test_activation_pixels.length) return -1;
    const uint8_t *original = vmd_test_activation_pixels.bytes;
    const uint8_t *updated = pixels.bytes;
    int changed = 0;
    for (NSUInteger i = 0; i < pixels.length; i += 3) {
        // Include antialiased edges inside an unchanged glyph bounding box.
        if (abs(updated[i] - original[i]) > 2 || abs(updated[i + 1] - original[i + 1]) > 2 ||
            abs(updated[i + 2] - original[i + 2]) > 2) changed++;
    }
    fprintf(stderr, "Activation pixel changes for %s: %d\n", labelText, changed);
    return changed;
}

static double vmd_test_selection_center(void *object, const char *labelText, double baseline) {
    NSTextView *view = object;
    NSRange label = [view.string rangeOfString:[NSString stringWithUTF8String:labelText]];
    if (label.location == NSNotFound || !view.font) return INFINITY;
    NSRange space = [view.string rangeOfString:@" " options:0 range:label];
    if (space.location == NSNotFound) return INFINITY;
    NSLayoutManager *manager = view.layoutManager;
    NSRange glyph = [manager glyphRangeForCharacterRange:space actualCharacterRange:NULL];
    NSRect bounds = [manager boundingRectForGlyphRange:glyph inTextContainer:view.textContainer];
    NSRect frame = view.bounds;
    NSRange previous = view.selectedRange;
    view.selectedRange = NSMakeRange(0, 0);
    NSBitmapImageRep *before = [view bitmapImageRepForCachingDisplayInRect:frame];
    [view cacheDisplayInRect:frame toBitmapImageRep:before];
    view.selectedRange = space;
    NSBitmapImageRep *after = [view bitmapImageRepForCachingDisplayInRect:frame];
    [view cacheDisplayInRect:frame toBitmapImageRep:after];
    view.selectedRange = previous;
    const CGFloat scale = after.pixelsHigh / NSHeight(frame);
    const NSInteger x = (NSInteger)floor((NSMidX(bounds) + view.textContainerOrigin.x - NSMinX(frame)) * scale);
    if (x < 0 || x >= after.pixelsWide) return INFINITY;
    CGFloat expected = round(baseline) - view.font.capHeight / 2;
    CGFloat textHeight = view.font.ascender - view.font.descender;
    NSInteger start = MAX(0, (NSInteger)floor((expected - textHeight - NSMinY(frame)) * scale));
    NSInteger end = MIN(after.pixelsHigh, (NSInteger)ceil((expected + textHeight - NSMinY(frame)) * scale));
    NSInteger top = after.pixelsHigh;
    NSInteger bottom = -1;
    NSInteger center = (NSInteger)floor((expected - NSMinY(frame)) * scale);
    for (NSInteger y = start; y < end; y++) {
        NSColor *old = [[before colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
        NSColor *selected = [[after colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
        if (old && selected && (fabs(old.redComponent - selected.redComponent) +
            fabs(old.greenComponent - selected.greenComponent) +
            fabs(old.blueComponent - selected.blueComponent)) > 0.12) {
            top = MIN(top, y);
            bottom = MAX(bottom, y);
        } else if (y <= center) {
            top = after.pixelsHigh;
            bottom = -1;
        } else {
            break;
        }
    }
    if (top > bottom) return INFINITY;
    CGFloat actual = NSMinY(frame) + (top + bottom + 1) / (2 * scale);
    fprintf(stderr, "Selection center for %s: background %.2f, text %.2f points\n", labelText, actual, expected);
    return fabs(actual - expected);
}

static double vmd_test_baseline_delta(void *handle, const char *left, const char *right) {
    NSWindow *window = handle;
    NSMutableArray<NSTextField *> *leftLabels = [NSMutableArray array];
    NSMutableArray<NSTextField *> *rightLabels = [NSMutableArray array];
    vmd_test_find_text_labels(window.contentView, [NSString stringWithUTF8String:left], leftLabels);
    vmd_test_find_text_labels(window.contentView, [NSString stringWithUTF8String:right], rightLabels);
    NSTextField *a = leftLabels.firstObject;
    if (!a) return INFINITY;
    NSRect aFrame = [a convertRect:a.bounds toView:nil];
    NSTextField *b = nil;
    double distance = INFINITY;
    for (NSTextField *candidate in rightLabels) {
        NSRect frame = [candidate convertRect:candidate.bounds toView:nil];
        double gap = hypot(NSMinX(frame) - NSMaxX(aFrame), NSMidY(frame) - NSMidY(aFrame));
        if (gap < distance) {
            b = candidate;
            distance = gap;
        }
    }
    if (!b) return INFINITY;
    NSView *content = window.contentView;
    NSBitmapImageRep *bitmap = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
    [content cacheDisplayInRect:content.bounds toBitmapImageRep:bitmap];
    const char *capture = getenv("VMD_BASELINE_CAPTURE");
    if (capture) {
        [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
            writeToFile:[NSString stringWithUTF8String:capture] atomically:YES];
    }
    double ya = vmd_test_ink_bottom(bitmap, content, a, 0);
    double yb = vmd_test_ink_bottom(bitmap, content, b, 0);
    double delta = fabs(yb - ya);
    fprintf(stderr, "Painted glyph baseline delta: %.2f points\n", delta);
    return delta;
}

static bool vmd_test_mixed_inline_code_alignment(void *handle) {
    NSView *content = [(NSWindow *)handle contentView];
    NSMutableArray<NSTextField *> *labels = [NSMutableArray array];
    for (NSString *text in @[@"Mixed", @"app.php", @"after."]) {
        NSMutableArray<NSTextField *> *matches = [NSMutableArray array];
        vmd_test_find_text_labels(content, text, matches);
        if (matches.count != 1) return false;
        [labels addObject:matches.firstObject];
    }
    NSBitmapImageRep *bitmap = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
    [content cacheDisplayInRect:content.bounds toBitmapImageRep:bitmap];
    NSRect first = [labels[0] convertRect:labels[0].bounds toView:nil];
    double prose = vmd_test_ink_bottom(bitmap, content, labels[0], 0);
    for (NSUInteger i = 1; i < labels.count; i++) {
        NSTextField *label = labels[i];
        NSRect frame = [label convertRect:label.bounds toView:nil];
        // Measure the first 'a' in app.php. The 'p' descenders should
        // extend below the common baseline by their normal font metrics.
        double width = i == 1 ? label.font.maximumAdvancement.width : 0;
        double ink = vmd_test_ink_bottom(bitmap, content, label, width);
        double frameDelta = fabs(NSMinY(frame) - NSMinY(first));
        double inkDelta = fabs(ink - prose);
        fprintf(stderr, "Mixed line %s: frame delta %.2f, baseline delta %.2f points\n",
                label.stringValue.UTF8String, frameDelta, inkDelta);
        if (!isfinite(inkDelta) || frameDelta > 0.01 || inkDelta > 1.0) return false;
    }
    return true;
}

static bool vmd_test_copy_code(void *handle, const char *id, const char *expected) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, [NSString stringWithUTF8String:id]);
    if (!view || NSIsEmptyRect(view.visibleRect)) return false;

    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    NSMutableArray *snapshot = [NSMutableArray array];
    for (NSPasteboardItem *item in pasteboard.pasteboardItems) {
        NSPasteboardItem *copy = [[NSPasteboardItem alloc] init];
        for (NSPasteboardType type in item.types) {
            NSData *data = [item dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        if (copy.types.count) [snapshot addObject:copy];
    }
    NSInteger initial = pasteboard.changeCount;
    NSRect bounds = view.visibleRect;
    NSPoint point = [view convertPoint:NSMakePoint(NSMidX(bounds), NSMidY(bounds)) toView:nil];
    for (NSInteger up = 0; up < 2; up++) {
        NSEvent *event = [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
            location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:window.windowNumber context:nil eventNumber:up + 1
            clickCount:1 pressure:up ? 0.0 : 1.0];
        [NSApp sendEvent:event];
    }
    BOOL changed = pasteboard.changeCount != initial;
    BOOL copied = changed && [[pasteboard stringForType:NSPasteboardTypeString]
        isEqualToString:[NSString stringWithUTF8String:expected]];
    if (changed) {
        [pasteboard clearContents];
        if (snapshot.count) [pasteboard writeObjects:snapshot];
    }
    return copied;
}

static bool vmd_test_subview_has_fill(NSView *view, CGColorRef expected) {
    if (!view || view.hidden) return false;
    CGColorRef fill = view.layer.backgroundColor;
    if (fill && CGColorEqualToColor(fill, expected) && view.bounds.size.width > 1) return true;
    for (NSView *child in view.subviews) {
        if (vmd_test_subview_has_fill(child, expected)) return true;
    }
    return false;
}

static bool vmd_test_document_search_highlight(void *handle, const char *identifier, unsigned int rgb) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, [NSString stringWithUTF8String:identifier]);
    CGColorRef expected = [NSColor colorWithSRGBRed:((rgb >> 16) & 0xff) / 255.0
        green:((rgb >> 8) & 0xff) / 255.0 blue:(rgb & 0xff) / 255.0 alpha:1.0].CGColor;
    return vmd_test_subview_has_fill(view, expected);
}
