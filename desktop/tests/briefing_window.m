// Consume only the real VJSX test's audience, render, and presenter projections.
#import "../presentation_darwin.h"
static id readJSON(NSString *dir,NSString *name) {
    NSData *data=[NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:name]];
    return data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
}
static BOOL capture(NSView *v, NSString *path) {
    [v layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep=[v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    return [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}
int main(int argc,char **argv) {
    @autoreleasepool {
        if(argc!=3)return 1;
        [NSApplication sharedApplication];
        NSString *dir=@(argv[2]);
        NSArray *deck=readJSON(dir,@"audience.json"),*notes=readJSON(dir,@"notes.json");
        if(deck.count!=4 || notes.count!=4)return 2;
        NSString *image=[[NSData dataWithContentsOfFile:@(argv[1])] base64EncodedStringWithOptions:0];
        if(!image)return 3;
        const char *json=[NSString stringWithFormat:@"{\"sample\":\"%@\"}",image].UTF8String;
        if (mdx_series(@[@[@"A",@"B"],@[@"A",@"-1"]]) || mdx_series(@[@[@"A",@"B"],@[@"A",@"1a"]]))return 4;
        for(NSString *theme in @[@"midnight",@"paper"]) for(NSNumber *width in @[@1200,@720]) {
            NSDictionary *spec=readJSON(dir,[theme stringByAppendingString:@".json"]);
            if(![spec[@"theme"] isEqual:theme])return 5;
            MDXSlideWindow *w=mdx_build_show(deck,json,width.intValue>800,NSMakeRect(0,0,width.intValue,760),spec,notes);
            MDXPresenter *p=w->speaker;
            p->start-=65;
            [p toggleClock:nil];
            if (!p->paused || ![p->elapsed.stringValue hasPrefix:@"00:01:"])return 6;
            for(int i=0;i<4;i++){
                if(w->index!=i || w->counter.indexOfSelectedItem!=i || w.visible || p.visible ||
                    NSIntersectsRect(w->counter.frame,w->previous.frame))return 7;
                if(i==1) {
                    if(![p->notesView.string containsString:@"最低报价"] || [w->body.string containsString:@"最低报价"])return 8;
                    if(!capture(p.contentView,[NSString stringWithFormat:@"%@/speaker-%@.png",dir,width]))return 9;
                }
                if(i==2 && (w->figure.hidden!=(width.intValue<820) || ![w->body.string containsString:@"交期提醒"]))return 10;
                if(!capture(w.contentView,[NSString stringWithFormat:@"%@/%@-%@-%d.png",dir,theme,width,i]))return 11;
                [w advance:nil];
            }
            if(!p->paused || [p duration]<65 || w->index!=3)return 12;
            [p resetClock:nil];if([p duration]!=0)return 13;
            [p toggleClock:nil];if(p->paused)return 14;
            [w->counter selectItemAtIndex:0];[w jump:w->counter];
            if(w->index || ![p->notesView.string containsString:@"开场"])return 15;
            [w close];[w release];
        }
    }
    return 0;
}
