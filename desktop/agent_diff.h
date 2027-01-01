// Diff text stays selectable, including the original signs and line breaks.
// One background per logical line, even when TextKit wraps it across the view.
static NSInteger mdxDiffSign(NSString *text,NSUInteger start){
    if(start+1>=text.length||[text characterAtIndex:start+1]!=' ')return 0;
    unichar c=[text characterAtIndex:start];
    return c=='+'?1:(c==0x2212||c=='-'?-1:0);
}

static NSColor *mdxDiffInk(BOOL added){
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance){
        NSString *match=[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]];
        if([match isEqual:NSAppearanceNameDarkAqua])
            return added?[NSColor colorWithSRGBRed:.46 green:.91 blue:.59 alpha:1]:[NSColor colorWithSRGBRed:1 green:.58 blue:.56 alpha:1];
        return added?[NSColor colorWithSRGBRed:.02 green:.43 blue:.18 alpha:1]:[NSColor colorWithSRGBRed:.72 green:.12 blue:.16 alpha:1];
    }];
}

@interface MDXDiffText : NSTextView
@end
@implementation MDXDiffText
- (void)drawRect:(NSRect)dirty {
    NSLayoutManager *layout=self.layoutManager;
    NSPoint origin=self.textContainerOrigin;
    NSString *text=self.string;
    [layout ensureLayoutForTextContainer:self.textContainer];
    [layout enumerateLineFragmentsForGlyphRange:NSMakeRange(0,layout.numberOfGlyphs)
        usingBlock:^(NSRect rect,NSRect used,NSTextContainer *container,NSRange glyphs,BOOL *stop){
            rect=NSMakeRect(0,origin.y+rect.origin.y,self.bounds.size.width,rect.size.height);
            if(NSMinY(rect)>=NSMaxY(dirty)){*stop=YES;return;}
            if(!glyphs.length||NSMaxY(rect)<=NSMinY(dirty))return;
            NSUInteger index=[layout characterIndexForGlyphAtIndex:glyphs.location];
            NSInteger sign=mdxDiffSign(text,[text lineRangeForRange:NSMakeRange(index,0)].location);
            if(!sign)return;
            if(NSMaxRange(glyphs)==layout.numberOfGlyphs)rect.size.height+=5;
            NSColor *color=sign>0?NSColor.systemGreenColor:NSColor.systemRedColor;
            [[color colorWithAlphaComponent:.12] setFill];NSRectFillUsingOperation(rect,NSCompositingOperationSourceOver);
            [[color colorWithAlphaComponent:.08] setFill];rect.size.width=25;NSRectFillUsingOperation(rect,NSCompositingOperationSourceOver);
            [[color colorWithAlphaComponent:.85] setFill];rect.size.width=3;NSRectFillUsingOperation(rect,NSCompositingOperationSourceOver);
        }];
    [super drawRect:dirty];
}
@end

static MDXDiffText *mdxDiffText(NSString *text,CGFloat width){
    MDXDiffText *view=[[[MDXDiffText alloc]initWithFrame:MDXRect(0,0,width,1)]autorelease];
    view.editable=NO;
    view.drawsBackground=NO;
    view.verticallyResizable=NO;
    view.textContainer.widthTracksTextView=YES;
    view.textContainer.lineFragmentPadding=0;
    NSMutableAttributedString *content=[[[NSMutableAttributedString alloc]initWithString:text]autorelease];
    for(NSUInteger i=0;i<text.length;){
        NSRange range=[text lineRangeForRange:NSMakeRange(i,0)];
        NSInteger sign=mdxDiffSign(text,i);
        NSMutableParagraphStyle *style=MDXAuto(NSMutableParagraphStyle);
        style.firstLineHeadIndent=10;
        style.headIndent=sign?33:10;
        style.tailIndent=-8;
        BOOL gap=[text characterAtIndex:i]=='\n';
        style.lineSpacing=gap?0:2;
        style.paragraphSpacingBefore=gap?0:5;
        style.paragraphSpacing=gap?0:5;
        NSFont *font=[NSFont monospacedSystemFontOfSize:gap?3:(sign?13:12) weight:sign?NSFontWeightRegular:NSFontWeightSemibold];
        [content addAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:sign?MDXText:MDXMuted,NSParagraphStyleAttributeName:style} range:range];
        if(sign){
            [content addAttributes:@{NSFontAttributeName:[NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightBold],
                NSForegroundColorAttributeName:mdxDiffInk(sign>0),
                NSKernAttributeName:@7} range:NSMakeRange(i,1)];
        }
        i=NSMaxRange(range);
    }
    [view.textStorage setAttributedString:content];
    [view.layoutManager ensureLayoutForTextContainer:view.textContainer];
    CGFloat height=ceil(NSMaxY([view.layoutManager usedRectForTextContainer:view.textContainer]));
    [view setFrameSize:NSMakeSize(width,height+5)];
    return view;
}
static CGFloat mdxDiffBlock(NSView *parent,NSString *text,CGFloat y,CGFloat width){
    MDXDiffText *view=mdxDiffText(text,width);
    [view setFrameOrigin:NSMakePoint(15,y)];
    [parent addSubview:view];
    return NSMaxY(view.frame)+8;
}
