#pragma once
#import <AppKit/AppKit.h>

@interface VMDReviewChoice : NSObject
@property NSInteger index;
@end
@implementation VMDReviewChoice
- (void)choose:(NSMenuItem *)sender { self.index = sender.tag; }
@end

static int vmd_review_popup(const char *data, int checked, int author, int split) {
    NSArray *titles = [NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    VMDReviewChoice *choice = [[[VMDReviewChoice alloc] init] autorelease];
    choice.index = -1;
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    for (NSInteger i=0;i<(NSInteger)titles.count;i++) {
        if (i==split || (split==4 && i==1)) [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *item = [menu addItemWithTitle:titles[i] action:@selector(choose:) keyEquivalent:@""];
        item.tag = i;
        item.target = choice;
        item.state = i==checked || i==author ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
    return (int)choice.index;
}

@interface VMDReviewProof : NSPanel {
    NSArray *pages;
    NSSegmentedControl *mode;
    NSButton *markdown;
    NSTextView *body;
    NSTextField *note;
    BOOL zh;
}
@end
@implementation VMDReviewProof
- (void)updatePage:(id)sender {
    BOOL raw = markdown.state==NSControlStateValueOn;
    NSScrollView *scroll = body.enclosingScrollView;
    CGFloat y = scroll.contentView.bounds.origin.y;
    body.font = raw ? [NSFont monospacedSystemFontOfSize:14 weight:NSFontWeightRegular] : [NSFont systemFontOfSize:16];
    body.string = pages[mode.selectedSegment+(raw?2:0)];
    body.textColor = NSColor.labelColor;
    BOOL warning = mode.selectedSegment==1 && [pages[4] length];
    note.stringValue = warning ? [NSString stringWithFormat:zh ? @"%@ 处修订重叠或无法定位，未合入，见文末。" : @"%@ overlapping or missing changes excluded. See the end.",pages[5]] :
        (zh ? @"只读预览 · 不会接受修订或保存文件" : @"Read only · Changes are neither accepted nor saved");
    note.textColor = warning ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
    if (warning) {
        NSString *label = zh ? @"未合入的修订" : @"Excluded changes";
        NSString *tail = [NSString stringWithFormat:@"\n\n──────────\n%@\n%@",label,pages[4]];
        [body.textStorage appendAttributedString:[[[NSAttributedString alloc] initWithString:tail
            attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13],NSForegroundColorAttributeName:NSColor.secondaryLabelColor}] autorelease]];
    }
    [body.layoutManager ensureLayoutForTextContainer:body.textContainer];
    [scroll.contentView scrollToPoint:NSMakePoint(0,MIN(y,MAX(0,body.frame.size.height-scroll.contentSize.height)))];
}
- (void)cancelOperation:(id)sender { [NSApp stopModal]; }
- (void)present:(NSArray *)data final:(BOOL)final chinese:(BOOL)chinese {
    zh = chinese;
    pages = data;
    self.title = zh ? @"审阅 · 只读预览" : @"Review · Read Only";
    self.releasedWhenClosed = NO;
    self.contentMinSize = NSMakeSize(540,330);
    mode = [NSSegmentedControl segmentedControlWithLabels:zh ? @[@"原稿",@"最终稿"] : @[@"Original",@"Final"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(updatePage:)];
    mode.identifier = @"proof-mode";
    mode.frame = NSMakeRect(18,514,220,30);
    mode.autoresizingMask = NSViewMinYMargin;
    mode.selectedSegment = final ? 1 : 0;
    [self.contentView addSubview:mode];
    markdown = [NSButton checkboxWithTitle:@"Markdown" target:self action:@selector(updatePage:)];
    markdown.frame = NSMakeRect(574,516,120,24);
    markdown.identifier = @"proof-markdown";
    markdown.autoresizingMask = NSViewMinYMargin|NSViewMinXMargin;
    [self.contentView addSubview:markdown];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0,52,720,450)] autorelease];
    scroll.autoresizingMask = NSViewWidthSizable|NSViewHeightSizable;
    scroll.hasVerticalScroller = YES;
    body = [[[NSTextView alloc] initWithFrame:scroll.contentView.bounds] autorelease];
    body.identifier = @"proof-text";
    body.editable = NO;
    body.textContainerInset = NSMakeSize(28,22);
    body.textContainer.widthTracksTextView = YES;
    body.autoresizingMask = NSViewWidthSizable;
    scroll.documentView = body;
    [self.contentView addSubview:scroll];
    note = [NSTextField labelWithString:@""];
    note.frame = NSMakeRect(18,16,565,22);
    note.autoresizingMask = NSViewWidthSizable;
    [self.contentView addSubview:note];
    NSButton *close = [NSButton buttonWithTitle:zh ? @"完成" : @"Done" target:self action:@selector(cancelOperation:)];
    close.identifier = @"proof-close";
    close.frame = NSMakeRect(600,9,104,34);
    close.autoresizingMask = NSViewMinXMargin;
    close.keyEquivalent = @"\033";
    [self.contentView addSubview:close];
    [self updatePage:nil];
    [self center];
    [NSApp runModalForWindow:self];
    [self orderOut:nil];
}
@end

static void vmd_review_proof(const char *data, bool final, bool chinese) {
    NSArray *pages = [NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (pages.count!=6) return;
    VMDReviewProof *panel = [[VMDReviewProof alloc] initWithContentRect:NSMakeRect(0,0,720,560)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    [panel present:pages final:final chinese:chinese];
    [panel release];
}
