#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <math.h>

typedef struct VMDVisualCaretRow {
    double top;
    double height;
} VMDVisualCaretRow;

static const char VMDVisualCaretRowsKey;

@interface VMDVisualTextView : NSTextView
- (void)vmdObserveInsertionIndicator:(NSView *)view;
@end

@implementation VMDVisualTextView

- (NSRect)vmdCaretRectForNativeRect:(NSRect)rect {
    if (NSHeight(rect) <= 0) {
        return rect;
    }
    NSData *data = objc_getAssociatedObject(self, &VMDVisualCaretRowsKey);
    const VMDVisualCaretRow *rows = data.bytes;
    NSUInteger count = data.length / sizeof(*rows);
    CGFloat middle = NSMidY(rect);
    for (NSUInteger i = 0; i < count; i++) {
        VMDVisualCaretRow row = rows[i];
        if (middle >= row.top && middle < row.top + row.height) {
            CGFloat padding = fmin(3, row.height * 0.12);
            CGFloat top = fmax(NSMinY(self.bounds), row.top + padding);
            CGFloat bottom = fmin(NSMaxY(self.bounds), row.top + row.height - padding);
            if (bottom > top) {
                rect.origin.y = top;
                rect.size.height = bottom - top;
            }
            break;
        }
    }
    return rect;
}

- (void)drawInsertionPointInRect:(NSRect)rect color:(NSColor *)color turnedOn:(BOOL)on {
    [super drawInsertionPointInRect:[self vmdCaretRectForNativeRect:rect] color:color turnedOn:on];
}

- (void)vmdInsertionIndicatorMoved:(NSNotification *)notification {
    NSView *indicator = notification.object;
    NSRect frame = [self vmdCaretRectForNativeRect:indicator.frame];
    if (!NSEqualRects(frame, indicator.frame)) {
        indicator.frame = frame;
    }
}

- (void)vmdObserveInsertionIndicator:(NSView *)view {
    if (@available(macOS 14.0, *)) {
        if ([view isKindOfClass:[NSTextInsertionIndicator class]]) {
            view.postsFrameChangedNotifications = YES;
            [NSNotificationCenter.defaultCenter addObserver:self
                                                     selector:@selector(vmdInsertionIndicatorMoved:)
                                                         name:NSViewFrameDidChangeNotification
                                                       object:view];
            [self vmdInsertionIndicatorMoved:[NSNotification notificationWithName:NSViewFrameDidChangeNotification
                                                                          object:view]];
        }
    }
}

- (void)didAddSubview:(NSView *)subview {
    [super didAddSubview:subview];
    [self vmdObserveInsertionIndicator:subview];
}

- (void)willRemoveSubview:(NSView *)subview {
    [NSNotificationCenter.defaultCenter removeObserver:self
                                                   name:NSViewFrameDidChangeNotification
                                                 object:subview];
    [super willRemoveSubview:subview];
}

@end

static void vmd_set_visual_caret_rows(void *object, const VMDVisualCaretRow *rows, int count) {
    NSTextView *view = (NSTextView *)object;
    BOOL install = object_getClass(view) == [NSTextView class] && count > 0;
    if (install) {
        // Add only drawing behavior to vlang/ui's existing NSTextView.
        // No extra instance storage, delegate replacement or text handling.
        object_setClass(view, [VMDVisualTextView class]);
    }
    if (object_getClass(view) == [VMDVisualTextView class]) {
        NSData *data = count > 0
            ? [NSData dataWithBytes:rows length:(NSUInteger)count * sizeof(*rows)]
            : nil;
        NSData *previous = objc_getAssociatedObject(view, &VMDVisualCaretRowsKey);
        if (previous == data || [previous isEqualToData:data]) {
            return;
        }
        objc_setAssociatedObject(view, &VMDVisualCaretRowsKey, data, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (NSView *subview in view.subviews) {
            if (install) {
                [(VMDVisualTextView *)view vmdObserveInsertionIndicator:subview];
            } else if (@available(macOS 14.0, *)) {
                if ([subview isKindOfClass:[NSTextInsertionIndicator class]]) {
                    [(VMDVisualTextView *)view vmdInsertionIndicatorMoved:[NSNotification
                        notificationWithName:NSViewFrameDidChangeNotification object:subview]];
                }
            }
        }
    }
}
