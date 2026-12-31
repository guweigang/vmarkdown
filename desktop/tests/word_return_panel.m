#pragma once
#import "../docx_compare_darwin.h"

// Drive only the test process's own modal panel, without synthesizing
// keyboard events or relying on Accessibility permissions.
@interface MDXReturnPanel (StructureTest)
- (void)mdxTestChoices:(NSNumber *)mode;
@end
@implementation MDXReturnPanel (StructureTest)
- (void)mdxTestChoices:(NSNumber *)mode {
    if (NSApp.modalWindow != self || list.numberOfRows != 5 || primary.enabled ||
        ![summary.stringValue containsString:@"冲突"]) {
        [NSApp abortModal];
        return;
    }
    if (mode.intValue==3) {
        [useSafe performClick:nil];
        if (![decisions isEqual:@[@0,@1,@1,@1,@1]] || useSafe.enabled) { [NSApp abortModal]; return; }
        filter.selectedSegment=1;
        [self reloadItems:filter];
        if (list.numberOfRows!=1 || useSafe.enabled) { [NSApp abortModal]; return; }
        [keepLocal performClick:nil];
        filter.selectedSegment=2;
        [self reloadItems:filter];
        if (list.numberOfRows!=0 || pick.enabled || !primary.enabled) { [NSApp abortModal]; return; }
        [undoBatch performClick:nil];
        if (list.numberOfRows!=1 || pick.selectedSegment!=0) { [NSApp abortModal]; return; }
        filter.selectedSegment=0;
        [self reloadItems:filter];
        [self selectIndex:3];
        pick.selectedSegment=0;
        [self decide:pick];
        filter.selectedSegment=2;
        [self reloadItems:filter];
        [self selectIndex:1];
        if (![beforeText.string isEqual:items[3][@"local"]]) { [NSApp abortModal]; return; }
        pick.selectedSegment=2;
        [self decide:pick];
        [useSafe performClick:nil];
        [primary performClick:nil];
        return;
    }
    for (NSInteger i=0; i<5; i++) {
        [list selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
        if (pick.selectedSegment != 0 || ![heading.stringValue containsString:items[i][@"label"]] ||
            ![beforeText.string isEqual:items[i][@"local"]] ||
            ![afterText.string isEqual:items[i][@"remote"]]) {
            [NSApp abortModal];
            return;
        }
        pick.selectedSegment = i==0 && mode.intValue!=1 ? 2 : 1;
        [pick sendAction:pick.action to:pick.target];
    }
    if (!primary.enabled) { [NSApp abortModal]; return; }
    if (!mode.intValue) [self cancelOperation:nil];
    else [primary performClick:nil];
}
@end

static bool mdx_test_structure_panel(const char *data) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        for (NSNumber *mode in @[@1,@2,@0,@3]) {
            MDXReturnPanel *panel=[[MDXReturnPanel alloc] initWithContentRect:NSMakeRect(0,0,800,518)
                styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
            [panel performSelector:@selector(mdxTestChoices:) withObject:mode afterDelay:0.1
                           inModes:@[NSModalPanelRunLoopMode]];
            NSArray *result=[panel compare:rows skipped:0 chinese:YES];
            BOOL ok = mode.intValue==3 ? [result isEqual:@[@0,@1,@1,@2,@1]] : mode.intValue ? [result isEqual:@[mode,@1,@1,@1,@1]] : result==nil;
            [panel release];
            if (!ok) return false;
        }
        return true;
    }
}
