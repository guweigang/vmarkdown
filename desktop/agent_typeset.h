#pragma once
#import <JavaScriptCore/JavaScriptCore.h>

// Only trusted, bundled scripts are evaluated. Document text is passed by value.
static JSContext *mdxScriptContext(NSArray *files) {
    JSContext *ctx=[JSContext new];
    for(NSString *file in files){
        NSString *path=[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:file];
        NSString *src=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        if(!src){[ctx release];return nil;}
        [ctx evaluateScript:src];
        if(ctx.exception){[ctx release];return nil;}
    }
    return ctx;
}
static BOOL mdxNight(NSView *v){
    return [[v.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
}
static NSDictionary *mdxFormula(NSString *tex,BOOL display,BOOL dark) {
    static JSContext *ctx;
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        ctx=mdxScriptContext(@[@"math.js"]);
        cache=[NSCache new];cache.countLimit=96;
    });
    if(!ctx)return nil;
    NSArray *key=@[tex,@(display),@(dark)];
    NSDictionary *entry=[cache objectForKey:key];
    if(entry)return entry;
    JSValue *result=[ctx[@"mdxTypeset"] callWithArguments:key];
    if(!result.isObject)return nil;
    NSDictionary *obj=result.toDictionary;
    NSImage *image=[[[NSImage alloc]initWithData:[obj[@"xml"] dataUsingEncoding:NSUTF8StringEncoding]]autorelease];
    if(!image)return nil;
    image.accessibilityDescription=tex;
    entry=@{@"image":image,@"depth":obj[@"descent"]};
    [cache setObject:entry forKey:key];return entry;
}
static CGFloat mdxEquation(NSView *v,NSString *tex,CGFloat x,CGFloat y,CGFloat w){
    NSImage *image=mdxFormula(tex,YES,mdxNight(v))[@"image"];
    if(!image)return 0;
    CGFloat h=image.size.height+14;
    NSScrollView *sc=MDXAuto(NSScrollView);
    sc.drawsBackground=NO;sc.scrollerStyle=NSScrollerStyleOverlay;
    sc.hasHorizontalScroller=image.size.width+10>w;
    sc.frame=MDXRect(x,y,w,h+5);
    NSImageView *iv=MDXAuto(NSImageView);iv.image=image;iv.toolTip=tex;
    iv.frame=MDXRect(0,0,MAX(w,image.size.width+10),h);
    sc.documentView=iv;[v addSubview:sc];return h+5;
}
static void mdxColorCode(NSMutableAttributedString *text,NSString *language,BOOL dark){
    if(!text.length||!language.length)return;
    static JSContext *ctx;
    static dispatch_once_t once;
    dispatch_once(&once,^{ctx=mdxScriptContext(@[@"highlight/highlight.min.js",@"highlight/tokens.js"]);});
    if(!ctx)return;
    NSString *json=[ctx[@"vmdHighlight"] callWithArguments:@[text.string,language.lowercaseString]].toString;
    if(![json hasPrefix:@"["])return;
    NSArray *tokens=[NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:4] options:0 error:nil];
    NSArray *groups=@[@[@"keyword",@"literal",@"meta",@"operator",@"selector-tag"],
        @[@"string",@"regexp",@"attr",@"symbol"],@[@"title",@"built_in",@"type",@"name"],
        @[@"number",@"variable",@"attribute"],@[@"comment",@"quote"]];
    int light[]={0x942292,0x12653d,0x1256a7,0xa34510,0x626979};
    int night[]={0xe09bfc,0x9cdda9,0x86c4ff,0xffbe83,0xa1acba};
    for(NSDictionary *t in tokens){
        NSUInteger a=[t[@"start"]unsignedIntegerValue],b=[t[@"end"]unsignedIntegerValue];
        if(a>=b||b>text.length)continue;
        for(NSUInteger i=0;i<groups.count;i++)if([groups[i]containsObject:t[@"scope"]]){
            int c=dark?night[i]:light[i];
            NSColor *color=[NSColor colorWithSRGBRed:(c>>16)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:1];
            [text addAttribute:NSForegroundColorAttributeName value:color range:NSMakeRange(a,b-a)];break;
        }
    }
}
