#pragma once
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

@interface VMDWindowObservers : NSObject {
@public
    NSMutableArray *eventMonitors;
    NSMutableArray *notifications;
    BOOL selectionHover;
    NSTimer *titlebarTimer;
    CGFloat titlebarInset;
    NSRect windowedFrame;
    BOOL exitingFullScreen;
    BOOL animatingFullScreen;
    BOOL backgroundEntry;
    void (*refreshAfterTransition)(void);
    CGFloat initialViewportWidth;
    CALayer *pageLayer;
    CADisplayLink *transitionLink;
    NSTimer *transitionDeadline;
    NSWindow *transitionWindow; // Non-owning. The window owns its observers.
    NSRect transitionStart, transitionTarget;
    CFTimeInterval transitionTime, transitionDuration;
}
- (void)stop;
@end

@implementation VMDWindowObservers
- (instancetype)init {
    self = [super init];
    if (self) {
        eventMonitors = [[NSMutableArray alloc] init];
        notifications = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)cancelFrameUpdates {
    [transitionDeadline invalidate];
    transitionDeadline = nil;
    [transitionLink invalidate];
    transitionLink = nil;
    transitionWindow = nil;
}

- (void)showTransitionProgress:(double)t {
    NSWindow *window = transitionWindow;
    NSRect a = transitionStart, b = transitionTarget;
    CGFloat scale = window.backingScaleFactor;
    // Round the four edges together instead of accumulating size deltas.
    double remaining = (1 - t) * (1 - t) * (1 + 2 * t);
    CGFloat (^edge)(CGFloat, CGFloat) = ^CGFloat(CGFloat start, CGFloat end) {
        return round((start - end) * remaining * scale) / scale + end;
    };
    CGFloat x = edge(NSMinX(a), NSMinX(b)), y = edge(NSMinY(a), NSMinY(b));
    CGFloat right = edge(NSMaxX(a), NSMaxX(b)), top = edge(NSMaxY(a), NSMaxY(b));
    // Commit the exact target while the lightweight viewport is still mounted.
    // Don't leave a tiny outstanding move behind the final document reflow.
    BOOL done = MAX(MAX(fabs(x - NSMinX(b)), fabs(y - NSMinY(b))),
                    MAX(fabs(right - NSMaxX(b)), fabs(top - NSMaxY(b)))) <= 2;
    NSRect frame = done ? b : NSMakeRect(x, y, right - x, top - y);
    if (done) [self cancelFrameUpdates];
    if (NSEqualRects(window.frame, frame)) return;
    // When shrinking, let AppKit size and display the backing store in its
    // own resize transaction. Pre-drawing the narrower header exposes a gap.
    if (frame.size.width < window.frame.size.width) {
        [window setFrame:frame display:YES];
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [window setFrame:frame display:NO];
    [window.contentView layoutSubtreeIfNeeded];
    [window displayIfNeeded];
    [CATransaction commit];
}

- (void)advanceTransition:(CADisplayLink *)link {
    if (link != transitionLink) return;
    double t = (link.targetTimestamp - transitionTime) / transitionDuration;
    [self showTransitionProgress:MIN(1.0, MAX(0.0, t))];
}

- (void)finishTransition {
    [self cancelFrameUpdates];
    animatingFullScreen = NO;
    backgroundEntry = NO;
    exitingFullScreen = NO;
    initialViewportWidth = 0;
    if (pageLayer) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        pageLayer.sublayerTransform = CATransform3DIdentity;
        [CATransaction commit];
        [pageLayer release];
        pageLayer = nil;
    }
}

- (void)stop {
    [self finishTransition];
    [titlebarTimer invalidate];
    titlebarTimer = nil;
    for (id monitor in eventMonitors) {
        [NSEvent removeMonitor:monitor];
    }
    [eventMonitors removeAllObjects];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (id notification in notifications) {
        [center removeObserver:notification];
    }
    [notifications removeAllObjects];
    [center removeObserver:self];
}

- (void)windowWillClose:(NSNotification *)notification {
    [self stop];
}

- (void)dealloc {
    [self stop];
    [eventMonitors release];
    [notifications release];
    [super dealloc];
}
@end

static VMDWindowObservers *vmd_window_observers(NSWindow *window) {
    if (!window) return nil;
    SEL key = @selector(vmdWindowObservers);
    VMDWindowObservers *observers = objc_getAssociatedObject(window, key);
    if (!observers) {
        observers = [[[VMDWindowObservers alloc] init] autorelease];
        objc_setAssociatedObject(window, key, observers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NSNotificationCenter.defaultCenter addObserver:observers
            selector:@selector(windowWillClose:) name:NSWindowWillCloseNotification object:window];
    }
    return observers;
}

static void vmd_add_event_monitor(NSWindow *window, NSEventMask mask,
                                  NSEvent *(^handler)(NSEvent *)) {
    VMDWindowObservers *observers = vmd_window_observers(window);
    if (!observers) return;
    id monitor = [NSEvent addLocalMonitorForEventsMatchingMask:mask handler:handler];
    if (monitor) [observers->eventMonitors addObject:monitor];
}

static void vmd_add_window_notification(NSWindow *window, NSNotificationName name,
                                        void (^handler)(NSNotification *)) {
    VMDWindowObservers *observers = vmd_window_observers(window);
    if (!observers) return;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:name
        object:window queue:nil usingBlock:handler];
    if (token) [observers->notifications addObject:token];
}
