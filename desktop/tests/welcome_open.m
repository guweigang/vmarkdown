#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

static NSView *vmd_test_view(NSView *view, NSString *identifier) {
    if ([view.identifier isEqualToString:identifier]) {
        return view;
    }
    for (NSView *child in view.subviews) {
        NSView *match = vmd_test_view(child, identifier);
        if (match) {
            return match;
        }
    }
    return nil;
}

static bool welcome_test_choose(AXUIElementRef node, NSURL *expected, CGPoint *clickPoint) {
    CFTypeRef url = NULL;
    AXUIElementCopyAttributeValue(node, kAXURLAttribute, &url);
    if (url) {
        NSURL *candidate = nil;
        if ([(id)url isKindOfClass:[NSURL class]]) {
            candidate = (NSURL *)url;
        } else if ([(id)url isKindOfClass:[NSString class]]) {
            candidate = [NSURL URLWithString:(NSString *)url];
        }
        bool matches = [candidate.URLByStandardizingPath.path isEqualToString:expected.URLByStandardizingPath.path];
        CFRelease(url);
        if (matches) {
            AXValueRef position = NULL, size = NULL;
            CGPoint origin;
            CGSize dimensions;
            AXUIElementCopyAttributeValue(node, kAXPositionAttribute, (CFTypeRef *)&position);
            AXUIElementCopyAttributeValue(node, kAXSizeAttribute, (CFTypeRef *)&size);
            bool found = position && size && AXValueGetValue(position, kAXValueCGPointType, &origin)
                && AXValueGetValue(size, kAXValueCGSizeType, &dimensions)
                && dimensions.width > 0 && dimensions.height > 0;
            if (position) CFRelease(position);
            if (size) CFRelease(size);
            if (found) {
                *clickPoint = CGPointMake(origin.x + dimensions.width / 2, origin.y + dimensions.height / 2);
            }
            return found;
        }
    }
    CFTypeRef children = NULL;
    if (AXUIElementCopyAttributeValue(node, kAXChildrenAttribute, &children) != kAXErrorSuccess) {
        return false;
    }
    bool chosen = false;
    for (id child in (NSArray *)children) {
        if (welcome_test_choose((AXUIElementRef)child, expected, clickPoint)) {
            chosen = true;
            break;
        }
    }
    CFRelease(children);
    return chosen;
}

static void welcome_test_list_view(void) {
    CGEventRef down = CGEventCreateKeyboardEvent(NULL, 19, true);
    CGEventRef up = CGEventCreateKeyboardEvent(NULL, 19, false);
    if (down && up) {
        CGEventSetFlags(down, kCGEventFlagMaskCommand);
        CGEventSetFlags(up, kCGEventFlagMaskCommand);
        CGEventPost(kCGHIDEventTap, down);
        CGEventPost(kCGHIDEventTap, up);
    }
    if (down) CFRelease(down);
    if (up) CFRelease(up);
}

static void welcome_test_double_click(CGPoint point) {
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    // The open panel displays a remote system view. Send each click through
    // the WindowServer with its own events and timestamps.
    for (int count = 1; count <= 2; count++) {
        CGEventRef down = CGEventCreateMouseEvent(source, kCGEventLeftMouseDown, point, kCGMouseButtonLeft);
        CGEventRef up = CGEventCreateMouseEvent(source, kCGEventLeftMouseUp, point, kCGMouseButtonLeft);
        if (down && up) {
            CGEventSetIntegerValueField(down, kCGMouseEventClickState, count);
            CGEventSetIntegerValueField(up, kCGMouseEventClickState, count);
            CGEventPost(kCGHIDEventTap, down);
            CGEventPost(kCGHIDEventTap, up);
        }
        if (down) CFRelease(down);
        if (up) CFRelease(up);
        if (count == 1) [NSThread sleepForTimeInterval:0.06];
    }
    if (source) CFRelease(source);
}

static bool vmd_test_open_welcome(void *handle, const char *folder, const char *filename) {
    NSWindow *window = handle;
    NSView *group = vmd_test_view(window.contentView, @"welcome-actions");
    NSView *button = vmd_test_view(group, @"open");
    if (![button isKindOfClass:[NSButton class]]) {
        fprintf(stderr, "Welcome Open button was not found.\n");
        return false;
    }
    NSURL *directory = [NSURL fileURLWithPath:[NSString stringWithUTF8String:folder] isDirectory:YES];
    NSURL *expected = [directory URLByAppendingPathComponent:[NSString stringWithUTF8String:filename]];
    __block NSOpenPanel *picker = nil;
    __block bool choosing = false;
    NSTimer *choose = [NSTimer timerWithTimeInterval:0.7 repeats:YES block:^(NSTimer *timer) {
        if (choosing) return;
        NSOpenPanel *panel = (NSOpenPanel *)NSApp.modalWindow;
        if (![panel isKindOfClass:[NSOpenPanel class]] || !panel.canChooseFiles || panel.canChooseDirectories) {
            fprintf(stderr, "Welcome Open did not show the native file picker.\n");
            return;
        }
        if (![panel.directoryURL.URLByStandardizingPath.path isEqualToString:directory.URLByStandardizingPath.path]) {
            fprintf(stderr, "File picker did not navigate to the fixture directory.\n");
            [panel cancel:nil];
            return;
        }
        if (!CGPreflightPostEventAccess()) {
            fprintf(stderr, "The native UI test cannot post WindowServer events.\n");
            [panel cancel:nil];
            return;
        }
        NSRect frame = panel.frame;
        CGFloat mainScreenTop = NSMaxY(NSScreen.screens.firstObject.frame);
        CGRect panelBounds = CGRectMake(NSMinX(frame), mainScreenTop - NSMaxY(frame),
            NSWidth(frame), NSHeight(frame));
        bool firstAttempt = picker == nil;
        if (firstAttempt) {
            picker = [panel retain];
            // Column view can leave this folder's rows outside the visible picker.
            welcome_test_list_view();
        }
        choosing = true;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, firstAttempt ? 500 * NSEC_PER_MSEC : 0),
            dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            AXUIElementRef app = AXUIElementCreateApplication(getpid());
            AXUIElementSetMessagingTimeout(app, 2);
            CFTypeRef focused = NULL;
            AXError error = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute, &focused);
            CGPoint clickPoint;
            bool found = focused && welcome_test_choose((AXUIElementRef)focused, expected, &clickPoint);
            if (!found) found = welcome_test_choose(app, expected, &clickPoint);
            if (focused) CFRelease(focused);
            CFRelease(app);
            if (!found) {
                fprintf(stderr, "The picker did not expose its Markdown file row (AX status %d).\n", error);
            } else if (!CGRectContainsPoint(panelBounds, clickPoint)) {
                fprintf(stderr, "The Markdown file row is outside the visible picker.\n");
            } else {
                welcome_test_double_click(clickPoint);
            }
            // Retry only while the native panel is still modal and the prior
            // AX lookup and click sequence have finished.
            CFRunLoopPerformBlock(CFRunLoopGetMain(), (CFStringRef)NSModalPanelRunLoopMode, ^{
                choosing = false;
            });
            CFRunLoopWakeUp(CFRunLoopGetMain());
        });
    }];
    NSTimer *cancel = [NSTimer timerWithTimeInterval:10 repeats:NO block:^(NSTimer *timer) {
        if ([NSApp.modalWindow isKindOfClass:[NSOpenPanel class]]) {
            fprintf(stderr, "The Markdown file picker did not close after the selection attempt.\n");
            [(NSOpenPanel *)NSApp.modalWindow cancel:nil];
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:choose forMode:NSModalPanelRunLoopMode];
    [NSRunLoop.mainRunLoop addTimer:cancel forMode:NSModalPanelRunLoopMode];
    [NSApp activateIgnoringOtherApps:YES];
    [(NSButton *)button performClick:nil];
    [choose invalidate];
    [cancel invalidate];
    bool selected = [picker.URLs containsObject:expected];
    [picker release];
    return selected;
}

static bool vmd_test_has_document_tab(void *handle, const char *tabID, const char *filename) {
    NSWindow *window = handle;
    NSString *title = [NSString stringWithUTF8String:filename];
    NSView *tabs = vmd_test_view(window.contentView, @"documents");
    return vmd_test_view(window.contentView, @"welcome-actions") == nil &&
        [window.title hasPrefix:title] && vmd_test_view(tabs, [NSString stringWithUTF8String:tabID]) != nil;
}
