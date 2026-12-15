#pragma once
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@interface VMDWindowObservers : NSObject {
@public
    NSMutableArray *eventMonitors;
    NSMutableArray *notifications;
    BOOL selectionHover;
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

- (void)stop {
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
