#pragma once
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ImageIO/ImageIO.h>

static NSPopover *mdx_account_popover;
static NSUInteger mdx_profile_request;
static BOOL mdx_cache_profile(NSDictionary *data);
static void mdx_update_profile_views(void);
static void (*mdx_manage_links)(void);
static void mdx_account_refresh(void) {
    if(mdx_account_update)mdx_account_update();
}
static void mdx_identity_changed(NSWindow *keep) {
    mdx_account_epoch++;
    mdx_review_generation++;
    [mdx_sources removeAllObjects];
    [mdx_inflight removeAllObjects];
    [mdx_account_popover close];
    for(NSWindow *w in NSApp.windows)
        if(w!=keep && [w isKindOfClass:MDXShareWindow.class]) [w close];
    mdx_account_refresh();
}
static void mdx_check_account(void) {
    if(!mdx_device)return;
    NSUInteger epoch=mdx_account_epoch, request=++mdx_profile_request;
    mdx_review_api(@{@"op":@"status"},^(NSInteger status,NSMutableDictionary *data){
        if(epoch!=mdx_account_epoch || request!=mdx_profile_request)return;
        if(status==403){
            if(!mdx_change_device(nil,nil,nil)){
                mdx_account_locked=YES;
                [mdx_device release];mdx_device=nil;
                mdx_set_identity(nil);
                mdx_identity_changed(nil);
            }
            return;
        }
        mdx_account_offline=status!=200||!mdx_valid_identity(data[@"account"]);
        if(!mdx_account_offline && ![mdx_identity isEqual:data[@"account"]]){
            mdx_set_identity(data[@"account"]);
            mdx_cache_profile(data);
            mdx_identity_changed(nil);
        }else if(!mdx_account_offline && mdx_cache_profile(data)){
            mdx_update_profile_views();
        }else mdx_account_refresh();
    });
}
static void mdx_load_account(void) {
    mdx_account_ready=NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        @autoreleasepool {
            NSString *key=nil;
            OSStatus status=mdx_read_key(&key);
            NSString *old=mdx_share_read(@"Share.device");
            if(status==errSecItemNotFound && mdx_share_hex(old)){
                if(mdx_store_key(old)){key=old;status=errSecSuccess;}
                else status=errSecAuthFailed;
            }
            // A previous run may have been interrupted after Keychain commit.
            BOOL locked=(status!=errSecSuccess && status!=errSecItemNotFound);
            if(!locked && old && !mdx_remove_old_device())locked=YES;
            dispatch_async(dispatch_get_main_queue(),^{
                if(old || key)[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"MDX.PairedBefore"];
                mdx_account_ready=YES;mdx_account_locked=locked;
                if(!locked && key){
                    mdx_device=[key copy];
                    NSString *last=[NSUserDefaults.standardUserDefaults stringForKey:@"MDX.LastAccount"];
                    if(mdx_valid_identity(last))mdx_identity=[last copy];
                    mdx_check_account();
                }
                mdx_account_refresh();
            });
        }
    });
}
static void mdx_start_account(void (*refresh)(void),void (*manage)(void)){
    mdx_account_update=refresh;mdx_manage_links=manage;
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidBecomeActiveNotification object:NSApp queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
        if(mdx_account_ready && mdx_device)mdx_check_account();
    }];
    mdx_load_account();
}
static void mdx_account_warning(NSString *text){
    NSAlert *alert=[[[NSAlert alloc]init]autorelease];
    alert.messageText=text;
    [alert runModal];
}
static void mdx_sign_out(BOOL zh) {
    if(!mdx_device)return;
    NSString *token=[[mdx_device copy]autorelease];
    if(!mdx_change_device(nil,nil,nil)){
        mdx_account_warning(zh?@"无法从钥匙串移除登录信息，请重试。":@"Unable to remove the sign-in from Keychain. Try again.");
        return;
    }
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://share.markdocx.app/api"] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    req.HTTPMethod=@"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"mac" forHTTPHeaderField:@"X-MarkDocX"];
    [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    req.HTTPBody=[@"{\"op\":\"logout\"}" dataUsingEncoding:NSUTF8StringEncoding];
    [[mdx_review_session dataTaskWithRequest:req completionHandler:^(NSData *d,NSURLResponse *r,NSError *e){
        if(e || [(NSHTTPURLResponse *)r statusCode]!=200)
            mdx_account_warning(zh?@"已退出这台 Mac，未能确认服务器撤销。浏览器登录不受影响。":@"Signed out locally. Server revocation was not confirmed. Browser sign-in is unchanged.");
    }]resume];
}

// Decode a bounded thumbnail, discard metadata and keep only the circular PNG.
static NSImage *mdx_account_thumbnail(NSURL *url){
    CGImageSourceRef source=CGImageSourceCreateWithURL((CFURLRef)url,NULL);
    if(!source)return nil;
    NSDictionary *options=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@384};
    CGImageRef thumb=CGImageSourceCreateThumbnailAtIndex(source,0,(CFDictionaryRef)options);
    CFRelease(source);
    if(!thumb)return nil;
    NSImage *image=[[[NSImage alloc]initWithCGImage:thumb size:NSZeroSize]autorelease];
    CGImageRelease(thumb);
    return image;
}
static NSData *mdx_photo_data(NSImage *image,BOOL circle){
    NSBitmapImageRep *rep=[[[NSBitmapImageRep alloc]initWithBitmapDataPlanes:NULL pixelsWide:160 pixelsHigh:160 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0]autorelease];
    if(!rep)return nil;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    NSRect square=NSMakeRect(0,0,160,160);
    if(circle)[[NSBezierPath bezierPathWithOvalInRect:square]addClip];
    NSSize size=image.size;
    CGFloat side=MIN(size.width,size.height);
    [image drawInRect:square fromRect:NSMakeRect((size.width-side)/2,(size.height-side)/2,side,side)
        operation:NSCompositingOperationCopy fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    if(circle)return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [rep representationUsingType:NSBitmapImageFileTypeJPEG properties:@{NSImageCompressionFactor:@0.82}];
}
static NSData *mdx_avatar_png(NSImage *image){return mdx_photo_data(image,YES);}

// Only cache server-confirmed values. Preserve pre-sync local profiles separately.
static BOOL mdx_cache_profile(NSDictionary *data){
    NSDictionary *p=data[@"profile"];
    if(![mdx_identity isEqual:data[@"account"]]||![p isKindOfClass:NSDictionary.class]||
       !mdx_share_hex(p[@"revision"])||![p[@"nickname"] isKindOfClass:NSString.class]||
       ![p[@"username"] isKindOfClass:NSString.class]||![p[@"avatar"] isKindOfClass:NSString.class])return NO;
    NSString *uri=p[@"avatar"], *prefix=@"data:image/jpeg;base64,";
    NSDictionary *old=[NSUserDefaults.standardUserDefaults dictionaryForKey:mdx_cloud_key()];
    if([old[@"revision"] isEqual:p[@"revision"]] && (!uri.length||*mdx_avatar_path()))return NO;
    NSString *file=@"";
    if(uri.length){
        if(uri.length>48000||![uri hasPrefix:prefix])return NO;
        NSData *bytes=[[[NSData alloc]initWithBase64EncodedString:[uri substringFromIndex:prefix.length] options:0]autorelease];
        CGImageSourceRef source=bytes?CGImageSourceCreateWithData((CFDataRef)bytes,NULL):NULL;
        if(!source)return NO;
        CGImageRef thumb=CGImageSourceCreateThumbnailAtIndex(source,0,(CFDictionaryRef)@{
            (id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@256});
        CFRelease(source);
        if(!thumb)return NO;
        NSImage *image=[[[NSImage alloc]initWithCGImage:thumb size:NSZeroSize]autorelease];
        CGImageRelease(thumb);
        file=[NSString stringWithFormat:@"Avatar-%@.png",NSUUID.UUID.UUIDString];
        if(![mdx_avatar_png(image) writeToFile:[mdx_share_home() stringByAppendingPathComponent:file] atomically:YES])return NO;
    }
    [NSUserDefaults.standardUserDefaults setObject:@{@"name":p[@"nickname"],@"image":file,@"username":p[@"username"],@"avatar":uri,@"revision":p[@"revision"]} forKey:mdx_cloud_key()];
    NSString *prior=old[@"image"];
    if([prior hasPrefix:@"Avatar-"]&&[prior isEqual:prior.lastPathComponent]&&[prior.pathExtension isEqual:@"png"])
        unlink([mdx_share_home() stringByAppendingPathComponent:prior].fileSystemRepresentation);
    return YES;
}
static NSString *mdx_display_name(void){
    return [NSString stringWithUTF8String:mdx_account_name()];
}
static const char *mdx_initial(void){
    NSString *name=mdx_display_name();
    return name.length?[[[name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]] uppercaseString] UTF8String]:"";
}
@interface MDXAccountPanel : NSViewController {
    BOOL zh;
    NSUInteger epoch;
    NSImageView *photo;
    BOOL photoChanged;
}
- (instancetype)initChinese:(BOOL)chinese;
@end
@implementation MDXAccountPanel
- (BOOL)isChinese{return zh;}
- (instancetype)initChinese:(BOOL)chinese{
    if((self=[super initWithNibName:nil bundle:nil])){zh=chinese;epoch=mdx_account_epoch;}
    return self;
}
- (NSTextField *)label:(NSString *)text at:(CGFloat)y size:(CGFloat)size bold:(BOOL)bold{
    NSTextField *l=[NSTextField labelWithString:text];
    l.font=[NSFont systemFontOfSize:size weight:bold?NSFontWeightSemibold:NSFontWeightRegular];
    l.textColor=bold?NSColor.labelColor:NSColor.secondaryLabelColor;
    l.frame=NSMakeRect(14,y,252,21);l.alignment=NSTextAlignmentCenter;
    l.lineBreakMode=NSLineBreakByTruncatingTail;
    [self.view addSubview:l];return l;
}
- (void)button:(NSString*)title at:(CGFloat)y action:(SEL)action primary:(BOOL)primary{
    NSButton *b=[NSButton buttonWithTitle:title target:self action:action];
    b.frame=NSMakeRect(16,y,248,32);
    b.bezelStyle=NSBezelStyleRounded;
    if(primary){b.bezelColor=NSColor.systemBlueColor;b.keyEquivalent=@"\r";}
    [self.view addSubview:b];
}
- (void)loadView {
    BOOL signedIn=mdx_device!=nil;
    CGFloat h=signedIn?274:214;
    self.view=[[[NSView alloc]initWithFrame:NSMakeRect(0,0,280,h)]autorelease];
    NSImage *avatar=[NSImage imageWithSystemSymbolName:@"person.crop.circle" accessibilityDescription:nil];
    if(signedIn && mdx_avatar_path()[0])avatar=[[[NSImage alloc]initWithContentsOfFile:@(mdx_avatar_path())]autorelease]?:avatar;
    if(mdx_identity && !mdx_avatar_path()[0]){
        NSTextField *l=[self label:@(mdx_initial()) at:h-64 size:21 bold:YES];
        l.frame=NSMakeRect(115,h-69,50,50);l.wantsLayer=YES;
        l.layer.cornerRadius=25;l.layer.backgroundColor=NSColor.systemBlueColor.CGColor;
        l.textColor=NSColor.whiteColor;
        l.stringValue=@"";[self label:@(mdx_initial()) at:h-56 size:20 bold:YES].textColor=NSColor.whiteColor;
    }else{
        NSImageView *v=[NSImageView imageViewWithImage:avatar];
        v.imageScaling=NSImageScaleProportionallyUpOrDown;
        v.frame=NSMakeRect(115,h-69,50,50);v.contentTintColor=signedIn?nil:NSColor.secondaryLabelColor;
        [self.view addSubview:v];
    }
    [self label:mdx_profile()[@"name"]?:@"MarkDocX" at:h-99 size:16 bold:YES];
    if(signedIn){
        NSString *account=mdx_identity?:@"…";
        [self label:[NSString stringWithFormat:@"%@ · %@",mdx_account_offline?(zh?@"离线":@"Offline"):(zh?@"账号":@"Account"),account] at:h-120 size:12 bold:NO];
        [self button:zh?@"我的分享":@"My Shared Links" at:103 action:@selector(manage:) primary:YES];
        [self button:mdx_identity?(zh?@"编辑个人资料…":@"Edit Profile…"):(zh?@"重新连接":@"Reconnect") at:69 action:@selector(edit:) primary:NO];
        [self button:zh?@"退出这台 Mac":@"Sign Out on This Mac" at:35 action:@selector(logout:) primary:NO];
        [self label:zh?@"本地文稿不会自动上传":@"Local documents stay on this Mac" at:8 size:11 bold:NO];
    }else{
        [self label:mdx_account_locked?(zh?@"无法访问钥匙串":@"Keychain unavailable"):(zh?@"登录后可在线分享和协作审阅":@"Sign in to share and review online") at:h-123 size:12 bold:NO];
        [self button:mdx_account_locked?(zh?@"重试":@"Retry"):(zh?@"扫码登录":@"Sign In with QR Code") at:45 action:@selector(login:) primary:YES];
        [self label:zh?@"本地编辑无需登录":@"No sign-in needed for local editing" at:12 size:11 bold:NO];
    }
}
- (void)login:(id)sender {
    if(epoch!=mdx_account_epoch)return;
    [mdx_account_popover close];
    if(mdx_account_locked){mdx_load_account();return;}
    if(!mdx_account_ready||mdx_device)return;
    MDXShareController *controller=[[[MDXShareController alloc]init]autorelease];
    controller->loginOnly=YES;
    [controller present:nil chinese:zh];
}
- (void)manage:(id)sender {
    [mdx_account_popover close];
    if(epoch==mdx_account_epoch)mdx_manage_links();
}
- (void)logout:(id)sender {
    [mdx_account_popover close];
    if(epoch==mdx_account_epoch)mdx_sign_out(zh);
}
- (void)choose:(id)sender {
    NSOpenPanel *picker=[NSOpenPanel openPanel];
    picker.allowedContentTypes=@[UTTypePNG,UTTypeJPEG,UTTypeHEIC];
    if([picker runModal]!=NSModalResponseOK)return;
    NSImage *image=mdx_account_thumbnail(picker.URL);
    if(!image){mdx_account_warning(zh?@"无法读取这张图片":@"Unable to open this photo.");return;}
    photo.image=image;photoChanged=YES;
}
- (void)remove:(id)sender {photo.image=nil;photoChanged=YES;}
- (void)edit:(id)sender {
    [mdx_account_popover close];
    if(epoch!=mdx_account_epoch)return;
    if(!mdx_identity){mdx_check_account();return;}
    NSAlert *alert=[[[NSAlert alloc]init]autorelease];
    NSDictionary *base=mdx_profile();
    if(!base[@"revision"]){
        mdx_check_account();
        mdx_account_warning(zh?@"请联网同步资料。旧账号请先在浏览器账号中心设置用户名。":@"Connect to sync your profile. Older accounts need a username in the browser first.");
        return;
    }
    photoChanged=NO;
    alert.messageText=zh?@"个人资料":@"Profile";
    alert.informativeText=zh?@"昵称和头像与网页版同步。修改不会改变已有批注的署名。":@"Your name and photo sync with the web. Existing comments keep their original bylines.";
    NSView *form=[[[NSView alloc]initWithFrame:NSMakeRect(0,0,300,104)]autorelease];
    photo=[[[NSImageView alloc]initWithFrame:NSMakeRect(0,48,50,50)]autorelease];
    if(mdx_avatar_path()[0])photo.image=[[[NSImage alloc]initWithContentsOfFile:@(mdx_avatar_path())]autorelease];
    photo.imageScaling=NSImageScaleProportionallyUpOrDown;
    [form addSubview:photo];
    NSButton *choose=[NSButton buttonWithTitle:zh?@"选择头像…":@"Choose Photo…" target:self action:@selector(choose:)];
    choose.frame=NSMakeRect(58,54,127,34);[form addSubview:choose];
    NSButton *remove=[NSButton buttonWithTitle:zh?@"移除":@"Remove" target:self action:@selector(remove:)];
    remove.frame=NSMakeRect(194,54,100,34);[form addSubview:remove];
    NSTextField *name=[NSTextField textFieldWithString:mdx_display_name()];
    name.placeholderString=zh?@"昵称":@"Display name";name.frame=NSMakeRect(0,6,300,27);
    [form addSubview:name];alert.accessoryView=form;
    [alert addButtonWithTitle:zh?@"保存":@"Save"];
    [alert addButtonWithTitle:zh?@"取消":@"Cancel"];
    alert.window.initialFirstResponder=name;
    if([alert runModal]!=NSAlertFirstButtonReturn||epoch!=mdx_account_epoch)return;
    NSString *text=[name.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!text.length||text.length>40||[text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound){
        mdx_account_warning(zh?@"请输入 1 到 40 个字符的昵称":@"Enter a name of 1–40 characters.");return;
    }
    NSString *avatar=base[@"avatar"];
    if(photoChanged){
        avatar=@"";
        if(photo.image){
            NSData *jpeg=mdx_photo_data(photo.image,NO);
            if(!jpeg.length||jpeg.length>35980){mdx_account_warning(zh?@"头像处理失败":@"Could not prepare photo.");return;}
            avatar=[@"data:image/jpeg;base64," stringByAppendingString:[jpeg base64EncodedStringWithOptions:0]];
        }
    }
    if([text isEqual:base[@"name"]]&&[avatar isEqual:base[@"avatar"]])return;
    NSUInteger session=epoch;
    BOOL chinese=zh;
    ++mdx_profile_request;
    mdx_review_api(@{@"op":@"profile",@"expected":mdx_identity,@"save":@YES,@"previous":base[@"revision"],
                     @"username":base[@"username"],@"nickname":text,@"avatar":avatar},
      ^(NSInteger status,NSMutableDictionary *data){
        if(mdx_account_epoch!=session)return;
        ++mdx_profile_request;
        if(status!=200){
            mdx_check_account();
            mdx_account_warning(status==409?(chinese?@"账号资料已变化，请核对后再编辑。":@"Profile changed. Review it before editing again."):(chinese?@"资料未保存，请检查网络或重新登录。":@"Profile not saved. Check the connection or sign in again."));
            return;
        }
        if(mdx_cache_profile(data))mdx_update_profile_views();
        else mdx_check_account();
    });
}
@end

static void mdx_update_profile_views(void){
    mdx_account_refresh();
    if(mdx_account_popover.shown){
        BOOL chinese=[(MDXAccountPanel*)mdx_account_popover.contentViewController isChinese];
        mdx_account_popover.contentViewController=[[[MDXAccountPanel alloc]initChinese:chinese]autorelease];
    }
    for(NSWindow *w in NSApp.windows)
        if([w isKindOfClass:MDXShareWindow.class]&&[w.contentView isKindOfClass:WKWebView.class])
            [(WKWebView*)w.contentView evaluateJavaScript:@"window.dispatchEvent(new Event('mdx-profile'))" completionHandler:nil];
}
static void mdx_show_account(void *object,double x,double y,BOOL zh){
    NSWindow *window=object;
    if(mdx_account_popover.shown){[mdx_account_popover close];return;}
    if(!mdx_account_ready)return;
    if(mdx_device && mdx_account_offline)mdx_check_account();
    if(!mdx_account_popover){
        mdx_account_popover=[[NSPopover alloc]init];
        mdx_account_popover.behavior=NSPopoverBehaviorTransient;
    }
    mdx_account_popover.contentViewController=[[[MDXAccountPanel alloc]initChinese:zh]autorelease];
    mdx_account_popover.contentSize=mdx_account_popover.contentViewController.view.frame.size;
    [mdx_account_popover showRelativeToRect:NSMakeRect(x-14,y,28,1) ofView:window.contentView preferredEdge:NSMaxYEdge];
}
