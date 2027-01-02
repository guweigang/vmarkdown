#pragma once
#import "print_pipeline_darwin.h"

@protocol VMDPageHost
- (NSInteger)replaceBody:(NSRange)range text:(NSString *)text command:(int)command;
- (void)editMargin:(BOOL)isHeader rect:(NSRect)rect page:(NSUInteger)index;
@end

// An input surface aligned to the actual PDF, without a second text layout.
// Positions are UTF-16 in the document and points in each PDF media box.
@interface VMDPageCanvas : NSView <NSTextInputClient> {
@public
    PDFView *preview;
    id<VMDPageHost> host;
    BOOL zh;
    VMDPageMap *map;
    NSUInteger anchor, caret;
    CGFloat goal;
    NSString *marked;
    NSRange composition;
}
- (void)install:(VMDPageMap *)next;
- (void)reveal;
@end

@implementation VMDPageCanvas
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [marked release]; [map release];
    [super dealloc];
}
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder { self.needsDisplay=YES; return YES; }
- (BOOL)resignFirstResponder {
    if (marked.length) [self unmarkText];
    self.needsDisplay=YES;
    return YES;
}
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.IBeamCursor]; }
- (void)scrolled:(NSNotification *)note { self.needsDisplay=YES; }
- (void)install:(VMDPageMap *)next {
    if (!map) { anchor=caret=next->initial; goal=NAN; }
    [map release]; map=[next retain];
    anchor=MIN(anchor,map->text.length); caret=MIN(caret,map->text.length);
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc removeObserver:self];
    NSClipView *clip = preview.documentView.enclosingScrollView.contentView;
    clip.postsBoundsChangedNotifications=YES;
    [nc addObserver:self selector:@selector(scrolled:) name:NSViewBoundsDidChangeNotification object:clip];
    [nc addObserver:self selector:@selector(scrolled:) name:PDFViewScaleChangedNotification object:preview];
    self.needsDisplay=YES;
}
- (void)scrollWheel:(NSEvent *)event { [preview.documentView.enclosingScrollView scrollWheel:event]; }
- (NSRect)screenRun:(VMDPageRun)r {
    PDFPage *page=[preview.document pageAtIndex:r.page];
    return [self convertRect:[preview convertRect:r.rect fromPage:page] fromView:preview];
}
- (VMDPageRun)at:(NSUInteger)index {
    VMDPageRun best={0,0,0,NSMakeRect(map->left,map->height-map->top-18,1,18),12,0};
    NSUInteger distance=NSUIntegerMax;
    const VMDPageRun *runs=map->runs.bytes;
    for (NSUInteger i=0;i<map->runs.length/sizeof(*runs);i++) {
        VMDPageRun r=runs[i];
        if (r.start<=index && index<r.end) return r;
        NSUInteger d=index>=r.end?index-r.end:r.start-index;
        if (d<distance) { best=r; distance=d; }
    }
    return best;
}
- (CTLineRef)lineFor:(VMDPageRun)r {
    NSString *value=[map->text substringWithRange:NSMakeRange(r.start,r.end-r.start)];
    NSAttributedString *s=[[NSAttributedString alloc] initWithString:value attributes:@{NSFontAttributeName:vmdPaperFont(r.size,r.flags)}];
    CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)s);
    [s release];
    return line;
}
- (CGFloat)xFor:(NSUInteger)index run:(VMDPageRun)r {
    if (index<=r.start) return NSMinX(r.rect);
    CTLineRef line=[self lineFor:r];
    CGFloat scale=MIN(1,r.rect.size.width/MAX(1,CTLineGetTypographicBounds(line,NULL,NULL,NULL)));
    CGFloat value=CTLineGetOffsetForStringIndex(line,MIN(index,r.end)-r.start,NULL);
    CFRelease(line);
    return NSMinX(r.rect)+value*scale;
}
- (NSUInteger)hitRun:(VMDPageRun)r x:(CGFloat)x {
    if (x<=NSMinX(r.rect)) return r.start;
    if (x>=NSMaxX(r.rect)) return r.end;
    CTLineRef line=[self lineFor:r];
    CGFloat scale=MIN(1,r.rect.size.width/MAX(1,CTLineGetTypographicBounds(line,NULL,NULL,NULL)));
    CFIndex idx=CTLineGetStringIndexForPosition(line,CGPointMake((x-NSMinX(r.rect))/scale,0));
    CFRelease(line);
    return idx==kCFNotFound ? r.end : MIN(r.end,r.start+idx);
}
- (NSUInteger)hitPage:(NSUInteger)page point:(NSPoint)p {
    const VMDPageRun *items=map->runs.bytes;
    CGFloat score=CGFLOAT_MAX;
    NSUInteger best=caret;
    for (NSUInteger i=0;i<map->runs.length/sizeof(*items);i++) {
        VMDPageRun r=items[i];
        if (r.page!=page) continue;
        CGFloat dx=MAX(0,MAX(NSMinX(r.rect)-p.x,p.x-NSMaxX(r.rect)));
        CGFloat dy=MAX(0,MAX(NSMinY(r.rect)-p.y,p.y-NSMaxY(r.rect)));
        CGFloat d=dy*10000+dx;
        if (d<score) { best=i; score=d; }
    }
    return score==CGFLOAT_MAX ? caret : [self hitRun:items[best] x:p.x];
}
- (NSRect)insertionRect {
    VMDPageRun r=[self at:caret];
    r.rect.origin.x=[self xFor:caret run:r];
    r.rect.size.width=1.2;
    return [self screenRun:r];
}
- (void)reveal {
    if (!map || self.hidden) return;
    VMDPageRun r=[self at:caret];
    if (!NSContainsRect(self.bounds,[self insertionRect])) {
        r.rect.origin.x=[self xFor:caret run:r];
        r.rect.size.width=2;
        [preview goToRect:NSInsetRect(r.rect,-4,-10) onPage:[preview.document pageAtIndex:r.page]];
    }
    self.needsDisplay=YES;
    [self.inputContext invalidateCharacterCoordinates];
}
- (NSRange)selectedRange {return NSMakeRange(MIN(anchor,caret),MAX(anchor,caret)-MIN(anchor,caret));}
- (void)drawRect:(NSRect)dirty {
    if (!map || !preview.document) return;
    NSRange selected=self.selectedRange;
    if (selected.length) {
        [[NSColor.selectedTextBackgroundColor colorWithAlphaComponent:0.55] setFill];
        const VMDPageRun *runs=map->runs.bytes;
        for (NSUInteger i=0;i<map->runs.length/sizeof(*runs);i++) {
            VMDPageRun r=runs[i];
            NSRange range=NSIntersectionRange(selected,NSMakeRange(r.start,r.end-r.start));
            if (!range.length || !NSIntersectsRect(dirty,[self screenRun:r])) continue;
            CGFloat x=[self xFor:range.location run:r], end=[self xFor:NSMaxRange(range) run:r];
            r.rect.origin.x=MIN(x,end); r.rect.size.width=MAX(1,fabs(end-x));
            NSRectFillUsingOperation([self screenRun:r],NSCompositingOperationSourceOver);
        }
    }
    const VMDPageRun *breaks=map->breaks.bytes;
    for (NSUInteger i=0;i<map->breaks.length/sizeof(*breaks);i++) {
        VMDPageRun b=breaks[i];
        NSRect rect=[self screenRun:b];
        if (!NSIntersectsRect(dirty,rect)) continue;
        NSColor *ink=vmdPaperInk(0x396eb3);
        NSBezierPath *line=[NSBezierPath bezierPath];
        CGFloat dash[]={4,3};
        [line setLineDash:dash count:2 phase:0];
        [line moveToPoint:NSMakePoint(NSMinX(rect),NSMidY(rect))];
        [line lineToPoint:NSMakePoint(NSMaxX(rect),NSMidY(rect))];
        [ink setStroke]; [line stroke];
        NSString *label=zh ? @"  分页符  " : @"  Page Break  ";
        BOOL active=NSLocationInRange(b.start,selected);
        NSDictionary *style=@{NSFontAttributeName:[NSFont systemFontOfSize:11],NSForegroundColorAttributeName:active?NSColor.whiteColor:ink,
            NSBackgroundColorAttributeName:active?ink:NSColor.whiteColor};
        NSSize size=[label sizeWithAttributes:style];
        [label drawAtPoint:NSMakePoint(NSMidX(rect)-size.width/2,NSMidY(rect)-size.height/2) withAttributes:style];
    }
    if (self.window.firstResponder==self && (!selected.length || marked)) {
        NSRect rect=[self insertionRect];
        [vmdPaperInk(0x1761bc) setFill]; NSRectFill(rect);
        if (marked) [marked drawAtPoint:rect.origin withAttributes:@{NSBackgroundColorAttributeName:NSColor.textBackgroundColor,
            NSForegroundColorAttributeName:NSColor.textColor,NSUnderlineStyleAttributeName:@1,
            NSFontAttributeName:[NSFont systemFontOfSize:MAX(11,rect.size.height*0.7)]}];
    }
}
- (void)pointEvent:(NSEvent *)event drag:(BOOL)drag {
    if (!map) return;
    if (!drag && marked) [self unmarkText];
    NSPoint local=[preview convertPoint:event.locationInWindow fromView:nil];
    PDFPage *page=[preview pageForPoint:local nearest:drag];
    if (!page) return;
    NSUInteger n=[preview.document indexForPage:page];
    NSPoint point=[preview convertPoint:local toPage:page];
    if (!drag) {
        [self.window makeFirstResponder:self];
        const VMDPageRun *bs=map->breaks.bytes;
        for (NSUInteger i=0;i<map->breaks.length/sizeof(*bs);i++) {
            if (bs[i].page==n && NSPointInRect(point,bs[i].rect)) {
                anchor=bs[i].start; caret=bs[i].end; self.needsDisplay=YES; return;
            }
        }
        BOOL top=point.y>map->height-map->top;
        if (event.clickCount==2 && (top || point.y<map->bottom)) {
            CGFloat y=top ? map->height-map->top/2 : map->bottom/2;
            NSRect band=NSMakeRect(map->left,y-12,map->width-map->left-map->right,24);
            [host editMargin:top rect:[self.superview convertRect:[preview convertRect:band fromPage:page] fromView:preview] page:n];
            return;
        }
    }
    caret=[self hitPage:n point:point]; goal=NAN;
    if (!drag && !(event.modifierFlags&NSEventModifierFlagShift)) anchor=caret;
    if (!drag && event.clickCount==3 && map->text.length) {
        NSUInteger start=0, end=0;
        [map->text getLineStart:&start end:NULL contentsEnd:&end
                      forRange:NSMakeRange(caret,0)];
        anchor=start; caret=end;
    } else if (!drag && event.clickCount==2 && caret<map->text.length) {
        NSAttributedString *value=[[[NSAttributedString alloc] initWithString:map->text] autorelease]; NSRange word=[value doubleClickAtIndex:caret];
        anchor=word.location; caret=NSMaxRange(word);
    }
    self.needsDisplay=YES;
}
- (void)mouseDown:(NSEvent *)event { [self pointEvent:event drag:NO]; }
- (void)mouseDragged:(NSEvent *)event {
    [preview.documentView autoscroll:event];
    [self pointEvent:event drag:YES];
}
- (void)mouseUp:(NSEvent *)event { [self reveal]; }
- (void)moveTo:(NSUInteger)pos extend:(BOOL)extend {
    caret=MIN(pos,map->text.length);
    if (!extend) anchor=caret;
    [self reveal];
}
- (void)vertical:(int)direction extend:(BOOL)extend {
    VMDPageRun current=[self at:caret];
    if (isnan(goal)) goal=[self xFor:caret run:current];
    CGFloat best=CGFLOAT_MAX;
    const VMDPageRun *runs=map->runs.bytes;
    NSUInteger target=caret;
    for (NSUInteger i=0;i<map->runs.length/sizeof(*runs);i++) {
        VMDPageRun r=runs[i];
        CGFloat dy=((CGFloat)r.page-current.page)*map->height+NSMidY(current.rect)-NSMidY(r.rect);
        if (dy*direction<=1 || (r.page==current.page && NSIntersectsRect(NSMakeRect(0,NSMinY(r.rect),1,NSHeight(r.rect)),NSMakeRect(0,NSMinY(current.rect),1,NSHeight(current.rect))))) continue;
        CGFloat dx=MAX(0,MAX(NSMinX(r.rect)-goal,goal-NSMaxX(r.rect)));
        CGFloat d=fabs(dy)*10000+dx;
        if (d<best) {target=i; best=d;}
    }
    if (best!=CGFLOAT_MAX) {
        VMDPageRun r=runs[target];
        NSUInteger pos=[self hitRun:r x:goal];
        VMDPageRun resolved=[self at:pos];
        if (pos==r.end && pos<map->text.length && (resolved.page!=r.page || fabs(NSMidY(resolved.rect)-NSMidY(r.rect))>1))
            pos=[map->text rangeOfComposedCharacterSequenceAtIndex:pos-1].location;
        [self moveTo:pos extend:extend];
    }
}
- (NSUInteger)neighbor:(BOOL)right {
    NSString *text=map->text;
    NSUInteger p=caret;
    do {
        if (right && p<text.length) p=NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:p]);
        else if (!right && p>0) p=[text rangeOfComposedCharacterSequenceAtIndex:p-1].location;
        else break;
    } while (p<text.length && map->pad.length && [text characterAtIndex:p]==[map->pad characterAtIndex:0]);
    // The synthetic form feed is one structural boundary, not a typing stop.
    const VMDPageRun *bs=map->breaks.bytes;
    for (NSUInteger i=0;i<map->breaks.length/sizeof(*bs);i++) {
        VMDPageRun b=bs[i];
        if (p<b.start || p>b.end) continue;
        if (right) {
            p=b.end;
            while (p<text.length && [text characterAtIndex:p]=='\n') p++;
        } else {
            p=b.start;
            while (p && [text characterAtIndex:p-1]=='\n') p--;
        }
    }
    return p;
}
- (void)replace:(NSRange)range string:(NSString *)s command:(int)command {
    NSInteger after=[host replaceBody:range text:s command:command];
    if (after<0) { NSBeep(); return; }
    goal=NAN;
    [self moveTo:after extend:NO];
}
- (void)deleteDirection:(BOOL)forward {
    NSRange range=self.selectedRange;
    if (!range.length) {
        NSUInteger other=[self neighbor:forward];
        if (other==caret) return;
        range=NSMakeRange(MIN(other,caret),MAX(other,caret)-MIN(other,caret));
        NSRange br=[map->text rangeOfString:@"\f" options:0 range:range];
        if (br.length) range=br;
    }
    [self replace:range string:@"" command:0];
}
- (void)selectAll:(id)sender {anchor=0;caret=map->text.length;self.needsDisplay=YES;}
- (void)copy:(id)sender {
    if (!self.selectedRange.length) return;
    NSString *s=[map->text substringWithRange:self.selectedRange];
    if (map->pad.length) s=[s stringByReplacingOccurrencesOfString:map->pad withString:@""];
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:s forType:NSPasteboardTypeString];
}
- (void)cut:(id)sender {
    if (self.selectedRange.length) { [self copy:nil]; [self deleteDirection:NO]; }
}
- (void)paste:(id)sender {
    NSString *s=[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
    if (s) [self insertText:s replacementRange:NSMakeRange(NSNotFound,0)];
}
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if (!map || self.window.firstResponder!=self || marked || !(e.modifierFlags&NSEventModifierFlagCommand)) return NO;
    NSString *key=e.charactersIgnoringModifiers.lowercaseString;
    if ([key isEqual:@"a"]) [self selectAll:nil];
    else if ([key isEqual:@"c"]) [self copy:nil];
    else if ([key isEqual:@"x"]) [self cut:nil];
    else if ([key isEqual:@"v"]) [self paste:nil];
    else if ([key isEqual:@"z"]) [self replace:self.selectedRange string:@"" command:(e.modifierFlags&NSEventModifierFlagShift)?3:2];
    else if (e.keyCode==36 || e.keyCode==76) [self replace:self.selectedRange string:@"" command:1];
    else return NO;
    return YES;
}
- (void)keyDown:(NSEvent *)event {
    if (!map) return;
    if (!marked) {
        if ([self performKeyEquivalent:event]) return;
        BOOL shift=(event.modifierFlags&NSEventModifierFlagShift)!=0;
        if (event.keyCode==125 || event.keyCode==126) { [self vertical:event.keyCode==125 ? 1 : -1 extend:shift]; return; }
        goal=NAN;
        if (event.keyCode==123 || event.keyCode==124) {
            BOOL right=event.keyCode==124;
            NSUInteger next=(!shift && anchor!=caret) ? (right ? MAX(anchor,caret) : MIN(anchor,caret)) : [self neighbor:right];
            [self moveTo:next extend:shift]; return;
        }
    }
    [self interpretKeyEvents:@[event]];
}
- (void)doCommandBySelector:(SEL)command {
    if (command==@selector(deleteBackward:)) [self deleteDirection:NO];
    else if (command==@selector(deleteForward:)) [self deleteDirection:YES];
    else if (command==@selector(insertNewline:)) [self insertText:@"\n" replacementRange:NSMakeRange(NSNotFound,0)];
    else if (command==@selector(cancelOperation:)) {
        [marked release]; marked=nil; self.needsDisplay=YES;
    } else [super doCommandBySelector:command];
}
- (void)insertText:(id)value replacementRange:(NSRange)range {
    NSString *s=[value isKindOfClass:NSAttributedString.class] ? [value string] : value;
    if (marked || range.location==NSNotFound) range=marked ? composition : self.selectedRange;
    [marked release]; marked=nil;
    [self replace:range string:s command:0];
}
- (void)setMarkedText:(id)value selectedRange:(NSRange)selection replacementRange:(NSRange)replacement {
    if (!marked) composition=replacement.location==NSNotFound ? self.selectedRange : replacement;
    NSString *s=[value isKindOfClass:NSAttributedString.class] ? [value string] : value;
    [marked release]; marked=s.length ? [s copy] : nil;
    self.needsDisplay=YES;
}
- (void)unmarkText {
    if (marked) [self insertText:[[marked retain] autorelease] replacementRange:composition];
}
- (BOOL)hasMarkedText {return marked.length>0;}
- (NSRange)markedRange {return marked ? NSMakeRange(composition.location,marked.length) : NSMakeRange(NSNotFound,0);}
- (NSArray *)validAttributesForMarkedText {return @[];}
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)r actualRange:(NSRangePointer)actual {
    if (r.location>=map->text.length) return nil;
    r.length=MIN(r.length,map->text.length-r.location);
    if (actual) *actual=r;
    return [[[NSAttributedString alloc] initWithString:[map->text substringWithRange:r]] autorelease];
}
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual {
    if (actual) *actual=NSMakeRange(caret,0);
    return [self.window convertRectToScreen:[self convertRect:[self insertionRect] toView:nil]];
}
- (NSUInteger)characterIndexForPoint:(NSPoint)p {
    NSPoint local=[preview convertPoint:[self.window convertPointFromScreen:p] fromView:nil];
    PDFPage *page=[preview pageForPoint:local nearest:YES];
    return page ? [self hitPage:[preview.document indexForPage:page] point:[preview convertPoint:local toPage:page]] : NSNotFound;
}
@end
