// clang -fblocks -framework Cocoa desktop/tests/workbench_panel.m -o /tmp/workbench-panel
#import "../workbench_darwin.h"

@interface MDXWorkbench (Regression)
- (void)exercise:(NSNumber *)mode;
@end
@implementation MDXWorkbench (Regression)
- (void)exercise:(NSNumber *)mode {
    filter.selectedSegment=mode.integerValue;
    [self configure:filter];
    question.stringValue=mode.integerValue?@"":@"纸箱的采购金额是多少？";
    [run performClick:nil];
    if (mode.integerValue==0) {
        if (target!=7 || ![details.string containsString:@"1200"] ||
            ![details.string containsString:@"数量"]) abort();
    } else if (mode.integerValue==2) {
        if (edits.count!=2 || ![edits[0][@"line"] isEqual:@9]) abort();
    } else if (edits.count!=1) abort();
    if (!writable && mode.integerValue) {
        if (primary.enabled) abort();
        [self cancelOperation:nil];
    } else {
        if (!primary.enabled) abort();
        [primary performClick:nil];
    }
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray *rows=@[
            @{@"line":@1,@"text":@"# 采购报告"},
            @{@"line":@5,@"text":@"| 项目 | 数量 | 金额 |"},
            @{@"line":@6,@"text":@"| --- | --- | --- |"},
            @{@"line":@7,@"text":@"| 纸箱 | 10 | 1200 |"},
            @{@"line":@9,@"text":@"请请核对采购购金额。",@"editable":@YES},
            @{@"line":@10,@"text":@"请务必核对报价。",@"editable":@YES}
        ];
        for (int i=0;i<6;i++) {
            MDXWorkbench *panel=[[MDXWorkbench alloc] initWithContentRect:NSMakeRect(0,0,740,540)
                styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
            [panel performSelector:@selector(exercise:) withObject:@(i%3) afterDelay:0.1
                           inModes:@[NSModalPanelRunLoopMode]];
            NSDictionary *answer=[panel openRows:rows chinese:YES writable:i<3];
            [panel release];
            // Modal events drain their own autorelease pools. The result must
            // still be serializable after the window is gone.
            if (i>3) { if (answer) return 1; continue; }
            if (![NSJSONSerialization isValidJSONObject:answer] ||
                ![answer[@"selection"] isEqual:@NO] || [answer[@"locate"] intValue]!=(i%3?0:7)) return 2;
            if (i%3 && [answer[@"edits"] count]!=i%3) return 3;
        }
    }
    return 0;
}
