// clang -framework Cocoa -framework JavaScriptCore desktop/tests/chat_markdown.m -o /tmp/chat_markdown
#import "../agent_inline.h"
#include <assert.h>
int main(void) { @autoreleasepool {
    NSAttributedString *styled=mdxInline(@"**验收** · `A2` · ~~作废~~",14,NO,NO);
    assert([styled.string isEqual:@"验收 · A2 · 作废"]);
    assert([styled attribute:NSBackgroundColorAttributeName atIndex:5 effectiveRange:NULL]);
    assert([styled attribute:NSStrikethroughStyleAttributeName atIndex:10 effectiveRange:NULL]);
    NSAttributedString *link=mdxInline(@"[说明](https://example.com)",14,NO,NO);
    assert(![link attribute:NSLinkAttributeName atIndex:0 effectiveRange:NULL]);
    assert([mdxInline(@"**原文**",14,NO,YES).string isEqual:@"**原文**"]);
    assert(mdxTableRule(mdxCells(@"| :--- | ---: |"),2));
    assert(!mdxTableRule(mdxCells(@"| :--- | 100 |"),2));
    assert([mdxCells(@"| a\\|b | c |")[0] isEqual:@"a|b"]);
    [NSApplication sharedApplication];
    NSArray *diff=mdxInlineRows(@"📎请请核对 **供应商** 的的报价。",@"📎请核对 **供应商** 的报价。");
    NSAttributedString *old=diff[0];
    assert([old.string isEqual:@"📎请请核对 供应商 的的报价。"]);
    __block NSUInteger removed=0;
    [old enumerateAttribute:NSStrikethroughStyleAttributeName inRange:NSMakeRange(0,old.length) options:0 usingBlock:^(id value,NSRange r,BOOL *stop){
        if(value)removed+=r.length;
    }];
    assert(removed==2);
    assert(!mdx_inline_safe("[正文](doc.md)","[正文](other.md)"));
    MDXSurface *tasks=MDXAuto(MDXSurface);
    tasks.taskTarget=tasks;tasks.turnIndex=7;
    mdxMarkdown(tasks,@"- 报价\r\n  - [x] 纸箱\n\n```\n- [ ] 示例\n```",0,212,YES);
    int count=0;
    for(NSView *item in tasks.subviews)if([item.identifier hasPrefix:@"agent:check:"]){
        assert([item.identifier isEqual:@"agent:check:1:4:7"]);count++;
    }
    assert(count==1);
    for(int w=212;w<=450;w+=34) {
        MDXSurface *feed=MDXAuto(MDXSurface);
        CGFloat h=mdxMarkdown(feed,@"### 核查\n- 纸箱 **数量**\n> 付款\n|数量|单价|金额|\n|---|---|---|\n|10|125|1200|\n```v\nprintln('采购')",0,w,YES);
        assert(h>140);
        for(NSView *v in feed.subviews)assert(NSMaxX(v.frame)<=w+15 && NSMaxY(v.frame)<=h);
    }
    MDXLiveAnswer *live=MDXAuto(MDXLiveAnswer);
    live.frame=MDXRect(0,0,274,0);
    NSString *head=@"- 采购\n  1. 纸箱\n     - [x] 核价\n\n";
    [live renderDraft:[head stringByAppendingString:@"说明"] chinese:YES];
    NSView *first=[live.subviews.firstObject retain];
    assert([live.subviews[1] frame].origin.x<[live.subviews[3] frame].origin.x);
    assert([live.subviews[3] frame].origin.x<[live.subviews[5] frame].origin.x);
    NSString *tail=@"说明\n\n\x60\x60\x60python\nif price:\n\n    print(price)\n\x60\x60\x60\n\n$$\n\\frac{a}{b}\n$$";
    for(NSUInteger i=0;i<=tail.length;i++){
        [live renderDraft:[head stringByAppendingString:[tail substringToIndex:i]] chinese:YES];
        assert(live.subviews.firstObject==first);
        for(NSView *block in live.subviews)assert(NSMaxY(block.frame)<=live.frame.size.height);
    }
    [first release];
    for(NSNumber *width in @[@242,@274,@360,@480]){
        MDXLiveAnswer *preview=MDXAuto(MDXLiveAnswer);
        CGFloat w=width.doubleValue;
        preview.frame=MDXRect(0,0,w,0);
        NSArray *blocks=@[@"### 纸箱核价",@"- 报价\n  1. 单价\n     - [x] 125",
            @"### 金额",@"$$\\frac{1200}{10}$$",@"\x60\x60\x60python\nif cost:\n    print('金额', cost)\n\x60\x60\x60"];
        NSString *source=[blocks componentsJoinedByString:@"\n\n"];
        for(NSUInteger n=1;n<=source.length;n+=3)
            [preview renderDraft:[source substringToIndex:n] chinese:YES];
        [preview renderDraft:source chinese:YES];
        MDXSurface *final=MDXAuto(MDXSurface);
        CGFloat end=mdxMarkdown(final,source,100,w-30,YES);
        assert(end+29+34+17==100+preview.frame.size.height+mdxAnswerFooter);
        assert(final.subviews.count==preview.subviews.count);
        for(NSUInteger i=0;i<final.subviews.count;i++){
            NSRect draft=[preview.subviews[i]frame];
            assert(NSEqualRects(NSOffsetRect(draft,0,100),[final.subviews[i]frame]));
        }
    }
    MDXSurface *fallback=MDXAuto(MDXSurface);
    mdxMarkdown(fallback,@"def check(qty, price):\n    return qty * price\n\n后续说明",0,230,YES);
    assert(fallback.subviews.count==2);
    assert([fallback.subviews.lastObject isKindOfClass:NSTextField.class]);
    assert([[fallback.subviews.lastObject stringValue]isEqual:@"后续说明"]);
    puts("Stream and final block geometry matched at 242, 274, 360 and 480 points");
    if([NSBundle.mainBundle pathForResource:@"math" ofType:@"js"]){
        for(NSNumber *dark in @[@NO,@YES]){
            NSDictionary *eq=mdxFormula(@"\\frac{1200}{10}\\times x^2",YES,dark.boolValue);
            assert([eq[@"image"]size].height>25);
            assert(!mdxFormula(@"\\input{file}",YES,dark.boolValue));
            NSMutableAttributedString *code=[[[NSMutableAttributedString alloc]initWithString:@"def price(): return '金额'"]autorelease];
            mdxColorCode(code,@"python",dark.boolValue);
            assert([code attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL]);
        }
        puts("Bundled math and syntax colors passed");
    }
    puts("Markdown, literal text, inert links, narrow tables and unfinished fences passed");
} }
