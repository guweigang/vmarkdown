#pragma once
#import <AppKit/AppKit.h>

// An external destination can acknowledge receipt, but cannot participate
// in this document's undo transaction. Never grant delete/move permission.
@interface MDXTextDragSource : NSObject <NSDraggingSource>
@end
@implementation MDXTextDragSource
- (NSDragOperation)draggingSession:(NSDraggingSession *)s sourceOperationMaskForDraggingContext:(NSDraggingContext)c {
    return NSDragOperationCopy;
}
@end

// Publish the text immediately. RTF serialization may load the AppKit
// exporter for the first time, so defer it until a receiver asks for it.
@interface MDXDragRTF : NSObject <NSPasteboardItemDataProvider>
@property(copy) NSString *plain;
@property(copy) NSData *traits;
@end
@implementation MDXDragRTF
- (void)dealloc {
    [_plain release];
    [_traits release];
    [super dealloc];
}
- (void)pasteboard:(NSPasteboard *)board item:(NSPasteboardItem *)item provideDataForType:(NSPasteboardType)type {
    NSString *plain = self.plain;
    const char *bytes = plain.UTF8String;
    const unsigned char *styles = self.traits.bytes;
    NSMutableAttributedString *rich = [[[NSMutableAttributedString alloc] initWithString:plain] autorelease];
    NSUInteger n = strlen(bytes), start = 0;
    for (NSUInteger i = 0; i < n;) {
        unsigned char mask = styles[i];
        NSUInteger j = i + 1;
        while (j < n && styles[j] == mask) j++;
        NSString *run = [[[NSString alloc] initWithBytes:bytes+i length:j-i encoding:NSUTF8StringEncoding] autorelease];
        if (!run) return;
        NSRange range = NSMakeRange(start, run.length);
        NSFont *font = (mask & 1) ? [NSFont fontWithName:@"Menlo" size:14] : [NSFont fontWithName:@"Helvetica" size:14];
        if (!font) font = [NSFont systemFontOfSize:14];
        if (mask & 2) font = [NSFontManager.sharedFontManager convertFont:font toHaveTrait:NSBoldFontMask];
        if (mask & 4) font = [NSFontManager.sharedFontManager convertFont:font toHaveTrait:NSItalicFontMask];
        [rich addAttribute:NSFontAttributeName value:font range:range];
        if (mask & 8) [rich addAttribute:NSStrikethroughStyleAttributeName value:@1 range:range];
        start += run.length;
        i = j;
    }
    NSData *rtf = [rich RTFFromRange:NSMakeRange(0,rich.length) documentAttributes:@{}];
    if (rtf) [item setData:rtf forType:type];
}
@end

static BOOL mdx_start_text_drag(void *win, const char *bytes, const unsigned char *styles) {
    NSWindow *window = win;
    NSEvent *event = NSApp.currentEvent;
    if (event.window != window || event.type != NSEventTypeLeftMouseDragged) return NO;
    NSString *plain = [NSString stringWithUTF8String:bytes];
    if (!plain.length) return NO;
    NSPasteboardItem *item = [[[NSPasteboardItem alloc] init] autorelease];
    MDXDragRTF *provider = [[[MDXDragRTF alloc] init] autorelease];
    provider.plain = plain;
    provider.traits = [NSData dataWithBytes:styles length:strlen(bytes)];
    [item setDataProvider:provider forTypes:@[NSPasteboardTypeRTF]];
    [item setString:plain forType:NSPasteboardTypeString];
    NSDraggingItem *drag = [[[NSDraggingItem alloc] initWithPasteboardWriter:item] autorelease];
    NSView *view = window.contentView;
    NSPoint at = [view convertPoint:event.locationInWindow fromView:nil];
    NSRange line = [plain lineRangeForRange:NSMakeRange(0,0)];
    NSRange prefix = [plain rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,MIN(line.length,80))];
    NSTextField *label = [NSTextField labelWithString:[plain substringWithRange:prefix]];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.frame = NSMakeRect(0,0,MIN(260,MAX(55,label.intrinsicContentSize.width+8)),24);
    label.drawsBackground = YES;
    label.backgroundColor = NSColor.selectedTextBackgroundColor;
    NSBitmapImageRep *bitmap = [label bitmapImageRepForCachingDisplayInRect:label.bounds];
    [label cacheDisplayInRect:label.bounds toBitmapImageRep:bitmap];
    NSImage *image = [[[NSImage alloc] initWithSize:label.bounds.size] autorelease];
    [image addRepresentation:bitmap];
    [drag setDraggingFrame:NSMakeRect(at.x,at.y,label.bounds.size.width,24) contents:image];
    static MDXTextDragSource *source;
    if (!source) source = [MDXTextDragSource new];
    return [view beginDraggingSessionWithItems:@[drag] event:event source:source] != nil;
}

// Accept only the four text traits. Do not execute or import links,
// attachments or hidden metadata from another application.
static bool mdx_drag_traits(const char *bytes, unsigned char *out, int count) {
    NSPasteboard *board = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];
    NSData *data = [board dataForType:NSPasteboardTypeRTF];
    if (!data.length || data.length > 2097152) return false;
    NSAttributedString *rich = [[[NSAttributedString alloc] initWithRTF:data documentAttributes:nil] autorelease];
    if (!rich || ![rich.string isEqualToString:[NSString stringWithUTF8String:bytes]]) return false;
    NSUInteger offset = 0;
    for (NSUInteger i = 0; i < rich.length;) {
        NSRange r;
        NSDictionary *attrs = [rich attributesAtIndex:i effectiveRange:&r];
        NSFont *font = attrs[NSFontAttributeName];
        NSFontTraitMask traits = font ? [NSFontManager.sharedFontManager traitsOfFont:font] : 0;
        unsigned char mask = (font.isFixedPitch ? 1 : 0) | ((traits & NSBoldFontMask) ? 2 : 0)
            | ((traits & NSItalicFontMask) ? 4 : 0) | ([attrs[NSStrikethroughStyleAttributeName] integerValue] ? 8 : 0);
        NSUInteger size = [[rich.string substringWithRange:r] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (!size || offset + size > count) return false;
        memset(out+offset, mask, size);
        offset += size;
        i = NSMaxRange(r);
    }
    return offset == count;
}
