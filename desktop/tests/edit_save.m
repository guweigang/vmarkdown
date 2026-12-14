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
