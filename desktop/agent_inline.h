#pragma once
#include "agent_panel_darwin.h"

// The panel owns only display state. The document controller consumes one
// action at a time, and is the only code allowed to change the document.
@interface MDXInlinePanel:NSPanel<NSTextFieldDelegate>
@property(nonatomic,retain) NSTextField *prompt;
@property(nonatomic,copy) NSString *actionName;
@property(nonatomic) BOOL waiting;
@end
@implementation MDXInlinePanel
- (BOOL)canBecomeKeyWindow {return YES;}
- (void)dealloc {[_prompt release];[_actionName release];[super dealloc];}
- (void)choose:(NSControl *)sender {
    if(self.actionName || [(NSTextView *)self.prompt.currentEditor hasMarkedText])return;
    NSString *name=sender==self.prompt?@"submit":sender.identifier;
    if([name isEqual:@"submit"]&&(self.waiting||![self.prompt.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length))return;
    self.actionName=name;
}
- (void)cancelOperation:(id)sender {self.actionName=@"close";}
- (BOOL)control:(NSControl*)control textView:(NSTextView*)textView doCommandBySelector:(SEL)command {
    if(command==@selector(cancelOperation:)){[self cancelOperation:nil];return YES;}
    return NO;
}
@end
static MDXInlinePanel *inlinePanel;
static id inlineMonitor;
static void mdx_inline_focus(void){
    // A document refresh may restore the passage input after the panel opens.
    MDXInlinePanel *panel=inlinePanel;
    dispatch_async(dispatch_get_main_queue(),^{
        if(panel && panel==inlinePanel && panel.visible && !panel.actionName &&
           (NSApp.keyWindow==panel.parentWindow || NSApp.keyWindow==panel)){
            [panel makeKeyWindow];
            if(!panel.waiting && !panel.prompt.currentEditor)[panel makeFirstResponder:panel.prompt];
        }
    });
}
static void mdx_inline_close(void){
    MDXInlinePanel *p=inlinePanel;
    inlinePanel=nil;
    if(inlineMonitor){[NSEvent removeMonitor:inlineMonitor];inlineMonitor=nil;}
    [p.parentWindow removeChildWindow:p];
    [p orderOut:nil];[p release];
}
static const char *mdx_inline_action(void){
    if(!inlinePanel.visible||!inlinePanel.parentWindow.visible)return "close";
    NSString *s=[[inlinePanel.actionName retain]autorelease];
    inlinePanel.actionName=nil;
    return s.UTF8String?:"";
}
static const char *mdx_inline_prompt(void){return inlinePanel.prompt.stringValue.UTF8String?:"";}

// Compare formatting tokens and protected literals in source order.
static BOOL mdx_inline_safe(const char *old,const char *newText){
    NSString *a=@(old),*b=@(newText);
    if([b rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].length)return NO;
    NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:
        @"\x60+[^\x60]*\x60+|<[^>]*>|\\]\\([^)]*\\)|https?://\\S+|[+−-]?\\d+(?:[.,]\\d+)*[%％]?|^\\s*[-+>#]|[\\\\|*_~\\[\\]\x60<>$!#]" options:0 error:nil];
    NSMutableArray *tokens=[NSMutableArray array];
    for(NSString *text in @[a,b]){
        NSMutableArray *seq=[NSMutableArray array];
        for(NSTextCheckingResult *m in [re matchesInString:text options:0 range:NSMakeRange(0,text.length)])
            [seq addObject:[text substringWithRange:m.range]];
        [tokens addObject:seq];
    }
    return [tokens[0] isEqual:tokens[1]];
}

// Diff displayed grapheme clusters, so a pair of separated edits does not
// strike through unchanged text, split an emoji or count Markdown delimiters.
static NSArray *mdxInlineRows(NSString *before,NSString *after){
    NSMutableArray *rows=[NSMutableArray array], *units=[NSMutableArray array], *ranges=[NSMutableArray array];
    for(NSString *source in @[before,after]){
        NSMutableAttributedString *row=[[mdxInline(source,14,NO,NO) mutableCopy]autorelease];
        NSMutableArray *chars=[NSMutableArray array], *offsets=[NSMutableArray array];
        [row.string enumerateSubstringsInRange:NSMakeRange(0,row.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *part,NSRange range,NSRange enclosing,BOOL *stop){
            [chars addObject:part];
            [offsets addObject:[NSValue valueWithRange:range]];
        }];
        [rows addObject:row];[units addObject:chars];[ranges addObject:offsets];
    }
    NSOrderedCollectionDifference *diff=[units[1] differenceFromArray:units[0]];
    for(NSOrderedCollectionChange *change in diff){
        BOOL added=change.changeType==NSCollectionChangeInsert;
        NSRange r=[ranges[added][change.index] rangeValue];
        NSColor *tone=added?NSColor.systemGreenColor:NSColor.systemRedColor;
        [rows[added] addAttribute:NSBackgroundColorAttributeName value:[tone colorWithAlphaComponent:.20] range:r];
        if(!added)[rows[0] addAttribute:NSStrikethroughStyleAttributeName value:@1 range:r];
    }
    return rows;
}

static void mdx_inline_show(void *handle,const char *payload){
    NSDictionary *d=[NSJSONSerialization JSONObjectWithData:[@(payload) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSWindow *parent=(NSWindow *)handle;
    BOOL zh=[d[@"zh"]boolValue],waiting=[d[@"busy"]boolValue];
    NSString *before=d[@"before"],*after=d[@"after"],*note=d[@"note"];
    BOOL checking=[d[@"checking"]boolValue];
    BOOL full=[d[@"full"]boolValue],preview=!full&&after.length>0;
    if(!inlinePanel){
        inlinePanel=[[MDXInlinePanel alloc]initWithContentRect:NSMakeRect(0,0,420,100) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        inlinePanel.releasedWhenClosed=NO;inlinePanel.opaque=NO;inlinePanel.backgroundColor=NSColor.clearColor;
        inlinePanel.hasShadow=YES;inlinePanel.floatingPanel=NO;
        inlinePanel.prompt=MDXAuto(NSTextField);
        inlinePanel.prompt.delegate=inlinePanel;
        inlinePanel.prompt.target=inlinePanel;inlinePanel.prompt.action=@selector(choose:);
        inlinePanel.prompt.cell.sendsActionOnEndEditing=NO;
        inlinePanel.prompt.bordered=NO;inlinePanel.prompt.drawsBackground=NO;
        inlinePanel.prompt.font=[NSFont systemFontOfSize:14];
        inlinePanel.prompt.usesSingleLineMode=YES;inlinePanel.prompt.cell.scrollable=YES;
        inlinePanel.prompt.focusRingType=NSFocusRingTypeNone;
        [parent addChildWindow:inlinePanel ordered:NSWindowAbove];
        inlineMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown|NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *event){
            MDXInlinePanel *panel=inlinePanel;
            if(!panel || (event.window!=panel && event.window!=panel.parentWindow))return event;
            if(event.type==NSEventTypeLeftMouseDown){
                if(event.window==panel.parentWindow)panel.actionName=@"close";
                return event;
            }
            if([(NSTextView *)panel.prompt.currentEditor hasMarkedText])return event;
            if(event.keyCode==53){
                panel.actionName=@"close";
                return nil;
            }
            if(event.window==panel.parentWindow&&!panel.actionName&&!(event.modifierFlags&NSEventModifierFlagCommand)){
                [panel makeKeyWindow];
                if(!panel.waiting){
                    [panel makeFirstResponder:panel.prompt];
                    [(NSTextView *)panel.prompt.currentEditor keyDown:event];
                }
                return nil;
            }
            return event;
        }];
    }
    MDXInlinePanel *p=inlinePanel;
    p.appearance=[NSAppearance appearanceNamed:[d[@"dark"]boolValue]?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
    p.waiting=waiting;
    CGFloat w=MIN(520,MAX(310,[d[@"width"]doubleValue]-24));
    MDXSurface *root=MDXAuto(MDXSurface);root.radius=14;root.fill=NSColor.windowBackgroundColor;root.line=mdxShade(.19);
    mdxIcon(root,@"sparkles",MDXRect(14,11,18,18),14,MDXBlue);
    mdxLabel(root,checking?(zh?@"智能审校":@"AI check"):full?(zh?@"全文润色":@"Polish"):(zh?@"原位编辑":@"Inline edit"),MDXRect(38,11,86,19),13,NSFontWeightSemibold,MDXText);
    NSString *progress=[NSString stringWithFormat:zh?@"第 %@ / %@ 段":@"%@ / %@",d[@"index"],d[@"total"]];
    if(full)progress=waiting?[NSString stringWithFormat:zh?@"正在处理 · %@ / %@":@"Working · %@ / %@",d[@"index"],d[@"total"]]:[NSString stringWithFormat:zh?@"%@ 段正文":@"%@ passages",d[@"total"]];
    if(checking)progress=waiting?(zh?@"正在分析…":@"Checking…"):[NSString stringWithFormat:zh?@"%@ 处差异":@"%@ findings",d[@"total"]];
    mdxLabel(root,progress,MDXRect(zh?108:124,12,w-164,18),12,0,MDXMuted);
    MDXAction *close=mdxButton(root,p,@selector(choose:),@"close",nil,@"xmark",MDXRect(w-36,6,28,28),nil,MDXMuted);
    close.accessibilityLabel=close.toolTip=checking?@"关闭智能审校":full?(zh?@"关闭全文润色":@"Close polish"):zh?@"关闭原位编辑":@"Close inline edit";
    CGFloat y=39;
    if(checking){
        y+=mdxParagraph(root,zh?@"将核查依据发给模型分析（最多 12 处）。本地复算的金额和比例会进入审阅，接受后才修改正文。":@"Send evidence for up to 12 discrepancies to the model. Review all changes before applying.",16,y,w-32,13,MDXMuted)+10;
        if([d[@"clear"]boolValue])p.prompt.stringValue=zh?@"优先复核会影响合同总额的项目":@"Prioritize risks to the contract total";
    }else if(full){
        y+=mdxParagraph(root,zh?@"将正文分批发送给当前模型。建议会进入审阅窗格，接受后才会修改原文。":@"Send prose to the selected model in batches. Review suggestions before changing the document.",16,y,w-32,13,MDXMuted)+10;
        if([d[@"clear"]boolValue])p.prompt.stringValue=zh?@"修正错别字和重复用词，精简表达，保留原意和格式。":@"Correct typos and repetitions. Preserve facts and formatting.";
    }
    if(preview){
        NSScrollView *sc=MDXAuto(NSScrollView);sc.drawsBackground=NO;sc.hasVerticalScroller=YES;sc.autohidesScrollers=YES;
        MDXSurface *rows=MDXAuto(MDXSurface);
        NSArray *versions=mdxInlineRows(before,after);
        CGFloat h=0;
        for(int i=0;i<2;i++){
            NSColor *tone=i?NSColor.systemGreenColor:NSColor.systemRedColor;
            MDXSurface *row=mdxBox(rows,MDXRect(0,h,w-40,36),7,[tone colorWithAlphaComponent:.105],nil);
            mdxLabel(row,i?@"+":@"−",MDXRect(9,8,17,22),15,NSFontWeightSemibold,tone);
            NSTextField *label=mdxLabel(row,@"",MDXRect(28,8,w-81,20),14,0,MDXText);
            label.usesSingleLineMode=NO;label.maximumNumberOfLines=0;label.lineBreakMode=NSLineBreakByWordWrapping;
            label.attributedStringValue=versions[i];
            CGFloat height=ceil([label.cell cellSizeForBounds:MDXRect(0,0,w-81,10000)].height)+2;
            [label setFrameSize:MDXRect(0,0,w-81,height).size];
            [row setFrameSize:NSMakeSize(w-40,height+16)];h+=height+19;
        }
        rows.frame=MDXRect(0,0,w-40,h);
        sc.frame=MDXRect(12,y,w-24,MIN(h,200));sc.documentView=rows;
        [root addSubview:sc];y+=sc.frame.size.height+7;
    }
    if(!note.length&&preview&&[before isEqual:after])note=zh?@"本段暂无变化，可以继续调整。":@"No changes. Refine or move on.";
    if(note.length)y+=mdxParagraph(root,note,15,y,w-30,12,MDXMuted)+6;
    MDXSurface *field=mdxBox(root,MDXRect(12,y,w-24,40),9,NSColor.textBackgroundColor,mdxTint(.45));
    if(!full&&[d[@"clear"]boolValue])p.prompt.stringValue=@"";
    p.prompt.enabled=!waiting;p.prompt.placeholderString=checking?(zh?@"希望重点分析哪些风险？":@"Risk analysis focus"):preview?(zh?@"继续调整，例如「再简短一些」":@"Refine this suggestion…"):(zh?@"希望如何修改所选文字？":@"How should this selection change?");
    p.prompt.frame=MDXRect(10,10,w-(full?145:117),22);[field addSubview:p.prompt];
    NSString *submit=waiting?(zh?@"停止":@"Stop"):full?(zh?@"生成修订":@"Suggest"):preview?(zh?@"调整":@"Refine"):(zh?@"生成":@"Run");
    mdxButton(field,p,@selector(choose:),waiting?@"stop":@"submit",submit,nil,MDXRect(w-(full?125:97),6,full?95:67,28),mdxTint(.11),MDXBlue);
    y+=48;
    if(preview&&!waiting){
        MDXAction *queue=mdxButton(root,p,@selector(choose:),@"review",zh?@"加入审阅":@"Review",nil,MDXRect(12,y,88,29),mdxTint(.10),MDXBlue);
        queue.enabled=[d[@"ready"]boolValue];
        queue.toolTip=queue.enabled?(zh?@"将当前及剩余建议加入审阅，不修改正文":@"Send this and remaining suggestions to Review"):(zh?@"请先保存文档":@"Save your document first");
        mdxButton(root,p,@selector(choose:),@"reject",zh?@"拒绝":@"Reject",nil,MDXRect(w-168,y,72,29),mdxShade(.065),MDXText);
        mdxButton(root,p,@selector(choose:),@"accept",[before isEqual:after]?(zh?@"下一段":@"Next"):(zh?@"接受":@"Accept"),nil,MDXRect(w-88,y,76,29),MDXBlue,NSColor.whiteColor);
    }
    if(!preview||waiting)mdxLabel(root,waiting&&!checking?(zh?@"正在改写…":@"Rewriting…"):d[@"model"],MDXRect(16,y+6,w-(preview?195:34),19),11,0,MDXMuted);
    CGFloat height=y+39;
    NSRect bounds=parent.contentView.bounds;
    CGFloat x=MAX(6,MIN(NSWidth(bounds)-w-6,[d[@"x"]doubleValue]));
    CGFloat anchor=[d[@"y"]doubleValue],top=anchor+6;
    if(top+height>NSHeight(bounds)-8)top=MAX(6,anchor-height-32);
    NSRect frame=NSMakeRect(x,parent.contentView.isFlipped?top:NSHeight(bounds)-top-height,w,height);
    [p setFrame:[parent convertRectToScreen:[parent.contentView convertRect:frame toView:nil]] display:NO];
    root.frame=MDXRect(0,0,w,height);p.contentView=root;
    [p invalidateShadow];[p makeKeyAndOrderFront:nil];if(!waiting)[p makeFirstResponder:p.prompt];
}
static BOOL mdx_inline_open(void){return inlinePanel!=nil;}
