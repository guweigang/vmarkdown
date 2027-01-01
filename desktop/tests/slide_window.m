// Offscreen AppKit smoke test. No activation, event taps or synthetic input.
#import "../presentation_darwin.h"
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc!=3) return 1;
        [NSApplication sharedApplication];
        NSString *image=[[NSData dataWithContentsOfFile:@(argv[1])] base64EncodedStringWithOptions:0];
        if(!image) return 2;
        NSArray *deck=@[
            @[@{@"kind":@"h1",@"text":@"采购评估报告"}],
            @[@{@"kind":@"h2",@"text":@"供应商报价"},@{@"kind":@"table",@"rows":@[@[@"项目",@"数量",@"金额"],@[@"包装耗材",@"10",@"1200"]]},
              @{@"kind":@"img",@"text":@"sample"},@{@"kind":@"blockquote",@"text":@"‼ 采购风险\n报价超出预算，请复核供应商报价。"}],
            @[@{@"kind":@"h2",@"text":@"供应商报价"}]
        ];
        const char *json=[NSString stringWithFormat:@"{\"sample\":\"%@\"}",image].UTF8String;
        for (NSNumber *width in @[@1024,@720]) {
            NSRect rect=NSMakeRect(0,0,width.intValue,640);
            MDXSlideWindow *w=mdx_build_show(deck,json,width.intValue==1024,rect,nil,nil);
            [w back:nil];
            if (w.isVisible || w->previous.enabled || !w->next.enabled || w->counter.numberOfItems!=3) return 3;
            [w->counter selectItemAtIndex:2];[w jump:w->counter];[w advance:nil];
            if(w->index!=2 || !w->previous.enabled || w->next.enabled) return 4;
            [w back:nil];
            if(w->counter.indexOfSelectedItem!=1 || ![w->body.string containsString:@"1200"]
                || NSIntersectsRect(w->counter.frame,w->previous.frame)) return 5;
            NSView *v=w.contentView;
            [v layoutSubtreeIfNeeded];
            NSBitmapImageRep *rep=[v bitmapImageRepForCachingDisplayInRect:v.bounds];
            [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
            NSString *dest=[NSString stringWithFormat:@"%@/slide-%@.png",@(argv[2]),width];
            if (![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:dest atomically:YES]) return 6;
            [w close];[w release];
        }
    }
    return 0;
}
