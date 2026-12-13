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

static bool welcome_test_choose(AXUIElementRef node, NSURL *expected) {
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
            AXError opened = AXUIElementPerformAction(node, CFSTR("AXOpen"));
            // If the row stays open, select it for the panel's Open action.
            AXError selected = AXUIElementSetAttributeValue(node, kAXSelectedAttribute, kCFBooleanTrue);
            if (selected != kAXErrorSuccess) {
                AXUIElementRef parent = NULL;
                if (AXUIElementCopyAttributeValue(node, kAXParentAttribute, (CFTypeRef *)&parent) == kAXErrorSuccess && parent) {
                    NSArray *rows = @[(id)node];
                    selected = AXUIElementSetAttributeValue(parent, kAXSelectedRowsAttribute, (CFArrayRef)rows);
                    CFRelease(parent);
                }
            }
            fprintf(stderr, "Markdown picker AX row selection status %d, open status %d.\n", selected, opened);
            return true;
        }
    }
    CFTypeRef children = NULL;
    if (AXUIElementCopyAttributeValue(node, kAXChildrenAttribute, &children) != kAXErrorSuccess) {
        return false;
    }
    bool chosen = false;
    for (id child in (NSArray *)children) {
        if (welcome_test_choose((AXUIElementRef)child, expected)) {
            chosen = true;
            break;
        }
    }
    CFRelease(children);
    return chosen;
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
    NSTimer *choose = [NSTimer timerWithTimeInterval:0.5 repeats:NO block:^(NSTimer *timer) {
        NSOpenPanel *panel = (NSOpenPanel *)NSApp.modalWindow;
        if (![panel isKindOfClass:[NSOpenPanel class]] || !panel.canChooseFiles || panel.canChooseDirectories) {
            fprintf(stderr, "Welcome Open did not show the native file picker.\n");
            return;
        }
        picker = [panel retain];
        if (![panel.directoryURL.URLByStandardizingPath.path isEqualToString:directory.URLByStandardizingPath.path]) {
            fprintf(stderr, "File picker did not navigate to the fixture directory.\n");
            [panel cancel:nil];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            AXUIElementRef app = AXUIElementCreateApplication(getpid());
            AXUIElementSetMessagingTimeout(app, 2);
            CFTypeRef focused = NULL;
            AXError error = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute, &focused);
            bool chosen = focused && welcome_test_choose((AXUIElementRef)focused, expected);
            if (!chosen) chosen = welcome_test_choose(app, expected);
            if (focused) CFRelease(focused);
            CFRelease(app);
            if (!chosen) {
                fprintf(stderr, "The picker did not open its Markdown fixture (AX status %d).\n", error);
            } else {
                // The hosted picker may require a separate confirmation after selecting a row.
                CFRunLoopPerformBlock(CFRunLoopGetMain(), (CFStringRef)NSModalPanelRunLoopMode, ^{
                    if (NSApp.modalWindow == panel) {
                        NSEvent *enter = [NSEvent keyEventWithType:NSEventTypeKeyDown
                            location:NSZeroPoint modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                            windowNumber:panel.windowNumber context:nil characters:@"\r"
                            charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36];
                        [NSApp postEvent:enter atStart:NO];
                    }
                });
                CFRunLoopWakeUp(CFRunLoopGetMain());
            }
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
