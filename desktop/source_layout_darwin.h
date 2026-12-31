#pragma once
#import <AppKit/AppKit.h>

// The source text view is inside the code editor body, not the scroll
// document itself. TextKit wraps long URLs and fallback fonts differently
// from the portable editor's initial estimate. Fit all three clipping bounds.
static void vmd_fit_source_text(NSTextView *editor) {
    NSView *body = editor.superview;
    NSScrollView *scroll = editor.enclosingScrollView;
    NSView *document = scroll.documentView;
    if (!document || body.superview != document || editor.hasMarkedText ||
        ![body.identifier hasSuffix:@":body"] || NSWidth(editor.bounds) <= 0) return;
    NSLayoutManager *manager = editor.layoutManager;
    NSTextContainer *container = editor.textContainer;
    [manager ensureLayoutForTextContainer:container];
    CGFloat bottom = NSMaxY([manager usedRectForTextContainer:container]);
    if (manager.extraLineFragmentTextContainer == container)
        bottom = MAX(bottom,NSMaxY(manager.extraLineFragmentRect));
    CGFloat pad = NSMinY(editor.frame) + editor.textContainerOrigin.y;
    CGFloat height = MAX(scroll.contentSize.height,ceil(pad + bottom + MAX(pad,12)));
    NSView *gutter = nil;
    for (NSView *view in document.subviews)
        if ([view.identifier hasSuffix:@":gutter"]) gutter = view;
    for (NSView *view in @[document,body,editor]) {
        CGFloat h = view == editor ? height - NSMinY(editor.frame) : height;
        if (NSHeight(view.frame) != h) [view setFrameSize:NSMakeSize(NSWidth(view.frame),h)];
    }
    if (gutter && NSHeight(gutter.frame) != height)
        [gutter setFrameSize:NSMakeSize(NSWidth(gutter.frame),height)];
    // Only the line buttons near the viewport are mounted.
    NSString *text = editor.string;
    NSUInteger line = 0, start = 0;
    for (NSView *button in gutter.subviews) {
        if (![button.identifier containsString:@":component:line:"]) continue;
        NSUInteger index = [[button.identifier componentsSeparatedByString:@":"].lastObject integerValue];
        if (index < line) { line = 0; start = 0; }
        while (line < index && start < text.length) {
            NSRange next = [text rangeOfString:@"\n" options:0 range:NSMakeRange(start,text.length-start)];
            if (next.location == NSNotFound) return;
            start = NSMaxRange(next);
            line++;
        }
        NSRect fragment = start < text.length ? [manager lineFragmentRectForGlyphAtIndex:
            [manager glyphIndexForCharacterAtIndex:start] effectiveRange:NULL] : manager.extraLineFragmentRect;
        if (NSHeight(fragment) > 0 && NSMinY(button.frame) != pad + NSMinY(fragment))
            [button setFrameOrigin:NSMakePoint(NSMinX(button.frame),pad + NSMinY(fragment))];
    }
}
