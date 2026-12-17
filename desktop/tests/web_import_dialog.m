static bool VMDTestLongURLWasScrollable;
static bool VMDTestURLWasClicked;

static void vmd_test_schedule_web_import_input(const char *raw) {
    NSString *url = [NSString stringWithUTF8String:raw];
    VMDTestLongURLWasScrollable = false;
    VMDTestURLWasClicked = false;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *unused) {
        NSWindow *window = NSApp.modalWindow;
        NSResponder *responder = window.firstResponder;
        if (![responder isKindOfClass:[NSTextView class]]) {
            NSLog(@"URL dialog did not initially focus the text view (responder class %@).", [responder class]);
            [NSApp abortModal];
            return;
        }
        NSTextView *input = (NSTextView *)responder;
        NSScrollView *scroll = input.enclosingScrollView;
        [window makeFirstResponder:window];
        NSPoint point = [scroll convertPoint:NSMakePoint(NSMidX(scroll.bounds), NSMidY(scroll.bounds))
                                      toView:nil];
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:point modifierFlags:0
            timestamp:now + 0.01 windowNumber:window.windowNumber context:nil eventNumber:2 clickCount:1 pressure:0];
        [NSApp postEvent:up atStart:YES];
        NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point modifierFlags:0
            timestamp:now windowNumber:window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
        [NSApp sendEvent:down];
        VMDTestURLWasClicked = window.firstResponder == input;
        if (!VMDTestURLWasClicked) {
            NSLog(@"Click in the URL field did not focus the text view (responder class %@).", [window.firstResponder class]);
            [NSApp abortModal];
            return;
        }
        NSString *first = [url substringToIndex:1];
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
            timestamp:now windowNumber:window.windowNumber context:nil characters:first
            charactersIgnoringModifiers:first isARepeat:NO keyCode:4];
        [NSApp postEvent:key atStart:NO];
        NSTimer *fill = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *unused) {
            if (NSApp.modalWindow != window) return;
            if (![input.string isEqualToString:first]) {
                NSLog(@"The URL field did not receive the typed character after clicking.");
                [NSApp abortModal];
                return;
            }
            [input insertText:[url substringFromIndex:1] replacementRange:NSMakeRange(NSNotFound, 0)];
            [input.layoutManager ensureLayoutForTextContainer:input.textContainer];
            NSRect wrapped = [input.layoutManager usedRectForTextContainer:input.textContainer];
            [input scrollRangeToVisible:NSMakeRange(input.string.length, 0)];
            VMDTestLongURLWasScrollable = scroll.hasVerticalScroller && !scroll.hasHorizontalScroller
                && NSWidth(wrapped) <= input.textContainer.containerSize.width
                && NSHeight(wrapped) > scroll.contentSize.height
                && scroll.contentView.bounds.origin.y > 0;
            [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
                timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
                context:nil characters:@"\r" charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36] atStart:NO];
        }];
        [NSRunLoop.mainRunLoop addTimer:fill forMode:NSModalPanelRunLoopMode];
        NSTimer *timeout = [NSTimer timerWithTimeInterval:1 repeats:NO block:^(NSTimer *unused) {
            if (NSApp.modalWindow == window) {
                NSLog(@"Return did not close the focused URL dialog.");
                [NSApp abortModal];
            }
        }];
        [NSRunLoop.mainRunLoop addTimer:timeout forMode:NSModalPanelRunLoopMode];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool vmd_test_long_web_import_scrolls(void) {
    return VMDTestURLWasClicked && VMDTestLongURLWasScrollable;
}

static bool VMDTestPluginErrorDetailsMatched;

static void vmd_test_schedule_plugin_error_details(const char *location, const char *message) {
    NSString *expectedLocation = [NSString stringWithUTF8String:location];
    NSString *expectedMessage = [NSString stringWithUTF8String:message];
    VMDTestPluginErrorDetailsMatched = false;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *unused) {
        NSWindow *window = NSApp.modalWindow;
        if (!window) return;
        NSView *view = vmd_test_view(window.contentView, @"plugin-error-detail");
        if ([view isKindOfClass:NSTextView.class]) {
            NSTextView *text = (NSTextView *)view;
            VMDTestPluginErrorDetailsMatched = text.enclosingScrollView != nil && text.selectable && !text.editable
                && [text.string hasPrefix:[expectedLocation stringByAppendingString:@"\n\n"]]
                && [text.string containsString:expectedMessage] && [text.string containsString:@"at run"];
        }
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool vmd_test_plugin_error_details_matched(void) {
    return VMDTestPluginErrorDetailsMatched;
}

static bool VMDTestPluginSourceWasLinked;
static bool VMDTestPluginDraftPromptSeen;

static void vmd_test_schedule_plugin_source_click(const char *location, bool replaceDraft) {
    NSString *expected = [NSString stringWithUTF8String:location];
    VMDTestPluginSourceWasLinked = false;
    VMDTestPluginDraftPromptSeen = false;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *unused) {
        NSWindow *window = NSApp.modalWindow;
        if (!window) return;
        NSTextView *text = (NSTextView *)vmd_test_view(window.contentView, @"plugin-error-detail");
        if (![text isKindOfClass:NSTextView.class] || ![text.string hasPrefix:expected]
            || ![text.textStorage attribute:NSLinkAttributeName atIndex:0 effectiveRange:NULL]) {
            [NSApp abortModal];
            return;
        }
        VMDTestPluginSourceWasLinked = true;
        [text.layoutManager ensureLayoutForTextContainer:text.textContainer];
        NSRange glyph = [text.layoutManager glyphRangeForCharacterRange:NSMakeRange(0, 1)
                                                   actualCharacterRange:NULL];
        NSRect box = [text.layoutManager boundingRectForGlyphRange:glyph inTextContainer:text.textContainer];
        NSPoint origin = text.textContainerOrigin;
        NSPoint point = [text convertPoint:NSMakePoint(origin.x + NSMidX(box), origin.y + NSMidY(box))
                                    toView:nil];
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        for (NSInteger up = 0; up < 2; up++) {
            NSEvent *event = [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
                location:point modifierFlags:0 timestamp:now + up * 0.01 windowNumber:window.windowNumber
                context:nil eventNumber:up + 1 clickCount:1 pressure:up ? 0 : 1];
            [NSApp postEvent:event atStart:NO];
        }
        NSTimer *confirm = [NSTimer timerWithTimeInterval:0.4 repeats:NO block:^(NSTimer *unused) {
            if (NSApp.modalWindow && NSApp.modalWindow != window) {
                VMDTestPluginDraftPromptSeen = true;
                [NSApp stopModalWithCode:replaceDraft ? NSAlertFirstButtonReturn : NSAlertSecondButtonReturn];
            } else if (NSApp.modalWindow == window) {
                [NSApp abortModal];
            }
        }];
        [NSRunLoop.mainRunLoop addTimer:confirm forMode:NSModalPanelRunLoopMode];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool vmd_test_plugin_source_prompt_seen(void) {
    return VMDTestPluginSourceWasLinked && VMDTestPluginDraftPromptSeen;
}
