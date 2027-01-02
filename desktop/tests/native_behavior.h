#pragma once
#import <AppKit/AppKit.h>

// Run commands against the mounted body view, comparing movement with an
// ordinary NSTextView. No CGEvents, input source changes or global clipboard.
static bool vmd_behavior_commands(void *object) {
    NSTextView *view = object;
    if (!view || !view.isSelectable || !view.isEditable) return false;
    NSTextView *reference = [[[NSTextView alloc] initWithFrame:view.frame] autorelease];
    reference.string = view.string;
    NSRange start = [view.string rangeOfString:@"beta"];
    if (start.location == NSNotFound) return false;
    for (NSString *name in @[@"moveWordForward:",@"moveWordBackward:",@"moveForwardAndModifySelection:",
            @"moveWordForwardAndModifySelection:",@"moveWordBackwardAndModifySelection:",
            @"moveToBeginningOfLine:",@"moveToEndOfLine:"]) {
        for (NSTextView *v in @[reference,view]) {
            v.selectedRange = NSMakeRange(start.location,0);
            [v doCommandBySelector:NSSelectorFromString(name)];
        }
        if (!NSEqualRanges(reference.selectedRange,view.selectedRange)) {
            NSLog(@"Different %@ expected %@ actual %@",name,NSStringFromRange(reference.selectedRange),NSStringFromRange(view.selectedRange));
            return false;
        }
    }
    view.selectedRange = start;
    if (![view.accessibilityRole isEqualToString:NSAccessibilityTextAreaRole] ||
        ![view.accessibilitySelectedText isEqualToString:@"beta"]) return false;
    NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
    BOOL wrote = [view writeSelectionToPasteboard:pb types:view.writablePasteboardTypes];
    BOOL copied = [[pb stringForType:NSPasteboardTypeString] isEqualToString:@"beta"];
    reference.string = @"";
    BOOL pasted = [reference readSelectionFromPasteboard:pb type:NSPasteboardTypeString];
    [pb releaseGlobally];
    return wrote && copied && pasted && [reference.string isEqual:@"beta"];
}

// Compare deletion granularity without touching the open document.
static bool vmd_behavior_local(void *object) {
    NSTextView *body = object;
    NSTextView *sample = [[[[body class] alloc] initWithFrame:body.frame] autorelease];
    NSTextView *control = [[[NSTextView alloc] initWithFrame:body.frame] autorelease];
    for (NSString *input in @[@"采购 e\u0301", @"报告👩🏽‍💻", @"报价 34.50 元", @"A 中文 word"]) {
        for (NSString *action in @[@"deleteBackward:",@"deleteWordBackward:",@"deleteForward:"]) {
            for (NSTextView *v in @[control,sample]) {
                v.string = input;
                v.selectedRange = NSMakeRange([action isEqual:@"deleteForward:"] ? 1 : input.length,0);
                [v doCommandBySelector:NSSelectorFromString(action)];
            }
            if (![control.string isEqual:sample.string] || !NSEqualRanges(control.selectedRange,sample.selectedRange)) return false;
        }
    }
    sample.string = @"采购报价";
    sample.selectedRange = NSMakeRange(2,2);
    [sample setMarkedText:@"jine" selectedRange:NSMakeRange(4,0) replacementRange:NSMakeRange(NSNotFound,0)];
    if (!sample.hasMarkedText) return false;
    [sample insertText:@"金额" replacementRange:NSMakeRange(NSNotFound,0)];
    return !sample.hasMarkedText && [sample.string isEqual:@"采购金额"];
}

static bool vmd_behavior_context(void *object) {
    NSTextView *view = object;
    if (!view.window.isKeyWindow || view.window.firstResponder != view) return false;
    NSRange before = view.selectedRange;
    NSRect rect = [view firstRectForCharacterRange:before actualRange:NULL];
    NSPoint point = [view.window convertPointFromScreen:NSMakePoint(NSMidX(rect), NSMidY(rect))];
    NSEvent *event = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:point
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:view.window.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:1];
    NSMenu *menu = [view menuForEvent:event];
    BOOL hasCopy = NO;
    for (NSMenuItem *item in menu.itemArray) if (item.action == @selector(copy:)) hasCopy = YES;
    return hasCopy && NSEqualRanges(before,view.selectedRange);
}

static bool vmd_test_body_visible(void *object, const char *token) {
    NSTextView *v = object;
    return [v isKindOfClass:NSClassFromString(@"VMDVisualTextView")] &&
        v.window.firstResponder == v && !v.hiddenOrHasHiddenAncestor && v.alphaValue == 1 &&
        [v.string containsString:[NSString stringWithUTF8String:token]];
}
