#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <math.h>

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
    [super didChangeText];
}

- (void)setMarkedText:(id)text selectedRange:(NSRange)selection replacementRange:(NSRange)replacement {
    [super setMarkedText:text selectedRange:selection replacementRange:replacement];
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
