#pragma once
#include "agent_typeset.h"
// Interpret typography only. Never install links, HTML or remote attachments
// from model output. Source navigation belongs to the verified turn.
static NSAttributedString *mdxInline(NSString *s,CGFloat size,BOOL bold,BOOL literal) {
    NSAttributedString *parsed=nil;
    if(!literal){
        NSAttributedStringMarkdownParsingOptions *opts=MDXAuto(NSAttributedStringMarkdownParsingOptions);
        opts.interpretedSyntax=NSAttributedStringMarkdownInterpretedSyntaxInlineOnlyPreservingWhitespace;
        parsed=[[[NSAttributedString alloc]initWithMarkdownString:s options:opts baseURL:nil error:nil]autorelease];
    }
    if(!parsed.length)parsed=[[[NSAttributedString alloc]initWithString:s]autorelease];
    NSMutableAttributedString *out=[[[NSMutableAttributedString alloc]initWithString:parsed.string]autorelease];
    NSMutableParagraphStyle *style=MDXAuto(NSMutableParagraphStyle);
    style.lineSpacing=4;
    style.lineBreakMode=NSLineBreakByWordWrapping;
    [parsed enumerateAttribute:NSInlinePresentationIntentAttributeName inRange:NSMakeRange(0,parsed.length) options:0 usingBlock:^(NSNumber *value,NSRange r,BOOL *stop){
        NSUInteger intent=value.unsignedIntegerValue;
        BOOL mono=literal||(intent&NSInlinePresentationIntentCode);
        CGFloat weight=bold||(intent&NSInlinePresentationIntentStronglyEmphasized)?NSFontWeightSemibold:NSFontWeightRegular;
        NSFont *font=mono?[NSFont monospacedSystemFontOfSize:size-1 weight:weight]:[NSFont systemFontOfSize:size weight:weight];
        [out addAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:MDXText,NSParagraphStyleAttributeName:style} range:r];
        if(mono&&!literal)[out addAttribute:NSBackgroundColorAttributeName value:mdxShade(.085) range:r];
        if(intent&NSInlinePresentationIntentEmphasized)[out addAttribute:NSObliquenessAttributeName value:@.2 range:r];
        if(intent&NSInlinePresentationIntentStrikethrough)[out addAttribute:NSStrikethroughStyleAttributeName value:@1 range:r];
    }];
    return out;
}
static NSAttributedString *mdxInlineMath(NSString *s,CGFloat size,BOOL bold,CGFloat w,BOOL dark) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        pattern=[[NSRegularExpression alloc]initWithPattern:@"\x60+[^\x60]*\x60+|(?<!\\\\)\\$(?!\\s|\\$)([^$\\n]+?)\\$|\\\\\\((.+?)\\\\\\)" options:0 error:nil];
    });
    NSMutableAttributedString *out=MDXAuto(NSMutableAttributedString);
    NSUInteger start=0;
    for(NSTextCheckingResult *m in [pattern matchesInString:s options:0 range:NSMakeRange(0,s.length)]){
        NSRange r=[m rangeAtIndex:1];if(r.location==NSNotFound)r=[m rangeAtIndex:2];
        if(r.location==NSNotFound)continue;
        NSString *tex=[s substringWithRange:r];
        NSDictionary *eq=mdxFormula(tex,NO,dark);
        NSImage *image=eq[@"image"];
        if(!image)continue;
        if(m.range.location>start)[out appendAttributedString:mdxInline([s substringWithRange:NSMakeRange(start,m.range.location-start)],size,bold,NO)];
        if(image.size.width<=w-6){
            NSTextAttachment *attachment=MDXAuto(NSTextAttachment);
            attachment.image=image;
            attachment.bounds=MDXRect(0,-[eq[@"depth"]doubleValue],image.size.width,image.size.height);
            [out appendAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
        }else [out appendAttributedString:mdxInline(tex,size,NO,YES)];
        start=NSMaxRange(m.range);
    }
    if(start<s.length)[out appendAttributedString:mdxInline([s substringFromIndex:start],size,bold,NO)];
    return out;
}
static CGFloat mdxRichText(NSView *v,NSString *s,CGFloat x,CGFloat y,CGFloat w,CGFloat size,BOOL bold,BOOL literal) {
    NSTextField *label=mdxLabel(v,@"",MDXRect(x,y,w,20),size,0,MDXText);
    label.usesSingleLineMode=NO;label.maximumNumberOfLines=0;label.lineBreakMode=NSLineBreakByWordWrapping;
    label.selectable=YES;
    label.attributedStringValue=!literal&&([s containsString:@"$"]||[s containsString:@"\\("])?
        mdxInlineMath(s,size,bold,w,mdxNight(v)):mdxInline(s,size,bold,literal);
    CGFloat h=ceil([label.cell cellSizeForBounds:MDXRect(0,0,w,CGFLOAT_MAX)].height)+3;
    label.frame=MDXRect(x,y,w,h);return h;
}
static NSString *mdxTrim(NSString *s){
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static NSArray *mdxCells(NSString *line) {
    NSString *s=mdxTrim(line);
    if(![s containsString:@"|"])return @[];
    if([s hasPrefix:@"|"])s=[s substringFromIndex:1];
    if([s hasSuffix:@"|"]&&![s hasSuffix:@"\\|"])s=[s substringToIndex:s.length-1];
    NSMutableArray *cells=[NSMutableArray array];
    NSMutableString *cell=[NSMutableString string];
    for(NSUInteger i=0;i<s.length;i++){
        unichar c=[s characterAtIndex:i];
        if(c=='\\'&&i+1<s.length&&[s characterAtIndex:i+1]=='|'){[cell appendString:@"|"];i++;}
        else if(c=='|'){[cells addObject:mdxTrim(cell)];[cell setString:@""];}
        else [cell appendFormat:@"%C",c];
    }
    [cells addObject:mdxTrim(cell)];return cells;
}
static BOOL mdxTableRule(NSArray *cells,NSUInteger count){
    if(count<2||cells.count!=count)return NO;
    for(NSString *s in cells)if([s rangeOfString:@"^:?-+:?$" options:NSRegularExpressionSearch].location==NSNotFound)return NO;
    return YES;
}
static CGFloat mdxRichTable(NSView *v,NSArray *rows,CGFloat y,CGFloat w){
    NSUInteger count=[rows.firstObject count];
    CGFloat width=MAX(w,76*count);
    NSScrollView *sc=MDXAuto(NSScrollView);sc.drawsBackground=NO;
    sc.hasHorizontalScroller=width>w;sc.scrollerStyle=NSScrollerStyleOverlay;
    MDXSurface *grid=MDXAuto(MDXSurface);grid.appearance=v.effectiveAppearance;grid.line=mdxShade(.14);grid.radius=8;
    CGFloat top=0;
    for(NSArray *row in rows){
        BOOL head=row==rows.firstObject;
        MDXSurface *line=mdxBox(grid,MDXRect(0,top,width,1),head?7:0,head?mdxShade(.06):nil,nil);
        CGFloat h=30;
        for(NSUInteger j=0;j<count;j++){
            CGFloat x=round(width*j/count),right=round(width*(j+1)/count);
            h=MAX(h,mdxRichText(line,row[j],x+7,7,right-x-14,13,head,NO)+12);
        }
        line.frame=MDXRect(0,top,width,h);
        if(!head)mdxBox(line,MDXRect(0,0,width,1),0,mdxShade(.1),nil);
        top+=h;
    }
    grid.frame=MDXRect(0,0,width,top);
    sc.frame=MDXRect(15,y,w,top+(width>w?10:0));sc.documentView=grid;[v addSubview:sc];
    return NSMaxY(sc.frame)+10;
}
@interface MDXCodeCopy:MDXAction
@property(nonatomic,copy) NSString *snippet;
@end
@implementation MDXCodeCopy
- (void)dealloc {[_snippet release];[super dealloc];}
- (void)copySnippet:(id)sender {
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:_snippet forType:NSPasteboardTypeString];
    self.image=mdxSymbol(@"checkmark",13);
}
@end
static CGFloat mdxMarkdownBlocks(NSView *v,NSString *s,CGFloat y,CGFloat w,BOOL zh,BOOL continued){
    CGFloat initialY=y;
    NSArray *lines=[[s stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"] componentsSeparatedByString:@"\n"];
    NSMutableArray *levels=[NSMutableArray array];
    CGFloat continuation=0;
    for(NSUInteger i=0;i<lines.count;i++){
        NSString *raw=lines[i];NSUInteger spaces=0;
        for(NSUInteger n=0;n<raw.length;n++){
            unichar c=[raw characterAtIndex:n];
            if(c==' ')spaces++;else if(c=='\t')spaces+=4-spaces%4;else break;
        }
        if(!spaces&&raw.length){continuation=0;[levels removeAllObjects];}
        NSString *line=mdxTrim(lines[i]);
        if(!line.length)continue;
        CGFloat inset=spaces?continuation:0;
        NSString *end=[line hasPrefix:@"$$"]?@"$$":[line hasPrefix:@"\\["]?@"\\]":nil;
        if(end){
            NSMutableString *math=[NSMutableString stringWithString:[line substringFromIndex:2]];
            NSUInteger j=i;
            while(![math hasSuffix:end]&&j+1<lines.count)[math appendFormat:@"\n%@",mdxTrim(lines[++j])];
            if([math hasSuffix:end]){
                [math deleteCharactersInRange:NSMakeRange(math.length-2,2)];
                CGFloat height=mdxEquation(v,mdxTrim(math),15+inset,y,w-inset);
                if(!height)height=mdxRichText(v,mdxTrim(math),15+inset,y,w-inset,14,NO,YES)+8;
                i=j;y+=height;continue;
            }
        }
        // Some responses omit the fence around a Python function. Only
        // infer it for a definition and an indented suite, never ordinary prose.
        BOOL python=[line rangeOfString:@"^(async +)?def +[A-Za-z_][A-Za-z_0-9]*[(].*[)]:$" options:NSRegularExpressionSearch].length>0
            &&i+1<lines.count&&([lines[i+1] hasPrefix:@"    "]||[lines[i+1] hasPrefix:@"\\t"]);
        if(python||[line hasPrefix:@"```"]||[line hasPrefix:@"~~~"]){
            NSString *fence=[line substringToIndex:3];
            NSMutableArray *body=[NSMutableArray array];
            if(python){
                [body addObject:line];
                while(i+1<lines.count&&([lines[i+1] hasPrefix:@" "]||[lines[i+1] hasPrefix:@"\\t"]))[body addObject:lines[++i]];
            }else while(++i<lines.count&&![mdxTrim(lines[i]) isEqual:fence])[body addObject:lines[i]];
            CGFloat width=w-inset;
            MDXSurface *box=mdxBox(v,MDXRect(15+inset,y,width,32),10,mdxShade(.045),mdxShade(.1));
            NSString *language=python?@"python":mdxTrim([line substringFromIndex:3]);
            mdxLabel(box,language.length?language:(zh?@"代码":@"Code"),MDXRect(10,7,width-54,20),12,NSFontWeightMedium,MDXMuted);
            MDXCodeCopy *copy=MDXAuto(MDXCodeCopy);copy.frame=MDXRect(width-34,3,28,26);
            copy.snippet=[body componentsJoinedByString:@"\n"];copy.target=copy;copy.action=@selector(copySnippet:);
            copy.bordered=NO;copy.imagePosition=NSImageOnly;copy.image=mdxSymbol(@"doc.on.doc",13);
            copy.toolTip=copy.accessibilityLabel=zh?@"复制代码":@"Copy code";[box addSubview:copy];
            mdxBox(box,MDXRect(0,32,width,1),0,mdxShade(.09),nil);
            CGFloat h=mdxRichText(box,copy.snippet,10,42,width-20,14,NO,YES)+50;
            NSTextField *code=box.subviews.lastObject;
            NSMutableAttributedString *painted=[[code.attributedStringValue mutableCopy]autorelease];
            mdxColorCode(painted,[language componentsSeparatedByString:@" "].firstObject,mdxNight(v));
            code.attributedStringValue=painted;
            box.frame=MDXRect(15+inset,y,width,h);y+=h+10;continue;
        }
        NSArray *header=mdxCells(line);
        if(header.count&&i+1<lines.count&&mdxTableRule(mdxCells(lines[i+1]),header.count)){
            NSMutableArray *rows=[NSMutableArray arrayWithObject:header];i++;
            while(i+1<lines.count){
                NSArray *row=mdxCells(lines[i+1]);if(row.count!=header.count)break;
                [rows addObject:row];i++;
            }
            y=mdxRichTable(v,rows,y,w);continue;
        }
        if([line isEqual:@"---"]||[line isEqual:@"***"]){
            mdxBox(v,MDXRect(15,y+3,w,1),0,mdxShade(.12),nil);y+=15;continue;
        }
        NSRange title=[line rangeOfString:@"^#{1,6} +" options:NSRegularExpressionSearch];
        NSRange list=[line rangeOfString:@"^([-*+]|[0-9]+[.)]) +" options:NSRegularExpressionSearch];
        BOOL quote=[line hasPrefix:@">"];
        CGFloat indent=inset,size=14;
        if(title.length){
            size=title.length<=3?17:15;line=[line substringFromIndex:title.length];if(y>initialY||continued)y+=6;
        }else if(list.length){
            NSString *mark=mdxTrim([line substringToIndex:list.length]);
            while(levels.count&&[levels.lastObject unsignedIntegerValue]>spaces)[levels removeLastObject];
            if(!levels.count||[levels.lastObject unsignedIntegerValue]!=spaces)[levels addObject:@(spaces)];
            NSUInteger depth=levels.count-1;
            CGFloat left=MIN(depth*17,MAX(0,w-157));
            line=[line substringFromIndex:list.length];
            BOOL task=[line rangeOfString:@"^\\[[ xX]\\] +" options:NSRegularExpressionSearch].length>0;
            if(task){
                BOOL done=[line characterAtIndex:1]!=' ';
                MDXSurface *feed=[v isKindOfClass:MDXSurface.class]?(MDXSurface *)v:nil;
                if(feed.taskTarget){
                    NSUInteger offset=[[raw substringToIndex:[raw rangeOfString:@"["].location] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
                    NSString *key=[NSString stringWithFormat:@"agent:check:%lu:%lu:%ld",(unsigned long)i,(unsigned long)offset,(long)feed.turnIndex];
                    MDXAction *box=mdxButton(v,feed.taskTarget,@selector(press:),key,nil,done?@"checkmark.square.fill":@"square",MDXRect(13+left,y-2,23,23),nil,done?MDXBlue:MDXMuted);
                    box.accessibilityLabel=box.toolTip=[(done?(zh?@"取消勾选 ":@"Uncheck "):(zh?@"标记完成 ":@"Check ")) stringByAppendingString:[line substringFromIndex:4]];
                }else mdxIcon(v,done?@"checkmark.square.fill":@"square",MDXRect(17+left,y+2,15,15),13,done?MDXBlue:MDXMuted);
                line=mdxTrim([line substringFromIndex:3]);
            }else{
                NSString *bullet=mark.length==1?@[@"•",@"◦",@"▪"][depth%3]:mark;
                mdxLabel(v,bullet,MDXRect(16+left,y,mark.length==1?17:64,20),14,NSFontWeightMedium,MDXMuted);
            }
            indent=left+(task?22:mark.length==1?17:MIN(64,mark.length*9+6));
            // Models also emit a checkbox after a value, outside GFM task syntax.
            if(![line containsString:@"\x60"]){
                line=[line stringByReplacingOccurrencesOfString:@"[ ] " withString:@"☐ "];
                line=[line stringByReplacingOccurrencesOfString:@"[x] " withString:@"☑ " options:NSCaseInsensitiveSearch range:NSMakeRange(0,line.length)];
            }
            continuation=indent;
        }else if(quote){indent+=12;line=mdxTrim([line substringFromIndex:1]);}
        CGFloat h=mdxRichText(v,line,15+indent,y,w-indent,size,title.length>0,NO);
        if(quote)mdxBox(v,MDXRect(16+inset,y,3,h),1,mdxTint(.45),nil);
        y+=h+(list.length?5:9);
    }
    return y;
}

static CGFloat mdxMarkdown(NSView *v,NSString *s,CGFloat y,CGFloat w,BOOL zh){
    return mdxMarkdownBlocks(v,s,y,w,zh,NO);
}

// Freeze completed paragraphs only after a new top-level block starts.
// A blank line inside a list, equation or fenced snippet is not a boundary.
static NSUInteger mdxStablePrefix(NSString *draft) {
    NSUInteger offset=0,stable=0;
    NSString *end=nil;
    BOOL blank=NO;
    for(NSString *raw in [draft componentsSeparatedByString:@"\n"]){
        NSString *s=mdxTrim(raw);
        if(end){
            if([s hasSuffix:end])end=nil;
        }else if(!s.length)blank=YES;
        else{
            if(blank&&[raw hasPrefix:s])stable=offset;
            blank=NO;
            if([s hasPrefix:@"\x60\x60\x60"]||[s hasPrefix:@"~~~"])end=[s substringToIndex:3];
            if([s hasPrefix:@"$$"]&&(s.length==2||![s hasSuffix:@"$$"]))end=@"$$";
            if([s hasPrefix:@"\\["]&&![s hasSuffix:@"\\]"])end=@"\\]";
        }
        offset+=raw.length+1;
    }
    return stable;
}
@interface MDXLiveAnswer:MDXSurface {
    NSUInteger frozenCount;
    CGFloat frozenHeight;
    NSString *prefix;
}
- (void)renderDraft:(NSString*)draft chinese:(BOOL)zh;
@end
@implementation MDXLiveAnswer
- (void)dealloc {[prefix release];[super dealloc];}
- (void)renderDraft:(NSString*)draft chinese:(BOOL)zh {
    CGFloat w=self.frame.size.width;
    if(prefix&&![draft hasPrefix:prefix]){
        [prefix release];prefix=nil;frozenCount=0;frozenHeight=0;
    }
    while(self.subviews.count>frozenCount)[self.subviews.lastObject removeFromSuperview];
    NSUInteger stable=mdxStablePrefix(draft);
    if(stable>prefix.length){
        NSString *delta=[draft substringWithRange:NSMakeRange(prefix.length,stable-prefix.length)];
        frozenHeight=mdxMarkdownBlocks(self,delta,frozenHeight,w-30,zh,frozenHeight>0);
        frozenCount=self.subviews.count;
        [prefix release];prefix=[[draft substringToIndex:stable]copy];
    }
    NSString *tail=[draft substringFromIndex:prefix.length];
    CGFloat height=mdxMarkdownBlocks(self,tail,frozenHeight,w-30,zh,frozenHeight>0);
    [self setFrameSize:NSMakeSize(w,height)];
}
@end
