#pragma once
#import <AppKit/AppKit.h>

// Only the two body responders represent fragments of a larger text.
static bool (*VMDSelectBody)(const char *);
static void vmd_set_select_body(bool (*selectBody)(const char *)) {
    VMDSelectBody = selectBody;
}

static BOOL vmd_select_body(NSTextView *view) {
    return VMDSelectBody && view.window.firstResponder == view && !view.hasMarkedText &&
        view.identifier.length && VMDSelectBody(view.identifier.UTF8String);
}
