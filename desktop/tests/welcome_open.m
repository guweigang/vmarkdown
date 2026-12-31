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

static AXUIElementRef welcome_test_file(AXUIElementRef node, NSURL *expected) {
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
            return (AXUIElementRef)CFRetain(node);
        }
    }
    CFTypeRef children = NULL;
    if (AXUIElementCopyAttributeValue(node, kAXChildrenAttribute, &children) != kAXErrorSuccess) {
        return NULL;
    }
    AXUIElementRef file = NULL;
    for (id child in (NSArray *)children) {
        file = welcome_test_file((AXUIElementRef)child, expected);
        if (file) break;
    }
    CFRelease(children);
    return file;
}

static bool welcome_test_center(AXUIElementRef node, CGPoint *point) {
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
    if (found) *point = CGPointMake(origin.x + dimensions.width / 2, origin.y + dimensions.height / 2);
    return found;
}

static AXUIElementRef welcome_test_open_button(AXUIElementRef node) {
    CFTypeRef identifier = NULL;
    AXUIElementCopyAttributeValue(node, kAXIdentifierAttribute, &identifier);
    bool match = identifier && CFEqual(identifier, CFSTR("OKButton"));
    if (identifier) CFRelease(identifier);
    if (match) return (AXUIElementRef)CFRetain(node);

    CFTypeRef children = NULL;
    AXUIElementCopyAttributeValue(node, kAXChildrenAttribute, &children);
    if (!children) return NULL;
    AXUIElementRef button = NULL;
    for (id child in (NSArray *)children) {
        button = welcome_test_open_button((AXUIElementRef)child);
        if (button) break;
    }
    CFRelease(children);
    return button;
}

static bool welcome_test_select_row(AXUIElementRef file) {
    AXUIElementRef row = (AXUIElementRef)CFRetain(file);
    while (row) {
        CFTypeRef role = NULL;
        AXUIElementCopyAttributeValue(row, kAXRoleAttribute, &role);
        bool isRow = role && CFEqual(role, kAXRowRole);
        if (role) CFRelease(role);
        AXUIElementRef parent = NULL;
        AXUIElementCopyAttributeValue(row, kAXParentAttribute, (CFTypeRef *)&parent);
        if (isRow) {
            CFArrayRef selection = (CFArrayRef)@[(id)row];
            if (parent) AXUIElementSetAttributeValue(parent, kAXSelectedRowsAttribute, selection);
            CFTypeRef selected = NULL;
            AXUIElementCopyAttributeValue(row, kAXSelectedAttribute, &selected);
            bool matches = selected && CFEqual(selected, kCFBooleanTrue);
            if (selected) CFRelease(selected);
            if (parent) CFRelease(parent);
            CFRelease(row);
            return matches;
        }
        CFRelease(row);
        row = parent;
    }
    return false;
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

static bool vmd_test_open_picker(NSView *button, const char *folder, const char *filename) {
    if (![button isKindOfClass:[NSButton class]]) {
        fprintf(stderr, "File picker button was not found.\n");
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
            fprintf(stderr, "The action did not show the native file picker.\n");
            return;
        }
        if (![panel.directoryURL.URLByStandardizingPath.path isEqualToString:directory.URLByStandardizingPath.path]) {
            fprintf(stderr, "File picker did not navigate to the fixture directory.\n");
            [panel cancel:nil];
            return;
        }
        // AX can select the correct row before the remote Open button
        // becomes enabled. Confirm only the expected URL, on the main thread.
        if (picker == panel && panel.URLs.count == 1 &&
            [panel.URL.URLByStandardizingPath isEqual:expected.URLByStandardizingPath]) {
            [panel ok:nil];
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
            AXUIElementRef file = focused ? welcome_test_file((AXUIElementRef)focused, expected) : NULL;
            if (!file) file = welcome_test_file(app, expected);
            if (!file) {
                fprintf(stderr, "The picker did not expose its target file row (AX status %d).\n", error);
            } else {
                // Confirm the selection through AppKit's own Open button.
                // Synthetic double clicks can hit an unselected remote row.
                AXUIElementRef open = focused ? welcome_test_open_button((AXUIElementRef)focused) : NULL;
                if (!open) open = welcome_test_open_button(app);
                if (open && welcome_test_select_row(file)) {
                    CFTypeRef enabled = NULL;
                    AXUIElementCopyAttributeValue(open, kAXEnabledAttribute, &enabled);
                    if (enabled && CFEqual(enabled, kCFBooleanTrue)) {
                        AXUIElementPerformAction(open, kAXPressAction);
                    }
                    if (enabled) CFRelease(enabled);
                } else {
                    CGPoint clickPoint;
                    if (welcome_test_center(file, &clickPoint) && CGRectContainsPoint(panelBounds, clickPoint)) {
                        welcome_test_double_click(clickPoint);
                    }
                }
                if (open) CFRelease(open);
                CFRelease(file);
            }
            if (focused) CFRelease(focused);
            CFRelease(app);
            // Retry only while the native panel is still modal and the prior
            // AX lookup and click sequence have finished.
            CFRunLoopPerformBlock(CFRunLoopGetMain(), (CFStringRef)NSModalPanelRunLoopMode, ^{
                choosing = false;
            });
            CFRunLoopWakeUp(CFRunLoopGetMain());
        });
    }];
    NSTimer *cancel = [NSTimer timerWithTimeInterval:20 repeats:NO block:^(NSTimer *timer) {
        if ([NSApp.modalWindow isKindOfClass:[NSOpenPanel class]]) {
            fprintf(stderr, "The file picker did not close after the selection attempt.\n");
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

static bool vmd_test_open_welcome(void *handle, const char *folder, const char *filename) {
    NSWindow *window = handle;
    NSView *group = vmd_test_view(window.contentView, @"welcome-actions");
    return vmd_test_open_picker(vmd_test_view(group, @"open"), folder, filename);
}

static bool vmd_test_choose_semantic_model(void *handle, const char *folder, const char *filename) {
    NSWindow *window = handle;
    return vmd_test_open_picker(vmd_test_view(window.contentView, @"settings-choose-model"), folder, filename);
}

static bool vmd_test_has_index_progress(void *handle) {
    NSWindow *window = handle;
    NSView *footer = vmd_test_view(window.contentView, @"document-footer");
    NSView *progress = vmd_test_view(footer, @"semantic-index-progress");
    return progress && !progress.hidden;
}

static bool vmd_test_has_document_tab(void *handle, const char *tabID, const char *filename) {
    NSWindow *window = handle;
    NSString *title = [NSString stringWithUTF8String:filename];
    NSView *tabs = vmd_test_view(window.contentView, @"documents");
    return vmd_test_view(window.contentView, @"welcome-actions") == nil &&
        [window.title hasPrefix:title] && (tabs ? vmd_test_view(tabs, [NSString stringWithUTF8String:tabID]) != nil :
            vmd_test_view(window.contentView, @"document-title") != nil);
}
