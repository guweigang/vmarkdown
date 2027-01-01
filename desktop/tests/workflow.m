#import <Cocoa/Cocoa.h>
static void workflow_preferences(void){
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{@"MDXLocalModelName":@"workbuddy-ai/deepseek-v4.1-flash",@"MDXChatModelEnabled":@YES,@"MDXLocalModelPort":@3425,@"DesktopLanguage":@"chinese"} forName:NSArgumentDomain];
}
static void workflow_capture(void *handle,const char *name){
    NSView *v=((NSWindow*)handle).contentView;
    [v layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep=[v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    if(![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[@(name) stringByAppendingPathExtension:@"png"] atomically:YES])abort();
}
static NSButton *workflow_find(NSView *v,NSString *key){
    if([v isKindOfClass:NSButton.class]&&([v.identifier hasPrefix:key]||[[(NSButton*)v title] isEqual:key]))return (NSButton*)v;
    for(NSView *sub in v.subviews){
        NSButton *b=workflow_find(sub,key);
        if(b)return b;
    }
    return nil;
}
static void workflow_modal(int mode,BOOL final){
    NSTimer *t=[NSTimer timerWithTimeInterval:.35 repeats:NO block:^(NSTimer *timer){
        NSWindow *w=NSApp.modalWindow;
        NSString *key=final?(mode==2?@"确认应用":@"取消"):(mode?@"预览差异":@"取消");
        NSButton *b=workflow_find(w.contentView,key);
        if(!b)abort();
        if(!final&&mode==1){
            int count=0;
            NSMutableArray *queue=[NSMutableArray arrayWithObject:w.contentView];
            while(queue.count){
                NSView *v=[[[queue lastObject] retain] autorelease];[queue removeLastObject];
                [queue addObjectsFromArray:v.subviews];
                if([v isKindOfClass:NSButton.class]&&[(NSButton*)v state]==1&&[v.toolTip length]){
                    NSLog(@"change %@",v.toolTip);
                    if(![v.toolTip containsString:@"C1"]){[(NSButton*)v performClick:nil]; count++;}
                }
            }
            if(count!=2)abort();
        }
        workflow_capture(w,[[NSString stringWithFormat:@"modal-%d-%d",mode,final] UTF8String]);
        if(!final&&mode)workflow_modal(mode,YES);
        [b performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:t forMode:NSModalPanelRunLoopMode];
}
static void workflow_press(void *handle,const char *key){
    NSButton *b=workflow_find(((NSWindow*)handle).contentView,@(key));
    if(!b.enabled){workflow_capture(handle,"missing");NSLog(@"missing %s",key);abort();}
    [b scrollRectToVisible:b.bounds];
    NSLog(@"press %@",b.identifier);
    [b performClick:nil];
}
