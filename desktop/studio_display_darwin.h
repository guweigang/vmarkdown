#pragma once
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

// The text storage is always the complete script. Suppress glyphs, including
// paragraph separators, without adding attributes to the undoable buffer.
@interface VMDCodeLayout : NSObject <NSLayoutManagerDelegate>
@property(copy) NSIndexSet *hidden;
@end
@implementation VMDCodeLayout
- (void)dealloc { [_hidden release]; [super dealloc]; }
- (NSUInteger)layoutManager:(NSLayoutManager *)manager shouldGenerateGlyphs:(const CGGlyph *)glyphs
        properties:(const NSGlyphProperty *)properties characterIndexes:(const NSUInteger *)indexes
        font:(NSFont *)font forGlyphRange:(NSRange)range {
    if (!_hidden.count || !range.length) return 0;
    NSGlyphProperty *copy = malloc(sizeof(*copy) * range.length);
    for (NSUInteger i=0; i<range.length; i++)
        copy[i] = [_hidden containsIndex:indexes[i]] ? NSGlyphPropertyNull : properties[i];
    [manager setGlyphs:glyphs properties:copy characterIndexes:indexes font:font forGlyphRange:range];
    free(copy);
    return range.length;
}
- (BOOL)layoutManager:(NSLayoutManager *)manager shouldSetLineFragmentRect:(NSRectPointer)rect
        lineFragmentUsedRect:(NSRectPointer)used baselineOffset:(CGFloat *)baseline
        inTextContainer:(NSTextContainer *)container forGlyphRange:(NSRange)range {
    if (!_hidden.count || !range.length || ![_hidden containsIndexesInRange:
            [manager characterRangeForGlyphRange:range actualGlyphRange:NULL]]) return NO;
    rect->size.height = used->size.height = *baseline = 0;
    return YES;
}
@end

// A nonactivating child panel lets the pointer pass through to the editor.
@interface VMDCodeHover : NSObject
@property(retain) NSTextView *editor;
@property(assign) int ticket;
@property(assign) NSPoint point;
@property(assign) int position;
@property(assign) int navigation;
@property(assign) int kind;
@property(assign) int target;
- (void)navigate:(int)kind at:(int)position;
- (void)dismiss;
- (void)track:(NSPoint)point;
@end
static VMDCodeHover *VMDHover;
static NSPanel *VMDTip;
typedef bool (*VMDInfoCallback)(int64_t, int64_t);
static VMDInfoCallback VMDRequestInfo;
// 1 = automatic signature, 2 = explicit signature, 3 = definition.
typedef bool (*VMDNavigationCallback)(int64_t, int64_t, int64_t);
static VMDNavigationCallback VMDNavigate;
@implementation VMDCodeHover
- (void)dismiss {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    _ticket++;
    _navigation++;
    _kind = 0;
    if (VMDTip.isVisible) {
        [VMDTip.parentWindow removeChildWindow:VMDTip];
        [VMDTip orderOut:nil];
    }
}
- (NSInteger)symbolAt:(NSPoint)p {
    if (!_editor.window.isKeyWindow || _editor.hasMarkedText || !NSPointInRect(p,_editor.visibleRect)) return NSNotFound;
    if (![_editor isKindOfClass:NSTextView.class]) {
        NSPoint screen = [_editor.window convertPointToScreen:[_editor convertPoint:p toView:nil]];
        NSUInteger pos = [_editor characterIndexForPoint:screen];
        if (pos == NSNotFound) return NSNotFound;
        NSRect r = [_editor firstRectForCharacterRange:NSMakeRange(pos,1) actualRange:NULL];
        return NSPointInRect(screen,r) ? pos : NSNotFound;
    }
    NSPoint q = NSMakePoint(p.x-_editor.textContainerOrigin.x,p.y-_editor.textContainerOrigin.y);
    NSLayoutManager *lm = _editor.layoutManager;
    NSUInteger g = [lm glyphIndexForPoint:q inTextContainer:_editor.textContainer];
    if (g >= lm.numberOfGlyphs || !NSPointInRect(q,[lm boundingRectForGlyphRange:NSMakeRange(g,1)
            inTextContainer:_editor.textContainer])) return NSNotFound;
    NSUInteger pos = [lm characterIndexForGlyphAtIndex:g];
    if (pos >= _editor.string.length) return NSNotFound;
    unichar ch = [_editor.string characterAtIndex:pos];
    if (![[NSCharacterSet alphanumericCharacterSet] characterIsMember:ch] && ch != '_' && ch != '$') return NSNotFound;
    return pos;
}
- (void)navigate:(int)kind at:(int)position {
    [self dismiss];
    _target = position;
    _kind = kind;
    [self performSelector:@selector(requestNavigation) withObject:nil afterDelay:kind==1 ? 0.20 : 0];
}
- (void)requestNavigation {
    if (!_editor.window.isKeyWindow || _editor.hasMarkedText || !_kind) { [self dismiss]; return; }
    if (!VMDNavigate(_target,_kind,_navigation))
        [self performSelector:@selector(requestNavigation) withObject:nil afterDelay:0.08];
}
- (void)track:(NSPoint)p {
    // A pending automatic lookup must not swallow the last mouse move
    // before the pointer settles. Keep explicit and visible help intact.
    if (_kind > 1 || (_kind && VMDTip.isVisible)) return;
    NSInteger pos = [self symbolAt:p];
    if (_kind && pos == NSNotFound) return;
    [self dismiss];
    if (pos == NSNotFound) return;
    _position = (int)pos;
    _point = p;
    [self performSelector:@selector(request) withObject:nil afterDelay:0.42];
}
- (void)request {
    if (_editor.window.isKeyWindow && !_editor.hasMarkedText && !VMDRequestInfo(_position,_ticket))
        [self performSelector:@selector(request) withObject:nil afterDelay:0.15];
}
@end

static void vmd_code_present(const char *message, int start, int length, BOOL navigation) {
    NSTextView *editor = VMDHover.editor;
    if (!editor.window.isKeyWindow || editor.hasMarkedText) return;
    if (!VMDTip) {
        VMDTip = [[NSPanel alloc] initWithContentRect:NSZeroRect
            styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        VMDTip.ignoresMouseEvents = YES;
        VMDTip.hasShadow = YES;
        VMDTip.opaque = NO;
        VMDTip.backgroundColor = NSColor.clearColor;
    }
    VMDTip.appearance = editor.effectiveAppearance;
    NSTextField *label = [NSTextField wrappingLabelWithString:[NSString stringWithUTF8String:message]];
    label.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    if (start >= 0 && length > 0 && (NSUInteger)start+length <= label.stringValue.length) {
        NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString:label.stringValue
            attributes:@{NSFontAttributeName:label.font,NSForegroundColorAttributeName:NSColor.labelColor}] autorelease];
        [text addAttributes:@{NSFontAttributeName:[NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightBold],
            NSBackgroundColorAttributeName:[NSColor.systemBlueColor colorWithAlphaComponent:0.25]}
            range:NSMakeRange(start,length)];
        label.attributedStringValue = text;
    }
    label.maximumNumberOfLines = 12;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.preferredMaxLayoutWidth = MIN(500, NSWidth(editor.visibleRect)-24);
    NSSize size = label.fittingSize;
    label.frame = NSMakeRect(12,8,ceil(size.width),ceil(size.height));
    NSPoint p = [editor.window convertPointToScreen:[editor convertPoint:VMDHover.point toView:nil]];
    if (navigation) {
        NSRect caret = [editor firstRectForCharacterRange:NSMakeRange(VMDHover.target,0) actualRange:NULL];
        p = NSMakePoint(NSMinX(caret), NSMaxY(caret));
    }
    NSRect screen = editor.window.screen.visibleFrame;
    NSRect rect = NSMakeRect(p.x,p.y-22-size.height-16,ceil(size.width)+24,ceil(size.height)+16);
    rect.origin.x = MAX(NSMinX(screen)+4,MIN(rect.origin.x,NSMaxX(screen)-rect.size.width-4));
    if (navigation && p.y+rect.size.height+6 < NSMaxY(screen)) rect.origin.y = p.y+6;
    if (rect.origin.y < NSMinY(screen)) rect.origin.y = p.y+16;
    [VMDTip setFrame:rect display:NO];
    NSView *box = [[[NSView alloc] initWithFrame:NSMakeRect(0,0,rect.size.width,rect.size.height)] autorelease];
    box.wantsLayer = YES;
    box.layer.cornerRadius = 8;
    [editor.effectiveAppearance performAsCurrentDrawingAppearance:^{
        box.layer.backgroundColor = NSColor.controlBackgroundColor.CGColor;
        box.layer.borderColor = NSColor.separatorColor.CGColor;
    }];
    box.layer.borderWidth = 1;
    [box addSubview:label];
    VMDTip.contentView = box;
    [editor.window addChildWindow:VMDTip ordered:NSWindowAbove];
}

static void vmd_code_tip(int ticket, const char *message) {
    if (VMDHover.ticket == ticket && !VMDHover.kind) vmd_code_present(message,0,0,NO);
}
static void vmd_code_navigation(int kind, int position) {
    [VMDHover navigate:kind at:position];
}
static bool vmd_code_current(int ticket) {
    return VMDHover.navigation == ticket && VMDHover.kind && VMDHover.editor.window.isKeyWindow;
}
static void vmd_code_finish(const char *text, int start, int length) {
    if (!text || !*text) [VMDHover dismiss];
    else vmd_code_present(text,start,length,YES);
}
static bool vmd_code_cancel(void) {
    BOOL open = VMDTip.isVisible || VMDHover.kind > 1;
    [VMDHover dismiss];
    return open;
}
static void vmd_code_watch(NSTextView *editor) {
    if (!VMDHover) {
        VMDHover = [VMDCodeHover new];
        [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMouseMoved|NSEventMaskLeftMouseDown|
            NSEventMaskRightMouseDown|NSEventMaskKeyDown|NSEventMaskScrollWheel handler:^NSEvent *(NSEvent *event) {
            NSTextView *view = VMDHover.editor;
            // This monitor observes the entire process. Moving across the
            // document or the help panel must not cancel a Studio signature.
            // The Studio delegate dismisses it when key focus actually changes.
            if (!view || event.window != view.window) return event;
            if (event.type == NSEventTypeKeyDown && event.keyCode == 53 && VMDTip.isVisible &&
                event.window == view.window && !view.hasMarkedText) {
                [VMDHover dismiss];
                return nil;
            }
            if (event.type == NSEventTypeLeftMouseDown && event.window == view.window &&
                (event.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagControl|
                    NSEventModifierFlagOption|NSEventModifierFlagShift)) == NSEventModifierFlagCommand) {
                NSPoint p = [view convertPoint:event.locationInWindow fromView:nil];
                NSView *hit = [view.window.contentView hitTest:[view.window.contentView.superview
                    convertPoint:event.locationInWindow fromView:nil]];
                NSInteger target = [VMDHover symbolAt:p];
                if (target != NSNotFound && [hit isDescendantOf:view]) {
                    [VMDHover navigate:3 at:(int)target];
                    return nil;
                }
            }
            if (event.type == NSEventTypeMouseMoved && event.window == view.window)
                [VMDHover track:[view convertPoint:event.locationInWindow fromView:nil]];
            else [VMDHover dismiss];
            return event;
        }];
    }
    if (VMDHover.editor != editor) {
        [VMDHover dismiss];
        VMDHover.editor = editor;
        editor.window.acceptsMouseMovedEvents = YES;
    }
}

static void vmd_studio_watch(void *input, VMDInfoCallback info, VMDNavigationCallback navigation) {
    VMDRequestInfo = info;
    VMDNavigate = navigation;
    vmd_code_watch(input);
}

static bool vmd_code_anchor(void *view, int location, double *x, double *y) {
    NSTextView *editor = view;
    if (location < 0 || !editor.window || ([editor isKindOfClass:NSTextView.class] && location > editor.string.length)) return false;
    NSRect rect = [editor firstRectForCharacterRange:NSMakeRange(location,0) actualRange:NULL];
    if (!rect.size.height) return false;
    rect = [editor.window.contentView convertRect:[editor.window convertRectFromScreen:rect] fromView:nil];
    *x = NSMinX(rect);
    *y = NSMinY(rect);
    return true;
}

static void vmd_code_reveal(void *view, int location, int length) {
    NSTextView *editor = view;
    if (location < 0 || location > editor.string.length) return;
    [editor scrollRangeToVisible:NSMakeRange(location,MIN(length,editor.string.length-location))];
}

// Position gutter controls and guides by logical line using actual glyph
// fragments. The logical index stays stable through wrapping and folding.
static void vmd_code_marks(NSView *parent, CGFloat *tops, NSUInteger count, NSIndexSet *folded) {
    for (NSView *item in parent.subviews) {
        NSString *key = item.identifier;
        BOOL mark = [key hasPrefix:@"studio-mark-"];
        if (!mark && ![key hasPrefix:@"plugin-studio-editor:component:line:"] &&
            ![key hasPrefix:@"plugin-studio-editor:component:fold:"]) continue;
        NSUInteger line = [[key componentsSeparatedByString:@":"].lastObject integerValue];
        item.hidden = line >= count || [folded containsIndex:line];
        if (item.hidden) continue;
        NSRect rect = item.frame;
        rect.origin.y = tops[line];
        if (mark && ([key containsString:@"-active:"] ||
            [key containsString:@"-body-g"])) rect.size.height = tops[line+1]-tops[line];
        item.frame = rect;
    }
}

// Track only our temporary ranges. TextKit moves these as characters are
// inserted or deleted. Never clear spelling, diagnostics or search globally.
static NSString *const VMDBracketMark = @"MarkDocX.Bracket";
static void vmd_code_brackets(void *view, int left, int right, bool dark) {
    NSTextView *editor = view;
    NSLayoutManager *lm = editor.layoutManager;
    NSUInteger n = editor.string.length;
    static char painted;
    if (objc_getAssociatedObject(lm,&painted)) {
        for (NSUInteger i=0; i<n;) {
            NSRange range;
            if ([lm temporaryAttribute:VMDBracketMark atCharacterIndex:i effectiveRange:&range]) {
                for (NSString *key in @[VMDBracketMark,NSBackgroundColorAttributeName,NSForegroundColorAttributeName])
                    [lm removeTemporaryAttribute:key forCharacterRange:range];
            }
            i = MAX(i+1,NSMaxRange(range));
        }
        objc_setAssociatedObject(lm,&painted,nil,OBJC_ASSOCIATION_ASSIGN);
    }
    if (left<0 || right<=left || right>=n || editor.hasMarkedText || editor.selectedRange.length) return;
    NSColor *bg = dark ? [NSColor colorWithSRGBRed:0.40 green:0.73 blue:1 alpha:1]
                       : [NSColor colorWithSRGBRed:0.0 green:0.35 blue:0.81 alpha:1];
    NSDictionary *attrs = @{VMDBracketMark:@YES, NSBackgroundColorAttributeName:bg,
                             NSForegroundColorAttributeName:dark ? NSColor.blackColor : NSColor.whiteColor};
    [lm addTemporaryAttributes:attrs forCharacterRange:NSMakeRange(left,1)];
    [lm addTemporaryAttributes:attrs forCharacterRange:NSMakeRange(right,1)];
    objc_setAssociatedObject(lm,&painted,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void vmd_code_sync(void *view, const int *lines, int size, bool wrap, VMDInfoCallback callback, VMDNavigationCallback navigation) {
    VMDNavigate = navigation;
    NSTextView *editor = view;
    VMDRequestInfo = callback;
    vmd_code_watch(editor);
    if (editor.hasMarkedText) return;
    NSLayoutManager *lm = editor.layoutManager;
    static char layoutKey;
    VMDCodeLayout *layout = objc_getAssociatedObject(editor,&layoutKey);
    if (!layout) {
        layout = [[[VMDCodeLayout alloc] init] autorelease];
        objc_setAssociatedObject(editor,&layoutKey,layout,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        lm.delegate = layout;
    }
    NSScrollView *body = editor.enclosingScrollView;
    NSScrollView *outer = body.superview.enclosingScrollView;
    NSView *gutter = nil;
    for (NSView *child in outer.documentView.subviews)
        if ([child.identifier hasSuffix:@":gutter"]) gutter = child;
    if (!gutter) return;
    NSString *text = editor.string;
    NSUInteger length = text.length, count = 1;
    NSUInteger *starts = malloc(sizeof(*starts)*(length+2));
    starts[0] = 0;
    for (NSUInteger i=0;i<length;i++) if ([text characterAtIndex:i]=='\n') starts[count++]=i+1;
    starts[count]=length;
    NSMutableIndexSet *hidden = [NSMutableIndexSet indexSet], *folded = [NSMutableIndexSet indexSet];
    for (int i=0;i<size;i+=2) {
        NSUInteger a=lines[i], b=lines[i+1]+1;
        if (a >= b || b > count) continue;
        [hidden addIndexesInRange:NSMakeRange(starts[a],starts[b]-starts[a])];
        [folded addIndexesInRange:NSMakeRange(a,b-a)];
    }
    if (![layout.hidden isEqualToIndexSet:hidden]) {
        layout.hidden = hidden;
        [lm invalidateGlyphsForCharacterRange:NSMakeRange(0,length) changeInLength:0 actualCharacterRange:NULL];
        [editor setNeedsDisplay:YES];
    }
    if (wrap && NSMinX(body.contentView.bounds) != 0) [body.contentView scrollToPoint:NSZeroPoint];
    [lm ensureLayoutForTextContainer:editor.textContainer];
    CGFloat pad = NSMinY(editor.frame)+editor.textContainerOrigin.y;
    CGFloat *tops = calloc(count+1,sizeof(*tops));
    for (NSUInteger i=0;i<count;i++) {
        if ([folded containsIndex:i]) continue;
        NSRect line = starts[i]<length ? [lm lineFragmentRectForGlyphAtIndex:
            [lm glyphIndexForCharacterAtIndex:starts[i]] effectiveRange:NULL] : lm.extraLineFragmentRect;
        tops[i] = pad + line.origin.y;
    }
    tops[count] = pad + NSMaxY([lm usedRectForTextContainer:editor.textContainer]);
    for (NSInteger i=count-1;i>=0;i--) if ([folded containsIndex:i]) tops[i]=tops[i+1];
    CGFloat height = MAX(outer.contentSize.height,ceil(tops[count]+pad));
    for (NSView *v in @[outer.documentView,gutter,body,body.documentView,editor]) {
        CGFloat h = v==editor ? height-NSMinY(editor.frame) : height;
        if (NSHeight(v.frame)!=h) [v setFrameSize:NSMakeSize(NSWidth(v.frame),h)];
    }
    vmd_code_marks(gutter,tops,count,folded);
    vmd_code_marks(body.documentView,tops,count,folded);
    free(starts);
    free(tops);
}
