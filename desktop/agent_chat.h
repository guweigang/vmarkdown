#pragma once
#import <AppKit/AppKit.h>

#define MDXMagpie @"opencode-zen-free/deepseek-v4.1-flash-free"
#define MDXBlue NSColor.systemBlueColor
#define MDXText NSColor.labelColor
#define MDXMuted NSColor.secondaryLabelColor
#define MDXAuto(T) [[[T alloc] init] autorelease]
#define MDXRect NSMakeRect

static NSColor *mdxTint(CGFloat alpha) {return [MDXBlue colorWithAlphaComponent:alpha];}
static NSColor *mdxShade(CGFloat alpha) {return [MDXText colorWithAlphaComponent:alpha];}

@interface MDXSurface:NSView
@property(nonatomic,retain) NSColor *fill,*line;
@property(nonatomic,assign) id taskTarget;
@property(nonatomic) NSInteger turnIndex;
@property(nonatomic) CGFloat radius;
@end
@implementation MDXSurface
- (BOOL)isFlipped {return YES;}
- (void)dealloc {[_fill release];[_line release];[super dealloc];}
- (void)drawRect:(NSRect)r {
    NSBezierPath *p=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,.5,.5) xRadius:_radius yRadius:_radius];
    if(_fill){[_fill setFill];[p fill];}
    if(_line){[_line setStroke];[p stroke];}
}
@end
static MDXSurface *mdxBox(NSView *v,NSRect frame,CGFloat radius,NSColor *bg,NSColor *border) {
    MDXSurface *box=MDXAuto(MDXSurface);box.frame=frame;box.fill=bg;box.line=border;box.radius=radius;
    [v addSubview:box];return box;
}
static NSTextField *mdxLabel(NSView *v,NSString *text,NSRect frame,CGFloat size,CGFloat weight,NSColor *color) {
    NSTextField *t=[NSTextField labelWithString:text?:@""];
    t.frame=frame;t.font=[NSFont systemFontOfSize:size weight:weight];t.textColor=color;
    t.lineBreakMode=NSLineBreakByTruncatingTail;
    [v addSubview:t];return t;
}
static CGFloat mdxParagraph(NSView *v,NSString *text,CGFloat x,CGFloat y,CGFloat w,CGFloat size,NSColor *color) {
    NSTextField *label=mdxLabel(v,@"",MDXRect(x,y,w,20),size,0,color);
    label.usesSingleLineMode=NO;label.maximumNumberOfLines=0;label.lineBreakMode=NSLineBreakByWordWrapping;
    label.selectable=YES;
    NSMutableParagraphStyle *p=MDXAuto(NSMutableParagraphStyle);p.lineSpacing=3;
    label.attributedStringValue=[[[NSAttributedString alloc] initWithString:text?:@"" attributes:@{NSFontAttributeName:label.font,NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:p}] autorelease];
    CGFloat height=ceil([label.cell cellSizeForBounds:MDXRect(0,0,w,10000)].height)+2;
    label.frame=MDXRect(x,y,w,height);return height;
}
static NSImage *mdxSymbol(NSString *name,CGFloat size) {
    return [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium]];
}
static NSImageView *mdxIcon(NSView *v,NSString *name,NSRect frame,CGFloat size,NSColor *color) {
    NSImageView *image=MDXAuto(NSImageView);image.frame=frame;image.image=mdxSymbol(name,size);
    image.contentTintColor=color;[v addSubview:image];return image;
}
@interface MDXAction:NSButton
@property(nonatomic,retain) NSColor *base,*ink;
@property(nonatomic) CGFloat radius;
@property(nonatomic) BOOL hover;
@end
@implementation MDXAction
- (void)dealloc {[_base release];[_ink release];[super dealloc];}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for(NSTrackingArea *a in [[self.trackingAreas copy] autorelease])if(a.owner==self)[self removeTrackingArea:a];
    [self addTrackingArea:[[[NSTrackingArea alloc]initWithRect:NSZeroRect options:NSTrackingInVisibleRect|NSTrackingActiveInKeyWindow|NSTrackingMouseEnteredAndExited owner:self userInfo:nil] autorelease]];
}
- (void)mouseEntered:(NSEvent*)e{_hover=YES;self.needsDisplay=YES;}
- (void)mouseExited:(NSEvent*)e{_hover=NO;self.needsDisplay=YES;}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *path=[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:_radius yRadius:_radius];
    if(_base){[_base setFill];[path fill];}
    if(self.enabled&&(_hover||self.highlighted)){[mdxShade(self.highlighted?.14:.075) setFill];[path fill];}
    // Borderless AppKit buttons otherwise pin trailing symbols to the hover edge.
    if(self.imagePosition==NSImageTrailing && self.image){
        [self.cell drawInteriorWithFrame:NSInsetRect(self.bounds,9,0) inView:self];
    }else [super drawRect:dirty];
}
@end
static MDXAction *mdxButton(NSView *v,id target,SEL action,NSString *key,NSString *title,NSString *icon,NSRect rect,NSColor *bg,NSColor *ink) {
    MDXAction *b=MDXAuto(MDXAction);b.frame=rect;b.bordered=NO;b.radius=8;b.base=bg;b.ink=ink;
    b.identifier=key;b.target=target;b.action=action;b.title=title?:@"";b.font=[NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    if(icon){b.image=mdxSymbol(icon,14);b.imagePosition=title.length?NSImageLeading:NSImageOnly;}
    b.contentTintColor=ink;b.lineBreakMode=NSLineBreakByTruncatingTail;
    if(title.length)b.attributedTitle=[[[NSAttributedString alloc]initWithString:title attributes:@{NSForegroundColorAttributeName:ink,NSFontAttributeName:b.font}]autorelease];
    [v addSubview:b];return b;
}
static NSString *mdxPretty(NSDictionary *p) {
    if([p[@"alias"] length])return p[@"alias"];
    if([p[@"name"] isEqual:MDXMagpie])return @"DeepSeek V4.1 Flash";
    return [p[@"name"] lastPathComponent]?:@"";
}
static BOOL mdxGateway(NSDictionary *p) {
    return [p[@"name"] isEqual:MDXMagpie] && [p[@"port"] intValue]==3425;
}
static NSDictionary *mdxCurrent(void) {
    return @{@"name":@(mdx_agent_model()),@"port":@(mdx_agent_port()).stringValue};
}
static NSArray *mdxProfiles(void) {
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    NSMutableArray *items=[NSMutableArray arrayWithArray:[d arrayForKey:@"MDXModelProfiles"]?:@[]];
    NSDictionary *current=mdxCurrent();
    if(mdx_agent_enabled()){
        BOOL found=NO;
        for(NSDictionary *p in items)if([p[@"name"]isEqual:current[@"name"]]&&[p[@"port"]isEqual:current[@"port"]])found=YES;
        if(!found)[items addObject:current];
    }
    if(![d boolForKey:@"MDXOfferedMagpie"]){
        BOOL found=NO;for(NSDictionary *p in items)if(mdxGateway(p))found=YES;
        if(!found)[items addObject:@{@"name":MDXMagpie,@"port":@"3425"}];
    }
    return items;
}
static NSInteger mdxActive(NSArray *items) {
    NSDictionary *c=mdxCurrent();
    for(NSDictionary *p in items)if([p[@"name"]isEqual:c[@"name"]]&&[p[@"port"]isEqual:c[@"port"]])return [items indexOfObject:p];
    return NSNotFound;
}
static void mdxChoose(NSDictionary *p) {
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    if(p){[d setObject:p[@"name"] forKey:@"MDXLocalModelName"];[d setInteger:[p[@"port"]integerValue] forKey:@"MDXLocalModelPort"];}
    [d setBool:p!=nil forKey:@"MDXChatModelEnabled"];
}
#include "agent_models.h"
#include "agent_markdown.h"
#include "agent_diff.h"

typedef void (*MDXChatCallback)(const char *,const char *,const char *);
@interface MDXComposer:NSTextView
@property(nonatomic,assign) id receiver;
@property(nonatomic,retain) NSUndoManager *mdxDraftHistory;
@end
@implementation MDXComposer
- (void)dealloc {[_mdxDraftHistory release];[super dealloc];}
- (void)keyDown:(NSEvent*)e {
    if((e.keyCode==36||e.keyCode==76)&&!self.hasMarkedText&&!(e.modifierFlags&NSEventModifierFlagShift)){
        [_receiver performSelector:@selector(submit:) withObject:self];return;
    }
    [super keyDown:e];
}
@end

// AppKit events and queued render callbacks both run on the main thread.
static NSUInteger mdxInputEpoch;
// Reserve the final single citation row and turn spacing while streaming.
// Replacing a full draft with its verified counterpart must not move text.
static const CGFloat mdxAnswerFooter=29+34+17;
@interface MDXChat:MDXSurface<NSTextViewDelegate>{
    MDXChatCallback callback;
    NSDictionary *state;
    MDXSurface *top,*bottom,*feed,*composer;
    NSScrollView *scroll,*input;
    MDXComposer *editor;
    NSTextField *placeholder,*liveStatus;
    MDXLiveAnswer *live;
    NSMutableSet *expanded;
    MDXAction *send;
    BOOL zh,busy,asking,forceBottom;
    CGFloat lastWidth,lastHeight;
}
- (void)update:(NSDictionary*)newState callback:(MDXChatCallback)event;
@end
// A receipt describes a particular transition, never an arbitrary later edit.
// Build the visible summary and the clipboard representation together.
static NSDictionary *mdxProposalReceipt(NSDictionary *turn,NSString *version,BOOL zh){
    NSArray *rows=turn[@"proposal_rows"];
    NSUInteger n=[turn[@"changes"] count];
    unsigned rejected=[turn[@"rejected_mask"] unsignedIntValue];
    if((![turn[@"applied_version"] length]&&!rejected)||!n||n>8||rows.count<n)return nil;
    BOOL restored=[version isEqual:turn[@"version"]];
    BOOL historical=!restored&&![version isEqual:turn[@"applied_version"]];
    unsigned mask=restored?0:[turn[@"applied_mask"] unsignedIntValue];
    unsigned blocked=restored?0:[turn[@"blocked_mask"] unsignedIntValue];
    NSUInteger skipped=__builtin_popcount(blocked);
    NSUInteger count=__builtin_popcount(mask & ((1u<<n)-1));
    NSString *title=[NSString stringWithFormat:zh?@"已应用 %lu 项 · 未应用 %lu 项":@"%lu applied · %lu skipped",(unsigned long)count,(unsigned long)(n-count)];
    if(skipped)title=[NSString stringWithFormat:zh?@"已应用 %lu · 待选 %lu · 跳过 %lu":@"%lu applied · %lu left · %lu skipped",(unsigned long)count,(unsigned long)(n-count-skipped),(unsigned long)skipped];
    if(restored)title=zh?@"已恢复原文 · 全部未应用":@"Restored · None applied";
    if(historical)title=zh?@"历史记录 · 文稿已变化":@"History · Document changed";
    if(rejected){
        unsigned declined=__builtin_popcount(rejected & ~mask);
        title=[NSString stringWithFormat:zh?@"已应用 %lu · 已拒绝 %u · 待处理 %lu":@"%lu applied · %u rejected · %lu pending",(unsigned long)count,declined,(unsigned long)(n-count-declined)];
    }
    NSMutableArray *labels=[NSMutableArray array],*copyRows=[NSMutableArray arrayWithObject:title];
    NSString *answer=turn[@"answer"];
    NSRange start=[answer rangeOfString:rows.firstObject];
    NSString *proof=start.location==NSNotFound?@"":[[answer substringToIndex:start.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(proof.length)[copyRows addObject:proof];
    for(NSUInteger j=0;j<n;j++){
        BOOL used=mask&(1u<<j)?YES:NO;
        NSString *status=used?(zh?@"已应用":@"Applied"):(zh?@"未应用":@"Skipped");
        if(blocked&(1u<<j))status=zh?@"已跳过":@"Skipped";
        if(historical)status=used?(zh?@"当时已应用":@"Applied then"):(zh?@"当时未应用":@"Skipped then");
        if(!used&&(rejected&(1u<<j)))status=zh?@"已拒绝":@"Rejected";
        NSArray *parts=[rows[j] componentsSeparatedByString:@"\n"];
        NSString *label=parts.firstObject;
        if([label hasPrefix:@"T"]&&parts.count==3&&[parts[1] length]>2&&[parts[2] length]>2)
            label=[NSString stringWithFormat:@"%@   %@ → %@",[label componentsSeparatedByString:@" "].firstObject,[parts[1] substringFromIndex:2],[parts[2] substringFromIndex:2]];
        else if([label hasPrefix:@"L"])label=[label stringByAppendingString:zh?@" · 正文":@" · Text"];
        [labels addObject:@[label,status,@(used)]];
        [copyRows addObject:[NSString stringWithFormat:@"[%@] %@",status,rows[j]]];
    }
    NSArray *actual=restored?@[]:turn[@"actual_formulas"];
    NSMutableArray *results=[NSMutableArray array];
    if(actual.count)[results addObject:[actual componentsJoinedByString:@"\n\n"]];
    for(NSUInteger j=n;j<rows.count;j++){
        NSArray *parts=[rows[j] componentsSeparatedByString:@"\n"];
        if(parts.count!=3||[parts[1] length]<=2)continue;
        NSString *prefix=[parts.firstObject stringByAppendingString:@"\n"];
        BOOL changed=NO;
        for(NSString *entry in actual)if([entry hasPrefix:prefix]){changed=YES;break;}
        if(!changed)[results addObject:[NSString stringWithFormat:@"%@   %@%@",
            [parts.firstObject componentsSeparatedByString:@" "].firstObject,[parts[1] substringFromIndex:2],
            restored?@"":(zh?@" · 未变化":@" · Unchanged")]];
    }
    if(results.count)[results insertObject:restored?(zh?@"原始公式值":@"Original values"):historical?(zh?@"应用时的公式值":@"Values at application"):(zh?@"实际重算结果":@"Formula results") atIndex:0];
    [copyRows addObjectsFromArray:results];
    return @{@"title":title,@"labels":labels,@"proof":proof,@"results":[results componentsJoinedByString:@"\n"],@"text":[copyRows componentsJoinedByString:@"\n\n"]};
}
@implementation MDXChat
- (instancetype)init {
    if((self=[super initWithFrame:NSZeroRect])){
        expanded=[NSMutableSet new];
        top=mdxBox(self,NSZeroRect,0,nil,nil);
        scroll=MDXAuto(NSScrollView);scroll.drawsBackground=NO;scroll.hasVerticalScroller=YES;scroll.scrollerStyle=NSScrollerStyleOverlay;scroll.autohidesScrollers=YES;
        feed=MDXAuto(MDXSurface);scroll.documentView=feed;[self addSubview:scroll];
        bottom=mdxBox(self,NSZeroRect,0,nil,nil);
        composer=mdxBox(bottom,NSZeroRect,16,NSColor.textBackgroundColor,NSColor.separatorColor);
        input=MDXAuto(NSScrollView);input.drawsBackground=NO;input.autohidesScrollers=YES;
        editor=MDXAuto(MDXComposer);editor.receiver=self;editor.delegate=self;
        editor.richText=NO;editor.drawsBackground=NO;editor.font=[NSFont systemFontOfSize:14];editor.textColor=MDXText;
        editor.horizontallyResizable=NO;editor.verticallyResizable=YES;
        editor.minSize=NSMakeSize(0,22);editor.maxSize=NSMakeSize(CGFLOAT_MAX,CGFLOAT_MAX);
        editor.textContainer.widthTracksTextView=YES;editor.textContainer.lineFragmentPadding=0;
        editor.autoresizingMask=NSViewWidthSizable;editor.automaticQuoteSubstitutionEnabled=NO;
        editor.automaticDashSubstitutionEnabled=NO;editor.automaticTextReplacementEnabled=NO;
        editor.mdxDraftHistory=MDXAuto(NSUndoManager);
        editor.mdxDraftHistory.levelsOfUndo=100;
        editor.allowsUndo=YES;input.documentView=editor;[composer addSubview:input];
    }
    return self;
}
- (NSUndoManager*)undoManagerForTextView:(NSTextView*)view {return editor.mdxDraftHistory;}
- (void)dealloc {[editor.mdxDraftHistory removeAllActions];editor.delegate=nil;editor.receiver=nil;[expanded release];[state release];[super dealloc];}
- (void)emit:(NSString*)action {
    if(!state||!callback||editor.hasMarkedText)return;
    callback([state[@"id"]UTF8String],action.UTF8String,editor.string.UTF8String);
}
- (void)textDidChange:(NSNotification*)note {
    mdxInputEpoch++;
    placeholder.hidden=editor.string.length>0;
    if(!editor.hasMarkedText)[self emit:@"draft"];
    [self resizeComposer];
    [self updateSend];
}
- (void)textDidBeginEditing:(NSNotification*)n {composer.line=mdxTint(.75);composer.needsDisplay=YES;}
- (void)textDidEndEditing:(NSNotification*)n {composer.line=NSColor.separatorColor;composer.needsDisplay=YES;}
- (void)updateSend {
    send.enabled=busy||[state[@"mode"]intValue]==2||[editor.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length>0;
    send.base=busy?MDXText:(send.enabled?MDXBlue:mdxShade(.15));
    send.needsDisplay=YES;
}
- (void)submit:(id)sender {
    if(busy&&sender==editor)return;
    if(!busy&&!editor.string.length&&[state[@"mode"]intValue]!=2){[self.window makeFirstResponder:editor];return;}
    forceBottom=YES;[self emit:@"agent:send"];
}
- (MDXAction*)button:(NSView*)view key:(NSString*)key label:(NSString*)label symbol:(NSString*)symbol rect:(NSRect)rect {
    MDXAction *b=mdxButton(view,self,@selector(press:),key,nil,symbol,rect,nil,MDXMuted);
    b.accessibilityLabel=b.toolTip=label;return b;
}
- (NSMenuItem*)option:(NSMenu*)menu title:(NSString*)title symbol:(NSString*)symbol key:(NSString*)key {
    NSMenuItem *item=[menu addItemWithTitle:title action:@selector(press:) keyEquivalent:@""];
    item.target=self;item.identifier=key;
    if(symbol)item.image=mdxSymbol(symbol,14);return item;
}
- (NSArray*)modes {return zh?@[@"问答",@"改写",@"校对",@"任务"]:@[@"Ask",@"Rewrite",@"Proofread",@"Plan"];}
- (void)press:(id)sender {
    NSString *key=[sender identifier];
    if([key isEqual:@"send"]){[self submit:sender];return;}
    if([key isEqual:@"focus"]){[self.window makeFirstResponder:editor];return;}
    if([key hasPrefix:@"expand:"]){
        CGFloat anchor=[sender convertRect:[sender bounds] toView:scroll].origin.y;
        if([expanded containsObject:key])[expanded removeObject:key];else [expanded addObject:key];
        [self messages:NO];
        for(NSView *row in feed.subviews){
            NSView *target=[row.identifier isEqual:key]?row:nil;
            if(!target)for(NSView *child in row.subviews)if([child.identifier isEqual:key]){target=child;break;}
            if(!target)continue;
            NSPoint pos=scroll.contentView.bounds.origin;
            pos.y+=[target convertRect:target.bounds toView:scroll].origin.y-anchor;
            [scroll.contentView scrollToPoint:pos];[scroll reflectScrolledClipView:scroll.contentView];break;
        }
        return;
    }
    if([key hasPrefix:@"copy:"]){
        NSInteger i=[key substringFromIndex:5].integerValue;
        if(i<[state[@"turns"]count]){
            [NSPasteboard.generalPasteboard clearContents];[NSPasteboard.generalPasteboard setString:(mdxProposalReceipt(state[@"turns"][i],state[@"version"],zh)[@"text"]?:state[@"turns"][i][@"answer"]) forType:NSPasteboardTypeString];
            [sender setImage:mdxSymbol(@"checkmark",13)];
        }
        return;
    }
    if([key isEqual:@"choose"]){
        mdxChoose([sender representedObject]);[self emit:@"agent:refresh"];return;
    }
    if([key hasPrefix:@"agent:"]){
        if(editor.hasMarkedText)return;
        if([key hasPrefix:@"agent:retry:"]||[key hasPrefix:@"agent:example:"])forceBottom=YES;
        if([key hasPrefix:@"agent:follow:"]||[key hasPrefix:@"agent:mode:"])[self.window makeFirstResponder:editor];
        if([key isEqual:@"agent:new"]||[key hasPrefix:@"agent:history:"]){
            [editor breakUndoCoalescing];
            [editor.mdxDraftHistory removeAllActions];
            forceBottom=YES;[expanded removeAllObjects];
        }
        [self emit:key];return;
    }
    NSMenu *menu=MDXAuto(NSMenu);menu.autoenablesItems=NO;
    if([key isEqual:@"mode"]){
        NSArray *icons=@[@"bubble.left",@"pencil",@"checkmark.circle",@"list.bullet.rectangle"];
        for(NSInteger i=0;i<4;i++){
            NSMenuItem *m=[self option:menu title:self.modes[i] symbol:icons[i] key:[NSString stringWithFormat:@"agent:mode:%ld",(long)i]];
            m.state=i==[state[@"mode"]intValue];m.enabled=i!=3||![state[@"pending"]boolValue];
        }
    }else if([key isEqual:@"model"]){
        NSArray *items=mdxProfiles();
        for(NSDictionary *p in items){
            NSMenuItem *m=[self option:menu title:mdxPretty(p) symbol:mdxGateway(p)?@"cloud":@"server.rack" key:@"choose"];
            m.representedObject=p;m.state=mdx_agent_enabled()&&[items indexOfObject:p]==mdxActive(items);
            m.toolTip=p[@"name"];
        }
        [menu addItem:NSMenuItem.separatorItem];
        [self option:menu title:zh?@"管理模型…":@"Manage models…" symbol:@"slider.horizontal.3" key:@"agent:settings"];
    }else if([key isEqual:@"history"]){
        NSArray *history=state[@"history"];
        if(!history.count)[self option:menu title:zh?@"当前文档暂无其他对话":@"No other chats" symbol:nil key:@""].enabled=NO;
        for(NSInteger i=0;i<history.count;i++)
            [self option:menu title:history[i] symbol:@"bubble.left" key:[NSString stringWithFormat:@"agent:history:%ld",(long)i]].enabled=!busy;
    }else {
        [self option:menu title:zh?@"模型设置…":@"Model settings…" symbol:@"slider.horizontal.3" key:@"agent:settings"];
        [self option:menu title:[state[@"audit"]boolValue]?(zh?@"继续采购核查":@"Resume audit"):(zh?@"采购核查":@"Purchase audit") symbol:@"tablecells" key:@"agent:audit"].enabled=!busy&&!asking;
        [menu addItem:NSMenuItem.separatorItem];
        [self option:menu title:zh?@"清空当前对话…":@"Clear conversation…" symbol:@"trash" key:@"agent:clear"].enabled=[state[@"turns"]count]>0||busy;
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,[sender bounds].size.height+3) inView:sender];
}
- (CGFloat)bubble:(NSString*)s y:(CGFloat)y width:(CGFloat)w {
    CGFloat size=MIN(w*.89,ceil([s sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:14]}].width)+30);
    MDXSurface *bubble=mdxBox(feed,NSMakeRect(w-size-15,y,size,30),14,mdxTint(.105),nil);
    CGFloat h=mdxParagraph(bubble,s,12,9,size-24,14,MDXText)+17;
    [bubble setFrameSize:NSMakeSize(size,h)];return y+h+20;
}
- (CGFloat)welcome:(CGFloat)w height:(CGFloat)height {
    CGFloat y=MAX(14,MIN(115,(height-324)*.37));
    MDXSurface *mark=mdxBox(feed,MDXRect(round(w/2)-24,y,48,48),15,mdxTint(.095),nil);
    mdxIcon(mark,@"sparkles",MDXRect(7,7,34,34),24,MDXBlue);
    mdxLabel(feed,zh?@"想从哪里开始？":@"Ask about this document",MDXRect(5,y+62,w-10,29),w<290?16:18,NSFontWeightSemibold,MDXText).alignment=NSTextAlignmentCenter;
    mdxLabel(feed,state[@"file"],MDXRect(18,y+95,w-36,20),12,0,MDXMuted).alignment=NSTextAlignmentCenter;
    y+=141;
    NSArray *titles=zh?@[@"梳理章节结构",@"查看表格金额",@"检查单元格公式",@"查看审阅记录"]:@[@"Outline the document",@"Check table amounts",@"Inspect formulas",@"View reviews"];
    NSArray *icons=@[@"list.bullet.indent",@"tablecells",@"function",@"text.bubble"];
    for(int i=0;i<4;i++){
        CGFloat x=MAX(14,(w-300)/2);
        MDXSurface *r=mdxBox(feed,MDXRect(x,y,w-2*x,40),11,mdxShade(.027),mdxShade(.06));
        mdxIcon(r,icons[i],MDXRect(10,9,22,22),14,MDXMuted);
        mdxLabel(r,titles[i],MDXRect(41,10,r.bounds.size.width-78,21),13,0,MDXText);
        mdxIcon(r,@"arrow.up.right",MDXRect(r.bounds.size.width-30,10,18,18),11,MDXMuted);
        [self button:r key:[NSString stringWithFormat:@"agent:example:%d",i] label:titles[i] symbol:nil rect:r.bounds];
        y+=47;
    }
    return y;
}
- (void)messages:(BOOL)follow {
    CGFloat w=scroll.contentSize.width,y=15,height=scroll.contentSize.height;
    if(w<120)return;
    CGFloat old=scroll.contentView.bounds.origin.y,outlineTop=-1;
    live=nil;liveStatus=nil;
    [feed setSubviews:@[]];NSArray *turns=state[@"turns"];
    if(!turns.count&&!busy)y=[self welcome:w height:height];
    for(NSInteger i=0;i<turns.count;i++){
        NSDictionary *turn=turns[i];
        if(i+1==turns.count&&[turn[@"outline"]boolValue]&&!busy)outlineTop=MAX(0,y-12);
        NSString *tool=turn[@"tool"];
        BOOL plan=[tool isEqual:@"task:plan"],step=[tool hasPrefix:@"task:"]&&!plan;
        NSDictionary *receipt=mdxProposalReceipt(turn,state[@"version"],zh);
        BOOL current=[turn[@"version"]isEqual:state[@"version"]];
        if(!step)y=[self bubble:turn[@"question"] y:y width:w];
        if(!step){
            mdxIcon(feed,@"sparkles",MDXRect(14,y,19,19),14,MDXBlue);
            NSString *caption=[turn[@"outline"]boolValue]?[(zh?@"已调用 · ":@"Called · ") stringByAppendingString:tool]:(zh?@"文档助手":@"Assistant");
            if ([turn[@"changes"] count]) caption=zh?@"修改提案 · 待确认":@"Proposed edits · Pending";
            if ([tool isEqual:@"inventory"]) {
                caption=[NSString stringWithFormat:zh?@"已核对 %lu 项查询":@"Verified %lu queries",(unsigned long)[turn[@"plan"] count]];
            }
            mdxLabel(feed,receipt[@"title"]?:caption,MDXRect(39,y+1,w-85,19),12,NSFontWeightSemibold,MDXText);

            y+=28;
        }
        NSString *answer=turn[@"answer"];
        NSArray *lines=[answer componentsSeparatedByString:@"\n"];
        NSString *expand=[NSString stringWithFormat:@"expand:%ld",(long)i];
        BOOL folded=NO;
        if(plan){
            NSDictionary *latest=turn;
            for(NSInteger k=i+1;k<turns.count;k++){
                NSString *kind=turns[k][@"tool"];
                if(![kind hasPrefix:@"task:"]||[kind isEqual:@"task:plan"])break;
                latest=turns[k];
            }
            NSInteger total=[latest[@"plan"]count],done=[latest[@"done"]integerValue];
            BOOL ended=[latest[@"tool"]isEqual:@"task:end"];
            BOOL flow=[turn[@"flow"] length]>0;
            NSString *status=ended?(zh?@"已结束":@"Ended"):[latest[@"ask"]length]?(zh?@"等待答复":@"Waiting for reply"):
                !flow&&done>=total?(zh?@"核查完成":@"Completed"):!current?(zh?@"旧版本":@"Previous version"):
                busy?(zh?@"正在执行":@"Running"):(zh?@"已暂停":@"Paused");
            BOOL open=[expanded containsObject:expand];
            MDXSurface *panel=mdxBox(feed,MDXRect(15,y,w-30,54),11,mdxShade(.035),mdxShade(.09));
            mdxIcon(panel,open?@"chevron.down":@"chevron.right",MDXRect(9,10,16,18),11,MDXMuted);
            mdxLabel(panel,status,MDXRect(30,10,w-146,21),13,NSFontWeightSemibold,MDXText);
            if(flow){
                NSString *count=[NSString stringWithFormat:zh?@"已完成 %ld 步":@"%ld steps done",(long)done];
                mdxLabel(panel,count,MDXRect(30,29,w-55,17),11,0,MDXMuted);
            }else if(total){
                NSTextField *counter=mdxLabel(panel,[NSString stringWithFormat:@"%ld / %ld",(long)done,(long)total],MDXRect(w-115,10,72,21),12,NSFontWeightMedium,MDXMuted);
                counter.alignment=NSTextAlignmentRight;
                CGFloat span=(w-54-4*(total-1))/total;
                for(NSInteger n=0;n<total;n++)mdxBox(panel,MDXRect(12+n*(span+4),38,span,4),2,n<done?MDXBlue:mdxShade(.12),nil);
            }
            [self button:panel key:expand label:zh?@"查看执行计划":@"View plan" symbol:nil rect:panel.bounds];
            y+=62;
            if(open)y+=mdxParagraph(feed,answer,16,y,w-32,13,MDXMuted)+9;
        }
        if(step){
            NSString *caption=receipt[@"title"]?:turn[@"question"];
            if([caption rangeOfString:@"^[0-9]+/[0-9]+ · " options:NSRegularExpressionSearch].location==0){
                caption=[NSString stringWithFormat:@"%02ld   %@",(long)[turn[@"done"]integerValue],[caption componentsSeparatedByString:@" · "].lastObject];
            }
            BOOL adjustment=[tool isEqual:@"task:adjust"];
            if(adjustment&&lines.count&&[lines[0]length])caption=lines[0];
            BOOL resolved=[turn[@"ask"]length]&&i+1<turns.count&&([turns[i+1][@"tool"]isEqual:@"task:answer"]||[turns[i+1][@"tool"]isEqual:@"task:end"]);
            BOOL issue=[answer containsString:@"不一致"]||[answer containsString:@"依据不足"]||[answer containsString:@"缺少"]||[turn[@"ask"]length];
            BOOL detail=![turn[@"edits"]count]&&(![turn[@"ask"]length]||resolved)&&![tool isEqual:@"task:end"];
            folded=detail&&![expanded containsObject:expand];
            mdxIcon(feed,issue?@"exclamationmark.circle":[tool isEqual:@"task:adjust"]?@"arrow.triangle.branch":@"checkmark.circle",MDXRect(15,y+3,18,18),13,issue?NSColor.systemOrangeColor:MDXMuted);
            mdxLabel(feed,caption,MDXRect(38,y+3,w-82,20),adjustment?12:13,NSFontWeightMedium,adjustment?MDXMuted:MDXText).toolTip=caption;
            if(detail){
                mdxIcon(feed,folded?@"chevron.right":@"chevron.down",MDXRect(w-36,y+4,16,16),11,MDXMuted);
                [self button:feed key:expand label:caption symbol:nil rect:MDXRect(10,y-2,w-20,28)];
            }
            y+=30;
        }
        BOOL proposal=[tool isEqual:@"propose_changes"]||[turn[@"changes"] count]>0;
        BOOL rich=!proposal&&!step&&!plan&&([turn[@"model"]boolValue]||[turn[@"outline"]boolValue])&&![turn[@"edits"]count]&&![tool hasPrefix:@"audit:"]&&![answer hasPrefix:@"原文 · "];
        if(rich){
            feed.taskTarget=busy?nil:self;
            feed.turnIndex=i;
            y=mdxMarkdown(feed,answer,y,w-30,zh);
            feed.taskTarget=nil;
        }
        if(proposal&&!folded){
            if(receipt){
                BOOL open=[expanded containsObject:expand];
                NSString *toggle=open?(zh?@"收起差异":@"Hide differences"):(zh?@"查看逐项差异":@"Show differences");
                mdxIcon(feed,open?@"chevron.down":@"chevron.right",MDXRect(15,y,18,20),11,MDXMuted);
                mdxLabel(feed,toggle,MDXRect(38,y,w-60,20),12,0,MDXMuted);
                [self button:feed key:expand label:toggle symbol:nil rect:MDXRect(10,y-2,w-20,24)];
                y+=26;
                if(open&&[receipt[@"proof"]length])y=mdxDiffBlock(feed,receipt[@"proof"],y,w-30);
                NSUInteger j=0;
                for(NSArray *item in receipt[@"labels"]){
                    BOOL used=[item[2]boolValue];
                    NSColor *ink=used?NSColor.systemGreenColor:MDXMuted;
                    mdxIcon(feed,used?@"checkmark.circle.fill":@"minus.circle",MDXRect(15,y,18,21),13,ink);
                    mdxLabel(feed,item[0],MDXRect(38,y,w-148,21),12,NSFontWeightMedium,used?MDXText:MDXMuted).toolTip=turn[@"proposal_rows"][j];
                    mdxLabel(feed,item[1],MDXRect(w-105,y,90,21),12,NSFontWeightMedium,ink).alignment=NSTextAlignmentRight;
                    y+=26;
                    if(open)y=mdxDiffBlock(feed,turn[@"proposal_rows"][j],y,w-30);
                    j++;
                }
                if([receipt[@"results"]length])y=mdxDiffBlock(feed,receipt[@"results"],y+6,w-30);
            }else y=mdxDiffBlock(feed,answer,y,w-30);
            lines=@[];
        }
        if(plan||rich)lines=@[];
        NSMutableOrderedSet *refs=[NSMutableOrderedSet orderedSet];
        for(NSString *line in lines) {
            BOOL warning=[line containsString:@"不一致"];
            BOOL summary=[line hasPrefix:@"任务完成"];
            if(folded&&!warning&&!summary&&![line containsString:@"待核实"]&&![line containsString:@"用户补充"])continue;
            NSString *body=line;
            if([line hasPrefix:@"L"]&&[line containsString:@"  "]){
                NSInteger ref=[[line substringFromIndex:1] integerValue];
                if([turn[@"refs"]containsObject:@(ref)]||[turn[@"line"]integerValue]==ref){
                    [refs addObject:@(ref)];
                    body=[line substringFromIndex:[line rangeOfString:@"  "].location+2];
                }
            }
            if(!body.length)continue;
            if(([tool isEqual:@"read_table"]||[tool isEqual:@"task:read_table"]) && ([body hasPrefix:@"原文 · T"]||[body hasPrefix:@"T"]) && [body containsString:@" | "]){
                NSArray *parts=[([body hasPrefix:@"T"]?[@"原文 · " stringByAppendingString:body]:body) componentsSeparatedByString:@" · "];
                if(parts.count==3){
                    MDXSurface *table=mdxBox(feed,MDXRect(15,y,w-30,32),10,mdxShade(.035),mdxShade(.10));
                    mdxLabel(table,[NSString stringWithFormat:zh?@"表格原文  ·  %@":@"Source table  ·  %@",parts[1]],MDXRect(10,9,w-55,18),11,NSFontWeightMedium,MDXMuted);
                    CGFloat row=32;
                    for(NSString *cell in [parts[2] componentsSeparatedByString:@" | "]){
                        NSRange split=[cell rangeOfString:@" "];
                        mdxBox(table,MDXRect(10,row,w-50,1),0,mdxShade(.07),nil);
                        if(split.location!=NSNotFound&&split.location<=6){
                            mdxLabel(table,[cell substringToIndex:split.location],MDXRect(10,row+8,46,18),12,NSFontWeightMedium,MDXMuted);
                            row+=mdxParagraph(table,[cell substringFromIndex:NSMaxRange(split)],56,row+7,w-100,13,MDXText)+12;
                        }else row+=mdxParagraph(table,cell,10,row+7,w-54,13,MDXText)+12;
                    }
                    [table setFrameSize:NSMakeSize(w-30,row+2)];y+=row+10;continue;
                }
            }
            if([turn[@"edits"]count]&&[body containsString:@" → "]){
                NSDictionary *edit=nil;
                for(NSDictionary *candidate in turn[@"edits"]){
                    NSString *pair=[NSString stringWithFormat:@"%@ → %@",candidate[@"before"],candidate[@"after"]];
                    if([body isEqual:pair]){edit=candidate;break;}
                }
                if(edit){
                    NSString *pair=[NSString stringWithFormat:@"− %@\n+ %@",edit[@"before"],edit[@"after"]];
                    y=mdxDiffBlock(feed,pair,y,w-30);
                    continue;
                }
            }
            if(warning||summary){
                MDXSurface *card=mdxBox(feed,MDXRect(15,y,w-30,30),10,warning?[NSColor.systemOrangeColor colorWithAlphaComponent:.09]:mdxTint(.08),nil);
                mdxIcon(card,warning?@"exclamationmark.triangle":@"checkmark.seal",MDXRect(8,8,19,19),14,warning?NSColor.systemOrangeColor:MDXBlue);
                CGFloat ch=mdxParagraph(card,body,33,9,w-72,13,MDXText)+16;
                [card setFrameSize:NSMakeSize(w-30,ch)];y+=ch+6;
            }else y+=mdxParagraph(feed,body,15,y,w-30,plan?13:14,MDXText)+5;
        }
        if(!folded){
            if([turn[@"line"]intValue]>0)[refs addObject:turn[@"line"]];
            [refs addObjectsFromArray:turn[@"refs"]?:@[]];
        }
        if(!current&&!step&&!receipt){mdxLabel(feed,zh?@"旧版本 · 仅供查看":@"Previous version",MDXRect(15,y,w-30,20),11,0,MDXMuted);y+=23;}
        if(current && !folded && [turn[@"citations"] count]){
            CGFloat x=15;
            for(NSString *key in turn[@"citations"]){
                CGFloat width=ceil([key sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12]}].width)+24;
                if(x+width>w-12){x=15;y+=28;}
                mdxButton(feed,self,@selector(press:),[NSString stringWithFormat:@"agent:cell:%@:%ld",key,(long)i],key,nil,MDXRect(x,y,width,23),mdxShade(.055),MDXMuted);
                x+=width+5;
            }
            y+=29;
            if(![turn[@"flow"] length]||![turn[@"changes"] count])[refs removeAllObjects];
        }
        if(current&&refs.count){
            CGFloat x=15;
            for(NSNumber *ref in refs){
                NSString *label=zh?[NSString stringWithFormat:@"第 %@ 行",ref]:[NSString stringWithFormat:@"Line %@",ref];
                CGFloat cw=ceil([label sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12]}].width)+23;
                if(x+cw>w-12){x=15;y+=28;}
                MDXAction *b=mdxButton(feed,self,@selector(press:),[NSString stringWithFormat:@"agent:locate:%@:%ld",ref,(long)i],label,nil,MDXRect(x,y,cw,23),mdxShade(.055),MDXMuted);
                b.toolTip=[NSString stringWithFormat:@"L%@",ref];x+=cw+5;
            }
            y+=29;
            if([turn[@"edits"]count]){
                MDXAction *b=mdxButton(feed,self,@selector(press:),[NSString stringWithFormat:@"agent:add:%ld",(long)i],zh?@"加入审阅":@"Review changes",nil,MDXRect(15,y+4,130,30),mdxTint(.1),MDXBlue);
                b.enabled=!busy&&[state[@"can_add"]boolValue];
                if(!b.enabled)b.toolTip=zh?@"请先保存并关闭只读和修订":@"Save and disable read-only and tracking";
                y+=41;
            }
        }
        NSInteger target=i;
        if(current&&[turn[@"resume_version"] isEqual:state[@"version"]]){
            while(--target>=0&&![turns[target][@"changes"] count]){}
        }
        NSDictionary *origin=target>=0?turns[target]:nil;
        BOOL original=[origin[@"version"] isEqual:state[@"version"]];
        BOOL appliedNow=[origin[@"applied_version"] isEqual:state[@"version"]];
        NSInteger left=[origin[@"changes"] count]-(original?0:__builtin_popcount([origin[@"applied_mask"] unsignedIntValue]));
        unsigned rejected=[origin[@"rejected_mask"] unsignedIntValue];
        unsigned taken=original?0:[origin[@"applied_mask"] unsignedIntValue];
        left-=__builtin_popcount((rejected|(appliedNow?[origin[@"blocked_mask"] unsignedIntValue]:0))&~taken);
        BOOL canRelocate=[origin[@"anchors"] count]==[origin[@"changes"] count]&&left>0;
        if(receipt&&!original&&!appliedNow&&left>0&&!canRelocate){
            y=mdxDiffBlock(feed,zh?@"文稿已变化，剩余修改已暂停。请重新核查，避免覆盖手动修改。":@"Document changed. Recheck remaining edits before applying.",y,w-30);
        }
        if(proposal&&[origin[@"changes"] count]){
            mdxButton(feed,self,@selector(press:),@"agent:review-queue",zh?@"在审阅窗格中查看":@"Show in Review",nil,MDXRect(15,y,w-30,26),nil,MDXBlue);
            y+=30;
        }
        if((proposal||target!=i)&&left>0&&(original||appliedNow||canRelocate)){
            NSString *prompt=original?(zh?@"审阅修改…":@"Review changes…"):[NSString stringWithFormat:zh?@"继续处理剩余 %ld 项…":@"Review %ld remaining…",(long)left];
            if(!original&&!appliedNow)prompt=zh?@"核对当前文稿与冲突…":@"Review against current document…";
            MDXAction *review=mdxButton(feed,self,@selector(press:),[NSString stringWithFormat:@"agent:preview:%ld",(long)target],prompt,nil,MDXRect(15,y,w-30,30),mdxTint(.11),MDXBlue);
            review.enabled=!busy&&[state[@"writable"]boolValue];
            y+=36;
        }
        if(!step){
            [self button:feed key:[NSString stringWithFormat:@"copy:%ld",(long)i] label:zh?@"复制回答":@"Copy Markdown" symbol:@"doc.on.doc" rect:MDXRect(10,y,29,28)];
            if(rich&&current){
                BOOL available=!busy&&![state[@"pending"]boolValue];
                [self button:feed key:[NSString stringWithFormat:@"agent:retry:%ld",(long)i] label:zh?@"重新生成":@"Regenerate" symbol:@"arrow.clockwise" rect:MDXRect(41,y,29,28)].enabled=available;
                [self button:feed key:[NSString stringWithFormat:@"agent:follow:%ld",(long)i] label:zh?@"继续追问":@"Follow up" symbol:@"arrowshape.turn.up.left" rect:MDXRect(72,y,29,28)].enabled=available;
                BOOL write=!busy&&[state[@"writable"]boolValue];
                MDXAction *insert=mdxButton(feed,self,@selector(press:),[NSString stringWithFormat:@"agent:insert:%ld",(long)i],zh?@"插入正文":@"Insert",nil,MDXRect(w-(w>=278?164:118),y+1,72,26),mdxTint(.085),MDXBlue);
                insert.enabled=write;
                insert.toolTip=zh?@"在光标或选区之后插入":@"Insert after the caret or selection";
                if(w>=278){
                    MDXAction *replace=mdxButton(feed,self,@selector(press:),[NSString stringWithFormat:@"agent:replace:%ld",(long)i],zh?@"替换选区":@"Replace",nil,MDXRect(w-86,y+1,72,26),mdxShade(.05),MDXText);
                    replace.enabled=write;
                }else [self button:feed key:[NSString stringWithFormat:@"agent:replace:%ld",(long)i] label:zh?@"替换选区":@"Replace selection" symbol:@"arrow.left.arrow.right" rect:MDXRect(w-42,y,30,28)].enabled=write;
            }
            y+=34;
        }
        y+=step?4:17;
    }
    if(busy){
        if([state[@"submitted"]length])y=[self bubble:state[@"submitted"] y:y width:w];
        NSString *draft=state[@"preview"];
        NSProgressIndicator *spinner=MDXAuto(NSProgressIndicator);
        spinner.style=NSProgressIndicatorStyleSpinning;spinner.controlSize=NSControlSizeSmall;
        spinner.frame=MDXRect(16,y+2,16,16);[feed addSubview:spinner];[spinner startAnimation:nil];
        NSString *progress=[state[@"step"]intValue]==30?@"正在调整计划…":[state[@"step"]intValue]==10?@"正在规划…":@"正在处理…";
        NSString *inventory=state[@"inventory_progress"];
        if(inventory.length) progress=[NSString stringWithFormat:zh?@"正在核对 %@":@"Checking %@",inventory];
        liveStatus=mdxLabel(feed,draft.length?(zh?@"生成中 · 未核验":@"Generating…"):((zh||inventory.length)?progress:@"Working…"),MDXRect(40,y+1,w-60,21),13,0,MDXMuted);
        y+=28;
        live=MDXAuto(MDXLiveAnswer);live.frame=MDXRect(0,y,w,0);[feed addSubview:live];
        [live renderDraft:draft?:@"" chinese:zh];
        y+=live.frame.size.height+(draft.length?mdxAnswerFooter:0);
    }
    if([state[@"notice"]length])y+=mdxParagraph(feed,state[@"notice"],15,y,w-30,12,MDXMuted);
    [feed setFrameSize:NSMakeSize(w,MAX(height,y+12))];
    CGFloat end=MAX(0,feed.frame.size.height-height);
    if(forceBottom&&outlineTop>=0)end=MIN(end,outlineTop);
    [scroll.contentView scrollToPoint:NSMakePoint(0,follow?end:old)];
    [scroll reflectScrolledClipView:scroll.contentView];
}
- (void)resizeComposer {
    if(!state)return;
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    BOOL replies=asking&&![state[@"ask"]isEqual:@"contract"];
    BOOL resume=[state[@"pending"]boolValue]&&!asking&&!busy;
    CGFloat offset=asking||resume||[state[@"reply_to"]length]?39:0;
    CGFloat cw=w-24;
    [editor setFrameSize:NSMakeSize(cw-26,MAX(23,editor.frame.size.height))];
    [editor.layoutManager ensureLayoutForTextContainer:editor.textContainer];
    CGFloat textHeight=MAX(38,MIN(MAX(42,MIN(h*.24,128)),ceil([editor.layoutManager usedRectForTextContainer:editor.textContainer].size.height)+6));
    CGFloat ch=textHeight+55;
    CGFloat bh=offset+(replies?0:ch)+12;
    bottom.frame=MDXRect(0,h-bh,w,bh);
    composer.hidden=replies;
    composer.frame=MDXRect(12,offset,cw,ch);
    input.frame=MDXRect(13,11,cw-26,textHeight);
    for(NSView *view in composer.subviews)if(view!=input&&view!=placeholder){
        NSRect frame=view.frame;frame.origin.y=ch-39;view.frame=frame;
    }
    scroll.frame=MDXRect(0,44,w,MAX(5,h-bh-50));
    if(editor.string.length)[editor scrollRangeToVisible:editor.selectedRange];
}
- (void)layoutChat {
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    if(w<120||h<110||!state)return;
    BOOL follow=forceBottom||NSMaxY(scroll.contentView.bounds)>=feed.frame.size.height-3;
    lastWidth=w;lastHeight=h;
    top.frame=MDXRect(0,0,w,44);[top setSubviews:@[]];
    NSString *heading=zh?@"文档助手":@"Assistant";
    NSDictionary *last=[state[@"turns"]lastObject];
    if([state[@"pending"]boolValue]&&[last[@"flow"] length]){
        heading=[NSString stringWithFormat:@"%@  ·  %@",busy?(zh?@"核查中":@"Running"):(zh?@"已暂停":@"Paused"),[NSString stringWithFormat:zh?@"已完成 %@ 步":@"%@ steps done",last[@"done"]]];
    }else if([state[@"pending"]boolValue]&&[last[@"plan"]count]){
        NSString *status=asking?(zh?@"等待答复":@"Reply"):busy?(zh?@"执行中":@"Running"):(zh?@"已暂停":@"Paused");
        heading=[NSString stringWithFormat:@"%@  ·  %@ / %lu",status,last[@"done"],(unsigned long)[last[@"plan"]count]];
    }
    mdxLabel(top,heading,MDXRect(15,11,w-128,24),15,NSFontWeightSemibold,MDXText);
    [self button:top key:@"agent:new" label:zh?@"新建对话":@"New chat" symbol:@"square.and.pencil" rect:MDXRect(w-104,6,30,30)].enabled=!busy;
    [self button:top key:@"history" label:zh?@"对话历史":@"History" symbol:@"clock.arrow.circlepath" rect:MDXRect(w-73,6,30,30)];
    [self button:top key:@"more" label:zh?@"更多操作":@"More" symbol:@"ellipsis" rect:MDXRect(w-42,6,30,30)];
    mdxBox(top,MDXRect(13,43,w-26,1),0,mdxShade(.075),nil);
    for(NSView *view in [[bottom.subviews copy] autorelease])if(view!=composer)[view removeFromSuperview];
    for(NSView *view in [[composer.subviews copy] autorelease])if(view!=input)[view removeFromSuperview];
    if([state[@"reply_to"]length]){
        mdxIcon(bottom,@"arrowshape.turn.up.left",MDXRect(17,7,18,18),13,MDXBlue);
        mdxLabel(bottom,state[@"reply_to"],MDXRect(40,6,w-87,22),12,NSFontWeightMedium,MDXMuted);
        [self button:bottom key:@"agent:unfollow" label:zh?@"取消追问":@"Clear reply" symbol:@"xmark" rect:MDXRect(w-40,2,28,28)].enabled=!busy;
    }else if(asking){
        NSMutableArray *choices=[NSMutableArray arrayWithArray:@[@"skip",@"end"]];
        if([state[@"alt"]boolValue])[choices insertObject:@"table" atIndex:0];
        NSDictionary *titles=zh?@{@"table":@"改查表格",@"skip":@"跳过",@"end":@"结束任务"}:@{@"table":@"Table",@"skip":@"Skip",@"end":@"End"};
        CGFloat size=(w-24)/choices.count;
        for(NSInteger i=0;i<choices.count;i++){
            NSString *choice=choices[i];
            mdxButton(bottom,self,@selector(press:),[@"agent:gap:"stringByAppendingString:choice],titles[choice],nil,MDXRect(12+i*size,2,size-4,29),mdxShade(.055),MDXText);
        }
    }else if([state[@"pending"]boolValue]&&!busy){
        mdxButton(bottom,self,@selector(press:),@"agent:task",zh?@"继续任务":@"Resume task",nil,MDXRect(12,1,w-24,30),mdxTint(.1),MDXBlue);
    }
    NSInteger mode=[state[@"mode"]integerValue];
    NSString *hint=asking?(zh?@"输入合同总额（元）":@"Enter total"):(zh?@[@"问问这份文档…",@"描述希望的改写方式…",@"输入校对要求…",@"描述任务目标…"]:@[@"Ask about this document…",@"How should I rewrite it?",@"What should I check?",@"Describe your task…"])[mode];
    placeholder=mdxLabel(composer,hint,MDXRect(11,11,w-54,22),14,0,NSColor.placeholderTextColor);
    placeholder.hidden=editor.string.length>0;
    [composer addSubview:input positioned:NSWindowAbove relativeTo:placeholder];
    editor.accessibilityLabel=hint;
    NSImage *chevron=mdxSymbol(@"chevron.down",9);
    NSDictionary *metrics=@{NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightMedium]};
    CGFloat chrome=18+ceil(chevron.size.width)+8;
    NSString *modeName=asking?(zh?@"答复":@"Reply"):self.modes[mode];
    CGFloat modeWidth=MAX(64,ceil([modeName sizeWithAttributes:metrics].width)+chrome);
    MDXAction *modeButton=mdxButton(composer,self,@selector(press:),@"mode",modeName,nil,MDXRect(8,0,modeWidth,30),mdxShade(.055),MDXText);
    modeButton.image=chevron;modeButton.imagePosition=NSImageTrailing;modeButton.enabled=!asking&&!busy;
    NSArray *profiles=mdxProfiles();NSInteger idx=mdxActive(profiles);
    NSString *model=mdx_agent_enabled()&&idx!=NSNotFound?mdxPretty(profiles[idx]):(zh?@"选择模型":@"Select model");
    if(w<306&&[model isEqual:@"DeepSeek V4.1 Flash"])model=@"DeepSeek";
    CGFloat modelX=NSMaxX(modeButton.frame)+4;
    CGFloat mw=MIN(w-71-modelX,ceil([model sizeWithAttributes:metrics].width)+chrome);
    MDXAction *modelButton=mdxButton(composer,self,@selector(press:),@"model",model,nil,MDXRect(modelX,0,mw,30),nil,MDXMuted);
    modelButton.image=chevron;modelButton.imagePosition=NSImageTrailing;
    modelButton.toolTip=zh?@"切换模型或管理配置":@"Switch or configure models";modelButton.enabled=!busy;
    send=[self button:composer key:@"send" label:busy?(zh?@"停止":@"Stop"):(zh?@"发送":@"Send") symbol:busy?@"stop.fill":@"arrow.up" rect:MDXRect(w-63,0,30,30)];
    send.base=busy?MDXText:MDXBlue;send.contentTintColor=busy?NSColor.windowBackgroundColor:NSColor.whiteColor;
    send.radius=15;send.toolTip=zh?@"回车发送，Shift + 回车换行":@"Return to send, Shift + Return for a new line";
    [self updateSend];[self resizeComposer];[self messages:follow];forceBottom=NO;
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if(size.width!=lastWidth||size.height!=lastHeight)[self layoutChat];
}
- (void)preserveNewerDraft:(NSMutableDictionary*)snapshot {
    if([state[@"id"] isEqual:snapshot[@"id"]])snapshot[@"draft"]=[[editor.string copy] autorelease];
}
- (void)update:(NSDictionary*)s callback:(MDXChatCallback)event {
    if([state isEqual:s]&&lastWidth==self.bounds.size.width&&lastHeight==self.bounds.size.height)return;
    if(live&&busy&&[s[@"busy"]boolValue]&&lastWidth==self.bounds.size.width&&lastHeight==self.bounds.size.height){
        NSMutableDictionary *match=[[s mutableCopy]autorelease];
        match[@"preview"]=state[@"preview"]?:@"";
        if([state isEqual:match]){
            BOOL follow=NSMaxY(scroll.contentView.bounds)>=feed.frame.size.height-3;
            NSPoint origin=scroll.contentView.bounds.origin;
            [state release];state=[s retain];
            liveStatus.stringValue=zh?@"生成中 · 未核验":@"Generating…";
            [live renderDraft:s[@"preview"]?:@"" chinese:zh];
            CGFloat height=scroll.contentSize.height;
            [feed setFrameSize:NSMakeSize(feed.frame.size.width,MAX(height,NSMaxY(live.frame)+mdxAnswerFooter+12))];
            if(follow)origin.y=MAX(0,feed.frame.size.height-height);
            [scroll.contentView scrollToPoint:origin];[scroll reflectScrolledClipView:scroll.contentView];
            return;
        }
    }
    BOOL changed=![state[@"id"]isEqual:s[@"id"]];
    if(busy&&![s[@"busy"]boolValue]&&[[s[@"turns"] lastObject][@"outline"] boolValue]&&
       ![s[@"turns"] isEqual:state[@"turns"]])forceBottom=YES;
    callback=event;zh=[s[@"zh"]boolValue];busy=[s[@"busy"]boolValue];asking=!busy&&[s[@"ask"]length];
    if(changed){forceBottom=YES;[expanded removeAllObjects];}
    [state release];state=[s retain];
    self.appearance=[NSAppearance appearanceNamed:[s[@"dark"]boolValue]?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
    NSString *draft=s[@"draft"]?:@"";
    if(changed||(!editor.hasMarkedText&&![editor.string isEqual:draft])){
        [editor breakUndoCoalescing];
        editor.string=draft;
        [editor.mdxDraftHistory removeAllActions];
    }
    [self layoutChat];
}
@end
static NSView *mdxFindChat(NSView *root) {
    if([root.identifier isEqual:@"agent-panel"])return root;
    for(NSView *child in root.subviews.reverseObjectEnumerator){
        NSView *found=mdxFindChat(child);if(found)return found;
    }
    return nil;
}
// The UI reconciler may recycle the host NSView for the next sidebar.
static NSUInteger mdxChatGeneration;
static BOOL mdxChatMounted;
static void mdx_chat_unmount(void *handle) {
    if(!mdxChatMounted)return;
    mdxChatMounted=NO;
    ++mdxChatGeneration;
    NSWindow *window=(NSWindow*)handle;
    NSView *host=mdxFindChat(window.contentView);
    for(NSView *child in [[host.subviews copy] autorelease]){
        if([child isKindOfClass:MDXChat.class])[child removeFromSuperview];
    }
}
static void mdx_chat_render(void *handle,const char *json,void *event) {
    NSWindow *window=(NSWindow*)handle;if(!window)return;
    NSString *payload=@(json);
    mdxChatMounted=YES;
    NSUInteger generation=++mdxChatGeneration;
    NSUInteger epoch=mdxInputEpoch;
    dispatch_async(dispatch_get_main_queue(),^{
        if(generation!=mdxChatGeneration)return;
        NSView *host=mdxFindChat(window.contentView);if(!host)return;
        MDXChat *chat=nil;
        for(NSView *v in host.subviews)if([v isKindOfClass:MDXChat.class]){chat=(MDXChat*)v;break;}
        if(!chat){
            chat=MDXAuto(MDXChat);chat.frame=host.bounds;chat.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
            [host addSubview:chat];
        }
        NSMutableDictionary *state=[NSJSONSerialization JSONObjectWithData:[payload dataUsingEncoding:NSUTF8StringEncoding] options:NSJSONReadingMutableContainers error:nil];
        if(!state)return;
        // Changing a profile need not change any document or conversation fields.
        state[@"profiles"]=mdxProfiles();
        state[@"activeModel"]=mdx_agent_enabled()?mdxCurrent():@{};
        if(epoch!=mdxInputEpoch)[chat preserveNewerDraft:state];
        [chat update:state callback:(MDXChatCallback)event];
    });
}

static NSScrollView *mdxAnswerPreview(NSString *text,CGFloat y,CGFloat height){
    NSScrollView *scroll=MDXAuto(NSScrollView);
    scroll.frame=MDXRect(0,y,410,height);
    scroll.hasVerticalScroller=YES;
    scroll.borderType=NSBezelBorder;
    NSTextView *view=[[[NSTextView alloc]initWithFrame:MDXRect(0,0,scroll.contentSize.width,height)]autorelease];
    view.autoresizingMask=NSViewWidthSizable;
    view.textContainer.widthTracksTextView=YES;
    view.textContainerInset=NSMakeSize(7,7);
    view.editable=NO;
    view.font=[NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
    view.string=text;
    scroll.documentView=view;
    return scroll;
}

static BOOL mdx_confirm_answer(const char *path,const char *old,const char *text,int line,BOOL replace,BOOL zh,BOOL dark){
    NSAlert *a=MDXAuto(NSAlert);
    a.messageText=replace?(zh?@"替换选中的正文？":@"Replace selected text?"):(zh?@"将回答插入正文？":@"Insert answer?");
    NSString *name=[@(path) lastPathComponent];
    a.informativeText=[NSString stringWithFormat:zh?@"%@ · 第 %d 行    保留 Markdown 格式，可撤销。":@"%@ · Line %d    Keeps Markdown formatting. You can undo.",name.length?name:(zh?@"未命名":@"Untitled"),line];
    MDXSurface *panel=MDXAuto(MDXSurface);
    CGFloat y=strlen(old)?104:0;
    panel.frame=MDXRect(0,0,410,y+232);
    if(y){
        mdxLabel(panel,replace?(zh?@"当前选区":@"Selection"):(zh?@"插入位置 · ▏表示光标":@"Insertion point · ▏"),MDXRect(0,0,410,20),12,NSFontWeightSemibold,MDXMuted);
        [panel addSubview:mdxAnswerPreview(@(old),24,68)];
    }
    mdxLabel(panel,zh?@"写入内容 · Markdown":@"New Markdown",MDXRect(0,y,410,20),12,NSFontWeightSemibold,MDXMuted);
    [panel addSubview:mdxAnswerPreview(@(text),y+24,206)];
    a.accessoryView=panel;
    [a addButtonWithTitle:replace?(zh?@"确认替换":@"Replace"):(zh?@"确认插入":@"Insert")];
    [a addButtonWithTitle:zh?@"取消":@"Cancel"].keyEquivalent=@"\033";
    a.window.appearance=[NSAppearance appearanceNamed:dark?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
    return a.runModal==NSAlertFirstButtonReturn;
}

typedef const char *(*MDXRecalculate)(void *,int);
static NSString *mdxApplyTitle(BOOL zh,int count){
    return [NSString stringWithFormat:zh?@"应用所选修改（%d 项）":@"Apply Selected (%d)",count];
}
@interface MDXProposalList : MDXSurface
@property(nonatomic,assign) NSButton *applyButton;
@property(nonatomic,assign) void *context;
@property(nonatomic,assign) MDXRecalculate recalculate;
@property(nonatomic,assign) NSView *derived;
@property(nonatomic) CGFloat listHeight;
@property(nonatomic) BOOL zh,valid,rejecting;
@end
@implementation MDXProposalList
- (void)showDerived:(NSString *)diff {
    [_derived removeFromSuperview];
    _derived=nil;
    _valid=diff!=nil;
    CGFloat height=_listHeight,width=self.frame.size.width;
    if(!_valid||diff.length){
        NSString *title=_valid?(_zh?@"公式联动 · 自动重算":@"Formula results · Automatic"):
            (_zh?@"当前选择无法重算，请调整勾选项":@"Cannot recalculate this selection");
        _derived=mdxDiffText(_valid?[NSString stringWithFormat:@"%@\n%@",title,diff]:title,width-24);
        [_derived setFrameOrigin:NSMakePoint(24,height)];
        [self addSubview:_derived];
        height+=NSHeight(_derived.frame)+8;
    }
    [self setFrameSize:NSMakeSize(width,height)];
}
- (void)toggle:(NSButton *)sender {
    int mask=0;
    for(NSView *row in self.subviews){
        if(row==_derived)continue;
        NSButton *check=row.subviews.firstObject;
        BOOL selected=check.state==NSControlStateValueOn;
        row.alphaValue=selected||[check.title containsString:@"冲突"]||[check.title containsString:@"Conflict"]?1:.55;
        if(selected)mask|=1<<check.tag;
    }
    if([sender.title hasPrefix:@"T"]&&_context){
        const char *result=_recalculate(_context,mask);
        [self showDerived:result?@(result):nil];
    }
    _applyButton.title=mdxApplyTitle(_zh,__builtin_popcount(mask));
    if(_rejecting)_applyButton.title=[NSString stringWithFormat:_zh?@"拒绝 %d 项":@"Reject %d",__builtin_popcount(mask)];
    _applyButton.enabled=mask!=0&&_valid;
}
@end

static int mdx_choose_proposal(const char *json,int count,int conflicts,int blocked,int initial,BOOL rejecting,BOOL zh,BOOL dark,void *context,MDXRecalculate recalculate){
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if(![rows isKindOfClass:NSArray.class]||count<1||count>8||count>rows.count)return 0;
    NSArray *entries=[rows subarrayWithRange:NSMakeRange(0,count)];
    BOOL hasTable=NO;
    NSAlert *a=MDXAuto(NSAlert);
    a.messageText=zh?@"审阅修改":@"Review Changes";
    a.informativeText=zh?@"仅应用勾选的修改。可一次撤销，不会自动保存。":@"Only checked changes will be applied. Undo in one step. No automatic save.";
    if(conflicts||blocked)a.informativeText=zh?@"冲突项默认保留本地内容。勾选即同意替换，灰色禁用项不会写入。":@"Conflicts keep local content unless checked. Disabled items are protected.";
    MDXProposalList *panel=MDXAuto(MDXProposalList);
    panel.rejecting=rejecting;
    if(rejecting){
        a.messageText=zh?@"拒绝修改":@"Reject Changes";
        a.informativeText=zh?@"保留原文。勾选的建议将标为已拒绝，可在审阅中恢复。":@"Keep the document unchanged. Reopen rejected items in Review.";
    }
    panel.applyButton=[a addButtonWithTitle:mdxApplyTitle(zh,count)];
    [a addButtonWithTitle:zh?@"取消":@"Cancel"].keyEquivalent=@"\033";
    NSMutableArray *checks=[NSMutableArray array];
    CGFloat width=470,y=0;
    // Keep the displayed order identical to the host selection mask.
    for(NSString *entry in entries){
        NSRange split=[entry rangeOfString:@"\n"];
        if(!split.location||split.location==NSNotFound||![@"LTC" containsString:[entry substringToIndex:1]])return 0;
        NSString *location=[entry substringToIndex:split.location];
        NSString *body=[entry substringFromIndex:NSMaxRange(split)];
        MDXDiffText *text=mdxDiffText(body,width-24);
        CGFloat height=NSHeight(text.frame)+26;
        MDXSurface *row=mdxBox(panel,MDXRect(0,y,width,height),0,nil,nil);
        NSButton *check=[NSButton checkboxWithTitle:location target:panel action:@selector(toggle:)];
        int bit=1<<checks.count;
        check.enabled=rejecting||!(blocked&bit);
        check.state=(initial&bit)?NSControlStateValueOn:NSControlStateValueOff;
        if(conflicts&bit)check.contentTintColor=NSColor.systemOrangeColor;
        check.frame=MDXRect(0,0,width,24);
        hasTable|=[location hasPrefix:@"T"];
        check.tag=checks.count;
        check.toolTip=location;
        [row addSubview:check];
        [checks addObject:check];
        [text setFrameOrigin:NSMakePoint(24,26)];
        [row addSubview:text];
        y+=height+9;
    }
    panel.frame=MDXRect(0,0,width,y);
    panel.context=rejecting?NULL:context;
    panel.recalculate=recalculate;
    panel.zh=zh;
    panel.listHeight=y;
    [panel showDerived:[[rows subarrayWithRange:NSMakeRange(count,rows.count-count)] componentsJoinedByString:@"\n\n"]];
    [panel toggle:nil];
    y=NSHeight(panel.frame);
    CGFloat limit=MIN(380,MAX(180,NSScreen.mainScreen.visibleFrame.size.height-335));
    if(y>limit||hasTable){
        NSScrollView *scroll=MDXAuto(NSScrollView);
        scroll.frame=MDXRect(0,0,width+18,MIN(y,limit));
        scroll.drawsBackground=NO;
        scroll.hasVerticalScroller=YES;
        scroll.documentView=panel;
        a.accessoryView=scroll;
    }else a.accessoryView=panel;
    a.window.appearance=[NSAppearance appearanceNamed:dark?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
    NSModalResponse response=a.runModal;
    panel.context=NULL;
    if(response!=NSAlertFirstButtonReturn)return 0;
    if(!panel.valid)return 0;
    int mask=0;
    for(NSUInteger j=0;j<checks.count;j++)if([checks[j] state]==NSControlStateValueOn)mask|=1<<j;
    return mask;
}
