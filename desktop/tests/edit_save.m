#include <signal.h>
#include <unistd.h>

static bool vmd_test_window_ready(void *handle) {
    NSWindow *parent = handle;
    if (NSApp.isActive && parent.isKeyWindow) return true;
    [NSApp activateIgnoringOtherApps:YES];
    [parent makeKeyAndOrderFront:nil];
    return false;
}

static NSUInteger vmd_test_focus_losses(void *handle) {
    static NSUInteger count = 0;
    static bool observing = false;
    if (!observing) {
        observing = true;
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResignKeyNotification
            object:(NSWindow *)handle queue:nil usingBlock:^(NSNotification *note) { count++; }];
    }
    return count;
}

static bool vmd_test_app_active(void) {
    return NSApp.isActive;
}

static bool vmd_test_document_tool_group_ready(void *handle, int *check) {
    NSView *content = [(NSWindow *)handle contentView];
    NSView *header = vmd_test_view(content, @"document-header");
    if (vmd_test_view(header, @"plugin:workbench")) { *check = __LINE__; return false; }
    NSMutableArray *groups=[NSMutableArray arrayWithObjects:@[@"toolbar-glass-navigation",@"chrome:view"],nil];
    CGFloat width=NSWidth(header.bounds);
    CGFloat spacing=width<780 ? 4 : 8;
    if(width>=600)[groups addObject:@[@"toolbar-glass-group-new-tab",@"new-tab"]];
    else if(vmd_test_view(header,@"new-tab")){ *check = __LINE__; return false; }
    if(width<676)
        [groups addObject:@[@"toolbar-glass-group-chrome:more",@"chrome:more"]];
    else if(width<740 && vmd_test_view(header,@"chrome:insert"))
        [groups addObject:@[@"toolbar-glass-group-chrome:insert",@"chrome:insert"]];
    if(width>=740 && vmd_test_view(header,@"chrome:table"))
        [groups addObject:@[@"toolbar-glass-group-chrome:table",@"chrome:table",@"chrome:insert",@"chrome:image"]];
    [groups addObject:@[@"toolbar-glass-group-chrome:review",@"chrome:review",@"chrome:ai"]];
    if(width>=676)[groups addObject:@[@"toolbar-glass-group-chrome:zoom",@"chrome:zoom"]];
    [groups addObject:@[@"toolbar-glass-group-chrome:share",@"chrome:share"]];
    [groups addObject:@[@"toolbar-glass-group-inspector:show",@"inspector:show",@"inspector:document"]];
    NSRect headerFrame = [header convertRect:header.bounds toView:content];
    CGFloat previousRight = NSMinX(headerFrame);
    for (NSArray *identifiers in groups) {
        NSView *group = vmd_test_view(header, identifiers[0]);
        if (!group || group.subviews.count != 1) { *check = __LINE__; return false; }
        NSRect groupFrame = [group convertRect:group.bounds toView:content];
        if (NSHeight(groupFrame) != 38 || fabs(NSMidY(groupFrame)-NSMinY(headerFrame)-26)>0.5) { *check = __LINE__; return false; }
        CGFloat gap = NSMinX(groupFrame) - previousRight;
        if (identifiers == groups[0]) {
            if (gap!=95) { *check = __LINE__; return false; }
        } else if (identifiers == groups[1]) {
            if (gap<8) { *check = __LINE__; return false; }
        } else if (gap!=spacing) { *check = __LINE__; return false; }
        previousRight=NSMaxX(groupFrame);
        NSView *effect = group.subviews.firstObject.subviews.firstObject;
        CGFloat radius = effect.layer.cornerRadius;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
        if (@available(macOS 26.0, *)) {
            if ([effect isKindOfClass:NSGlassEffectView.class]) radius = ((NSGlassEffectView *)effect).cornerRadius;
        }
#endif
        if (radius != 19) { *check = __LINE__; return false; }
        for (NSUInteger i = 1; i < identifiers.count; ++i) {
            NSView *button = vmd_test_view(header, identifiers[i]);
            NSRect buttonFrame = [button convertRect:button.bounds toView:content];
            if (!button || !NSContainsRect(groupFrame, buttonFrame) ||
                NSMinX(buttonFrame) != NSMinX(groupFrame) + 40 * (i - 1)) { *check = __LINE__; return false; }
            NSPoint center = NSMakePoint(NSMidX(button.bounds), NSMidY(button.bounds));
            NSView *hit = [content hitTest:[button convertPoint:center toView:content.superview]];
            while (hit && hit != button) hit = hit.superview;
            if (hit != button) { *check = __LINE__; return false; }
        }
    }
    if (NSHeight(headerFrame) > 52) {
        NSView *rail = vmd_test_view(header, @"toolbar-glass-tab-rail");
        NSView *pill = vmd_test_view(header, @"documents:component:indicator");
        if (!rail || !pill) { *check = __LINE__; return false; }
        NSRect outer = [rail convertRect:rail.bounds toView:header];
        NSRect inner = [pill convertRect:pill.bounds toView:header];
        CGFloat top = NSMinY(inner) - NSMinY(outer);
        CGFloat bottom = NSMaxY(outer) - NSMaxY(inner);
        fprintf(stderr, "Tab selection insets: %.1f / %.1f pt\n", top, bottom);
        if (fabs(top - 3) > 0.01 || fabs(bottom - 3) > 0.01) { *check = __LINE__; return false; }
    }
    NSView *account = vmd_test_view(header, @"chrome:account");
    if (!account) { *check = __LINE__; return false; }
    NSRect box = [account convertRect:account.bounds toView:content];
    NSView *ring = vmd_test_view(header, @"toolbar-glass-account");
    if (!ring || !NSEqualRects(box,[ring convertRect:ring.bounds toView:content]) ||
        ring.subviews.count != 1 || ring.subviews.firstObject.layer.cornerRadius != 19) { *check = __LINE__; return false; }
    if (NSMinX(box)-previousRight != spacing || NSWidth(box)!=38 || NSHeight(box)!=38 ||
        fabs(NSMidY(box)-NSMinY(headerFrame)-26)>0.5 || NSMaxX(headerFrame)-NSMaxX(box)!=12) { *check = __LINE__; return false; }
    NSPoint center = NSMakePoint(NSMidX(box),NSMidY(box));
    NSView *hit = [content hitTest:[content convertPoint:center toView:content.superview]];
    while (hit && hit!=account) hit=hit.superview;
    *check = __LINE__;
    return hit==account;
}

static bool vmd_test_document_tool_group(void *handle) {
    // Glass installation is dispatched after the window rebuild.
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 1;
    int check = 0;
    while (!vmd_test_document_tool_group_ready(handle, &check)) {
        if (NSProcessInfo.processInfo.systemUptime >= deadline) {
            NSLog(@"Toolbar validation failed at line %d",check);
            return false;
        }
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return true;
}

// Posted mouse events can still be waiting when a run-loop timer fires.
// A sentinel behind the last event starts the assertion delay after dispatch.
static BOOL VMDPendingGesture;
static void vmd_test_after(double delay, void (*callback)(void)) {
    if (VMDPendingGesture) {
        VMDPendingGesture = 0;
        __block id monitor = nil;
        monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskApplicationDefined handler:^NSEvent *(NSEvent *event) {
            if (event.subtype != 1208 || event.data1 != 0x4d4458) return event;
            [NSEvent removeMonitor:monitor];
            vmd_test_after(delay,callback);
            return nil;
        }];
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
            modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:0 context:nil
            subtype:1208 data1:0x4d4458 data2:0] atStart:NO];
        return;
    }
    NSTimer *timer = [NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        @try {
            callback();
        } @catch (NSException *error) {
            fprintf(stderr, "Native test exception: %s\n%s\n", error.description.UTF8String,
                [error.callStackSymbols componentsJoinedByString:@"\n"].UTF8String);
            exit(1);
        }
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
    if (!NSApp.isActive) [NSApp activateIgnoringOtherApps:YES];
    if (!window.isKeyWindow) [window makeKeyAndOrderFront:nil];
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

static bool vmd_test_focus_search(void *handle) {
    NSWindow *window = handle;
    NSView *field = vmd_test_view(window.contentView, @"workspace-search-query");
    return [field isKindOfClass:NSTextField.class] && [window makeFirstResponder:field] &&
        [(NSTextField *)field currentEditor] == window.firstResponder;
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

static bool vmd_test_tab_wheel(void *handle, const char *identifier, int horizontal) {
    NSWindow *window = handle;
    NSView *scroll = vmd_test_view(window.contentView, [NSString stringWithUTF8String:identifier]);
    if (![scroll isKindOfClass:NSScrollView.class]) return false;
    CGEventRef wheel = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, 0, horizontal);
    if (!wheel) return false;
    [scroll scrollWheel:[NSEvent eventWithCGEvent:wheel]];
    CFRelease(wheel);
    NSScrollView *rail = (NSScrollView *)scroll;
    return rail.hasHorizontalScroller && rail.horizontalScroller.hidden;
}

static bool vmd_test_clip_tab_close(void *handle, const char *identifier, bool left) {
    NSView *root = [(NSWindow *)handle contentView];
    NSView *button = vmd_test_view(root, @(identifier));
    NSScrollView *rail = button.enclosingScrollView;
    if (!button || !rail) return false;
    NSClipView *clip = rail.contentView;
    NSRect frame = [button convertRect:button.bounds toView:clip];
    NSPoint p = clip.bounds.origin;
    p.x = NSMidX(frame) - (left ? 0 : NSWidth(clip.bounds));
    [clip scrollToPoint:p];
    [rail reflectScrolledClipView:clip];
    CAGradientLayer *mask = (CAGradientLayer *)rail.layer.mask;
    CGFloat exposed = NSWidth(button.visibleRect);
    fprintf(stderr, "Clipped close: %s visible %.1f of %.1f, fade %s\n",
        left ? "left" : "right", exposed, NSWidth(button.bounds), mask.locations.description.UTF8String);
    return exposed > 0 && exposed < NSWidth(button.bounds) && mask.locations.count == 4 &&
        [mask.locations[1] doubleValue] > 0 && [mask.locations[2] doubleValue] < 1;
}

static bool vmd_test_tab_fully_visible(void *handle, const char *identifier) {
    NSWindow *window = handle;
    NSView *tab = vmd_test_view(window.contentView, [NSString stringWithUTF8String:identifier]);
    return tab && !NSIsEmptyRect(tab.visibleRect) && NSWidth(tab.visibleRect) >= NSWidth(tab.bounds) - 1;
}

static NSTextField *vmd_test_tab_title(NSView *view, NSString *title) {
    if ([view isKindOfClass:NSTextField.class] &&
        [[(NSTextField *)view stringValue] isEqualToString:title]) return (NSTextField *)view;
    for (NSView *child in view.subviews) {
        NSTextField *label = vmd_test_tab_title(child, title);
        if (label) return label;
    }
    return nil;
}

static bool vmd_test_dirty_tab_layout(void *handle, const char *tab_id, const char *dot_id,
                                      const char *close_id, const char *title, bool shortened) {
    NSView *content = [(NSWindow *)handle contentView];
    NSView *tab = vmd_test_view(content, [NSString stringWithUTF8String:tab_id]);
    NSView *dot = vmd_test_view(tab, [NSString stringWithUTF8String:dot_id]);
    NSView *close = vmd_test_view(tab, [NSString stringWithUTF8String:close_id]);
    NSTextField *label = vmd_test_tab_title(tab, [NSString stringWithUTF8String:title]);
    if (!dot || !close || !label || !vmd_test_tab_fully_visible(handle, tab_id) ||
        !vmd_test_tab_fully_visible(handle, dot_id) || !vmd_test_tab_fully_visible(handle, close_id)) {
        fprintf(stderr, "Tab controls missing or clipped (tab %d, dot %d, close %d, label %d)\n",
                !!tab, !!dot, !!close, !!label);
        return false;
    }
    NSRect dot_frame = [dot convertRect:dot.bounds toView:tab];
    NSRect close_frame = [close convertRect:close.bounds toView:tab];
    NSRect label_frame = [label convertRect:label.bounds toView:tab];
    NSColor *yellow = [[NSColor colorWithCGColor:dot.layer.backgroundColor]
                       colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    NSPoint center = NSMakePoint(NSMidX(close.bounds), NSMidY(close.bounds));
    NSView *hit = [content hitTest:[close convertPoint:center toView:content.superview]];
    while (hit && hit != close) hit = hit.superview;
    CGFloat title_width = [label.attributedStringValue size].width;
    NSView *mark = close.subviews.firstObject;
    NSRect mark_frame = [mark convertRect:mark.bounds toView:tab];
    CGFloat axis = NSMidY(tab.bounds);
    bool centered = mark && fabs(NSMidY(label_frame) - axis) <= 0.5 &&
        fabs(NSMidY(dot_frame) - axis) < 0.01 && fabs(NSMidY(close_frame) - axis) < 0.01 &&
        fabs(NSMidY(mark_frame) - axis) < 0.01;
    if (!centered || getenv("VMD_TEST_TAB_CENTERS"))
        fprintf(stderr, "Tab centers: rail %.2f title %.2f dot %.2f close %.2f mark %.2f\n",
                axis, NSMidY(label_frame), NSMidY(dot_frame), NSMidY(close_frame), NSMidY(mark_frame));
    bool valid = centered && NSWidth(dot_frame) == 6 && NSHeight(dot_frame) == 6 && dot.layer.cornerRadius == 3 &&
        yellow.redComponent > 0.75 && yellow.greenComponent > 0.5 && yellow.blueComponent < 0.5 &&
        NSWidth(label_frame) >= 28 && NSMaxX(label_frame) <= NSMinX(dot_frame) &&
        NSMaxX(dot_frame) <= NSMinX(close_frame) &&
        label.cell.lineBreakMode == NSLineBreakByTruncatingTail &&
        (title_width > NSWidth(label_frame)) == shortened && hit == close;
    if (!valid) {
        fprintf(stderr, "Unexpected tab layout: tab %s, title %s (requires %.1f, shortened %d, line break %ld), dot %s (radius %.1f, RGB %.2f %.2f %.2f), close %s (hit %d)\n",
                NSStringFromRect(tab.bounds).UTF8String, NSStringFromRect(label_frame).UTF8String,
                title_width, shortened, (long)label.cell.lineBreakMode, NSStringFromRect(dot_frame).UTF8String,
                dot.layer.cornerRadius, yellow.redComponent, yellow.greenComponent, yellow.blueComponent,
                NSStringFromRect(close_frame).UTF8String, hit == close);
    }
    return valid;
}

static NSTextField *vmd_test_reader_field(NSView *view, NSString *text) {
    if ([view isKindOfClass:NSTextField.class] && [((NSTextField *)view).stringValue isEqualToString:text]) {
        return (NSTextField *)view;
    }
    for (NSView *child in view.subviews) {
        NSTextField *field = vmd_test_reader_field(child, text);
        if (field) return field;
    }
    return nil;
}

static uint64_t vmd_test_reader_ink_sample(void *handle, const char *text) {
    NSTextField *field = vmd_test_reader_field([(NSWindow *)handle contentView], @(text));
    if (!field) return 0;
    enum { extent = 48 };
    uint8_t pixels[extent * extent * 4] = {0};
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(pixels, extent, extent, 8, extent * 4,
        colorSpace, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colorSpace);
    if (!cg) return 0;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
    CGContextTranslateCTM(cg, 0, extent);
    CGContextScaleCTM(cg, 1, -1);
    [field drawRect:field.bounds];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(cg);
    uint64_t fingerprint = 0;
    for (size_t byte = 3; byte < sizeof pixels; byte += 4) {
        fingerprint = fingerprint * 131 + pixels[byte];
    }
    return fingerprint;
}

static bool vmd_test_insert_symbol_visible(void *handle) {
    NSView *symbol = vmd_test_view([(NSWindow *)handle contentView], @"table-insert-symbol");
    if (!symbol || symbol.hidden) return false;
    NSRect visible = symbol.visibleRect;
    NSRect bounds = symbol.bounds;
    return NSWidth(bounds) >= 8 && NSWidth(visible) >= NSWidth(bounds) - 0.1
        && NSHeight(visible) >= NSHeight(bounds) - 0.1;
}

static const char *vmd_test_document_hit(void *handle, double x, double y) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                     toView:content.superview];
    for (NSView *view = [content hitTest:point]; view && view != content; view = view.superview) {
        if (view.identifier.length) return view.identifier.UTF8String;
    }
    return "";
}

static bool vmd_test_row_axis_top_stroke(void *handle, const char *identifier) {
    NSView *view = vmd_test_view([(NSWindow *)handle contentView], @(identifier));
    if (!view || NSHeight(view.bounds) < 5) return false;
    double height = NSHeight(view.bounds);
    double top = view.isFlipped ? 0 : height - 1;
    bool found = false;
    for (CALayer *layer in view.layer.sublayers) {
        CGRect frame = layer.frame;
        if (layer.hidden || fabs(CGRectGetWidth(frame) - NSWidth(view.bounds)) > 0.01 ||
            fabs(CGRectGetHeight(frame) - 1) > 0.01) continue;
        if (fabs(CGRectGetMinY(frame) - top) > 0.01) return false;
        found = true;
    }
    return found;
}

static bool vmd_test_has_view(void *handle, const char *identifier) {
    return vmd_test_view([(NSWindow *)handle contentView], [NSString stringWithUTF8String:identifier]) != nil;
}

static CGFloat vmd_test_tab_visible_width(void *handle, const char *identifier) {
    NSView *tab = vmd_test_view([(NSWindow *)handle contentView], [NSString stringWithUTF8String:identifier]);
    return tab ? NSWidth(tab.visibleRect) : 0;
}

static bool vmd_test_click_visible_tab_action(void *handle, const char *identifier) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSView *button = vmd_test_view(content, [NSString stringWithUTF8String:identifier]);
    if (!button) return false;
    NSRect visible = NSIntersectionRect(button.visibleRect, button.bounds);
    if (NSIsEmptyRect(visible)) return false;
    NSPoint center = NSMakePoint(NSMidX(visible), NSMidY(visible));
    NSView *hit = [content hitTest:[button convertPoint:center toView:content.superview]];
    while (hit && hit != button) hit = hit.superview;
    return hit == button && vmd_test_press_search_result(handle, identifier);
}

static bool vmd_test_click_tab_action(void *handle, const char *identifier) {
    return vmd_test_tab_fully_visible(handle, identifier) &&
        vmd_test_click_visible_tab_action(handle, identifier);
}

static bool vmd_test_footer_bounds(void *handle) {
    NSView *root = [(NSWindow *)handle contentView];
    NSView *bar = vmd_test_view(root, @"document-footer");
    if (!bar) return false;
    NSRect footer = [bar convertRect:bar.bounds toView:root];
    if (fabs(NSMinX(footer)-NSMinX(root.bounds)) > 0.5 ||
        fabs(NSMaxX(footer)-NSMaxX(root.bounds)) > 0.5) return false;
    for (NSString *name in @[@"document-navigation", @"right-sidebar", @"directory-panel"]) {
        NSView *side = vmd_test_view(root, name);
        if (!side || [side isHiddenOrHasHiddenAncestor]) continue;
        NSRect bounds = [side convertRect:side.bounds toView:root];
        CGFloat gap = root.isFlipped ? NSMinY(footer)-NSMaxY(bounds) : NSMinY(bounds)-NSMaxY(footer);
        if (fabs(gap) > 0.5) return false;
    }
    return true;
}

static bool vmd_test_footer_modes(void *handle, bool readOnly, bool tracking) {
    if (!vmd_test_footer_bounds(handle)) return false;
    NSView *root = [(NSWindow *)handle contentView];
    NSView *footer = vmd_test_view(root, @"document-footer");
    NSView *group = vmd_test_view(footer, @"modes");
    NSView *lock = vmd_test_view(group, @"read-only");
    NSView *track = vmd_test_view(group, @"review:track");
    if (!lock || !track || vmd_test_view(group,@"paper:toggle")) return false;
    NSRect l = lock.frame, t = track.frame;
    bool matched = fabs(NSHeight(l) - NSHeight(t)) < 0.5
        && fabs(NSMidY(l) - NSMidY(t)) < 0.5 && NSMaxX(l)<NSMinX(t)
        && NSContainsRect(lock.visibleRect, lock.bounds)
        && NSContainsRect(track.visibleRect, track.bounds)
        && [lock.accessibilityRole isEqualToString:track.accessibilityRole]
        && [lock.accessibilityValue isEqual:readOnly ? @"on" : @"off"]
        && [track.accessibilityValue isEqual:tracking ? @"on" : @"off"]
        && track.isAccessibilityEnabled == !readOnly;
    if (!matched) {
        NSLog(@"Footer layout %@ %@, visible %@ %@, roles %@ %@, values %@ %@, tracking enabled %d",
            NSStringFromRect(l), NSStringFromRect(t),
            NSStringFromRect(lock.visibleRect), NSStringFromRect(track.visibleRect),
            lock.accessibilityRole, track.accessibilityRole, lock.accessibilityValue, track.accessibilityValue,
            track.isAccessibilityEnabled);
    }
    return matched;
}

static void vmd_test_cycle_document_tab(void *handle, bool backward) {
    NSWindow *window = handle;
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagControl | (backward ? NSEventModifierFlagShift : 0)
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil
        characters:@"\t" charactersIgnoringModifiers:@"\t" isARepeat:NO keyCode:48];
    [NSApp sendEvent:event];
}

static bool vmd_test_snapshot(void *handle, const char *path) {
    NSView *view = ((NSWindow *)handle).contentView;
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    if (!bitmap) return false;
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:[NSString stringWithUTF8String:path] atomically:YES];
}

static bool vmd_test_directory_has_no_glass(void *handle) {
    NSWindow *window = handle;
    NSView *directory = vmd_test_view(window.contentView, @"directory-panel");
    if (!directory || !vmd_test_view(directory, @"directory-title") ||
        !vmd_test_view(directory, @"directory-tree")) return false;
    Class backdrop = NSClassFromString(@"VMDGlassBackdrop");
    for (NSView *child in directory.subviews) {
        if ([child isKindOfClass:backdrop]) return false;
    }
    return true;
}

static bool vmd_test_studio_toolbar(void *handle) {
    NSWindow *window = handle;
    NSView *closeGlass = vmd_test_view(window.contentView, @"toolbar-glass-plugin-studio-close");
    NSView *fileGlass = vmd_test_view(window.contentView, @"toolbar-glass-plugin-studio-files");
    NSView *close = vmd_test_view(window.contentView, @"plugin-studio:close");
    NSView *save = vmd_test_view(window.contentView, @"plugin-studio:save");
    if (!closeGlass.subviews.count || !fileGlass.subviews.count || !close || !save) {
        fprintf(stderr, "Studio toolbar: close material=%lu, file material=%lu, close=%d, save=%d\n",
                (unsigned long)closeGlass.subviews.count, (unsigned long)fileGlass.subviews.count,
                close != nil, save != nil);
        return false;
    }
    NSRect closeRect = [close convertRect:close.bounds toView:nil];
    NSRect saveRect = [save convertRect:save.bounds toView:nil];
    return NSContainsRect([closeGlass convertRect:closeGlass.bounds toView:nil], closeRect) &&
        NSContainsRect([fileGlass convertRect:fileGlass.bounds toView:nil], saveRect) &&
        !NSIntersectsRect(closeRect, saveRect);
}

static bool vmd_test_studio_message_lines(void *handle, const char *message) {
    NSWindow *window = handle;
    NSView *row = vmd_test_view(window.contentView, @"plugin-studio:type-error:0");
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSView *child in row.subviews) {
        if (![child isKindOfClass:[NSTextField class]]) continue;
        NSString *line = ((NSTextField *)child).stringValue;
        if ([line containsString:@" · "]) continue;
        NSRect text = [((NSTextField *)child).cell drawingRectForBounds:child.bounds];
        if (((NSTextField *)child).intrinsicContentSize.width > NSWidth(text)) return false;
        [lines addObject:line];
    }
    return lines.count > 1 && [[lines componentsJoinedByString:@" "] isEqualToString:
        [NSString stringWithUTF8String:message]];
}

static bool vmd_test_studio_location_aligned(void *handle, NSUInteger location, NSInteger line) {
    NSWindow *window = handle;
    NSTextView *editor = (NSTextView *)vmd_test_view(window.contentView, @"plugin-studio-editor:component:text");
    NSString *identifier = [NSString stringWithFormat:@"plugin-studio-editor:component:line:%ld", line - 1];
    NSView *number = vmd_test_view(window.contentView, identifier);
    if (!editor || !number) return false;
    NSRect glyph = [editor firstRectForCharacterRange:NSMakeRange(location, 1) actualRange:NULL];
    NSRect glyphInWindow = [window convertRectFromScreen:glyph];
    NSRect numberInWindow = [number convertRect:number.bounds toView:nil];
    return NSHeight(glyph) > 0 && fabs(NSMidY(glyphInWindow) - NSMidY(numberInWindow)) < 5;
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

static void vmd_test_counted_click(void *handle, double x, double y, NSEventModifierFlags modifiers, int count) {
    NSWindow *window = handle;
    [window makeKeyAndOrderFront:nil];
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                     toView:nil];
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    NSEvent *(^click)(BOOL) = ^(BOOL up) {
        return [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
            location:point modifierFlags:modifiers timestamp:now + up * 0.01
            windowNumber:window.windowNumber context:nil eventNumber:up + 1
            clickCount:count pressure:up ? 0.0 : 1.0];
    };
    // NSButton may synchronously track until mouse-up inside sendEvent:.
    // Custom document views return immediately. Deliver exactly one release.
    NSEvent *release = click(YES);
    __block BOOL queued = NO;
    NSTimer *tracking = [NSTimer timerWithTimeInterval:0.01 repeats:NO block:^(NSTimer *timer) {
        queued = YES;
        [NSApp postEvent:release atStart:YES];
    }];
    [NSRunLoop.mainRunLoop addTimer:tracking forMode:NSEventTrackingRunLoopMode];
    [NSApp sendEvent:click(NO)];
    [tracking invalidate];
    if (!queued) [NSApp sendEvent:release];
}

static void vmd_test_document_click(void *handle, double x, double y, NSEventModifierFlags modifiers) {
    vmd_test_counted_click(handle, x, y, modifiers, 1);
}

static void vmd_test_click_document_point(void *handle, double x, double y) {
    vmd_test_document_click(handle, x, y, 0);
}

static void vmd_test_shift_click_document_point(void *handle, double x, double y) {
    vmd_test_document_click(handle, x, y, NSEventModifierFlagShift);
}

static CGPoint VMDTestOriginalPointer;
static bool VMDTestPointerSaved;

static void vmd_test_restore_document_pointer(void) {
    CGWarpMouseCursorPosition(VMDTestOriginalPointer);
}

static void vmd_test_move_document_pointer(void *handle, double x, double y) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                     toView:nil];
    NSPoint screen = [window convertPointToScreen:point];
    if (!VMDTestPointerSaved) {
        CGEventRef original = CGEventCreate(NULL);
        if (original) {
            VMDTestOriginalPointer = CGEventGetLocation(original);
            CFRelease(original);
            VMDTestPointerSaved = true;
            atexit(vmd_test_restore_document_pointer);
        }
    }
    CGPoint location = CGPointMake(screen.x, NSMaxY(NSScreen.screens.firstObject.frame) - screen.y);
    CGEventRef move = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, location, kCGMouseButtonLeft);
    if (move) {
        CGEventPost(kCGHIDEventTap, move);
        CFRelease(move);
    }
}

static void vmd_test_hover_document_point(void *handle, double x, double y) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                   toView:nil];
    NSEvent *event = [NSEvent mouseEventWithType:NSEventTypeMouseMoved location:point
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil eventNumber:0 clickCount:0 pressure:0];
    [NSApp sendEvent:event];
}

static void vmd_test_drag_document_text(void *handle, double x1, double y1, double x2, double y2) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSMutableArray<NSEvent *> *events = [NSMutableArray array];
    NSTimeInterval time = NSProcessInfo.processInfo.systemUptime;
    for (int i = 0; i <= 8; i++) {
        double ratio = (double)i / 8;
        double x = x1 + (x2 - x1) * ratio, y = y1 + (y2 - y1) * ratio;
        NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y) toView:nil];
        NSEventType type = i == 0 ? NSEventTypeLeftMouseDown : i == 8 ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDragged;
        [events addObject:[NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:time+i*0.01
            windowNumber:window.windowNumber context:nil eventNumber:i+1 clickCount:1 pressure:i==8?0:1]];
    }
    // Send the entire gesture through the window's event dispatch and monitors.
    // Do not let pending focus/resize events move the document between
    // computing the glyph positions and dispatching this gesture.
    for (NSEvent *event in events.reverseObjectEnumerator) [NSApp postEvent:event atStart:YES];
    VMDPendingGesture = YES;
}

static void vmd_test_document_width(void *handle, double width) {
    NSWindow *window = handle;
    [window setContentSize:NSMakeSize(width, window.contentView.bounds.size.height)];
}

static void vmd_test_document_size(void *handle, double width, double height) {
    NSWindow *window = handle;
    [window setContentSize:NSMakeSize(width, height)];
}

static void vmd_test_document_drag_event(void *handle, int phase, double x, double y) {
    // A lone departure from the edge has no preceding down/drag pair left
    // in the queue. Deliver it before unrelated display and activation events.
    BOOL departure = phase == 3;
    if (departure) phase = 1;
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y) toView:nil];
    NSEventType type = phase == 0 ? NSEventTypeLeftMouseDown :
        phase == 1 ? NSEventTypeLeftMouseDragged : NSEventTypeLeftMouseUp;
    NSEvent *event = [NSEvent mouseEventWithType:type location:point modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil eventNumber:phase + 1 clickCount:1 pressure:phase == 2 ? 0 : 1];
    // NSTextView may enter a nested tracking loop during mouseDown. Queue
    // the initial pair together so the drag is available to that loop.
    // The observer runs after the drag is already owned by the document
    // monitor. Dispatch this one move through AppKit synchronously, before
    // another scheduled tick can carry the glyph out of the viewport.
    if (departure) {
        [NSApp sendEvent:event];
        return;
    }
    [NSApp postEvent:event atStart:NO];
    // Tracking mode only dequeues drag and release events. Wait for the
    // application-defined completion marker only after mouse-up.
    if (phase == 2) VMDPendingGesture = YES;
}

static void vmd_test_axis_drag_event(void *handle, int phase, double x, double y) {
    NSWindow *window = handle;
    if (phase == 0) {
        if (!NSApp.isActive) [NSApp activateIgnoringOtherApps:YES];
        if (!window.isKeyWindow) [window makeKeyAndOrderFront:nil];
    }
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                   toView:nil];
    if (phase == 0) {
        NSView *hit = [content hitTest:[content.superview convertPoint:point fromView:nil]];
        BOOL axis = NO;
        for (NSView *view = hit; view; view = view.superview) {
            if ([view.identifier hasPrefix:@"table:axis:"]) { axis = YES; break; }
        }
        if (!axis) fprintf(stderr, "Axis gesture starts at %.1f,%.1f on %s (%s), key=%d\n",
            x, y, (hit.identifier ?: @"<none>").UTF8String, NSStringFromClass(hit.class).UTF8String, window.isKeyWindow);
    }
    NSEventType type = phase == 0 ? NSEventTypeLeftMouseDown :
        phase == 1 ? NSEventTypeLeftMouseDragged : NSEventTypeLeftMouseUp;
    NSEvent *event = [NSEvent mouseEventWithType:type location:point modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil eventNumber:phase + 1 clickCount:1 pressure:phase == 2 ? 0 : 1];
    [NSApp sendEvent:event];
}

static void vmd_test_table_mouse_event(void *handle, int phase, double x, double y, bool option, int clicks) {
    NSWindow *window = handle;
    if (phase == 0 && !window.isKeyWindow) {
        [NSApp activateIgnoringOtherApps:YES];
        [window makeKeyAndOrderFront:nil];
    }
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                   toView:nil];
    NSEventType type = phase == 0 ? NSEventTypeLeftMouseDown :
        phase == 1 ? NSEventTypeLeftMouseDragged : NSEventTypeLeftMouseUp;
    NSEvent *event = [NSEvent mouseEventWithType:type location:point modifierFlags:option ? NSEventModifierFlagOption : 0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil eventNumber:phase + 1 clickCount:clicks pressure:phase == 2 ? 0 : 1];
    [NSApp sendEvent:event];
}

static void vmd_test_block_drag_event(void *handle, int phase, double x, double y, bool option) {
    vmd_test_table_mouse_event(handle, phase, x, y, option, 1);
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
    NSRange space = [view.string rangeOfCharacterFromSet:NSCharacterSet.whitespaceCharacterSet options:0 range:label];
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

static bool vmd_test_with_pasteboard(bool (^action)(NSPasteboard *)) {
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    NSMutableArray *snapshot = [NSMutableArray array];
    for (NSPasteboardItem *item in pasteboard.pasteboardItems) {
        NSPasteboardItem *copy = [[NSPasteboardItem alloc] init];
        for (NSPasteboardType type in item.types) {
            NSData *data = [item dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        if (copy.types.count) [snapshot addObject:copy];
        [copy release];
    }
    NSInteger initial = pasteboard.changeCount;
    BOOL result = action(pasteboard);
    if (pasteboard.changeCount != initial) {
        [pasteboard clearContents];
        if (snapshot.count) [pasteboard writeObjects:snapshot];
    }
    return result;
}

static bool vmd_test_check_copy(const char *expected, void (^copyAction)(void)) {
    return vmd_test_with_pasteboard(^bool(NSPasteboard *pasteboard) {
        NSInteger initial = pasteboard.changeCount;
        copyAction();
        return pasteboard.changeCount != initial && [[pasteboard stringForType:NSPasteboardTypeString]
            isEqualToString:[NSString stringWithUTF8String:expected]];
    });
}

static void vmd_test_document_command(NSWindow *window, NSString *characters, unsigned short code) {
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagCommand timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:window.windowNumber context:nil characters:characters
        charactersIgnoringModifiers:characters isARepeat:NO keyCode:code];
    [NSApp sendEvent:key];
}

static bool vmd_test_document_is_edited(void *handle) {
    return [(NSWindow *)handle isDocumentEdited];
}

static bool vmd_test_copy_selection(void *handle, const char *expected) {
    NSWindow *window = handle;
    return vmd_test_check_copy(expected, ^{
        vmd_test_document_command(window, @"c", 8);
    });
}

static void vmd_test_edit_menu_command(SEL command) {
    NSMenu *menu = [NSApp.mainMenu itemAtIndex:2].submenu;
    for (NSMenuItem *item in menu.itemArray) {
        if (item.action == command && [item.target validateMenuItem:item]) {
            [menu performActionForItemAtIndex:[menu indexOfItem:item]];
            return;
        }
    }
}

static bool vmd_test_copy_selection_from_menu(const char *expected) {
    return vmd_test_check_copy(expected, ^{
        vmd_test_edit_menu_command(@selector(copy:));
    });
}

static bool vmd_test_cut_selection(void *handle, const char *expected, bool fromMenu) {
    return vmd_test_check_copy(expected, ^{
        if (fromMenu) vmd_test_edit_menu_command(@selector(cut:));
        else vmd_test_document_command(handle, @"x", 7);
    });
}

static bool vmd_test_paste_selection(void *handle, const char *replacement, bool rich) {
    return vmd_test_with_pasteboard(^bool(NSPasteboard *pasteboard) {
        [pasteboard clearContents];
        if (![pasteboard setString:[NSString stringWithUTF8String:replacement] forType:NSPasteboardTypeString]) return false;
        if (rich) {
            [pasteboard setString:@"<p><strong>替换🙂</strong>已核对</p>" forType:NSPasteboardTypeHTML];
            vmd_test_edit_menu_command(@selector(paste:));
        } else {
            vmd_test_document_command(handle, @"v", 9);
        }
        return true;
    });
}

static bool vmd_test_copy_code(void *handle, const char *id, const char *expected) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, [NSString stringWithUTF8String:id]);
    if (!view || NSIsEmptyRect(view.visibleRect)) return false;

    NSRect bounds = view.visibleRect;
    NSPoint point = [view convertPoint:NSMakePoint(NSMidX(bounds), NSMidY(bounds)) toView:nil];
    return vmd_test_check_copy(expected, ^{
        for (NSInteger up = 0; up < 2; up++) {
            NSEvent *event = [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
                location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                windowNumber:window.windowNumber context:nil eventNumber:up + 1
                clickCount:1 pressure:up ? 0.0 : 1.0];
            [NSApp sendEvent:event];
        }
    });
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

static bool vmd_test_fill_at_point(NSView *view, NSPoint point, CGColorRef expected) {
    if (view.hidden || !NSPointInRect([view convertPoint:point fromView:nil], view.visibleRect)) return false;
    CGColorRef fill = view.layer.backgroundColor;
    if (fill && CGColorEqualToColor(fill, expected)) return true;
    for (NSView *child in view.subviews) {
        if (vmd_test_fill_at_point(child, point, expected)) return true;
    }
    return false;
}

static bool vmd_test_selection_highlight_at(void *handle, const char *identifier, unsigned int rgb, double x, double y) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSView *view = vmd_test_view(content, [NSString stringWithUTF8String:identifier]);
    if (!view) return false;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y) toView:nil];
    CGColorRef color = [NSColor colorWithSRGBRed:((rgb >> 16) & 0xff) / 255.0
        green:((rgb >> 8) & 0xff) / 255.0 blue:(rgb & 0xff) / 255.0 alpha:1.0].CGColor;
    return vmd_test_fill_at_point(view, point, color);
}

static void vmd_test_alert_text(NSView *view, NSMutableArray<NSString *> *text, NSString *buttonTitle, NSButton **button) {
    if ([view isKindOfClass:NSTextField.class]) [text addObject:((NSTextField *)view).stringValue];
    if ([view isKindOfClass:NSButton.class] && [((NSButton *)view).title isEqualToString:buttonTitle]) *button = (NSButton *)view;
    for (NSView *child in view.subviews) vmd_test_alert_text(child, text, buttonTitle, button);
}

static bool vmd_test_expect_tab_close_alert(const char *expectedDetail, const char *buttonTitle, void (^request)(void)) {
    NSString *detail = [NSString stringWithUTF8String:expectedDetail];
    NSString *buttonName = [NSString stringWithUTF8String:buttonTitle];
    __block BOOL matched = NO;
    NSTimer *alertTimer = [NSTimer timerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *timer) {
        NSMutableArray<NSString *> *text = [NSMutableArray array];
        NSButton *button = nil;
        vmd_test_alert_text(NSApp.modalWindow.contentView, text, buttonName, &button);
        matched = button && [text containsObject:detail];
        if (!matched) fprintf(stderr, "Unexpected tab close alert: %s\n", [text componentsJoinedByString:@" | "].UTF8String);
        if (matched) [button performClick:nil];
        else [NSApp stopModalWithCode:NSAlertSecondButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:alertTimer forMode:NSModalPanelRunLoopMode];
    request();
    [alertTimer invalidate];
    return matched;
}

static bool vmd_test_tab_close_shortcut(void *handle, const char *expectedDetail, const char *buttonTitle) {
    return vmd_test_expect_tab_close_alert(expectedDetail, buttonTitle, ^{
        vmd_test_press_command(handle, "w", 13);
    });
}

static bool vmd_test_tab_close_menu(void *handle, const char *tabID, const char *menuTitle,
                                    const char *expectedDetail, const char *buttonTitle) {
    NSWindow *window = handle;
    NSString *tabName = [NSString stringWithUTF8String:tabID];
    BOOL closeWindow = tabName.length == 0;
    NSView *tab = closeWindow ? nil : vmd_test_view(window.contentView, tabName);
    if (!closeWindow && (!tab || NSWidth(tab.visibleRect) < 12)) return false;
    NSPoint point = [tab convertPoint:NSMakePoint(NSMidX(tab.visibleRect), NSMidY(tab.visibleRect)) toView:nil];
    NSString *menuName = [NSString stringWithUTF8String:menuTitle];
    __block BOOL choseMenu = closeWindow;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification
        object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSMenu *menu = note.object;
            NSMenuItem *item = [menu itemWithTitle:menuName];
            choseMenu = item.enabled;
            if (choseMenu) [NSApp sendAction:item.action to:item.target from:item];
            [menu performSelector:@selector(cancelTracking) withObject:nil afterDelay:0.05
                inModes:@[NSEventTrackingRunLoopMode]];
        }];
    bool matched = vmd_test_expect_tab_close_alert(expectedDetail, buttonTitle, ^{
        if (closeWindow) {
            [window performClose:nil];
        } else {
            [NSApp sendEvent:[NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:point modifierFlags:0
                timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
                context:nil eventNumber:1 clickCount:1 pressure:1]];
        }
    });
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    return choseMenu && matched;
}

// Supply chooser results while exercising the real close prompt and file writes.
static NSArray<NSString *> *VMDTestSaveDestinations;
static NSUInteger VMDTestSaveDestinationIndex;
static BOOL VMDTestCancelSecondSave;
static BOOL VMDTestCreateCompetingFile;
static NSString *VMDTestRemovedSaveDirectory;

static bool vmd_test_save_responses_active(void) {
    return VMDTestSaveDestinationIndex < VMDTestSaveDestinations.count;
}

static const char *vmd_test_save_destination(void) {
    NSUInteger index = VMDTestSaveDestinationIndex++;
    if (index >= VMDTestSaveDestinations.count) return NULL;
    if (index == 1) {
        if (VMDTestCancelSecondSave) return NULL;
        if (VMDTestRemovedSaveDirectory.length &&
            ![NSFileManager.defaultManager removeItemAtPath:VMDTestRemovedSaveDirectory error:NULL]) {
            fprintf(stderr, "Could not remove the temporary Save As directory.\n");
            return NULL;
        }
        if (VMDTestCreateCompetingFile &&
            ![@"另一程序刚创建的文件。\n" writeToFile:VMDTestSaveDestinations[0] atomically:YES
                encoding:NSUTF8StringEncoding error:NULL]) {
            fprintf(stderr, "Could not create the competing temporary file.\n");
            return NULL;
        }
    }
    return VMDTestSaveDestinations[index].UTF8String;
}

static bool vmd_test_save_untitled_shortcut(void *handle, const char *path) {
    VMDTestSaveDestinations = @[@"", path ? [NSString stringWithUTF8String:path] : @""];
    VMDTestSaveDestinationIndex = 1;
    VMDTestCancelSecondSave = !path;
    VMDTestRemovedSaveDirectory = nil;
    VMDTestCreateCompetingFile = NO;
    vmd_test_press_command(handle, "s", 1);
    VMDTestSaveDestinations = nil;
    return VMDTestSaveDestinationIndex == 2;
}

static bool vmd_test_expect_save_close_error(const char *failedName, bool (^request)(void)) {
    NSString *failed = [NSString stringWithUTF8String:failedName];
    __block BOOL sawError = NO;
    __block BOOL matchedError = NO;
    NSTimer *watch = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        if (!NSApp.modalWindow) return;
        NSMutableArray<NSString *> *text = [NSMutableArray array];
        NSButton *button = nil;
        vmd_test_alert_text(NSApp.modalWindow.contentView, text, @"", &button);
        if (![text containsObject:@"无法保存文件"]) return;
        sawError = YES;
        NSString *combined = [text componentsJoinedByString:@"\n"];
        matchedError = failed.length && [combined containsString:failed];
        if (!matchedError) fprintf(stderr, "Unexpected Save and Close error: %s\n", combined.UTF8String);
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:watch forMode:NSModalPanelRunLoopMode];
    bool chose = request();
    [watch invalidate];
    return chose && (failed.length ? matchedError : !sawError);
}

static bool vmd_test_save_close_shortcut_failure(void *handle, const char *detail, const char *name) {
    return vmd_test_expect_save_close_error(name, ^{
        return vmd_test_tab_close_shortcut(handle, detail, "保存并关闭");
    });
}

static bool vmd_test_save_close_with_paths(const char *first, const char *second, bool cancelSecond,
                                          const char *removedDirectory, bool competingFile,
                                          const char *failedName, bool (^request)(void)) {
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    if (first) [paths addObject:[NSString stringWithUTF8String:first]];
    if (second) [paths addObject:[NSString stringWithUTF8String:second]];
    VMDTestSaveDestinations = paths;
    VMDTestSaveDestinationIndex = 0;
    VMDTestCancelSecondSave = cancelSecond;
    VMDTestRemovedSaveDirectory = [NSString stringWithUTF8String:removedDirectory];
    VMDTestCreateCompetingFile = competingFile;
    bool chose = vmd_test_expect_save_close_error(failedName, request);
    NSUInteger replies = VMDTestSaveDestinationIndex;
    VMDTestSaveDestinations = nil;
    VMDTestRemovedSaveDirectory = nil;
    if (replies != paths.count) fprintf(stderr, "Save As decisions handled: %lu of %lu\n",
        (unsigned long)replies, (unsigned long)paths.count);
    return chose && replies == paths.count;
}

static bool vmd_test_save_close_menu(void *handle, const char *tabID, const char *detail,
                                    const char *first, const char *second, bool cancelSecond,
                                    const char *removedDirectory, bool competingFile, const char *failedName) {
    return vmd_test_save_close_with_paths(first, second, cancelSecond, removedDirectory, competingFile, failedName, ^{
        return vmd_test_tab_close_menu(handle, tabID, "关闭其他标签页", detail, "保存并关闭");
    });
}

static bool vmd_test_workspace_close_prompt(void *handle, bool quit, const char *detail, const char *choice) {
    return vmd_test_expect_tab_close_alert(detail, choice, ^{
        if (quit) {
            vmd_test_press_command(handle, "q", 12);
        } else {
            [[(NSWindow *)handle standardWindowButton:NSWindowCloseButton] performClick:nil];
        }
    });
}

static void vmd_test_interrupt_recovery(bool crash) {
    if (crash) abort();
    kill(getpid(), SIGKILL);
}

static bool vmd_test_document_window_visible(void *handle) {
    return [(NSWindow *)handle isVisible];
}

static bool vmd_test_workspace_close_conflict(void *handle, bool quit, const char *detail,
                                             const char *destination, const char *failedName) {
    return vmd_test_save_close_with_paths(destination, NULL, false, "", false, failedName, ^{
        return vmd_test_workspace_close_prompt(handle, quit, detail, "保存并关闭");
    });
}

static bool vmd_test_save_recovered_workspace(void *handle, const char *detail, const char *destination) {
    return vmd_test_save_close_with_paths(destination, NULL, false, "", false, "", ^{
        return vmd_test_workspace_close_prompt(handle, true, detail, "保存并关闭");
    });
}

static void vmd_test_finish_workspace_close(void *handle, bool quit, const char *detail, void (*completed)(void)) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    NSString *note = quit ? NSApplicationWillTerminateNotification : NSWindowWillCloseNotification;
    id target = quit ? (id)NSApp : (id)handle;
    id observer = [center addObserverForName:note object:target queue:nil
        usingBlock:^(NSNotification *notification) { completed(); }];
    vmd_test_workspace_close_prompt(handle, quit, detail, "保存并关闭");
    [center removeObserver:observer];
}

// Preselect the first path, then exercise cancellation in the second system panel.
static bool vmd_test_cancel_actual_save_panel(void *handle, const char *tabID, const char *detail,
                                             const char *first) {
    VMDTestSaveDestinations = @[[NSString stringWithUTF8String:first]];
    VMDTestSaveDestinationIndex = 0;
    __block BOOL sawSavePanel = NO;
    const NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 8;
    NSTimer *watch = [NSTimer timerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer) {
        NSWindow *modal = NSApp.modalWindow;
        if ([modal isKindOfClass:NSSavePanel.class]) {
            sawSavePanel = YES;
            [(NSSavePanel *)modal cancel:nil];
            [timer invalidate];
        } else if (modal && NSProcessInfo.processInfo.systemUptime > deadline) {
            [timer invalidate];
            [NSApp stopModalWithCode:NSModalResponseCancel];
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:watch forMode:NSModalPanelRunLoopMode];
    bool chose = vmd_test_tab_close_menu(handle, tabID, "关闭其他标签页", detail, "保存并关闭");
    [watch invalidate];
    VMDTestSaveDestinations = nil;
    return chose && VMDTestSaveDestinationIndex == 1 && sawSavePanel;
}

static bool vmd_test_table_context_choice(void *handle, double x, double y, const char *choice,
                                          const char *disabled, const char *absent) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSPoint point = [content convertPoint:NSMakePoint(x, content.isFlipped ? y : NSMaxY(content.bounds) - y)
                                   toView:nil];
    NSString *wanted = @(choice);
    NSString *grey = @(disabled);
    NSString *hidden = @(absent);
    __block BOOL matched = NO;
    NSView *hit = [content hitTest:[content.superview convertPoint:point fromView:nil]];
    NSMutableArray<NSString *> *hits = [NSMutableArray array];
    for (NSView *view = hit; view && view != content; view = view.superview) {
        if (view.identifier.length) [hits addObject:view.identifier];
    }
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification
        object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSMenu *menu = note.object;
            NSMenuItem *item = [menu itemWithTitle:wanted];
            NSMenuItem *disabledItem = [menu itemWithTitle:grey];
            matched = (!wanted.length || item.enabled)
                && (!grey.length || (disabledItem && !disabledItem.enabled))
                && (!hidden.length || ![menu itemWithTitle:hidden]);
            if (matched && wanted.length) [NSApp sendAction:item.action to:item.target from:item];
            [menu performSelector:@selector(cancelTracking) withObject:nil afterDelay:0.02
                inModes:@[NSEventTrackingRunLoopMode]];
        }];
    [NSApp sendEvent:[NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:point modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:1]];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    if (!matched) fprintf(stderr, "Context hit at %.1f,%.1f: %s; wanted=%s disabled=%s absent=%s\n",
        x, y, [hits componentsJoinedByString:@" / "].UTF8String, choice, disabled, absent);
    return matched;
}

#import "../studio_display_darwin.h"
static bool vmd_test_code_layout(bool wrapped, bool expectFold) {
    NSTextView *editor = VMDHover.editor;
    NSString *text = editor.string;
    NSRange header = [text rangeOfString:@"// markdocx-plugin:"];
    NSRange type = [text rangeOfString:@"type LinkQuery"];
    NSRange start = [text rangeOfString:@"function run"];
    NSRange end = [text rangeOfString:@"}" options:NSBackwardsSearch];
    if (!editor || header.location==NSNotFound || type.location==NSNotFound || start.location==NSNotFound) return false;
    CGFloat (^y)(NSRange) = ^CGFloat(NSRange r) {
        return NSMinY([editor firstRectForCharacterRange:NSMakeRange(r.location,1) actualRange:NULL]);
    };
    NSView *inside = vmd_test_view(editor.window.contentView,@"plugin-studio-editor:component:line:5");
    BOOL closed = inside.hidden;
    CGFloat head = y(header)-y(type), block = y(start)-y(end);
    NSInteger line = header.location ? 4 : 3;
    BOOL aligned = vmd_test_studio_location_aligned(editor.window,type.location,line);
    fprintf(stderr,"wrap=%d folded=%d header=%.1f block=%.1f aligned=%d\n",wrapped,closed,head,block,aligned);
    return aligned && closed == expectFold && ((head>50)==wrapped) && (!closed || (block>0 && block<48));
}
static int vmd_test_hover_ticket;
static bool vmd_test_code_hover_interrupted(void) {
    return !VMDHover.editor.window.isKeyWindow || VMDHover.ticket != vmd_test_hover_ticket;
}
static bool vmd_test_code_hover(bool verify) {
    if (verify) {
        NSTextField *label = VMDTip.contentView.subviews.firstObject;
        fprintf(stderr,"hover key=%d visible=%d ticket=%d/%d at=%d info=%s\n",
            VMDHover.editor.window.isKeyWindow, VMDTip.isVisible,vmd_test_hover_ticket,VMDHover.ticket,
            VMDHover.position, label.stringValue.UTF8String ?: "");
        return VMDTip.isVisible && [label.stringValue containsString:@"AstContext"];
    }
    NSTextView *editor = VMDHover.editor;
    NSRange name = [editor.string rangeOfString:@"context:"];
    if (name.location==NSNotFound) return false;
    NSRect rect = [editor firstRectForCharacterRange:NSMakeRange(name.location+2,1) actualRange:NULL];
    NSPoint p = [editor.window convertPointFromScreen:NSMakePoint(NSMidX(rect),NSMidY(rect))];
    [NSApp sendEvent:[NSEvent mouseEventWithType:NSEventTypeMouseMoved location:p modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:editor.window.windowNumber
        context:nil eventNumber:0 clickCount:0 pressure:0]];
    vmd_test_hover_ticket = VMDHover.ticket;
    fprintf(stderr,"hover start key=%d name=%lu pos=%d ticket=%d\n",editor.window.isKeyWindow,name.location,VMDHover.position,vmd_test_hover_ticket);
    return VMDHover.position >= name.location && VMDHover.position < NSMaxRange(name);
}

static bool vmd_test_code_brackets(int step, bool move) {
    NSTextView *editor = VMDHover.editor;
    NSString *text = editor.string;
    NSString *pattern = step<4 ? @"(command === 'count')" : step<8 ? @"{ source, selection, ast, snapshot }" : @"[\"selected-links\"]";
    NSRange pair = [text rangeOfString:pattern];
    if (pair.location==NSNotFound) return false;
    NSUInteger left=pair.location, right=NSMaxRange(pair)-1;
    NSUInteger points[]={left,left+1,right,right+1};
    if (move) {
        [editor scrollRangeToVisible:pair];
        editor.selectedRange = step==12 ? NSMakeRange(left,1) : NSMakeRange(points[step%4],0);
        return true;
    }
    NSLayoutManager *lm=editor.layoutManager;
    NSUInteger count=0;
    for (NSUInteger i=0;i<text.length;i++) {
        if (![lm temporaryAttribute:VMDBracketMark atCharacterIndex:i effectiveRange:NULL]) continue;
        if (i!=left && i!=right) return false;
        count++;
    }
    if(step==12) return count==0;
    NSColor *first=[lm temporaryAttribute:NSBackgroundColorAttributeName atCharacterIndex:left effectiveRange:NULL];
    NSColor *last=[lm temporaryAttribute:NSBackgroundColorAttributeName atCharacterIndex:right effectiveRange:NULL];
    return count==2 && first.alphaComponent==1 && [first isEqual:last];
}

static bool vmd_test_studio_symbol(const char *needle, int offset, bool click) {
    NSTextView *editor = VMDHover.editor;
    BOOL kit = [editor isKindOfClass:NSTextView.class];
    NSString *source = nil;
    if (kit) source = editor.string;
#ifdef MDX_SCI
    else source = [NSString stringWithUTF8String:mdx_text()];
#endif
    NSRange name = [source rangeOfString:[NSString stringWithUTF8String:needle] options:NSBackwardsSearch];
    if (!source || name.location==NSNotFound || offset < 0 || offset > name.length) return false;
    NSRange point = NSMakeRange(name.location+offset,0);
    if (kit) {
        [editor scrollRangeToVisible:name];
        if (!click) { editor.selectedRange = point; return true; }
    }
#ifdef MDX_SCI
    else {
        mdx_reveal(name.location,name.length);
        if (!click) {mdx_select(point.location,0);return true;}
    }
#endif
    NSPoint p;
    if (kit) {
        // firstRectForCharacterRange can give the insertion edge. Aim at
        // the visible glyph, including on short windows and 1x displays.
        NSLayoutManager *layout = editor.layoutManager;
        NSRange glyphs = [layout glyphRangeForCharacterRange:NSMakeRange(point.location,1) actualCharacterRange:NULL];
        NSRect rect = [layout boundingRectForGlyphRange:glyphs inTextContainer:editor.textContainer];
        rect = NSOffsetRect(rect,editor.textContainerOrigin.x,editor.textContainerOrigin.y);
        [editor.window.contentView layoutSubtreeIfNeeded];
        [editor scrollRectToVisible:NSInsetRect(rect,-4,-8)];
        // The horizontal code body is nested in the outer vertical scroll.
        // Reveal the glyph in both coordinate systems before hit-testing.
        for (NSScrollView *scroll = editor.enclosingScrollView; scroll;
             scroll = scroll.superview.enclosingScrollView) {
            NSClipView *clip = scroll.contentView;
            NSRect visible = clip.bounds;
            NSRect target = [editor convertRect:rect toView:scroll.documentView];
            if (NSHeight(scroll.documentView.frame) > NSHeight(visible))
                visible.origin.y = NSMidY(target) - NSHeight(visible)/2;
            if (NSWidth(scroll.documentView.frame) > NSWidth(visible))
                visible.origin.x = NSMidX(target) - NSWidth(visible)/2;
            [clip scrollToPoint:[clip constrainBoundsRect:visible].origin];
            [scroll reflectScrolledClipView:clip];
        }
        p = [editor convertPoint:NSMakePoint(NSMidX(rect),NSMidY(rect)) toView:nil];
    } else {
        NSRect rect = [editor firstRectForCharacterRange:NSMakeRange(point.location,1) actualRange:NULL];
        p = [editor.window convertPointFromScreen:NSMakePoint(NSMidX(rect),NSMidY(rect))];
    }
    NSPoint local = [editor convertPoint:p fromView:nil];
    if ([VMDHover symbolAt:local] == NSNotFound) {
        NSLog(@"Missing symbol %@ at %@ in %@",name.length ? [source substringWithRange:name] : @"",NSStringFromPoint(local),NSStringFromRect(editor.visibleRect));
        return false;
    }
    for (NSNumber *type in @[@(NSEventTypeLeftMouseDown),@(NSEventTypeLeftMouseUp)]) {
        [NSApp sendEvent:[NSEvent mouseEventWithType:type.integerValue location:p
            modifierFlags:NSEventModifierFlagCommand timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:editor.window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1]];
    }
    return true;
}
static bool vmd_test_studio_hint(const char *expected, const char *active) {
    // Diagnostics can finish between the V worker check and the retry timer.
    // Wait only for this request, never for a different caret or another tab.
    int ticket = VMDHover.navigation;
    NSTimeInterval limit = NSProcessInfo.processInfo.systemUptime + 5;
    while (*expected && !VMDTip.isVisible && vmd_code_current(ticket) &&
           NSProcessInfo.processInfo.systemUptime < limit)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    NSTextField *label = VMDTip.contentView.subviews.firstObject;
    fprintf(stderr,"Studio hint key=%d kind=%d caret=%lu target=%d visible=%d text=%s\n",
        VMDHover.editor.window.isKeyWindow,VMDHover.kind,VMDHover.editor.selectedRange.location,
        VMDHover.target,VMDTip.isVisible,label.stringValue.UTF8String ?: "");
    if (!*expected) return !VMDTip.isVisible;
    if (!VMDTip.isVisible || ![label.stringValue containsString:[NSString stringWithUTF8String:expected]]) return false;
    if (!*active) return true;
    NSRange range = [label.stringValue rangeOfString:[NSString stringWithUTF8String:active]];
    return range.location != NSNotFound && [label.attributedStringValue
        attribute:NSBackgroundColorAttributeName atIndex:range.location effectiveRange:NULL] != nil;
}

static bool mdx_binding_hit(void *handle,const char *name) {
    NSView *root=((NSWindow *)handle).contentView;
    NSView *v=vmd_test_view(root,@(name));
    if(!v)return false;
    NSPoint center=[v convertPoint:NSMakePoint(NSMidX(v.bounds),NSMidY(v.bounds)) toView:root.superview];
    NSView *hit=[root hitTest:center];
    if(hit==v || [hit isDescendantOf:v]) return true;
    NSLog(@"binding %@ intercepted by %@ %@",@(name),hit.class,hit.identifier);
    return false;
}

static void vmd_drop_test_setup(void *handle, bool src) {
    NSWindow *w=handle;
    [w setContentSize:NSMakeSize(800,680)];
    [w setFrameTopLeftPoint:NSMakePoint(src?12:880,NSMaxY(w.screen.visibleFrame)-36)];
}
static void vmd_drop_test_point(void *handle,double x,double y,const char *path) {
    NSWindow *w=handle;
    NSView *v=w.contentView;
    NSPoint p=[w convertPointToScreen:[v convertPoint:NSMakePoint(x,v.flipped?y:v.bounds.size.height-y) toView:nil]];
    [[NSString stringWithFormat:@"%d %ld %.1f %.1f",getpid(),(long)w.windowNumber,p.x,NSScreen.screens.firstObject.frame.size.height-p.y] writeToFile:[NSString stringWithUTF8String:path] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
