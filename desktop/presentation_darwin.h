#pragma once
#import <AppKit/AppKit.h>

#import <ImageIO/ImageIO.h>
#import "render_widgets_darwin.h"
#import "presenter_darwin.h"

static NSImage *mdx_slide_image(NSString *encoded, NSSize box) {
    if (!encoded.length || box.width <= 0 || box.height <= 0) return nil;
    NSData *data = [[[NSData alloc] initWithBase64EncodedString:encoded options:0] autorelease];
    CGImageSourceRef src = data ? CGImageSourceCreateWithData((CFDataRef)data,NULL) : NULL;
    if (!src) return nil;
    NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (id)kCGImageSourceThumbnailMaxPixelSize:@(MIN(2048, 2 * MAX(box.width,box.height)))};
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src,0,(CFDictionaryRef)opts);
    CFRelease(src);
    if (!cg) return nil;
    CGFloat w=CGImageGetWidth(cg), h=CGImageGetHeight(cg);
    CGFloat scale=MIN(1,MIN(box.width/w,box.height/h));
    NSImage *image=[[[NSImage alloc] initWithCGImage:cg size:NSMakeSize(w*scale,h*scale)] autorelease];
    CGImageRelease(cg);
    return image;
}

static NSString *mdx_slide_label(NSArray *page, NSUInteger i, NSUInteger count) {
    NSString *label=[NSString stringWithFormat:@"%lu / %lu", (unsigned long)i+1,(unsigned long)count];
    for (NSDictionary *b in page) {
        if ([b[@"kind"] hasPrefix:@"h"] && [b[@"text"] length]) {
            NSString *title=[b[@"text"] componentsSeparatedByString:@"\n"].firstObject;
            if (title.length>42) title=[[title substringWithRange:[title rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,42)]] stringByAppendingString:@"…"];
            return [label stringByAppendingFormat:@"   %@", title];
        }
    }
    return label;
}

// Content is plain host data. No WebView, document mutations or global event taps.
static NSAttributedString *mdx_rendered_page(NSArray *blocks, NSDictionary *spec, CGFloat size, BOOL zh, NSDictionary *assets, NSSize box, BOOL paper) {
    BOOL cover=[spec[@"layout"] isEqual:@"cover"], inserted=NO;
    NSMutableAttributedString *text=[[[NSMutableAttributedString alloc] init] autorelease];
    NSMutableDictionary *decoded=[NSMutableDictionary dictionary];
    NSUInteger pixels=0;
    for (NSDictionary *b in blocks) {
        NSString *kind=b[@"kind"], *s=b[@"text"] ?: @"";
        BOOL title=[kind isEqual:@"h1"]||[kind isEqual:@"h2"];
        BOOL heading=title||[kind hasPrefix:@"h"];
        BOOL table=[kind isEqual:@"table"], code=[kind isEqual:@"pre"];
        if(table){
            NSArray *rows=b[@"rows"];
            if (!inserted) {
                inserted=YES;
                for(NSString *widget in spec[@"widgets"]) mdx_attach(text,mdx_widget(widget,rows,floor(box.width-2),size,paper));
            }
            NSUInteger n=0;
            for(NSArray *cells in rows) n=MAX(n,cells.count);
            CGFloat pitch=box.width/MAX(n,1);
            // Keep each cell in its own column. Wide or verbose tables use
            // labelled lines so TextKit can wrap without hiding values.
            NSFont *font=[NSFont monospacedDigitSystemFontOfSize:size*.88 weight:NSFontWeightMedium];
            BOOL fits=n>0 && pitch>=size*2;
            for(NSArray *cells in rows) for(NSString *cell in cells)
                if ([cell containsString:@"\n"] || [cell containsString:@"\t"] ||
                    [cell sizeWithAttributes:@{NSFontAttributeName:font}].width+size>pitch) fits=NO;
            NSMutableParagraphStyle *style=[[[NSMutableParagraphStyle alloc] init] autorelease];
            NSMutableArray *tabs=[NSMutableArray array];
            for(NSUInteger col=1;col<n;col++)
                [tabs addObject:[[[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentLeft location:pitch*col options:@{}] autorelease]];
            style.tabStops=tabs;
            style.lineSpacing=size*.16;
            for(NSUInteger r=0;r<rows.count;r++) {
                NSArray *cells=rows[r];
                NSString *line=[cells componentsJoinedByString:@"\t"];
                if (!fits && rows.count>1) {
                    if(!r) continue;
                    NSMutableArray *fields=[NSMutableArray array];
                    for(NSUInteger c=0;c<cells.count;c++) {
                        NSString *name=c<[rows[0] count]?rows[0][c]:@"";
                        [fields addObject:name.length?[NSString stringWithFormat:@"%@  %@",name,cells[c]]:cells[c]];
                    }
                    line=[fields componentsJoinedByString:@"\u2028"];
                }
                style.paragraphSpacing=size*(r+1==rows.count?.95:.4);
                [text appendAttributedString:[[[NSAttributedString alloc] initWithString:[line stringByAppendingString:@"\n"]
                    attributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:r?mdx_ink(paper):mdx_accent(paper),NSParagraphStyleAttributeName:[[style copy] autorelease]}] autorelease]];
            }
            continue;
        }
        if([kind isEqual:@"img"]) {
            NSImage *image=decoded[s];
            if (!image && assets[s] && pixels<12000000 && decoded.count<32) {
                @autoreleasepool {
                    image=mdx_slide_image(assets[s],box);
                    if (image) {
                        decoded[s]=image;
                        NSImageRep *rep=image.representations.firstObject;
                        pixels+=rep.pixelsWide*rep.pixelsHigh;
                    }
                }
            }
            if (image) {
                NSTextAttachment *attachment=[[[NSTextAttachment alloc] init] autorelease];
                attachment.image=image;
                attachment.bounds=NSMakeRect(0,0,image.size.width,image.size.height);
                [text appendAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
                s=@"";
            } else s=zh?@"〔图片未载入〕":@"[Image unavailable]";
        }
        NSFont *font=code?[NSFont monospacedSystemFontOfSize:size*.84 weight:NSFontWeightRegular]:
            [NSFont systemFontOfSize:size*(title?(cover?2.36:1.85):heading?1.25:1) weight:heading?NSFontWeightBold:NSFontWeightRegular];
        NSColor *color=heading?mdx_ink(paper):(cover?mdx_accent(paper):mdx_muted(paper));
        if([kind isEqual:@"blockquote"]) color=paper?mdx_rgb(0x934318):[s hasPrefix:@"‼"]?[NSColor colorWithSRGBRed:1 green:.65 blue:.6 alpha:1]:
            [s hasPrefix:@"⚠"]?[NSColor colorWithSRGBRed:1 green:.81 blue:.52 alpha:1]:
            [NSColor colorWithSRGBRed:.55 green:.8 blue:1 alpha:1];
        NSMutableParagraphStyle *style=[[[NSMutableParagraphStyle alloc] init] autorelease];
        style.paragraphSpacing=title?size:0.55*size;
        style.lineSpacing=size*.18;
        [text appendAttributedString:[[[NSAttributedString alloc] initWithString:[s stringByAppendingString:@"\n"]
            attributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:style}] autorelease]];
    }
    return text;
}

static NSAttributedString *mdx_slide_body(NSArray *blocks, CGFloat size, BOOL zh, NSDictionary *assets, NSSize box) {
    return mdx_rendered_page(blocks,nil,size,zh,assets,box,NO);
}

@interface MDXSlideWindow : NSWindow {
@public
    NSArray *pages,*specs,*notes;
    NSScrollView *scroll;
    NSImageView *figure;
    MDXPresenter *speaker;
    BOOL paper;
    NSInteger index;
    BOOL zh;
    NSTextView *body;
    NSPopUpButton *counter;
    NSDictionary *assets;
    NSButton *previous,*next;
}
@end
@implementation MDXSlideWindow
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [speaker orderOut:nil];[speaker release];[specs release];[notes release];[pages release];[assets release];[super dealloc]; }
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)jump:(NSPopUpButton *)sender {
    NSInteger target=sender.indexOfSelectedItem;
    if (target>=0 && target<(NSInteger)pages.count && target!=index) {
        index=target;
        [self drawPage];
    }
}
- (void)hideSpeaker:(id)sender { [speaker orderOut:nil]; }
- (void)showSpeaker:(id)sender {
    if(speaker.visible){ [self hideSpeaker:nil];return; }
    for(NSScreen *screen in NSScreen.screens) {
        if(screen!=self.screen) { [speaker revealOn:screen]; return; }
    }
    NSAlert *alert=[[[NSAlert alloc] init] autorelease];
    alert.messageText=zh?@"在放映屏幕上显示备注？":@"Show notes on the audience display?";
    alert.informativeText=zh?@"观众和屏幕共享参与者也能看到备注。":@"Your audience and screen sharing participants can see the notes.";
    [alert addButtonWithTitle:zh?@"取消":@"Cancel"];
    [alert addButtonWithTitle:zh?@"显示":@"Show"];
    if([alert runModal]==NSAlertSecondButtonReturn) [speaker revealOn:self.screen];
}
- (void)drawPage {
    CGFloat w=NSWidth(self.frame),h=NSHeight(self.frame),left=w*.095;
    CGFloat size=MIN(36,MAX(17,w/50));
    NSDictionary *spec=specs.count==pages.count?specs[index]:nil;
    BOOL cover=[spec[@"layout"] isEqual:@"cover"];
    NSMutableArray *blocks=[[pages[index] mutableCopy] autorelease];
    NSImage *image=nil;
    if (w>=820 && cover) image=mdx_cover_art(w*.31,h*.54,paper);
    if (w>=820 && [spec[@"layout"] isEqual:@"columns"]) {
        for(NSUInteger i=0;i<blocks.count;i++) {
            NSDictionary *b=blocks[i];
            if(![b[@"kind"] isEqual:@"img"]) continue;
            image=mdx_slide_image(assets[b[@"text"]],NSMakeSize(w*.34,h*.60));
            if(image) [blocks removeObjectAtIndex:i];
            break;
        }
    }
    figure.image=image; figure.hidden=!image;
    figure.frame=NSMakeRect(w*.56,h*.2,w*.35,h*.60);
    CGFloat top=cover?h*.30:MAX(42,h*.085);
    scroll.frame=NSMakeRect(left,86,image?w*.435:w-2*left,h-86-top);
    [scroll tile];
    [body setFrameSize:scroll.contentSize];
    NSSize box=NSMakeSize(MAX(1,scroll.contentSize.width-22),h*.46);
    NSAttributedString *content=spec?mdx_rendered_page(blocks,spec,size,zh,assets,box,paper):
        mdx_slide_body(blocks,size,zh,assets,box);
    [body.textStorage setAttributedString:content];
    [body.layoutManager ensureLayoutForTextContainer:body.textContainer];
    [body scrollPoint:NSZeroPoint];
    [body.enclosingScrollView reflectScrolledClipView:body.enclosingScrollView.contentView];
    speaker.title=[NSString stringWithFormat:@"%@   ·   %@",zh?@"演讲者":@"Presenter",mdx_slide_label(pages[index],index,pages.count)];
    NSString *note=notes.count==pages.count?notes[index]:@"";
    speaker->notesView.string=note.length?note:(zh?@"本页没有备注":@"No notes for this slide");
    [speaker->notesView scrollPoint:NSZeroPoint];
    [counter selectItemAtIndex:index];
    previous.enabled=index>0;
    next.enabled=index+1<(NSInteger)pages.count;
}
- (void)advance:(id)sender { if(index+1<(NSInteger)pages.count){index++;[self drawPage];} }
- (void)back:(id)sender { if(index>0){index--;[self drawPage];} }
- (void)finish:(id)sender { [NSApp stopModal]; }
- (void)sendEvent:(NSEvent *)event {
    if(event.type==NSEventTypeKeyDown) {
        switch(event.keyCode) {
            case 45: [self showSpeaker:nil];return;
            case 53: if(speaker.visible)[self hideSpeaker:nil];else [self finish:nil];return;
            case 123: case 126: case 116: [self back:nil];return;
            case 124: case 125: case 121: case 49: [self advance:nil];return;
            case 115: index=0; [self drawPage];return;
            case 119: index=pages.count-1; [self drawPage];return;
            case 13: if(event.modifierFlags&NSEventModifierFlagCommand){[self finish:nil];return;}
        }
    }
    [super sendEvent:event];
}
@end

static MDXSlideWindow *mdx_build_show(NSArray *deck, const char *images, bool chinese, NSRect frame, NSDictionary *plan, NSArray *notes) {
    MDXSlideWindow *win=[[MDXSlideWindow alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    win.releasedWhenClosed=NO;
    win->paper=[plan[@"theme"] isEqual:@"paper"];
    win->specs=[plan[@"pages"] retain];win->notes=[notes retain];
    win->speaker=[[MDXPresenter alloc] initChinese:chinese];
    win->speaker.appearance=[NSAppearance appearanceNamed:win->paper?NSAppearanceNameAqua:NSAppearanceNameDarkAqua];
    win->speaker.contentView.wantsLayer=YES;
    win->speaker.contentView.layer.backgroundColor=mdx_rgb(win->paper?0xf7f9f8:0x152030).CGColor;
    [NSNotificationCenter.defaultCenter addObserver:win selector:@selector(hideSpeaker:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
    win->figure=[[[NSImageView alloc] init] autorelease];
    win->figure.imageScaling=NSImageScaleProportionallyDown;
    [win.contentView addSubview:win->figure];
    win->assets=[[NSJSONSerialization JSONObjectWithData:[@(images) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] retain];
    win->pages=[deck retain];win->zh=chinese;
    win.appearance=[NSAppearance appearanceNamed:win->paper?NSAppearanceNameAqua:NSAppearanceNameDarkAqua];
    win.backgroundColor=win->paper?mdx_rgb(0xf7f9f8):[NSColor colorWithSRGBRed:.055 green:.075 blue:.115 alpha:1];
    win.contentView.wantsLayer=YES;
    win.contentView.layer.backgroundColor=win.backgroundColor.CGColor;
    win.collectionBehavior=NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorMoveToActiveSpace;
    CGFloat w=NSWidth(frame),h=NSHeight(frame),left=w*.095;
    NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(left,90,w-2*left,h-90-MAX(65,h*.115))] autorelease];
    win->scroll=scroll;scroll.hasVerticalScroller=YES;scroll.autohidesScrollers=YES;scroll.drawsBackground=NO;
    NSTextView *body=[[[NSTextView alloc] initWithFrame:NSMakeRect(0,0,scroll.contentSize.width,scroll.contentSize.height)] autorelease];
    body.drawsBackground=NO;body.editable=NO;body.selectable=NO;
    body.verticallyResizable=YES;body.horizontallyResizable=NO;
    body.maxSize=NSMakeSize(CGFLOAT_MAX,CGFLOAT_MAX);
    body.textContainer.widthTracksTextView=YES;
    body.autoresizingMask=NSViewWidthSizable;
    scroll.documentView=body;win->body=body;
    [win.contentView addSubview:scroll];
    win->previous=[NSButton buttonWithTitle:chinese?@"上一页":@"Previous" target:win action:@selector(back:)];
    win->next=[NSButton buttonWithTitle:chinese?@"下一页":@"Next" target:win action:@selector(advance:)];
    NSButton *exit=[NSButton buttonWithTitle:chinese?@"结束放映  Esc":@"End  Esc" target:win action:@selector(finish:)];
    NSButton *presenter=[NSButton buttonWithTitle:chinese?@"备注与计时":@"Presenter" target:win action:@selector(showSpeaker:)];
    presenter.toolTip=chinese?@"显示演讲者备注与计时 (N)":@"Presenter notes and timer (N)";
    CGFloat x=w-left;
    for(NSButton *button in @[exit,win->next,win->previous,presenter]){
        [button sizeToFit];x-=button.frame.size.width;
        [button setFrameOrigin:NSMakePoint(x,32)];
        [win.contentView addSubview:button];x-=10;
    }
    NSPopUpButton *count=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(left,30,MIN(420,MAX(72,x-left-12)),30) pullsDown:NO] autorelease];
    count.target=win;count.action=@selector(jump:);
    count.toolTip=chinese?@"跳转到幻灯片":@"Go to slide";
    count.cell.lineBreakMode=NSLineBreakByTruncatingTail;
    for(NSUInteger i=0;i<deck.count;i++) [count addItemWithTitle:mdx_slide_label(deck[i],i,deck.count)];
    win->counter=count;
    [win.contentView addSubview:count];
    [win drawPage];
    return win;
}

static void mdx_present_slides(const char *raw, const char *images, const char *render, const char *speakerNotes, bool chinese) {
    NSArray *deck=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if(![deck isKindOfClass:NSArray.class]||!deck.count)return;
    NSWindow *parent=NSApp.keyWindow;
    NSScreen *screen=parent.screen?:NSScreen.mainScreen;
    if(!screen)return;
    NSDictionary *plan=[NSJSONSerialization JSONObjectWithData:[@(render) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSArray *notes=[NSJSONSerialization JSONObjectWithData:[@(speakerNotes) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    MDXSlideWindow *win=mdx_build_show(deck,images,chinese,screen.frame,plan,notes);
    [NSApp runModalForWindow:win];
    [win hideSpeaker:nil];[win orderOut:nil];[win close];[win release];
    if(parent.isVisible)[parent makeKeyAndOrderFront:nil];
}
