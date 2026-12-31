#pragma once
#import <AppKit/AppKit.h>

// Measure only. The UI tree must be the single owner of scroll geometry:
// changing documentView here lets the next gutter refresh clamp the offset
// against the old estimate before TextKit gets to correct it again.
static double vmd_measure_source_text(NSTextView *editor, double *rows, int count) {
    if (!editor || editor.hasMarkedText || NSWidth(editor.bounds) <= 0 || count < 1) return 0;
    NSLayoutManager *manager = editor.layoutManager;
    NSTextContainer *container = editor.textContainer;
    if (!manager || !container) return 0;
    [manager ensureLayoutForTextContainer:container];
    CGFloat bottom = NSMaxY([manager usedRectForTextContainer:container]);
    if (manager.extraLineFragmentTextContainer == container)
        bottom = MAX(bottom, NSMaxY(manager.extraLineFragmentRect));
    CGFloat pad = NSMinY(editor.frame) + editor.textContainerOrigin.y;
    NSString *text = editor.string;
    NSUInteger start = 0;
    for (int i = 0; i < count; i++) {
        NSRect fragment = start < text.length ? [manager lineFragmentRectForGlyphAtIndex:
            [manager glyphIndexForCharacterAtIndex:start] effectiveRange:NULL] : manager.extraLineFragmentRect;
        rows[i] = pad + NSMinY(fragment);
        if (i+1 < count) {
            NSRange next = [text rangeOfString:@"\n" options:0 range:NSMakeRange(start,text.length-start)];
            if (next.location == NSNotFound) return 0;
            start = NSMaxRange(next);
        }
    }
    return ceil(pad + bottom + MAX(pad,12));
}
