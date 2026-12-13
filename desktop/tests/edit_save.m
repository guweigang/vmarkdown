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
