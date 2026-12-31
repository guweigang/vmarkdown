static bool vmd_test_dark_window(void *raw) {
    NSWindow *w=raw;
    return [[w.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
}
static bool vmd_test_clear_controls(void *raw) {
    NSWindow *w=raw;
    NSView *root=w.contentView;
    for (NSString *identifier in @[@"read-only",@"style:templates",@"style:check",@"inspector:back"]) {
        NSView *view=vmd_test_view(root,identifier);
        if (!view) {NSLog(@"missing %@",identifier); return false;}
        NSPoint p=[view convertPoint:NSMakePoint(NSMidX(view.bounds),NSMidY(view.bounds)) toView:root.superview];
        NSView *hit=[root hitTest:p];
        if (hit!=view && ![hit isDescendantOf:view]) {NSLog(@"%@ hit %@",identifier,hit); return false;}
    }
    NSMenu *menu=vmd_test_menu(@"View")?:vmd_test_menu(@"视图");
    NSMenuItem *item=[menu itemWithTitle:@"Styles Pane"]?:[menu itemWithTitle:@"样式窗格"];
    return item.enabled && item.state==NSControlStateValueOn;
}
static void vmd_test_result_keys(NSWindow *panel, NSSearchField *query, NSTableView *list) {
    NSCAssert(query && panel.initialFirstResponder == query, @"Search should receive initial focus");
    NSCAssert(list.style == NSTableViewStyleInset && !list.usesAlternatingRowBackgroundColors, @"Unexpected result style");
    if (list.numberOfRows < 2) return;
    NSTextView *editor=(NSTextView *)[panel fieldEditor:YES forObject:query];
    NSCAssert([query.delegate control:query textView:editor doCommandBySelector:@selector(moveDown:)] &&
        list.selectedRow == 1, @"Down should select the next result");
    NSCAssert([query.delegate control:query textView:editor doCommandBySelector:@selector(moveUp:)] &&
        list.selectedRow == 0, @"Up should select the prior result");
}
static void vmd_test_choose_command(int stage) {
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.18 repeats:NO block:^(NSTimer *t) {
        NSWindow *panel=NSApp.modalWindow;
        NSCAssert(vmd_test_dark_window(panel)==(stage!=2),@"Wrong panel theme");
        if (stage==1 || stage==2) {
            NSButton *close=(NSButton *)vmd_test_view(panel.contentView,@"workbench-close");
            NSCAssert(close,@"Missing workbench");
            NSTableView *list=(NSTableView *)vmd_test_view(panel.contentView,@"macro-rows");
            NSCAssert(list.numberOfRows > 0, @"Missing workbench rows");
            [list selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            [list layoutSubtreeIfNeeded];
            NSTableCellView *cell=[list viewAtColumn:0 row:0 makeIfNecessary:NO];
            NSCAssert(cell.textField.stringValue.length > 0, @"Missing workbench row label");
            NSRect label=[cell.textField convertRect:cell.textField.bounds toView:list];
            NSCAssert(fabs(NSMidY(label) - NSMidY([list rectOfRow:0])) <= 1,
                @"Workbench label does not align with its selected row");
            vmd_test_result_keys(panel,(NSSearchField *)vmd_test_view(panel.contentView,@"workbench-search"),list);
            [close performClick:nil];
            return;
        }
        NSSearchField *query=(NSSearchField *)vmd_test_view(panel.contentView,@"commands-query");
        NSTableView *list=(NSTableView *)vmd_test_view(panel.contentView,@"commands-list");
        NSCAssert(query && list.numberOfRows>10,@"No command list");
        vmd_test_result_keys(panel,query,list);
        query.stringValue=@"styles pane";
        [query.delegate controlTextDidChange:nil];
        NSCAssert(list.numberOfRows==1,@"Unexpected filter count %ld",list.numberOfRows);
        [(NSButton *)vmd_test_view(panel.contentView,@"commands-run") performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}
static bool vmd_test_paragraph_menu(void *raw, double x, double y) {
    NSWindow *w=raw;
    NSView *root=w.contentView;
    NSPoint p=[root convertPoint:NSMakePoint(x,root.isFlipped?y:NSHeight(root.bounds)-y) toView:nil];
    __block BOOL found=NO;
    id observer=[NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        NSMenu *menu=note.object;
        BOOL paragraph=NO, styles=NO;
        for (NSMenuItem *item in menu.itemArray) {
            paragraph |= [item.title hasPrefix:@"段落与制表位"];
            styles |= [item.title hasPrefix:@"样式窗格"];
        }
        found |= paragraph && styles;
        [menu performSelector:@selector(cancelTracking) withObject:nil afterDelay:0.05 inModes:@[NSEventTrackingRunLoopMode]];
    }];
    [NSApp sendEvent:[NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:p modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1]];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    return found;
}

static bool vmd_test_ruler(void *raw, bool visible) {
    NSView *root=((NSWindow *)raw).contentView;
    NSView *ruler=vmd_test_view(root,@"layout-ruler");
    NSMenu *menu=vmd_test_menu(@"View")?:vmd_test_menu(@"视图");
    NSMenuItem *entry=[menu itemWithTitle:@"Horizontal Ruler"]?:[menu itemWithTitle:@"水平标尺"];
    if (!entry.enabled || (entry.state==NSControlStateValueOn)!=visible) return false;
    if (!visible) return !ruler;
    NSView *handle=vmd_test_view(root,@"ruler:0:left");
    if (!ruler || !handle || ruler.isHiddenOrHasHiddenAncestor || NSHeight(ruler.bounds)<30) return false;
    NSPoint p=[handle convertPoint:NSMakePoint(NSMidX(handle.bounds),NSMidY(handle.bounds)) toView:root.superview];
    NSView *hit=[root hitTest:p];
    return hit==handle || [hit isDescendantOf:handle];
}
