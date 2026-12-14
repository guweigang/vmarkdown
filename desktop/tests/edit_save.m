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
static double vmd_test_ink_bottom(NSBitmapImageRep *bitmap, NSView *content, NSTextField *field) {
    NSRect body = [content convertRect:content.bounds toView:nil];
    NSRect frame = [field convertRect:field.bounds toView:nil];
    double scale = bitmap.pixelsHigh / body.size.height;
    NSColor *ink = [field.textColor colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
    if (!ink) return INFINITY;
    NSInteger left = MAX(0, (NSInteger)floor((NSMinX(frame) - NSMinX(body) + 1) * scale));
    NSInteger right = MIN(bitmap.pixelsWide, (NSInteger)ceil((NSMaxX(frame) - NSMinX(body) - 1) * scale));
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
static NSRect vmd_test_activation_ink;
static NSColor *vmd_test_activation_color;

static double vmd_test_activation_delta(void *handle, const char *labelText, bool before) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    if (before) {
        NSMutableArray<NSTextField *> *labels = [NSMutableArray array];
        vmd_test_find_text_labels(content, [NSString stringWithUTF8String:labelText], labels);
        NSTextField *label = labels.firstObject;
        if (!label) return INFINITY;
        vmd_test_activation_region = NSInsetRect([label convertRect:label.bounds toView:nil], -4, -3);
        [vmd_test_activation_color release];
        vmd_test_activation_color = [[label.textColor colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace] retain];
    }
    NSRect body = [content convertRect:content.bounds toView:nil];
    NSBitmapImageRep *bitmap = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
    [content cacheDisplayInRect:content.bounds toBitmapImageRep:bitmap];
    NSRect region = vmd_test_activation_region;
    NSColor *ink = vmd_test_activation_color;
    double scale = bitmap.pixelsHigh / body.size.height;
    NSInteger left = MAX(0, (NSInteger)floor((NSMinX(region) - NSMinX(body)) * scale));
    NSInteger right = MIN(bitmap.pixelsWide, (NSInteger)ceil((NSMaxX(region) - NSMinX(body)) * scale));
    NSInteger top = MAX(0, (NSInteger)floor((NSMaxY(body) - NSMaxY(region)) * scale));
    NSInteger bottom = MIN(bitmap.pixelsHigh, (NSInteger)ceil((NSMaxY(body) - NSMinY(region)) * scale));
    NSInteger minX = right, minY = bottom, maxX = left - 1, maxY = top - 1;
    for (NSInteger y = top; y < bottom; y++) {
        for (NSInteger x = left; x < right; x++) {
            NSColor *pixel = [[bitmap colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
            if (pixel && fabs(pixel.redComponent - ink.redComponent) < 0.2 &&
                fabs(pixel.greenComponent - ink.greenComponent) < 0.2 &&
                fabs(pixel.blueComponent - ink.blueComponent) < 0.2) {
                minX = MIN(minX, x); maxX = MAX(maxX, x);
                minY = MIN(minY, y); maxY = MAX(maxY, y);
            }
        }
    }
    if (minX > maxX || minY > maxY) return INFINITY;
    NSRect painted = NSMakeRect(minX / scale, minY / scale, (maxX - minX + 1) / scale, (maxY - minY + 1) / scale);
    if (before) {
        vmd_test_activation_ink = painted;
        return 0;
    }
    double dx = NSMinX(painted) - NSMinX(vmd_test_activation_ink);
    double dy = NSMaxY(painted) - NSMaxY(vmd_test_activation_ink);
    fprintf(stderr, "Activation drift for %s: horizontal %.2f, vertical %.2f points\n", labelText, dx, dy);
    return fmax(fabs(dx), fabs(dy));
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
    double ya = vmd_test_ink_bottom(bitmap, content, a);
    double yb = vmd_test_ink_bottom(bitmap, content, b);
    double delta = fabs(yb - ya);
    fprintf(stderr, "Painted glyph baseline delta: %.2f points\n", delta);
    return delta;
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
