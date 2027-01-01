#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

static TISInputSourceRef vmd_test_previous_input_source;

static void vmd_test_restore_input_source(void) {
    if (vmd_test_previous_input_source) {
        TISSelectInputSource(vmd_test_previous_input_source);
        CFRelease(vmd_test_previous_input_source);
        vmd_test_previous_input_source = NULL;
    }
}

static bool vmd_test_select_pinyin(void) {
    if (!CGPreflightPostEventAccess()) {
        fprintf(stderr, "Posting physical keys to the macOS input method is unavailable.\n");
        return false;
    }
    NSDictionary *filter = @{(__bridge NSString *)kTISPropertyInputSourceID: @"com.apple.inputmethod.SCIM.ITABC"};
    CFArrayRef sources = TISCreateInputSourceList((__bridge CFDictionaryRef)filter, false);
    if (!sources || CFArrayGetCount(sources) == 0) {
        fprintf(stderr, "Enable the macOS Pinyin – Simplified input source to run this test.\n");
        if (sources) CFRelease(sources);
        return false;
    }
    TISInputSourceRef pinyin = (TISInputSourceRef)CFArrayGetValueAtIndex(sources, 0);
    vmd_test_previous_input_source = TISCopyCurrentKeyboardInputSource();
    atexit(vmd_test_restore_input_source);
    OSStatus result = TISSelectInputSource(pinyin);
    CFRelease(sources);
    if (result != noErr) fprintf(stderr, "TISSelectInputSource returned %d.\n", result);
    return result == noErr;
}

static bool vmd_test_pinyin_is_selected(void) {
    TISInputSourceRef current = TISCopyCurrentKeyboardInputSource();
    if (!current) return false;
    CFStringRef identifier = TISGetInputSourceProperty(current, kTISPropertyInputSourceID);
    bool pinyin = identifier && CFEqual(identifier, CFSTR("com.apple.inputmethod.SCIM.ITABC"));
    CFRelease(current);
    return pinyin;
}

static void vmd_test_ime_key(CGKeyCode code, uint64_t flags) {
    // Never type into another application if the test window loses focus.
    if (!(code == kVK_Tab && (flags & kCGEventFlagMaskCommand)) && (!NSApp.isActive || !NSApp.keyWindow)) {
        fprintf(stderr, "Pinyin input interrupted: test window lost focus.\n");
        exit(1);
    }
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    for (int press = 1; press >= 0; press--) {
        CGEventRef event = CGEventCreateKeyboardEvent(source, code, press);
        if (event) {
            CGEventSetFlags(event, flags);
            CGEventPost(kCGHIDEventTap, event);
            CFRelease(event);
        }
    }
    if (source) CFRelease(source);
}

static void vmd_test_type_pinyin_keys(const CGKeyCode *keys, size_t count) {
    for (size_t i = 0; i < count; i++) {
        CGKeyCode code = keys[i];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 25 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            vmd_test_ime_key(code, 0);
        });
    }
}

static void vmd_test_type_pinyin(void) {
    static const CGKeyCode keys[] = {kVK_ANSI_N, kVK_ANSI_I, kVK_ANSI_H, kVK_ANSI_A, kVK_ANSI_O};
    vmd_test_type_pinyin_keys(keys, sizeof(keys) / sizeof(keys[0]));
}

static void vmd_test_type_split_pinyin(bool china, bool second_part) {
    static const CGKeyCode ni[] = {kVK_ANSI_N, kVK_ANSI_I};
    static const CGKeyCode hao[] = {kVK_ANSI_H, kVK_ANSI_A, kVK_ANSI_O};
    static const CGKeyCode zhong[] = {kVK_ANSI_Z, kVK_ANSI_H, kVK_ANSI_O, kVK_ANSI_N, kVK_ANSI_G};
    static const CGKeyCode guo[] = {kVK_ANSI_G, kVK_ANSI_U, kVK_ANSI_O};
    if (china) {
        if (second_part) vmd_test_type_pinyin_keys(guo, sizeof(guo) / sizeof(guo[0]));
        else vmd_test_type_pinyin_keys(zhong, sizeof(zhong) / sizeof(zhong[0]));
    } else {
        if (second_part) vmd_test_type_pinyin_keys(hao, sizeof(hao) / sizeof(hao[0]));
        else vmd_test_type_pinyin_keys(ni, sizeof(ni) / sizeof(ni[0]));
    }
}

static void vmd_test_type_shijie(void) {
    static const CGKeyCode keys[] = {
        kVK_ANSI_S, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_I, kVK_ANSI_E,
    };
    vmd_test_type_pinyin_keys(keys, sizeof(keys) / sizeof(keys[0]));
}

static void vmd_test_type_zhongguo(void) {
    static const CGKeyCode keys[] = {
        kVK_ANSI_Z, kVK_ANSI_H, kVK_ANSI_O, kVK_ANSI_N, kVK_ANSI_G,
        kVK_ANSI_G, kVK_ANSI_U, kVK_ANSI_O,
    };
    vmd_test_type_pinyin_keys(keys, sizeof(keys) / sizeof(keys[0]));
}

static unsigned vmd_test_pinyin_escape_events;
static bool vmd_test_pinyin_escape_target;
static bool vmd_test_pinyin_escape_marked;
static NSString *vmd_test_pinyin_last_resign_source;

static void vmd_test_observe_pinyin_escape(void *handle) {
    NSWindow *window = handle;
    [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResignKeyNotification object:window
                                                    queue:nil usingBlock:^(NSNotification *note) {
        vmd_test_pinyin_last_resign_source = [NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier copy];
    }];
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        if (event.keyCode == kVK_Escape) {
            vmd_test_pinyin_escape_events++;
            vmd_test_pinyin_escape_target = event.window == window;
            NSResponder *responder = window.firstResponder;
            vmd_test_pinyin_escape_marked = [responder isKindOfClass:NSTextView.class] &&
                [(NSTextView *)responder hasMarkedText];
        }
        return event;
    }];
}

static bool vmd_test_pinyin_window_has_focus(void *handle) {
    return NSApp.isActive && [(NSWindow *)handle isKeyWindow];
}

static bool vmd_test_pinyin_activate_finder(void) {
    NSRunningApplication *finder = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.finder"].firstObject;
    return finder && [finder activateWithOptions:NSApplicationActivateIgnoringOtherApps];
}

static bool vmd_test_pinyin_finder_is_active(void) {
    return [NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqualToString:@"com.apple.finder"];
}

static bool vmd_test_pinyin_other_app_is_active(void) {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    return front && front.processIdentifier != getpid() && !NSApp.isActive;
}

static void vmd_test_pinyin_command_modifier(bool pressed) {
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, kVK_Command, pressed);
    if (event) {
        CGEventSetType(event, kCGEventFlagsChanged);
        CGEventSetFlags(event, pressed ? kCGEventFlagMaskCommand : 0);
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
    }
}

static void vmd_test_pinyin_switch_app(void) {
    vmd_test_pinyin_command_modifier(true);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        vmd_test_ime_key(kVK_Tab, kCGEventFlagMaskCommand);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        vmd_test_pinyin_command_modifier(false);
    });
}

static void vmd_test_pinyin_escape(void) {
    vmd_test_pinyin_escape_events = 0;
    vmd_test_pinyin_escape_target = false;
    vmd_test_pinyin_escape_marked = false;
    vmd_test_ime_key(kVK_Escape, 0);
}

static void vmd_test_log_pinyin_escape(void *handle) {
    NSWindow *window = handle;
    NSString *frontmost = NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier;
    NSString *key = NSApp.keyWindow ? NSStringFromClass(NSApp.keyWindow.class) : @"none";
    fprintf(stderr, "Pinyin Escape events=%u, document window=%d, marked at keydown=%d, document key window=%d, active=%d, key window=%s, frontmost=%s (pid %d, test pid %d), frontmost on resign=%s\n",
            vmd_test_pinyin_escape_events, vmd_test_pinyin_escape_target,
            vmd_test_pinyin_escape_marked, window.isKeyWindow, NSApp.isActive, key.UTF8String,
            (frontmost ?: @"none").UTF8String, NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier,
            getpid(), (vmd_test_pinyin_last_resign_source ?: @"none").UTF8String);
}

static bool vmd_test_ime_click_view(void *handle, const char *identifier) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, [NSString stringWithUTF8String:identifier]);
    if (!view || !NSApp.isActive || !window.isKeyWindow) return false;
    // An unclipped view can report the entire window in its visibleRect.
    NSRect target = NSIntersectionRect(view.bounds, view.visibleRect);
    if (NSIsEmptyRect(target)) return false;
    NSPoint center = NSMakePoint(NSMidX(target), NSMidY(target));
    NSPoint screen = [window convertPointToScreen:[view convertPoint:center toView:nil]];
    NSView *content = window.contentView;
    NSPoint point = [content.superview convertPoint:[window convertPointFromScreen:screen] fromView:nil];
    NSView *hit = [content hitTest:point];
    if (hit != view && ![hit isDescendantOf:view]) return false;
    CGPoint pointer = CGPointMake(screen.x, NSMaxY(NSScreen.screens.firstObject.frame) - screen.y);
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    for (int press = 1; press >= 0; press--) {
        CGEventRef event = CGEventCreateMouseEvent(source, press ? kCGEventLeftMouseDown : kCGEventLeftMouseUp,
                                                   pointer, kCGMouseButtonLeft);
        if (event) {
            CGEventSetIntegerValueField(event, kCGMouseEventClickState, 1);
            CGEventPost(kCGHIDEventTap, event);
            CFRelease(event);
        }
    }
    if (source) CFRelease(source);
    return true;
}

static void vmd_test_ime_watch_for_modal(void *handle) {
    NSWindow *window = handle;
    NSTimer *watch = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
        if (NSApp.modalWindow || window.attachedSheet) {
            fprintf(stderr, "Unexpected dialog in Pinyin regression: %s\n",
                    (NSApp.modalWindow ?: window.attachedSheet).title.UTF8String);
            exit(1);
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:watch forMode:NSRunLoopCommonModes];
    [NSRunLoop.mainRunLoop addTimer:watch forMode:NSModalPanelRunLoopMode];
}
