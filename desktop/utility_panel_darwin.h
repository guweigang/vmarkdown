#pragma once
#import <AppKit/AppKit.h>

// Keep the field editor active so typing resumes after browsing results.
static BOOL mdx_browse_results(NSTableView *list, SEL command) {
    if (command != @selector(moveDown:) && command != @selector(moveUp:)) return NO;
    NSInteger row = list.selectedRow + (command == @selector(moveDown:) ? 1 : -1);
    if (row >= 0 && row < list.numberOfRows) {
        [list selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        [list scrollRowToVisible:row];
    }
    return YES;
}

static void mdx_result_list(NSScrollView *scroll, NSTableView *list) {
    scroll.borderType = NSNoBorder;
    scroll.wantsLayer = YES;
    scroll.layer.cornerRadius = 10;
    scroll.layer.masksToBounds = YES;
    list.style = NSTableViewStyleInset;
    list.rowHeight = 32;
    list.intercellSpacing = NSMakeSize(6, 2);
    list.usesAlternatingRowBackgroundColors = NO;
    list.allowsColumnReordering = NO;
}
