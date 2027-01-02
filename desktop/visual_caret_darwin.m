#import "document_selection_darwin.h"
#import "pinyin_focus_darwin.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "window_observers_darwin.h"
#include <math.h>
#import "window_text_drop_darwin.h"

typedef struct VMDVisualCaretRow {
    double top;
    double height;
    double baseline;
} VMDVisualCaretRow;

typedef struct VMDVisualGlyph {
    int32_t start, end, row;
    double left, right;
} VMDVisualGlyph;

static const char VMDVisualCaretRowsKey;
static const char VMDVisualGlyphsKey;
static const char VMDVisualOriginalMinSizeKey;
static const char VMDVisualNativeIndicatorFrameKey;
static const char VMDVisualReaderViewsKey;
static const char VMDVisualReaderTextKey;
static const char VMDVisualReaderPrefixKey;
static const char VMDVisualReaderInkVisibleKey;
static const char VMDVisualCompositionTextKey;
static const char VMDVisualCompositionSelectionKey;
static const char VMDVisualCancellingCompositionKey;

@interface VMDVisualTextView : NSTextView
- (NSRect)vmdRectAlignedToVisualRow:(NSRect)rect;
- (void)vmdAlignInsertionIndicator:(NSView *)view;
- (void)vmdRefreshReaderInk;
@end

API_AVAILABLE(macos(14.0))
@interface VMDVisualInsertionIndicator : NSTextInsertionIndicator
@end

@implementation VMDVisualInsertionIndicator

- (void)setFrame:(NSRect)frame {
    VMDVisualTextView *editor = (VMDVisualTextView *)self.superview;
    if ([editor isKindOfClass:[VMDVisualTextView class]]) {
        objc_setAssociatedObject(self, &VMDVisualNativeIndicatorFrameKey, [NSValue valueWithRect:frame],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        frame = [editor vmdRectAlignedToVisualRow:frame];
        // AppKit restarts the idle blink delay on every frame assignment.
        // Normalize the requested frame before AppKit sees a change.
        if (NSEqualRects(self.frame, frame)) {
            return;
        }
    }
    [super setFrame:frame];
}

@end

@interface VMDVisualLayoutManager : NSLayoutManager
@end

@implementation VMDVisualLayoutManager

- (void)drawGlyphsForGlyphRange:(NSRange)range atPoint:(NSPoint)origin {
    if (![objc_getAssociatedObject(self.firstTextView, &VMDVisualReaderInkVisibleKey) boolValue]) {
        [super drawGlyphsForGlyphRange:range atPoint:origin];
    }
}

- (void)drawBackgroundForGlyphRange:(NSRange)range atPoint:(NSPoint)origin {
    if (![objc_getAssociatedObject(self.firstTextView, &VMDVisualReaderInkVisibleKey) boolValue]) {
        [super drawBackgroundForGlyphRange:range atPoint:origin];
    }
}

@end

@implementation VMDVisualTextView

- (void)selectAll:(id)sender {
    if (!vmd_select_body(self)) [super selectAll:sender];
}

- (void)vmdRefreshReaderInk {
    NSArray<NSView *> *labels = objc_getAssociatedObject(self, &VMDVisualReaderViewsKey);
    NSString *text = objc_getAssociatedObject(self, &VMDVisualReaderTextKey);
    NSString *prefix = objc_getAssociatedObject(self, &VMDVisualReaderPrefixKey);
    NSData *glyphs = objc_getAssociatedObject(self, &VMDVisualGlyphsKey);
    // A live TextKit edit can precede the AST update, and marked IME text is
    // owned by AppKit. The projection is valid only for its exact text.
    BOOL visible = labels.count > 0 && glyphs.length > 0 &&
                   !self.hasMarkedText && [text isEqualToString:self.string];
    for (NSView *label in labels) {
        // The renderer can reuse a label for an inactive row before the
        // editor receives its new set of labels.
        if ([label.identifier hasPrefix:prefix] && label.hidden == visible) {
            label.hidden = !visible;
        }
    }
    if (visible != [objc_getAssociatedObject(self, &VMDVisualReaderInkVisibleKey) boolValue]) {
        objc_setAssociatedObject(self, &VMDVisualReaderInkVisibleKey, @(visible),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        self.needsDisplay = YES;
    }
}

- (void)setSelectedRanges:(NSArray<NSValue *> *)ranges
                  affinity:(NSSelectionAffinity)affinity
            stillSelecting:(BOOL)selecting {
    BOOL hadSelection = self.selectedRange.length > 0;
    [super setSelectedRanges:ranges affinity:affinity stillSelecting:selecting];
    [self vmdRefreshReaderInk];
    if (hadSelection || self.selectedRange.length > 0) {
        self.needsDisplay = YES;
    }
}

- (void)didChangeText {
    [self vmdRefreshReaderInk];
    if (![objc_getAssociatedObject(self, &VMDVisualCancellingCompositionKey) boolValue]) {
        [super didChangeText];
    }
}

- (void)setMarkedText:(id)text selectedRange:(NSRange)selection replacementRange:(NSRange)replacement {
    if (!self.hasMarkedText && [text length] > 0) {
        NSRange originalSelection = self.selectedRange;
        // An IME can replace the native selection before it commits any Markdown.
        NSAttributedString *original = originalSelection.length > 0 ?
            [[[NSAttributedString alloc] initWithAttributedString:self.textStorage] autorelease] : nil;
        objc_setAssociatedObject(self, &VMDVisualCompositionTextKey, original, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &VMDVisualCompositionSelectionKey,
                                 original ? [NSValue valueWithRange:originalSelection] : nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [super setMarkedText:text selectedRange:selection replacementRange:replacement];
    [self vmdRefreshReaderInk];
}

- (void)keyDown:(NSEvent *)event {
    NSAttributedString *original = objc_getAssociatedObject(self, &VMDVisualCompositionTextKey);
    NSEventModifierFlags shortcut = NSEventModifierFlagCommand | NSEventModifierFlagControl |
        NSEventModifierFlagOption | NSEventModifierFlagShift;
    if (event.keyCode != 53 || (event.modifierFlags & shortcut) || !self.hasMarkedText || !original) {
        [super keyDown:event];
        if (original && !self.hasMarkedText) {
            objc_setAssociatedObject(self, &VMDVisualCompositionTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(self, &VMDVisualCompositionSelectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    NSRange selection = [objc_getAssociatedObject(self, &VMDVisualCompositionSelectionKey) rangeValue];
    [original retain];
    objc_setAssociatedObject(self, &VMDVisualCancellingCompositionKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [super keyDown:event];
    void (^restore)(void) = ^{
        if (!self.hasMarkedText &&
            objc_getAssociatedObject(self, &VMDVisualCompositionTextKey) == original) {
            // AppKit may drop both the marked text and the replaced selection on Escape.
            [self.textStorage setAttributedString:original];
            [self setSelectedRange:selection];
            [self vmdRefreshReaderInk];
            objc_setAssociatedObject(self, &VMDVisualCompositionTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(self, &VMDVisualCompositionSelectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(self, &VMDVisualCancellingCompositionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    };
    if (self.hasMarkedText) dispatch_async(dispatch_get_main_queue(), restore);
    else restore();
    [original release];
}

- (void)insertText:(id)value replacementRange:(NSRange)range {
    if (!vmd_cancel_pinyin_flush(self, value)) {
        [super insertText:value replacementRange:range];
        return;
    }
    NSRange marked = self.markedRange;
    NSAttributedString *original = objc_getAssociatedObject(self, &VMDVisualCompositionTextKey);
    objc_setAssociatedObject(self, &VMDVisualCancellingCompositionKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [super unmarkText];
    if (original) {
        [self.textStorage setAttributedString:original];
        [self setSelectedRange:[objc_getAssociatedObject(self, &VMDVisualCompositionSelectionKey) rangeValue]];
    } else {
        [self.textStorage deleteCharactersInRange:marked];
        [self setSelectedRange:NSMakeRange(marked.location, 0)];
    }
    objc_setAssociatedObject(self, &VMDVisualCompositionTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &VMDVisualCompositionSelectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &VMDVisualCancellingCompositionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self vmdRefreshReaderInk];
}

- (void)unmarkText {
    [super unmarkText];
    [self vmdRefreshReaderInk];
}

- (NSInteger)vmdVisualRowIndexAtY:(CGFloat)y {
    NSData *data = objc_getAssociatedObject(self, &VMDVisualCaretRowsKey);
    const VMDVisualCaretRow *rows = data.bytes;
    NSUInteger count = data.length / sizeof(*rows);
    CGFloat nearest = INFINITY;
    NSInteger result = -1;
    for (NSUInteger i = 0; i < count; i++) {
        if (y >= rows[i].top && y < rows[i].top + rows[i].height) return (NSInteger)i;
        CGFloat distance = fmax(0, fmax(rows[i].top - y, y - rows[i].top - rows[i].height));
        if (distance < nearest) {
            nearest = distance;
            result = (NSInteger)i;
        }
    }
    return result;
}

- (NSUInteger)characterIndexForInsertionAtPoint:(NSPoint)point {
    if (![objc_getAssociatedObject(self, &VMDVisualReaderInkVisibleKey) boolValue]) {
        return [super characterIndexForInsertionAtPoint:point];
    }
    NSInteger row = [self vmdVisualRowIndexAtY:point.y];
    NSData *data = objc_getAssociatedObject(self, &VMDVisualGlyphsKey);
    const VMDVisualGlyph *glyphs = data.bytes;
    NSUInteger count = data.length / sizeof(*glyphs);
    NSUInteger index = NSNotFound;
    CGFloat nearest = INFINITY;
    for (NSUInteger i = 0; i < count; i++) {
        VMDVisualGlyph glyph = glyphs[i];
        if (glyph.row != row) continue;
        CGFloat left = fabs(glyph.left - point.x);
        CGFloat right = fabs(glyph.right - point.x);
        if (left < nearest) {
            nearest = left;
            index = glyph.start;
        }
        if (right < nearest) {
            nearest = right;
            index = glyph.end;
        }
    }
    return index == NSNotFound ? [super characterIndexForInsertionAtPoint:point] : index;
}

- (void)mouseDown:(NSEvent *)event {
    NSEventModifierFlags shortcuts = NSEventModifierFlagShift | NSEventModifierFlagCommand |
        NSEventModifierFlagOption | NSEventModifierFlagControl;
    if (event.clickCount != 1 || (event.modifierFlags & shortcuts) || !self.isSelectable ||
        ![objc_getAssociatedObject(self, &VMDVisualReaderInkVisibleKey) boolValue]) {
        [super mouseDown:event];
        return;
    }
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    NSUInteger anchor = [self characterIndexForInsertionAtPoint:point];
    if (anchor > self.string.length || NSLocationInRange(anchor, self.selectedRange)) {
        // AppKit handles dragging existing selected text and modified clicks.
        [super mouseDown:event];
        return;
    }

    // NSTextView's tracking can hit-test using different soft wraps. The
    // reader paints this paragraph, so use its geometry for both endpoints.
    [self retain];
    NSWindow *window = self.window;
    [window makeFirstResponder:self];
    NSString *text = [self.string copy];
    [self setSelectedRange:NSMakeRange(anchor, 0)];
    NSEventMask mask = NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp;
    while (self.window == window) {
        NSEvent *next = [window nextEventMatchingMask:mask untilDate:NSDate.distantFuture
                                              inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (!next) break;
        BOOL selecting = next.type == NSEventTypeLeftMouseDragged;
        if ([text isEqualToString:self.string] &&
            [objc_getAssociatedObject(self, &VMDVisualReaderInkVisibleKey) boolValue]) {
            if (selecting) [self autoscroll:next];
            NSPoint endpoint = [self convertPoint:next.locationInWindow fromView:nil];
            NSUInteger end = [self characterIndexForInsertionAtPoint:endpoint];
            if (end <= self.string.length) {
                NSRange range = NSMakeRange(MIN(anchor, end), MAX(anchor, end) - MIN(anchor, end));
                [self setSelectedRange:range
                              affinity:end < anchor ? NSSelectionAffinityUpstream : NSSelectionAffinityDownstream
                        stillSelecting:selecting];
            }
        }
        if (!selecting) break;
    }
    [text release];
    [self release];
}

- (NSRect)vmdRectAlignedToVisualRow:(NSRect)rect {
    if (NSHeight(rect) <= 0) return rect;
    NSData *rowData = objc_getAssociatedObject(self, &VMDVisualCaretRowsKey);
    const VMDVisualCaretRow *rows = rowData.bytes;
    NSInteger row = [self vmdVisualRowIndexAtY:NSMidY(rect)];
    NSData *data = objc_getAssociatedObject(self, &VMDVisualGlyphsKey);
    if (data.length > 0) {
        if (![objc_getAssociatedObject(self, &VMDVisualReaderInkVisibleKey) boolValue]) return rect;
        const VMDVisualGlyph *glyphs = data.bytes;
        NSUInteger count = data.length / sizeof(*glyphs);
        NSUInteger index = self.selectedRange.location;
        // When a wrapped boundary belongs to two rows, retain AppKit's
        // affinity, expressed by the row of its proposed insertion frame.
        NSInteger nearestRow = NSIntegerMax;
        CGFloat nearestX = INFINITY;
        NSInteger nativeRow = row;
        CGFloat nativeX = rect.origin.x;
        for (NSUInteger i = 0; i < count; i++) {
            VMDVisualGlyph glyph = glyphs[i];
            if (index != glyph.start && index != glyph.end) continue;
            NSInteger distance = labs(glyph.row - nativeRow);
            CGFloat x = index == glyph.start ? glyph.left : glyph.right;
            CGFloat horizontal = fabs(nativeX - x);
            if (distance < nearestRow || (distance == nearestRow && horizontal < nearestX)) {
                nearestRow = distance;
                nearestX = horizontal;
                row = glyph.row;
                rect.origin.x = x;
            }
        }
    }
    if (row < 0 || (NSUInteger)row >= rowData.length / sizeof(*rows)) return rect;
    VMDVisualCaretRow geometry = rows[row];
    CGFloat padding = fmin(3, geometry.height * 0.12);
    CGFloat top = fmax(NSMinY(self.bounds), geometry.top + padding);
    CGFloat bottom = fmin(NSMaxY(self.bounds), geometry.top + geometry.height - padding);
    if (bottom > top) {
        rect.origin.y = top;
        rect.size.height = bottom - top;
    }
    return rect;
}

- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange {
    NSRect rect = [super firstRectForCharacterRange:range actualRange:actualRange];
    if (range.length != 0 || !NSEqualRanges(range, self.selectedRange) ||
        ![objc_getAssociatedObject(self, &VMDVisualReaderInkVisibleKey) boolValue]) return rect;
    NSRect local = [self convertRect:[self.window convertRectFromScreen:rect] fromView:nil];
    local = [self vmdRectAlignedToVisualRow:local];
    return [self.window convertRectToScreen:[self convertRect:local toView:nil]];
}

- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    NSRange selection = self.selectedRange;
    if (selection.length == 0 ||
        ![objc_getAssociatedObject(self, &VMDVisualReaderInkVisibleKey) boolValue]) return;
    NSData *rowData = objc_getAssociatedObject(self, &VMDVisualCaretRowsKey);
    const VMDVisualCaretRow *rows = rowData.bytes;
    NSUInteger rowCount = rowData.length / sizeof(*rows);
    NSData *glyphData = objc_getAssociatedObject(self, &VMDVisualGlyphsKey);
    const VMDVisualGlyph *glyphs = glyphData.bytes;
    NSUInteger glyphCount = glyphData.length / sizeof(*glyphs);
    NSFont *font = self.font ?: self.typingAttributes[NSFontAttributeName];
    CGFloat halfHeight = font.capHeight / 2 +
        ceil(fmax(font.ascender - font.capHeight, -font.descender));
    NSBezierPath *path = [NSBezierPath bezierPath];
    for (NSUInteger i = 0; i < glyphCount; i++) {
        VMDVisualGlyph glyph = glyphs[i];
        if (glyph.start >= NSMaxRange(selection) || glyph.end <= selection.location ||
            glyph.row < 0 || (NSUInteger)glyph.row >= rowCount) continue;
        VMDVisualCaretRow row = rows[glyph.row];
        CGFloat middle = round(row.baseline) - font.capHeight / 2;
        CGFloat top = fmax(row.top, middle - halfHeight);
        CGFloat bottom = fmin(row.top + row.height, middle + halfHeight);
        NSRect rect = NSMakeRect(fmin(glyph.left, glyph.right), top,
                                 fabs(glyph.right - glyph.left), bottom - top);
        if (NSIntersectsRect(rect, dirty)) [path appendBezierPathWithRect:rect];
    }
    NSColor *color = self.window.isKeyWindow ? NSColor.selectedContentBackgroundColor :
                                              NSColor.unemphasizedSelectedContentBackgroundColor;
    [[color colorWithAlphaComponent:0.42] setFill];
    [path fill];
}

- (void)drawInsertionPointInRect:(NSRect)rect color:(NSColor *)color turnedOn:(BOOL)on {
    [super drawInsertionPointInRect:[self vmdRectAlignedToVisualRow:rect] color:color turnedOn:on];
}

- (void)vmdAlignInsertionIndicator:(NSView *)view {
    if (@available(macOS 14.0, *)) {
        if (object_getClass(view) == [NSTextInsertionIndicator class]) {
            object_setClass(view, [VMDVisualInsertionIndicator class]);
        }
        if (object_getClass(view) == [VMDVisualInsertionIndicator class]) {
            NSValue *previous = objc_getAssociatedObject(view, &VMDVisualNativeIndicatorFrameKey);
            view.frame = previous ? previous.rectValue : view.frame;
        }
    }
}

- (void)didAddSubview:(NSView *)subview {
    [super didAddSubview:subview];
    [self vmdAlignInsertionIndicator:subview];
}

@end

// Track projected text before AppKit can hand the gesture back to TextKit's
// native wrapping. Stop extending if the editor or its content changes.
typedef enum { VMDDragStart, VMDDragMove, VMDDragEnd, VMDDragCancel, VMDDragDoubleClick, VMDDragTripleClick } VMDVisualDragPhase;
typedef bool (*VMDVisualDocumentDrag)(const char *, int, NSUInteger, double, double);
typedef bool (*VMDVisualPointer)(const char *, int, double, double, bool, bool);

static NSPoint vmd_visual_window_point(NSView *content, NSEvent *event) {
    NSPoint point = [content convertPoint:event.locationInWindow fromView:nil];
    if (!content.isFlipped) point.y = NSMaxY(content.bounds) - point.y;
    return point;
}

// AppKit works in UTF-16. The rendered document and its glyph spans use UTF-8.
static bool vmd_visual_word(const char *bytes, int length, int offset, int *start, int *end) {
    if (offset < 0 || offset >= length) return false;
    @autoreleasepool {
        NSString *text = [[[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] autorelease];
        NSString *prefix = [[[NSString alloc] initWithBytes:bytes length:offset encoding:NSUTF8StringEncoding] autorelease];
        if (!text || !prefix || prefix.length >= text.length) return false;
        NSRange word = [[[[NSAttributedString alloc] initWithString:text] autorelease] doubleClickAtIndex:prefix.length];
        if (!word.length || word.location == NSNotFound) return false;
        word = [text rangeOfComposedCharacterSequencesForRange:word];
        *start = (int)[[text substringToIndex:word.location] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        *end = *start + (int)[[text substringWithRange:word] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        return true;
    }
}

// A stationary drag may produce no more frames. Deliver hover independently
// of rendering, and let the document controller reject stale tickets.
static unsigned long long vmd_tab_hover(void (*activate)(unsigned long long)) {
    static unsigned long long serial;
    unsigned long long ticket = ++serial;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        activate(ticket);
    });
    return ticket;
}

static void vmd_observe_visual_selection(void *object, double scrollEdge,
                                         VMDVisualDocumentDrag documentDrag, VMDVisualPointer pointer) {
    NSWindow *window = object;
    __block void *owner = NULL;
    __block NSUInteger anchor = 0;
    NSMutableString *expected = [NSMutableString string];
    NSMutableString *documentEditor = [NSMutableString string];
    NSMutableString *pointerTarget = [NSMutableString string];
    __block NSPoint pointerLocation = NSZeroPoint;
    __block BOOL fillDoubleClick = NO;
    __block BOOL draggedText = NO;
    vmd_add_event_monitor(window, NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp | NSEventMaskFlagsChanged | NSEventMaskKeyDown,
        ^NSEvent *(NSEvent *event) {
        if (event.window != window) return event;
        if (event.type == NSEventTypeKeyDown) {
            if (event.keyCode == 53 && [pointerTarget isEqualToString:@"text-drop"]) {
                pointer("text-drop", VMDDragCancel, 0, 0, false, false);
                [pointerTarget setString:@""];
                return nil;
            }
            return event;
        }
        bool option = (event.modifierFlags & NSEventModifierFlagOption) != 0;
        if (event.type == NSEventTypeFlagsChanged) {
            if ([pointerTarget hasPrefix:@"table:block-edge:"] || [pointerTarget isEqualToString:@"text-drop"]) {
                pointer(pointerTarget.UTF8String, VMDDragMove, pointerLocation.x, pointerLocation.y, false, option);
            }
            return event;
        }
        if (event.type == NSEventTypeLeftMouseDown) {
            if (documentEditor.length) documentDrag(documentEditor.UTF8String, VMDDragCancel, anchor, 0, 0);
            if (pointerTarget.length) pointer(pointerTarget.UTF8String, VMDDragCancel, 0, 0, false, false);
            owner = NULL;
            [expected setString:@""];
            [documentEditor setString:@""];
            [pointerTarget setString:@""];
            NSEventModifierFlags modifiers = NSEventModifierFlagCommand | NSEventModifierFlagControl;
            fillDoubleClick = NO;
            if (!window.isKeyWindow || (event.modifierFlags & modifiers)) return event;
            NSView *content = window.contentView;
            NSPoint hitPoint = [content.superview convertPoint:event.locationInWindow fromView:nil];
            NSView *hit = [content hitTest:hitPoint];
            if (event.clickCount == 1 && !option && !(event.modifierFlags & NSEventModifierFlagShift)) {
                for (NSView *view = hit; view; view = view.superview) {
                    if (![view.identifier isEqualToString:@"document:component:scroll"]) continue;
                    NSPoint point = vmd_visual_window_point(content, event);
                    if (pointer("table-insert-press", VMDDragStart, point.x, point.y, false, false)) {
                        [pointerTarget setString:@"table-insert-press"];
                        pointerLocation = point;
                        return nil;
                    }
                    break;
                }
            }
            if (!(event.modifierFlags & NSEventModifierFlagShift)) {
                for (NSView *view = hit; view; view = view.superview) {
                    BOOL fill = !option && [view.identifier hasPrefix:@"table:fill-handle:"];
                    BOOL image = !option && [view.identifier hasPrefix:@"object:move:"];
                    if ((!fill && !image && ![view.identifier hasPrefix:@"table:block-edge:"]) ||
                        (event.clickCount != 1 && !(fill && event.clickCount == 2))) continue;
                    [pointerTarget setString:view.identifier];
                    pointerLocation = vmd_visual_window_point(content, event);
                    if (pointer(pointerTarget.UTF8String, VMDDragStart, pointerLocation.x, pointerLocation.y, false, option)) {
                        fillDoubleClick = fill && event.clickCount == 2;
                        return nil;
                    }
                    [pointerTarget setString:@""];
                    break;
                }
            }
            // A first click may replace the hit row with an NSTextView. Keep
            // subsequent clicks in the same rendered coordinate system.
            if (!option && !(event.modifierFlags & NSEventModifierFlagShift) &&
                (event.clickCount == 2 || event.clickCount == 3)) {
                for (NSView *view = hit; view; view = view.superview) {
                    if (![view.identifier hasPrefix:@"visual-position:row:"] &&
                        ![view.identifier hasPrefix:@"visual-editor:"] &&
                        ![view isKindOfClass:VMDVisualTextView.class]) continue;
                    NSPoint at = vmd_visual_window_point(content, event);
                    // Unprojected text (including marked text) belongs to AppKit.
                    if ([hit isKindOfClass:VMDVisualTextView.class] &&
                        ![objc_getAssociatedObject(hit, &VMDVisualReaderInkVisibleKey) boolValue]) return event;
                    BOOL multiClick = pointer("visual-position", event.clickCount == 2 ?
                        VMDDragDoubleClick : VMDDragTripleClick, at.x, at.y, false, false);
                    if (multiClick) {
                        [pointerTarget setString:@"visual-position"];
                        return nil;
                    }
                    break;
                }
            }
            if (event.clickCount == 1 && !(event.modifierFlags & NSEventModifierFlagShift)) {
                for (NSView *view = hit; view; view = view.superview) {
                    if (![view.identifier hasPrefix:@"visual-position"] &&
                        ![view.identifier hasPrefix:@"visual-editor:"] &&
                        ![view isKindOfClass:VMDVisualTextView.class]) continue;
                    NSPoint point = vmd_visual_window_point(content, event);
                    if (pointer("text-drop", VMDDragStart, point.x, point.y, false, option)) {
                        [pointerTarget setString:@"text-drop"];
                        pointerLocation = point;
                        return nil;
                    }
                    break;
                }
            }
            if (option || event.clickCount != 1) return event;
            if (event.modifierFlags & NSEventModifierFlagShift) {
                for (NSView *view = hit; view; view = view.superview) {
                    if ([view.identifier hasPrefix:@"visual-position"] ||
                        [view.identifier hasPrefix:@"visual-editor:"] ||
                        [view.identifier hasPrefix:@"table:block-edge:"]) {
                        NSPoint point = vmd_visual_window_point(content, event);
                        if (pointer("visual-position", VMDDragStart, point.x, point.y, true, false)) return nil;
                        break;
                    }
                }
                return event;
            }
            // Inactive rows are rebuilt as the viewport scrolls. Keep their
            // gesture at window scope so recycling a row cannot lose mouse-up.
            for (NSView *view = hit; view; view = view.superview) {
                NSString *identifier = view.identifier;
                if (![identifier isEqualToString:@"visual-position"] &&
                    ![identifier hasPrefix:@"visual-position:"] &&
                    ![identifier hasPrefix:@"table:axis:row:"] &&
                    ![identifier hasPrefix:@"table:axis:column:"]) continue;
                NSPoint point = vmd_visual_window_point(content, event);
                [pointerTarget setString:identifier];
                if (pointer(pointerTarget.UTF8String, VMDDragStart, point.x, point.y, false, false)) return nil;
                [pointerTarget setString:@""];
                break;
            }
            while (hit && ![hit isKindOfClass:NSTextView.class]) hit = hit.superview;
            if (![hit isKindOfClass:VMDVisualTextView.class] ||
                ![objc_getAssociatedObject(hit, &VMDVisualReaderInkVisibleKey) boolValue]) return event;
            VMDVisualTextView *editor = (VMDVisualTextView *)hit;
            if (!editor.isSelectable || editor.hasMarkedText) return event;
            NSPoint local = [editor convertPoint:event.locationInWindow fromView:nil];
            anchor = [editor characterIndexForInsertionAtPoint:local];
            if (anchor > editor.string.length || NSLocationInRange(anchor, editor.selectedRange)) return event;
            if (![window makeFirstResponder:editor]) return event;
            owner = editor;
            draggedText = NO;
            [expected setString:editor.string];
            [editor setSelectedRange:NSMakeRange(anchor, 0)];
            return nil;
        }
        if (!owner && !pointerTarget.length) return event;
        BOOL selecting = event.type == NSEventTypeLeftMouseDragged;
        NSPoint point = vmd_visual_window_point(window.contentView, event);
        if (pointerTarget.length) {
            if (selecting && [pointerTarget isEqualToString:@"text-drop"] &&
                !NSPointInRect(event.locationInWindow, [window.contentView convertRect:window.contentView.bounds toView:nil]) &&
                pointer("text-export", VMDDragMove, point.x, point.y, false, option)) {
                [pointerTarget setString:@""];
                return nil;
            }
            pointerLocation = point;
            pointer(pointerTarget.UTF8String, selecting ? VMDDragMove :
                    (fillDoubleClick && !option ? VMDDragDoubleClick : VMDDragEnd),
                    point.x, point.y, false, option);
            if (!selecting) [pointerTarget setString:@""];
            return nil;
        }
        if (documentEditor.length) {
            documentDrag(documentEditor.UTF8String, selecting ? VMDDragMove : VMDDragEnd, anchor, point.x, point.y);
            if (!selecting) {
                owner = NULL;
                [documentEditor setString:@""];
            }
            return nil;
        }
        NSResponder *responder = window.firstResponder;
        if (responder == owner && [responder isKindOfClass:VMDVisualTextView.class]) {
            VMDVisualTextView *editor = (VMDVisualTextView *)responder;
            if ([expected isEqualToString:editor.string] &&
                [objc_getAssociatedObject(editor, &VMDVisualReaderInkVisibleKey) boolValue]) {
                NSPoint local = [editor convertPoint:event.locationInWindow fromView:nil];
                NSClipView *clip = editor.enclosingScrollView.contentView;
                NSPoint clipped = [clip convertPoint:event.locationInWindow fromView:nil];
                BOOL atEdge = selecting && clip &&
                    (clipped.y - NSMinY(clip.bounds) < scrollEdge || NSMaxY(clip.bounds) - clipped.y < scrollEdge);
                // At small page scales the native field can overlap the next painted paragraph.
                // Resolve the drop against the page even inside that field, but leave clicks native.
                if (selecting) draggedText = YES;
                if (((draggedText && !selecting) || !NSPointInRect(local, editor.bounds) || atEdge) && editor.identifier.length) {
                    // The document selection can outlive the block's native field.
                    [documentEditor setString:editor.identifier];
                    BOOL promoted = documentDrag(documentEditor.UTF8String, VMDDragStart, anchor, point.x, point.y);
                    if (promoted) {
                        [expected setString:@""];
                        if (!selecting) {
                            documentDrag(documentEditor.UTF8String, VMDDragEnd, anchor, point.x, point.y);
                            owner = NULL;
                            [documentEditor setString:@""];
                        }
                        return nil;
                    }
                    [documentEditor setString:@""];
                }
                NSUInteger end = [editor characterIndexForInsertionAtPoint:local];
                if (end <= editor.string.length) {
                    [editor setSelectedRange:NSMakeRange(MIN(anchor, end), MAX(anchor, end) - MIN(anchor, end))
                                     affinity:end < anchor ? NSSelectionAffinityUpstream : NSSelectionAffinityDownstream
                               stillSelecting:selecting];
                }
            }
        }
        if (!selecting) {
            owner = NULL;
            [expected setString:@""];
        }
        return nil;
    });
    vmd_add_window_notification(window, NSWindowDidResignKeyNotification, ^(NSNotification *note) {
        NSResponder *responder = [(NSWindow *)note.object firstResponder];
        if ([responder isKindOfClass:NSTextView.class]) vmd_suspend_pinyin((NSTextView *)responder);
        if (documentEditor.length) documentDrag(documentEditor.UTF8String, VMDDragCancel, anchor, 0, 0);
        if (pointerTarget.length) pointer(pointerTarget.UTF8String, VMDDragCancel, 0, 0, false, false);
        [documentEditor setString:@""];
        [pointerTarget setString:@""];
        owner = NULL;
        [expected setString:@""];
    });
}

static void vmd_set_visual_reader_ink(void *object, void *reader_object,
                                     const char *identifier_prefix, const char *text, int textLength,
                                     const VMDVisualGlyph *glyphs, int count) {
    VMDVisualTextView *view = (VMDVisualTextView *)object;
    if (object_getClass(view) != [VMDVisualTextView class] ||
        object_getClass(view.layoutManager) != [VMDVisualLayoutManager class]) {
        return;
    }
    NSView *reader = (NSView *)reader_object;
    NSString *prefix = [NSString stringWithUTF8String:identifier_prefix];
    NSMutableArray<NSView *> *labels = [NSMutableArray array];
    for (NSView *child in reader.subviews) {
        if ([child.identifier hasPrefix:prefix]) {
            [labels addObject:child];
        }
    }
    NSData *data = count > 0 ? [NSData dataWithBytes:glyphs length:(NSUInteger)count * sizeof(*glyphs)] : nil;
    objc_setAssociatedObject(view, &VMDVisualGlyphsKey, data, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &VMDVisualReaderViewsKey, labels, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &VMDVisualReaderPrefixKey, prefix, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *expected = [[NSString alloc] initWithBytes:text length:textLength encoding:NSUTF8StringEncoding];
    objc_setAssociatedObject(view, &VMDVisualReaderTextKey, expected, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [expected release];
    [view vmdRefreshReaderInk];
    for (NSView *child in view.subviews) {
        [view vmdAlignInsertionIndicator:child];
    }
}

static void vmd_set_visual_caret_rows(void *object, const VMDVisualCaretRow *rows, int count) {
    NSTextView *view = (NSTextView *)object;
    BOOL install = object_getClass(view) == [NSTextView class] && count > 0;
    if (install) {
        // Add drawing behavior to the existing text view and layout manager.
        // Keep their storage, layout and delegates in place.
        object_setClass(view, [VMDVisualTextView class]);
        // Route external drops through the document, never into the temporary field.
        [view unregisterDraggedTypes];
        objc_setAssociatedObject(view, &VMDVisualOriginalMinSizeKey,
                                 [NSValue valueWithSize:view.minSize], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSLayoutManager *manager = view.layoutManager;
        if (object_getClass(manager) == [NSLayoutManager class]) {
            object_setClass(manager, [VMDVisualLayoutManager class]);
        }
    }
    if (object_getClass(view) == [VMDVisualTextView class]) {
        NSSize minimum = [objc_getAssociatedObject(view, &VMDVisualOriginalMinSizeKey) sizeValue];
        if (count > 0) {
            // TextKit may size the view to its used glyphs, which can clip the
            // selection at the bottom of the last rendered row.
            VMDVisualCaretRow last = rows[count - 1];
            minimum.height = fmax(minimum.height, ceil(last.top + last.height));
        }
        if (!NSEqualSizes(view.minSize, minimum)) {
            view.minSize = minimum;
        }
        NSSize size = view.frame.size;
        if (size.height < minimum.height) {
            size.height = minimum.height;
            [view setFrameSize:size];
        }
        NSData *data = count > 0
            ? [NSData dataWithBytes:rows length:(NSUInteger)count * sizeof(*rows)]
            : nil;
        NSData *previous = objc_getAssociatedObject(view, &VMDVisualCaretRowsKey);
        if (previous == data || [previous isEqualToData:data]) {
            return;
        }
        objc_setAssociatedObject(view, &VMDVisualCaretRowsKey, data, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view.selectedRange.length > 0) {
            view.needsDisplay = YES;
        }
        for (NSView *subview in view.subviews) {
            [(VMDVisualTextView *)view vmdAlignInsertionIndicator:subview];
        }
    }
}


static void vmd_restore_source_scroll_after_layout(void *editorObject, void *scrollObject, double offset) {
    NSTextView *editor = editorObject;
    NSScrollView *scroll = scrollObject;
    NSWindow *window = editor.window;
    NSRange selection = editor.selectedRange;
    // Caret reveal may continue scrolling for several display frames after
    // a tab is restored. Preserve this transaction only until the next input,
    // selection change or explicit restoration of the same viewport.
    static char transactionKey;
    NSClipView *clip = scroll.contentView;
    if (!window || !clip || ![editor isDescendantOf:scroll]) return;
    NSObject *token = [[[NSObject alloc] init] autorelease];
    objc_setAssociatedObject(clip, &transactionKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __block BOOL cancelled = NO, restoring = NO;
    id input = [NSEvent addLocalMonitorForEventsMatchingMask:
        NSEventMaskScrollWheel | NSEventMaskKeyDown | NSEventMaskLeftMouseDown |
        NSEventMaskLeftMouseDragged | NSEventMaskRightMouseDown handler:^NSEvent *(NSEvent *e) {
            cancelled = YES;
            return e;
        }];
    void (^restore)(void) = ^{
        if (cancelled || restoring || objc_getAssociatedObject(clip, &transactionKey) != token) return;
        if (editor.window != window || scroll.window != window || editor.hiddenOrHasHiddenAncestor ||
            editor.hasMarkedText || !NSEqualRanges(editor.selectedRange, selection)) {
            cancelled = YES;
            return;
        }
        NSRect bounds = clip.bounds;
        bounds.origin.y = offset;
        NSPoint target = [clip constrainBoundsRect:bounds].origin;
        if (target.y == clip.bounds.origin.y) return;
        restoring = YES;
        [clip scrollToPoint:target];
        [scroll reflectScrolledClipView:clip];
        restoring = NO;
    };
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:NSViewBoundsDidChangeNotification object:clip
        queue:nil usingBlock:^(NSNotification *note) {
            if (!restoring && !cancelled) dispatch_async(dispatch_get_main_queue(), restore);
        }];
    [window.contentView layoutSubtreeIfNeeded];
    restore();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [center removeObserver:observer];
        if (input) [NSEvent removeMonitor:input];
        if (objc_getAssociatedObject(clip, &transactionKey) == token)
            objc_setAssociatedObject(clip, &transactionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
}
