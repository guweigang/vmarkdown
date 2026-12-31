static bool VMDTestLongURLWasScrollable;
static bool VMDTestURLWasClicked;

static void vmd_test_schedule_web_import_input(void *handle, const char *raw) {
    NSWindow *parent = handle;
    NSString *url = [NSString stringWithUTF8String:raw];
    VMDTestLongURLWasScrollable = false;
    VMDTestURLWasClicked = false;
    // Do not type until the test app has regained activation. Leave the
    // sheet's first responder untouched so a real focus regression fails.
    __block NSInteger attempts = 0;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        NSWindow *window = parent.attachedSheet;
        if (window && !NSApp.isActive && ++attempts < 6) {
            [NSApp activateIgnoringOtherApps:YES];
            return;
        }
        [timer invalidate];
        NSResponder *responder = window.firstResponder;
        if (!window.isKeyWindow || ![responder isKindOfClass:[NSTextView class]]) {
            NSLog(@"URL dialog did not initially focus the text view (responder class %@, active %d, key %@).", [responder class], NSApp.isActive, NSApp.keyWindow);
            [parent endSheet:window returnCode:NSModalResponseCancel];
            return;
        }
        NSTextView *input = (NSTextView *)responder;
        NSScrollView *scroll = input.enclosingScrollView;
        NSString *first = [url substringToIndex:1];
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil characters:first
            charactersIgnoringModifiers:first isARepeat:NO keyCode:4];
        [NSApp postEvent:key atStart:NO];
        NSTimer *fill = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *unused) {
            if (parent.attachedSheet != window) return;
            if (![input.string isEqualToString:first]) {
                NSLog(@"The URL field did not receive the first typed character on open, before any click.");
                [parent endSheet:window returnCode:NSModalResponseCancel];
                return;
            }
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
                [parent endSheet:window returnCode:NSModalResponseCancel];
                return;
            }
            [input setSelectedRange:NSMakeRange(input.string.length, 0)];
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
        [NSRunLoop.mainRunLoop addTimer:fill forMode:NSRunLoopCommonModes];
        NSTimer *timeout = [NSTimer timerWithTimeInterval:1 repeats:NO block:^(NSTimer *unused) {
            if (parent.attachedSheet == window) {
                NSLog(@"Return did not close the focused URL dialog.");
                [parent endSheet:window returnCode:NSModalResponseCancel];
            }
        }];
        [NSRunLoop.mainRunLoop addTimer:timeout forMode:NSRunLoopCommonModes];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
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

static void vmd_test_schedule_plugin_source_click(const char *location) {
    NSString *expected = [NSString stringWithUTF8String:location];
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *unused) {
        NSWindow *window = NSApp.modalWindow;
        if (!window) return;
        NSTextView *text = (NSTextView *)vmd_test_view(window.contentView, @"plugin-error-detail");
        if (![text isKindOfClass:NSTextView.class] || ![text.string hasPrefix:expected]
            || ![text.textStorage attribute:NSLinkAttributeName atIndex:0 effectiveRange:NULL]) {
            [NSApp abortModal];
            return;
        }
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
            if (NSApp.modalWindow == window) [NSApp abortModal];
        }];
        [NSRunLoop.mainRunLoop addTimer:confirm forMode:NSModalPanelRunLoopMode];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_macro_properties(const char *path) {
    NSString *snapshot = @(path);
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *unused) {
        NSWindow *window = NSApp.modalWindow;
        if (snapshot.length) vmd_test_snapshot(window, snapshot.UTF8String);
        [window makeFirstResponder:nil];
        [(NSTextField *)vmd_test_view(window.contentView, @"macro-name") setStringValue:@"整理"];
        [(NSTextField *)vmd_test_view(window.contentView, @"macro-title") setStringValue:@"整理标题"];
        [(NSButton *)vmd_test_view(window.contentView, @"macro-selection") setState:NSControlStateValueOn];
        [(NSPopUpButton *)vmd_test_view(window.contentView, @"macro-shortcut") selectItemAtIndex:3];
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void *vmd_test_recorder(void) {
    for (NSWindow *window in NSApp.windows)
        if (window.visible && [window isKindOfClass:NSClassFromString(@"VMDRecorder")]) return window;
    return NULL;
}

static bool vmd_test_record_step(int tag) {
    NSWindow *panel = vmd_test_recorder();
    for (NSButton *b in panel.contentView.subviews) {
        if (![b isKindOfClass:NSButton.class]) continue;
        NSString *action = tag == -1 ? @"complete:" : tag == -2 ? @"remove:" : tag == -3 ? @"editSteps:" : @"addStep:";
        if (b.action == NSSelectorFromString(action) && (tag < 0 || tag == b.tag)) {
            if (!b.enabled) return false;
            return [b sendAction:b.action to:b.target];
        }
    }
    return false;
}

// Send an in-table drag through the actual pasteboard and drop handlers.
@interface VMDTestStepDrag : NSObject
@property(assign) NSTableView *draggingSource;
@property(assign) NSPasteboard *draggingPasteboard;
@end
@implementation VMDTestStepDrag
@end

static void vmd_test_steps(int mode, const char *path) {
    NSString *snapshot = @(path);
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.18 repeats:NO block:^(NSTimer *unused) {
        NSWindow *panel = NSApp.modalWindow;
        NSView *view = panel.contentView;
        NSTableView *list = (NSTableView *)vmd_test_view(view, @"steps-list");
        NSButton *done = (NSButton *)vmd_test_view(view, @"steps-done");
        if (!list) { NSLog(@"Expected step editor, got %@",panel.class); [NSApp stopModalWithCode:NSModalResponseCancel]; return; }
        if (mode == 5) {
            NSPopUpButton *actions = (NSPopUpButton *)vmd_test_view(view,@"steps-actions");
            NSButton *add = (NSButton *)vmd_test_view(view,@"steps-add");
            void (^append)(NSInteger) = ^(NSInteger i) {
                // Commit the shared text editor before switching the row it edits.
                [panel makeFirstResponder:nil];
                [actions selectItemAtIndex:i];
                NSInteger before = list.numberOfRows;
                if (!add.enabled || ![add sendAction:add.action to:add.target] || list.numberOfRows <= before)
                    NSLog(@"Failed to append step %ld after %ld rows",(long)i,(long)before);
            };
            void (^fill)(NSString *,NSString *) = ^(NSString *key,NSString *value) {
                NSTextField *field = (NSTextField *)vmd_test_view(view,key);
                [panel makeFirstResponder:nil];
                field.stringValue = value;
                [field.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:field]];
            };
            append(13);
            fill(@"steps-first",@"客户");
            append(14);
            NSPopUpButton *source = (NSPopUpButton *)vmd_test_view(view,@"steps-source");
            [source selectItemAtIndex:1];
            [source sendAction:source.action to:source.target];
            fill(@"steps-value",@"星河");
            if (done.enabled) { NSLog(@"Empty branch accepted"); [NSApp stopModalWithCode:NSModalResponseCancel]; return; }
            append(0);
            append(10);
            // Use the editor's real menu, including its explicit target and field.
            NSButton *insert = (NSButton *)vmd_test_view(view,@"steps-first-insert");
            NSMenu *menu = [(id)panel variableMenuForButton:insert];
            NSMenuItem *item = [menu itemWithTitle:@"客户"];
            if (!insert || !item || !item.target || item.representedObject != insert) {
                NSLog(@"Missing prefix button or variable menu item");
                [NSApp stopModalWithCode:NSModalResponseCancel];
                return;
            }
            [item.target performSelector:item.action withObject:item];
            [panel makeFirstResponder:nil];
            [list selectRowIndexes:[NSIndexSet indexSetWithIndex:4] byExtendingSelection:NO];
            append(2);
        } else if (mode == 4) {
            [(NSButton *)vmd_test_view(view, @"steps-business") performClick:nil];
        } else if (mode == 3) {
            [(NSButton *)vmd_test_view(view, @"steps-example") performClick:nil];
        } else if (mode == 0) {
            NSPopUpButton *actions = (NSPopUpButton *)vmd_test_view(view, @"steps-actions");
            [actions selectItemAtIndex:9];
            [(NSButton *)vmd_test_view(view, @"steps-add") performClick:nil];
            if (done.enabled) { [NSApp stopModalWithCode:NSModalResponseCancel]; return; }
            NSPopUpButton *condition = (NSPopUpButton *)vmd_test_view(view, @"steps-condition");
            [condition selectItemAtIndex:1];
            [condition sendAction:condition.action to:condition.target];
            for (NSString *key in @[@"steps-first",@"steps-second",@"steps-value"]) {
                NSTextField *field = (NSTextField *)vmd_test_view(view,key);
                [field setStringValue:[key isEqual:@"steps-second"] ? @" " : @"  "];
                [field.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:field]];
            }
            NSStepper *count = (NSStepper *)vmd_test_view(view, @"steps-repeat");
            count.integerValue = 3;
            [count sendAction:count.action to:count.target];
            VMDTestStepDrag *drag = [[[VMDTestStepDrag alloc] init] autorelease];
            drag.draggingSource = list;
            drag.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
            id<NSTableViewDataSource> data = list.dataSource;
            BOOL moved = [data tableView:list writeRowsWithIndexes:[NSIndexSet indexSetWithIndex:2] toPasteboard:drag.draggingPasteboard] &&
                [data tableView:list validateDrop:(id)drag proposedRow:0 proposedDropOperation:NSTableViewDropAbove] == NSDragOperationMove &&
                [data tableView:list acceptDrop:(id)drag row:0 dropOperation:NSTableViewDropAbove];
            [drag.draggingPasteboard releaseGlobally];
            if (!moved || list.selectedRow != 0) { [NSApp stopModalWithCode:NSModalResponseCancel]; return; }
        } else {
            [(NSButton *)vmd_test_view(view, @"steps-down") performClick:nil];
            if (mode == 1) {
                [(NSButton *)vmd_test_view(view, @"steps-cancel") performClick:nil];
                return;
            }
        }
        if (snapshot.length) vmd_test_snapshot(panel, snapshot.UTF8String);
        if (done.enabled) [done sendAction:done.action to:done.target];
        else {
            NSLog(@"Step test %d failed: %@, rows=%@",mode,[[panel valueForKey:@"notice"] stringValue],[panel valueForKey:@"rows"]);
            [NSApp stopModalWithCode:NSModalResponseCancel];
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool VMDParameterFormSeen;
static bool vmd_test_saw_form(void) { return VMDParameterFormSeen; }
static void vmd_test_prompt(int mode, const char *path) {
    VMDParameterFormSeen = false;
    NSString *snapshot = @(path);
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.12 repeats:NO block:^(NSTimer *unused) {
        NSWindow *panel = NSApp.modalWindow;
        if (!panel) return;
        NSTextField *client = (NSTextField *)vmd_test_view(panel.contentView,@"macro-input-0");
        NSTextField *channel = (NSTextField *)vmd_test_view(panel.contentView,@"macro-input-1");
        [panel makeFirstResponder:nil];
        VMDParameterFormSeen = (client && channel && [@[@"星河",@"Acme"] containsObject:client.stringValue]
            && [@[@"外部",@"External"] containsObject:channel.stringValue]);
        if (snapshot.length) vmd_test_snapshot(panel, snapshot.UTF8String);
        client.stringValue = @"A\"中{{x}}";
        if (mode == 2) channel.stringValue = @"other";
        [NSApp stopModalWithCode:mode ? NSAlertFirstButtonReturn : NSAlertSecondButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static BOOL VMDTestBrowsed, VMDTestPlayed, VMDTestJumped;
static bool vmd_test_in_modal(void) { return NSApp.modalWindow != nil; }
static bool vmd_test_debug_navigation(void) {
    if (!VMDTestPlayed || !VMDTestJumped) NSLog(@"Debug navigation played=%d jumped=%d",VMDTestPlayed,VMDTestJumped);
    return VMDTestBrowsed && VMDTestPlayed && VMDTestJumped; }

static void vmd_test_gallery(const char *path) {
    NSString *snapshot = @(path);
    VMDTestBrowsed = VMDTestPlayed = VMDTestJumped = NO;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.16 repeats:NO block:^(NSTimer *unused) {
        NSWindow *panel = NSApp.modalWindow;
        NSView *view = panel.contentView;
        NSTableView *list = (NSTableView *)vmd_test_view(view,@"macro-rows");
        NSSegmentedControl *scope = (NSSegmentedControl *)vmd_test_view(view,@"templates-filter");
        NSSearchField *search = (NSSearchField *)vmd_test_view(view,@"templates-search");
        NSButton *use = (NSButton *)vmd_test_view(view,@"templates-use");
        if (snapshot.length) vmd_test_snapshot(panel,snapshot.UTF8String);
        scope.selectedSegment = 2;
        [scope sendAction:scope.action to:scope.target];
        BOOL ok = list.numberOfRows == 1;
        scope.selectedSegment = 1;
        search.stringValue = @"missing-template";
        [scope sendAction:scope.action to:scope.target];
        ok = ok && list.numberOfRows == 0 && !use.enabled;
        search.stringValue = [panel.title containsString:@"宏"] ? @"空格" : @"spaces";
        [scope sendAction:scope.action to:scope.target];
        VMDTestBrowsed = ok && list.numberOfRows == 1 && use.enabled;
        if (VMDTestBrowsed) [use performClick:nil];
        else [NSApp stopModal];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}
static void vmd_test_debugger(const char *path) {
    NSString *snapshot = @(path);
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *unused) {
        NSWindow *panel = NSApp.modalWindow;
        NSView *view = panel.contentView;
        NSTableView *list = (NSTableView *)vmd_test_view(view,@"macro-rows");
        NSTextView *after = (NSTextView *)vmd_test_view(view,@"macro-after");
        BOOL ok = list.numberOfRows == 4 && list.selectedRow == 0 && [after.string isEqual:@"Project  notes"];
        [(NSButton *)vmd_test_view(view,@"trace-next") performClick:nil];
        ok = ok && list.selectedRow == 1 && [after.string isEqual:@"Project notes"];
        if (snapshot.length) vmd_test_snapshot(panel,snapshot.UTF8String);
        [(NSButton *)vmd_test_view(view,@"trace-back") performClick:nil];
        ok = ok && list.selectedRow == 0;
        [(NSButton *)vmd_test_view(view,@"trace-last") performClick:nil];
        VMDTestPlayed = ok && list.selectedRow == 3;
        if (!VMDTestPlayed) { [NSApp stopModal]; return; }
        NSTimer *inspect = [NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *unused) {
            NSView *editor = NSApp.modalWindow.contentView;
            NSTableView *steps = (NSTableView *)vmd_test_view(editor,@"steps-list");
            VMDTestJumped = steps && steps.selectedRow == 1;
            [NSApp stopModalWithCode:NSModalResponseCancel];
        }];
        [NSRunLoop.mainRunLoop addTimer:inspect forMode:NSModalPanelRunLoopMode];
        [(NSButton *)vmd_test_view(view,@"trace-edit") performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool VMDTestPreviewOnly;
static bool vmd_test_preview_only(void) { return VMDTestPreviewOnly; }
static void vmd_test_heading_trace(void) {
    VMDTestPreviewOnly = false;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *unused) {
        NSView *view = NSApp.modalWindow.contentView;
        NSTableView *list = (NSTableView *)vmd_test_view(view,@"macro-rows");
        NSTextView *before = (NSTextView *)vmd_test_view(view,@"macro-before");
        NSTextView *after = (NSTextView *)vmd_test_view(view,@"macro-after");
        VMDTestPreviewOnly = list.numberOfRows == 3 && [before.string isEqual:@"# 中文目录"] &&
            [after.string isEqual:@"## 中文目录"];
        NSButton *dismiss = (NSButton *)vmd_test_view(view,@"macro-dismiss");
        if (dismiss) [dismiss performClick:nil];
        else [NSApp stopModal];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_workbench(int stage) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *unused) {
        NSView *view = NSApp.modalWindow.contentView;
        NSTableView *list = (NSTableView *)vmd_test_view(view,@"macro-rows");
        NSButton *use = (NSButton *)vmd_test_view(view,@"workbench-use");
        NSButton *toggle = (NSButton *)vmd_test_view(view,@"workbench-toggle");
        NSButton *close = (NSButton *)vmd_test_view(view,@"workbench-close");
        NSButton *batch = (NSButton *)vmd_test_view(view,@"workbench-batch");
        NSTextView *details = (NSTextView *)vmd_test_view(view,@"workbench-details");
        switch (stage) {
        case 0:
            NSCAssert(list.numberOfRows>=6 && !batch.enabled,@"Selection cannot batch");
            [list selectRowIndexes:[NSIndexSet indexSetWithIndex:5] byExtendingSelection:NO];
            [toggle performClick:nil];
            [close performClick:nil];
            break;
        case 1: case 5:
            NSCAssert(list.numberOfRows==1 && batch.enabled,@"Missing favorite");
            vmd_test_workbench(stage+1);
            [batch performClick:nil];
            break;
        case 2: case 6:
            NSCAssert(list.numberOfRows==2 && use.enabled,@"Need two open documents");
            [toggle performClick:nil];
            [toggle performClick:nil];
            vmd_test_workbench(stage+1);
            [use performClick:nil];
            break;
        case 3: case 7:
            NSCAssert(list.numberOfRows==2 && use.enabled && [details.string containsString:@"+"],@"Missing preview");
            [list selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
            NSCAssert([details.string containsString:@"+"],@"Second preview");
            if (stage==3) [close performClick:nil];
            else { vmd_test_workbench(8); [use performClick:nil]; }
            break;
        case 8:
            [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
            break;
        case 10: case 11: {
            NSSegmentedControl *scope = (NSSegmentedControl *)vmd_test_view(view,@"workbench-filter");
            scope.selectedSegment = 2;
            [scope sendAction:scope.action to:scope.target];
            NSCAssert(list.numberOfRows==1 && batch.enabled,@"Missing personal template");
            if (stage==10) [use performClick:nil];
            else {
                NSButton *remove = (NSButton *)vmd_test_view(view,@"workbench-remove");
                vmd_test_workbench(8);
                [remove performClick:nil];
                NSCAssert(list.numberOfRows==1,@"Cancel must keep template");
                vmd_test_workbench(12);
                [remove performClick:nil];
                NSCAssert(list.numberOfRows==0,@"Confirmed deletion");
                [close performClick:nil];
            }
            break;
        }
        case 12:
            [NSApp stopModalWithCode:NSAlertSecondButtonReturn];
            break;
        case 9:
            NSCAssert(vmd_test_view(view,@"personal-name"),@"Missing template name");
            [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
            break;
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}
