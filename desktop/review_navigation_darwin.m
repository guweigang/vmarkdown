#import <AppKit/AppKit.h>
#import "window_observers_darwin.h"
#include <math.h>
#include <stdbool.h>

typedef bool (*VMDReviewClick)(void *, double, double, bool);

static void vmd_observe_review_clicks(void *object, void *handler) {
    NSWindow *window = object;
    VMDReviewClick reviewClick = (VMDReviewClick)handler;
    __block NSInteger windowNumber = 0;
    __block NSPoint pressPoint = NSZeroPoint;
    __block BOOL dragged = NO;
    vmd_add_event_monitor(window, NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp,
        ^NSEvent *(NSEvent *event) {
        if (event.window != window) return event;
        NSView *content = window.contentView;
        if (event.type == NSEventTypeLeftMouseDown) {
            windowNumber = 0;
            NSEventModifierFlags modifiers = NSEventModifierFlagCommand | NSEventModifierFlagControl
                | NSEventModifierFlagOption | NSEventModifierFlagShift;
            if (!content || (event.modifierFlags & modifiers) != NSEventModifierFlagCommand) {
                return event;
            }
            NSPoint point = [content convertPoint:event.locationInWindow fromView:nil];
            double y = content.isFlipped ? point.y : NSMaxY(content.bounds) - point.y;
            if (!reviewClick(window, point.x, y, false)) {
                return event;
            }
            windowNumber = window.windowNumber;
            pressPoint = event.locationInWindow;
            dragged = NO;
            return nil;
        }
        if (windowNumber == 0 || event.windowNumber != windowNumber) {
            return event;
        }
        NSPoint point = event.locationInWindow;
        dragged |= hypot(point.x - pressPoint.x, point.y - pressPoint.y) >= 4;
        if (event.type == NSEventTypeLeftMouseUp) {
            windowNumber = 0;
            if (!dragged && content) {
                NSPoint local = [content convertPoint:pressPoint fromView:nil];
                double y = content.isFlipped ? local.y : NSMaxY(content.bounds) - local.y;
                reviewClick(window, local.x, y, true);
            }
        }
        return nil;
    });
}
