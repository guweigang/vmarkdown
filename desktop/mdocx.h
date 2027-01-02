#pragma once
#import <AppKit/AppKit.h>

static const char *mdx_native_save(const char *name,const char *data,int carried,int reviews,int images,bool share,bool zh,const char *title){
    NSArray *names=[NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSSavePanel *p=NSSavePanel.savePanel;
    p.title=@(title);
    p.message=share?(zh?@"审阅副本只保存到所选位置，不会上传。":@"This review copy is saved locally and will not be uploaded."):
        (zh?@"创建独立副本，保留原稿。":@"Create a separate copy and keep the original.");
    p.nameFieldStringValue=@(name);
    p.canCreateDirectories=YES;
    NSView *accessory=[[[NSView alloc]initWithFrame:NSMakeRect(0,0,424,188)]autorelease];
    NSTextField *head=[NSTextField labelWithString:[NSString stringWithFormat:(zh?@"包含正文、排版、样式、%d 处图片引用及 %d 条审阅记录":@"Text, layout, styles, %d image references, %d review entries"),images,reviews]];
    head.frame=NSMakeRect(10,162,404,22);
    [accessory addSubview:head];
    NSTextField *label=[NSTextField labelWithString:(zh?@"仅包含勾选的宏，打开文稿时不会自动执行。":@"Selected macros are included but won’t run on open.")];
    label.frame=NSMakeRect(10,135,404,22);
    label.textColor=NSColor.secondaryLabelColor;
    [accessory addSubview:label];
    NSScrollView *sc=[[[NSScrollView alloc]initWithFrame:NSMakeRect(9,8,406,123)]autorelease];
    sc.hasVerticalScroller=YES;sc.borderType=NSBezelBorder;
    CGFloat height=MAX(122,27*names.count+8);
    NSView *list=[[[NSView alloc]initWithFrame:NSMakeRect(0,0,380,height)]autorelease];
    NSMutableArray *buttons=[NSMutableArray array];
    for(NSInteger i=0;i<names.count;i++){
        NSButton *b=[NSButton checkboxWithTitle:names[i] target:nil action:nil];
        b.state=i<carried?NSControlStateValueOn:NSControlStateValueOff;
        b.frame=NSMakeRect(9,height-29-27*i,362,24);
        [buttons addObject:b];[list addSubview:b];
    }
    sc.documentView=list;[list scrollPoint:NSMakePoint(0,height-122)];
    [accessory addSubview:sc];p.accessoryView=accessory;
#ifdef MDX_FORMAT_TEST
    if(getenv("MDX_TEST_NATIVE"))return getenv("MDX_TEST_NATIVE");
#endif
    if([p runModal]!=NSModalResponseOK)return NULL;
    NSMutableArray *chosen=[NSMutableArray array];
    for(NSInteger i=0;i<buttons.count;i++)if([buttons[i] state]==NSControlStateValueOn)[chosen addObject:@(i)];
    NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"path":p.URL.path,@"indices":chosen} options:0 error:nil];
    return [[[NSString alloc]initWithData:json encoding:NSUTF8StringEncoding]autorelease].UTF8String;
}

// Finder supplies document URLs on cold launch as well as to a running app.
@interface MDXDocumentEvents : NSObject
@property(nonatomic,assign) void (*deliver)(const char *);
@end
@implementation MDXDocumentEvents
- (void)openDocuments:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    NSAppleEventDescriptor *list=[event paramDescriptorForKeyword:keyDirectObject];
    for(NSInteger i=1;i<=list.numberOfItems;i++){
        NSURL *url=[list descriptorAtIndex:i].fileURLValue;
        if(!url.isFileURL || ![@[@"md",@"mdx",@"mdocx",@"markdown",@"mdown",@"mkd"] containsObject:url.pathExtension.lowercaseString])continue;
        dispatch_async(dispatch_get_main_queue(), ^{self.deliver(url.path.UTF8String);});
    }
}
@end
static void mdx_watch_native_files(void (*deliver)(const char *)){
    static MDXDocumentEvents *events;
    events=[MDXDocumentEvents new];events.deliver=deliver;
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *note){
        [NSAppleEventManager.sharedAppleEventManager setEventHandler:events andSelector:@selector(openDocuments:reply:) forEventClass:kCoreEventClass andEventID:kAEOpenDocuments];
    }];
}

static bool mdx_hint_disabled(void){return [NSUserDefaults.standardUserDefaults boolForKey:@"MDXHideConversionHint"];}
static void mdx_hide_hint(void){[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"MDXHideConversionHint"];}
static const char *mdx_export_result(NSString *path, NSPopUpButton *format, NSButton *changes, bool pending){
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"path":path,@"mode":@(format.indexOfSelectedItem),@"proposed":[NSNumber numberWithBool:(pending && changes.state==NSControlStateValueOn)]} options:0 error:nil];
 return [[[NSString alloc]initWithData:json encoding:NSUTF8StringEncoding]autorelease].UTF8String;
}

static const char *mdx_export_choice(const char *name,const char *info,bool pending,bool zh){
 NSAlert *alert=[[[NSAlert alloc] init] autorelease];
 alert.messageText=zh?@"导出 Markdown 副本":@"Export Markdown Copy";
 alert.informativeText=@(info);
 NSView *options=[[[NSView alloc]initWithFrame:NSMakeRect(0,0,365,pending?70:32)]autorelease];
 NSPopUpButton *format=[[[NSPopUpButton alloc]initWithFrame:NSMakeRect(0,pending?38:0,360,30) pullsDown:NO]autorelease];
 [format addItemsWithTitles:zh?@[@"标准 Markdown (.md)",@"增强 Markdown (.md)",@"标准 Markdown 与图片 (.zip)"]:@[@"Standard Markdown (.md)",@"Enhanced Markdown (.md)",@"Standard Markdown with images (.zip)"]];
 [options addSubview:format];
 NSButton *changes=[NSButton checkboxWithTitle:zh?@"在副本中应用待处理修订（默认保留原文）":@"Apply pending changes to the copy only" target:nil action:nil];
 if(pending){changes.frame=NSMakeRect(0,0,360,30);[options addSubview:changes];}
 alert.accessoryView=options;
 [alert addButtonWithTitle:zh?@"继续…":@"Continue…"];
 [alert addButtonWithTitle:zh?@"取消":@"Cancel"];
#ifdef MDX_FORMAT_TEST
 if(getenv("MDX_TEST_EXPORT")){
    NSDictionary *answer=[NSJSONSerialization JSONObjectWithData:[@(getenv("MDX_TEST_EXPORT")) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    [format selectItemAtIndex:[answer[@"mode"] integerValue]];
    changes.state=[answer[@"proposed"] boolValue]?NSControlStateValueOn:NSControlStateValueOff;
    return mdx_export_result(answer[@"path"],format,changes,pending);
 }
#endif
 if(alert.runModal!=NSAlertFirstButtonReturn)return NULL;
 NSSavePanel *p=NSSavePanel.savePanel;
 p.title=alert.messageText;
 p.nameFieldStringValue=[[@(name) stringByAppendingString:zh?@"-副本":@"-copy"] stringByAppendingPathExtension:format.indexOfSelectedItem==2?@"zip":@"md"];
 if(p.runModal!=NSModalResponseOK)return NULL;
 return mdx_export_result(p.URL.path,format,changes,pending);
}

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
static void mdx_default_editor(bool mdx, bool zh) {
    NSString *ext = mdx ? @"mdx" : @"md";
    UTType *type = [UTType typeWithFilenameExtension:ext];
    if (!type || type.dynamic || ![type conformsToType:UTTypePlainText] || [type isEqual:UTTypePlainText]) {
        NSAlert *warning = [[[NSAlert alloc] init] autorelease];
        warning.messageText = zh ? @"请先将 MarkDocX 安装到应用程序，并检查文件类型。" : @"Install MarkDocX in Applications and check the file type.";
        [warning runModal];
        return;
    }
    [NSWorkspace.sharedWorkspace setDefaultApplicationAtURL:NSBundle.mainBundle.bundleURL toOpenContentType:type completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSAlert *notice = [[[NSAlert alloc] init] autorelease];
            notice.messageText = error ? error.localizedDescription : [NSString stringWithFormat:(zh ? @".%@ 将默认使用 MarkDocX 打开" : @"Open .%@ files with MarkDocX by default"), ext];
            [notice runModal];
        });
    }];
}
