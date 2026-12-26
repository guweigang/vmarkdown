#import <AppKit/AppKit.h>
#import "window_observers_darwin.h"
#include <math.h>
#include <stdbool.h>

typedef bool (*VMDReviewClick)(void *, double, double, bool);

static NSString *vmd_review_card_hit(NSWindow *window, NSPoint point) {
    NSView *content = window.contentView;
    NSPoint location = [content.superview convertPoint:point fromView:nil];
    for (NSView *v = [content hitTest:location]; v; v = v.superview) {
        if ([v isKindOfClass:NSButton.class] || [v isKindOfClass:NSTextView.class] ||
            ([v isKindOfClass:NSTextField.class] && [(NSTextField *)v isEditable]) ||
            [v.identifier hasPrefix:@"review:"]) return nil;
        if ([v.identifier hasPrefix:@"review-card:"]) return [v.identifier substringFromIndex:12];
    }
    return nil;
}

static void vmd_observe_review_clicks(void *object, void *handler, void *cardHandler) {
    void (*locate)(const char *) = cardHandler;
    __block BOOL cardPress = NO;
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
            cardPress = !(event.modifierFlags & modifiers) && vmd_review_card_hit(window,event.locationInWindow)!=nil;
            if (cardPress) {
                windowNumber = window.windowNumber;
                pressPoint = event.locationInWindow;
                dragged = NO;
                return nil;
            }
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
                if (cardPress) {
                    NSString *key = vmd_review_card_hit(window,pressPoint);
                    if (key && [key isEqual:vmd_review_card_hit(window,point)]) locate(key.UTF8String);
                    return nil;
                }
                NSPoint local = [content convertPoint:pressPoint fromView:nil];
                double y = content.isFlipped ? local.y : NSMaxY(content.bounds) - local.y;
                reviewClick(window, local.x, y, true);
            }
        }
        return nil;
    });
}
