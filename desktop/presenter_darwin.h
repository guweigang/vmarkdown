#pragma once
#import <AppKit/AppKit.h>

@interface MDXPresenter : NSPanel {
@public
    NSTextView *notesView;
    NSTextField *elapsed;
    NSButton *pause;
    NSTimer *pulse;
    NSTimeInterval start, accumulated;
    BOOL paused, zh;
}
- (instancetype)initChinese:(BOOL)chinese;
@end

@implementation MDXPresenter
- (NSTimeInterval)duration {
    return accumulated+(paused?0:NSProcessInfo.processInfo.systemUptime-start);
}
- (void)tick:(id)sender {
    long t=(long)[self duration];
    elapsed.stringValue=[NSString stringWithFormat:@"%02ld:%02ld:%02ld",t/3600,(t/60)%60,t%60];
}
- (void)toggleClock:(id)sender {
    if(paused) start=NSProcessInfo.processInfo.systemUptime;
    else accumulated=[self duration];
    paused=!paused;
    pause.title=paused?(zh?@"继续":@"Resume"):(zh?@"暂停":@"Pause");
    [self tick:nil];
}
- (void)resetClock:(id)sender {
    accumulated=0;start=NSProcessInfo.processInfo.systemUptime;[self tick:nil];
}
- (instancetype)initChinese:(BOOL)chinese {
    self=[super initWithContentRect:NSMakeRect(0,0,456,326) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    if(!self)return nil;
    self.releasedWhenClosed=NO;self.floatingPanel=YES;self.worksWhenModal=YES;zh=chinese;
    self.collectionBehavior=NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorMoveToActiveSpace;
    elapsed=[NSTextField labelWithString:@"00:00:00"];
    elapsed.font=[NSFont monospacedDigitSystemFontOfSize:29 weight:NSFontWeightMedium];
    elapsed.frame=NSMakeRect(20,262,195,42);
    [self.contentView addSubview:elapsed];
    pause=[NSButton buttonWithTitle:zh?@"暂停":@"Pause" target:self action:@selector(toggleClock:)];
    NSButton *reset=[NSButton buttonWithTitle:zh?@"重置":@"Reset" target:self action:@selector(resetClock:)];
    pause.frame=NSMakeRect(237,267,100,32);reset.frame=NSMakeRect(339,267,96,32);
    [self.contentView addSubview:pause];[self.contentView addSubview:reset];
    NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(16,16,424,232)] autorelease];
    scroll.hasVerticalScroller=YES;scroll.autohidesScrollers=YES;
    notesView=[[[NSTextView alloc] initWithFrame:NSMakeRect(0,0,scroll.contentSize.width,232)] autorelease];
    notesView.editable=NO;notesView.selectable=NO;notesView.font=[NSFont systemFontOfSize:19];
    notesView.textContainerInset=NSMakeSize(10,12);notesView.textContainer.widthTracksTextView=YES;
    scroll.documentView=notesView;[self.contentView addSubview:scroll];
    [self resetClock:nil];
    return self;
}
- (void)orderOut:(id)sender {
    [pulse invalidate];pulse=nil;
    [super orderOut:sender];
}
- (void)revealOn:(NSScreen *)screen {
    NSRect r=screen.visibleFrame;
    [self setFrameOrigin:NSMakePoint(NSMidX(r)-NSWidth(self.frame)/2,NSMidY(r)-NSHeight(self.frame)/2)];
    [self tick:nil];
    [pulse invalidate];
    pulse=[NSTimer timerWithTimeInterval:.5 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:pulse forMode:NSModalPanelRunLoopMode];
    [NSRunLoop.mainRunLoop addTimer:pulse forMode:NSRunLoopCommonModes];
    [self orderFront:nil];
}
@end
