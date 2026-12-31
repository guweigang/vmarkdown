#pragma once
// Model editing is a transaction. No changes to the shared workbench until Save.
@interface MDXModels:NSObject <NSWindowDelegate,NSTextFieldDelegate,NSURLSessionTaskDelegate>{
    NSPanel *panel;
    NSMutableArray *items;
    NSInteger selected;
    BOOL zh;
    MDXSurface *list,*details;
    NSTextField *alias,*name,*port,*status;
    NSURLSession *session;
    NSUInteger generation;
}
- (void)run:(BOOL)chinese;
@end

@implementation MDXModels
- (void)URLSession:(NSURLSession*)s task:(NSURLSessionTask*)t willPerformHTTPRedirection:(NSHTTPURLResponse*)r newRequest:(NSURLRequest*)q completionHandler:(void (^)(NSURLRequest*))reply {reply(nil);}
- (BOOL)windowShouldClose:(NSWindow*)w {[NSApp stopModal];return NO;}
- (void)cancel:(id)sender {[NSApp stopModal];}
- (NSTextField*)field:(NSString*)title value:(NSString*)value y:(CGFloat)y width:(CGFloat)w {
    mdxLabel(details,title,MDXRect(28,y,w,20),12,NSFontWeightMedium,MDXMuted);
    MDXSurface *box=mdxBox(details,MDXRect(28,y+24,w,34),8,NSColor.textBackgroundColor,NSColor.separatorColor);
    NSTextField *f=[NSTextField textFieldWithString:value?:@""];
    f.bordered=NO;f.drawsBackground=NO;f.font=[NSFont systemFontOfSize:13];
    f.frame=MDXRect(8,8,w-16,21);f.delegate=self;f.focusRingType=NSFocusRingTypeNone;
    f.accessibilityLabel=title;
    [box addSubview:f];return f;
}
- (void)controlTextDidChange:(NSNotification*)n {
    generation++;status.stringValue=@"";
    name.toolTip=name.stringValue;
}
- (void)controlTextDidBeginEditing:(NSNotification*)n {
    MDXSurface *box=(MDXSurface*)[n.object superview];box.line=MDXBlue;box.needsDisplay=YES;
}
- (void)controlTextDidEndEditing:(NSNotification*)n {
    MDXSurface *box=(MDXSurface*)[n.object superview];box.line=NSColor.separatorColor;box.needsDisplay=YES;
}
- (BOOL)commitFields {
    if(selected<0)return YES;
    NSString *model=[name.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *label=[alias.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *number=port.stringValue;
    NSString *msg=nil;
    if(!model.length||model.length>100)msg=zh?@"请填写模型 ID，最多 100 字符":@"Enter a model ID (1–100 characters)";
    else if(![number isEqual:@(number.integerValue).stringValue]||number.integerValue<1024||number.integerValue>65535)msg=zh?@"端口范围为 1024–65535":@"Use a port from 1024 to 65535";
    else if(label.length>40)msg=zh?@"显示名称最多 40 字符":@"Name is limited to 40 characters";
    for(NSInteger i=0;i<items.count;i++) if(i!=selected && [items[i][@"name"]isEqual:model] && [items[i][@"port"]isEqual:number])msg=zh?@"该模型和端口已存在":@"This model and port already exist";
    if(msg){status.textColor=NSColor.systemRedColor;status.stringValue=msg;return NO;}
    items[selected]=@{@"name":model,@"alias":label,@"port":number};
    return YES;
}
- (void)test:(id)sender {
    if(![self commitFields])return;
    NSDictionary *p=items[selected];NSUInteger token=++generation;
    status.stringValue=zh?@"正在获取模型列表…":@"Checking models…";status.textColor=MDXMuted;
    NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%@/v1/models",p[@"port"]]];
    NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8];
    NSString *gatewayToken = NSProcessInfo.processInfo.environment[@"MARKDOCX_MAGPIE_TOKEN"];
    if(mdxGateway(p) && gatewayToken.length && [gatewayToken rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location==NSNotFound)
        [r setValue:[@"Bearer " stringByAppendingString:gatewayToken] forHTTPHeaderField:@"Authorization"];
    [[session dataTaskWithRequest:r completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        NSInteger code=[(NSHTTPURLResponse*)response statusCode];
        id root=(data.length&&data.length<8388608)?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
        BOOL found=NO;
        if([root isKindOfClass:NSDictionary.class] && [root[@"data"] isKindOfClass:NSArray.class])
            for(id m in root[@"data"])if([m isKindOfClass:NSDictionary.class]&&[m[@"id"] isEqual:p[@"name"]])found=YES;
        dispatch_async(dispatch_get_main_queue(),^{
            if(token!=self->generation)return;
            BOOL ok=!error && code==200 && found;
            self->status.textColor=ok?NSColor.systemGreenColor:NSColor.systemOrangeColor;
            self->status.stringValue=ok?(self->zh?@"已连接，模型可用":@"Connected · Model listed"):
                (code==200?(self->zh?@"已连接，列表未找到此模型":@"Connected · Model not listed"):(self->zh?@"连接失败，请检查端口和服务":@"Check the service and port"));
        });
    }]resume];
}
- (void)save:(id)sender {
    if(![self commitFields])return;
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    [d setObject:items forKey:@"MDXModelProfiles"];[d setBool:YES forKey:@"MDXOfferedMagpie"];
    mdxChoose(selected>=0?items[selected]:nil);
    [NSApp stopModal];
}
- (void)choose:(NSButton*)b {
    if(b.tag==selected)return;
    if(![self commitFields])return;
    selected=b.tag;[self render];
}
- (void)add:(id)sender {
    if(![self commitFields])return;
    selected=items.count;
    [items addObject:@{@"name":@"",@"port":@"8080"}];
    [self render];[panel makeFirstResponder:name];
}
- (void)remove:(id)sender {
    if(selected<0)return;
    [items removeObjectAtIndex:selected];selected=-1;[self render];
}
- (void)render {
    generation++;[panel makeFirstResponder:nil];
    [list setSubviews:@[]];[details setSubviews:@[]];
    CGFloat y=8;
    for(NSInteger i=-1;i<(NSInteger)items.count;i++) {
        NSDictionary *p=i<0?nil:items[i];BOOL mag=mdxGateway(p),active=i==selected;
        NSString *label=i<0?(zh?@"离线模式":@"Offline"):mdxPretty(p);
        if(!label.length)label=zh?@"新模型":@"New model";
        MDXSurface *row=mdxBox(list,MDXRect(10,y,198,56),10,active?mdxTint(.13):nil,nil);
        mdxIcon(row,i<0?@"bolt.slash":mag?@"cloud":@"server.rack",MDXRect(9,15,24,24),16,active?MDXBlue:MDXMuted);
        mdxLabel(row,label,MDXRect(40,8,151,20),13,NSFontWeightSemibold,active?MDXBlue:MDXText).toolTip=label;
        mdxLabel(row,i<0?(zh?@"仅使用文档工具":@"Document tools only"):mag?@"Magpie · OpenCode":[@"127.0.0.1:" stringByAppendingString:p[@"port"]],MDXRect(40,30,150,17),11,0,MDXMuted);
        MDXAction *hit=mdxButton(row,self,@selector(choose:),@"select",@"",nil,row.bounds,nil,MDXText);
        hit.tag=i;hit.accessibilityLabel=label;y+=59;
    }
    [list setFrameSize:NSMakeSize(218,y+8)];
    if(selected>=0)[list scrollRectToVisible:MDXRect(0,8+59*(selected+1),218,56)];
    if(selected<0){
        mdxIcon(details,@"bolt.slash",MDXRect(26,36,36,36),26,MDXBlue);
        mdxLabel(details,zh?@"离线模式":@"Offline",MDXRect(27,84,393,32),21,NSFontWeightSemibold,MDXText);
        mdxParagraph(details,zh?@"可查看文档大纲、表格和审阅记录，也能运行采购核查。内容保留在本机。选择左侧模型可使用生成式问答、改写和校对。":@"Explore headings, tables and reviews and run purchase checks locally. Select a model for chat, rewriting and proofreading.",26,134,365,14,MDXMuted);
        return;
    }
    NSDictionary *p=items[selected];
    mdxLabel(details,zh?@"模型配置":@"Model configuration",MDXRect(26,22,320,29),20,NSFontWeightSemibold,MDXText);
    MDXAction *del=mdxButton(details,self,@selector(remove:),@"delete",nil,@"trash",MDXRect(392,20,30,30),nil,MDXMuted);
    del.toolTip=del.accessibilityLabel=zh?@"删除此配置":@"Remove profile";
    alias=[self field:zh?@"显示名称":@"Display name" value:p[@"alias"] y:69 width:393];
    alias.placeholderString=mdxPretty(p).length?mdxPretty(p):(zh?@"例如，写作助手":@"Writing assistant");
    name=[self field:zh?@"模型 ID":@"Model ID" value:p[@"name"] y:143 width:393];
    name.placeholderString=zh?@"服务提供的模型标识":@"Provider model ID";name.toolTip=name.stringValue;
    port=[self field:zh?@"服务地址":@"Endpoint" value:p[@"port"] y:217 width:393];
    NSView *box=port.superview;port.frame=MDXRect(119,8,49,21);
    mdxLabel(box,@"http://127.0.0.1:",MDXRect(10,8,109,21),13,0,MDXMuted);
    mdxLabel(box,@"/v1/chat/completions",MDXRect(169,8,216,21),13,0,MDXMuted);
    mdxButton(details,self,@selector(test:),@"test",zh?@"测试连接":@"Test connection",nil,MDXRect(28,292,117,30),mdxShade(.06),MDXText);
    status=mdxLabel(details,@"",MDXRect(156,299,267,21),12,0,MDXMuted);
    MDXSurface *hint=mdxBox(details,MDXRect(28,343,393,72),10,mdxShade(.04),nil);
    mdxIcon(hint,@"hand.raised",MDXRect(11,12,22,24),15,MDXMuted);
    mdxParagraph(hint,zh?@"服务会收到问题和相关文档片段。Magpie 会转发至外部模型。测试连接仅查询模型列表。":@"Requests may include relevant excerpts. Magpie forwards them externally. Testing only lists models.",39,11,339,12,MDXMuted);
}
- (void)run:(BOOL)chinese {
    zh=chinese;items=[NSMutableArray arrayWithArray:mdxProfiles()];
    selected=mdx_agent_enabled()?mdxActive(items):-1;
    if(selected==NSNotFound)selected=-1;
    session=[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration delegate:self delegateQueue:nil];
    panel=[[NSPanel alloc]initWithContentRect:MDXRect(0,0,668,490) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    panel.releasedWhenClosed=NO;panel.delegate=self;
    panel.title=zh?@"模型设置":@"Model settings";panel.appearance=NSApp.mainWindow.effectiveAppearance;
    MDXSurface *body=MDXAuto(MDXSurface);panel.contentView=body;
    mdxBox(body,MDXRect(0,0,219,490),0,mdxShade(.035),nil);
    mdxBox(body,MDXRect(219,0,1,490),0,NSColor.separatorColor,nil);
    mdxLabel(body,zh?@"选择模型":@"Select a model",MDXRect(20,20,179,20),12,NSFontWeightSemibold,MDXMuted);
    NSScrollView *scroll=MDXAuto(NSScrollView);scroll.frame=MDXRect(0,42,219,381);scroll.drawsBackground=NO;scroll.hasVerticalScroller=YES;scroll.scrollerStyle=NSScrollerStyleOverlay;scroll.autohidesScrollers=YES;
    list=MDXAuto(MDXSurface);scroll.documentView=list;[body addSubview:scroll];
    details=mdxBox(body,MDXRect(220,0,448,429),0,nil,nil);
    mdxBox(body,MDXRect(0,428,668,1),0,NSColor.separatorColor,nil);
    mdxButton(body,self,@selector(add:),@"add",zh?@"＋ 添加模型":@"＋ Add model",nil,MDXRect(12,443,115,32),nil,MDXBlue);
    NSButton *cancel=[NSButton buttonWithTitle:zh?@"取消":@"Cancel" target:self action:@selector(cancel:)];
    cancel.frame=MDXRect(433,442,93,34);cancel.keyEquivalent=@"\e";[body addSubview:cancel];
    NSButton *save=[NSButton buttonWithTitle:zh?@"保存并使用":@"Save & use" target:self action:@selector(save:)];
    save.frame=MDXRect(536,442,117,34);save.keyEquivalent=@"\r";[body addSubview:save];
    [self render];[panel center];[NSApp runModalForWindow:panel];generation++;[session invalidateAndCancel];
    [panel orderOut:nil];panel.delegate=nil;[panel release];
}
@end
static void mdx_agent_settings(bool zh) {
    MDXModels *controller=[MDXModels new];[controller run:zh];[controller release];
}
