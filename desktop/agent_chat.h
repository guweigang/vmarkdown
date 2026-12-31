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
    [super drawRect:dirty];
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

typedef void (*MDXChatCallback)(const char *,const char *,const char *);
@interface MDXComposer:NSTextView
@property(nonatomic,assign) id receiver;
@end
@implementation MDXComposer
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
        editor.allowsUndo=NO;input.documentView=editor;[composer addSubview:input];
    }
    return self;
}
- (void)dealloc {editor.delegate=nil;editor.receiver=nil;[expanded release];[state release];[super dealloc];}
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
            [NSPasteboard.generalPasteboard clearContents];[NSPasteboard.generalPasteboard setString:state[@"turns"][i][@"answer"] forType:NSPasteboardTypeString];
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
        [self option:menu title:zh?@"离线模式":@"Offline" symbol:@"bolt.slash" key:@"choose"].state=!mdx_agent_enabled();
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
        BOOL current=[turn[@"version"]isEqual:state[@"version"]];
        if(!step)y=[self bubble:turn[@"question"] y:y width:w];
        if(!step){
            mdxIcon(feed,@"sparkles",MDXRect(14,y,19,19),14,MDXBlue);
            NSString *caption=[turn[@"outline"]boolValue]?(zh?@"已调用 · list_headings":@"Called · list_headings"):(zh?@"文档助手":@"Assistant");
            mdxLabel(feed,caption,MDXRect(39,y+1,w-85,19),12,NSFontWeightSemibold,MDXText);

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
            NSString *status=ended?(zh?@"已结束":@"Ended"):[latest[@"ask"]length]?(zh?@"等待答复":@"Waiting for reply"):
                done>=total?(zh?@"核查完成":@"Completed"):!current?(zh?@"旧版本":@"Previous version"):
                busy?(zh?@"正在执行":@"Running"):(zh?@"已暂停":@"Paused");
            BOOL open=[expanded containsObject:expand];
            MDXSurface *panel=mdxBox(feed,MDXRect(15,y,w-30,54),11,mdxShade(.035),mdxShade(.09));
            mdxIcon(panel,open?@"chevron.down":@"chevron.right",MDXRect(9,10,16,18),11,MDXMuted);
            mdxLabel(panel,status,MDXRect(30,10,w-146,21),13,NSFontWeightSemibold,MDXText);
            if(total){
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
            NSString *caption=turn[@"question"];
            if([caption rangeOfString:@"^[0-9]+/[0-9]+ · " options:NSRegularExpressionSearch].location==0){
                caption=[NSString stringWithFormat:@"%02ld   %@",(long)[turn[@"done"]integerValue],[caption componentsSeparatedByString:@" · "].lastObject];
            }
            BOOL adjustment=[tool isEqual:@"task:adjust"];
            if(adjustment&&lines.count&&[lines[0]length])caption=lines[0];
            BOOL resolved=[turn[@"ask"]length]&&i+1<turns.count&&([turns[i+1][@"tool"]isEqual:@"task:answer"]||[turns[i+1][@"tool"]isEqual:@"task:end"]);
            BOOL issue=[answer containsString:@"不一致"]||[turn[@"ask"]length];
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
        BOOL rich=!step&&!plan&&([turn[@"model"]boolValue]||[turn[@"outline"]boolValue])&&![turn[@"edits"]count]&&![tool hasPrefix:@"audit:"]&&![answer hasPrefix:@"原文 · "];
        if(rich){
            feed.taskTarget=busy?nil:self;
            feed.turnIndex=i;
            y=mdxMarkdown(feed,answer,y,w-30,zh);
            feed.taskTarget=nil;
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
                    MDXSurface *diff=mdxBox(feed,MDXRect(15,y,w-30,10),9,mdxShade(.035),mdxShade(.09));
                    CGFloat dy=8;
                    for(NSString *field in @[@"before",@"after"]){
                        BOOL before=[field isEqual:@"before"];
                        NSColor *ink=before?NSColor.systemRedColor:NSColor.systemGreenColor;
                        mdxLabel(diff,before?@"−":@"+",MDXRect(9,dy,16,20),14,NSFontWeightSemibold,ink);
                        dy+=mdxParagraph(diff,edit[field],27,dy,w-66,13,before?MDXMuted:MDXText)+4;
                    }
                    [diff setFrameSize:NSMakeSize(w-30,dy+4)];y+=dy+11;continue;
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
        if(!current&&!step){mdxLabel(feed,zh?@"旧版本 · 仅供查看":@"Previous version",MDXRect(15,y,w-30,20),11,0,MDXMuted);y+=23;}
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
        liveStatus=mdxLabel(feed,draft.length?(zh?@"生成中 · 未核验":@"Generating…"):(zh?progress:@"Working…"),MDXRect(40,y+1,w-60,21),13,0,MDXMuted);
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
    if([state[@"pending"]boolValue]&&[last[@"plan"]count]){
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
    MDXAction *modeButton=mdxButton(composer,self,@selector(press:),@"mode",asking?(zh?@"答复":@"Reply"):self.modes[mode],nil,MDXRect(8,0,67,30),mdxShade(.055),MDXText);
    modeButton.image=mdxSymbol(@"chevron.down",9);modeButton.imagePosition=NSImageTrailing;modeButton.enabled=!asking&&!busy;
    NSArray *profiles=mdxProfiles();NSInteger idx=mdxActive(profiles);
    NSString *model=mdx_agent_enabled()&&idx!=NSNotFound?mdxPretty(profiles[idx]):(zh?@"离线模式":@"Offline");
    if(w<306&&[model isEqual:@"DeepSeek V4.1 Flash"])model=@"DeepSeek";
    CGFloat mw=MIN(w-150,ceil([model sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12]}].width)+31);
    MDXAction *modelButton=mdxButton(composer,self,@selector(press:),@"model",model,nil,MDXRect(79,0,mw,30),nil,MDXMuted);
    modelButton.image=mdxSymbol(@"chevron.down",9);modelButton.imagePosition=NSImageTrailing;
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
    if(!editor.hasMarkedText&&![editor.string isEqual:s[@"draft"]])editor.string=s[@"draft"]?:@"";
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
