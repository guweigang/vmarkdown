#pragma once
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

static NSString *mdx_share_home(void) {
    NSString *base=[NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES) firstObject];
    NSString *dir=[base stringByAppendingPathComponent:@"MarkDocX"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
    return dir;
}
static NSString *mdx_share_read(NSString *name){
    NSString *file=[mdx_share_home() stringByAppendingPathComponent:name];
    return [[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static BOOL mdx_share_hex(NSString *value) {
    return [value isKindOfClass:NSString.class] && value.length==64 &&
      [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet]].location==NSNotFound;
}
static void mdx_sign_out(BOOL zh);
static void mdx_check_account(void);
static const char *(*mdx_sync_review)(const char*);
#include "account_session_darwin.h"
#include "online_review.h"
// AppKit's File menu normally targets the selected document tab.
@interface MDXShareWindow : NSWindow
@end
@implementation MDXShareWindow
- (void)cancelOperation:(id)sender { [self performClose:sender]; }
@end

static bool mdx_close_key_share(void) {
    NSWindow *key=NSApp.keyWindow;
    if (![key isKindOfClass:MDXShareWindow.class]) return false;
    [key performClose:nil];
    return true;
}

@interface MDXShareController : NSObject<WKScriptMessageHandlerWithReply,NSWindowDelegate,WKNavigationDelegate,NSURLSessionTaskDelegate>{
    WKWebView *web;
    NSWindow *panel;
    BOOL chinese;
    NSURLSession *session;
    NSString *payload;
@public NSString *binding;
    BOOL loginOnly;
    NSURL *entry;
}
- (void)present:(NSData *)data chinese:(BOOL)zh;
@end
@implementation MDXShareController
- (void)present:(NSData *)data chinese:(BOOL)zh{
    NSURL *dir=[NSBundle.mainBundle.resourceURL URLByAppendingPathComponent:@"share" isDirectory:YES];
    entry=[[[dir URLByAppendingPathComponent:@"index.html"] absoluteURL] retain];
    payload=[[data base64EncodedStringWithOptions:0] copy];
    WKWebViewConfiguration *cfg=[[[WKWebViewConfiguration alloc] init] autorelease];
    chinese=zh;
    WKUserScript *language=[[[WKUserScript alloc] initWithSource:zh?@"window.mdxLocale='zh-CN'":@"window.mdxLocale='en'"
        injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES] autorelease];
    [cfg.userContentController addUserScript:language];
    cfg.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    [cfg.userContentController addScriptMessageHandlerWithReply:self contentWorld:WKContentWorld.pageWorld name:@"share"];
    web=[[WKWebView alloc]initWithFrame:NSMakeRect(0,0,780,690) configuration:cfg];
    web.navigationDelegate=self;
    panel=[[MDXShareWindow alloc]initWithContentRect:web.frame styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    panel.title=data?(zh?@"创建分享链接":@"Create Share Link"):(zh?@"管理在线分享":@"Manage Shared Links");
    // Inherit NSApp appearance, including changes while this window is open.
    panel.contentMinSize=NSMakeSize(460,380);
    if(loginOnly){
        panel.title=zh?@"登录 MarkDocX":@"Sign in to MarkDocX";
        panel.contentMinSize=NSMakeSize(460,330);
        [panel setContentSize:NSMakeSize(490,554)];
    }
    panel.tabbingMode=NSWindowTabbingModeDisallowed;
    panel.initialFirstResponder=web;
    web.underPageBackgroundColor=NSColor.windowBackgroundColor;
    panel.delegate=self;
    panel.contentView=web;
    [panel center];
    if(!loginOnly)[panel setFrameAutosaveName:@"MDXSharedLinks"];
    [panel makeKeyAndOrderFront:nil];
    session=[[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration delegate:self delegateQueue:NSOperationQueue.mainQueue] retain];
    [web loadFileURL:entry allowingReadAccessToURL:dir];
}
- (void)webView:(WKWebView*)view decidePolicyForNavigationAction:(WKNavigationAction*)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    decide([action.request.URL isEqual:entry]?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
- (void)URLSession:(NSURLSession*)s task:(NSURLSessionTask*)task willPerformHTTPRedirection:(NSHTTPURLResponse*)response newRequest:(NSURLRequest*)request completionHandler:(void (^)(NSURLRequest*))completion {
    completion(nil);
}
- (void)windowWillClose:(NSNotification*)note {
    panel.delegate=nil;
    panel=nil;
    web.navigationDelegate=nil;
    [web.configuration.userContentController removeScriptMessageHandlerForName:@"share" contentWorld:WKContentWorld.pageWorld];
    [session invalidateAndCancel];
}
- (void)dealloc {
    [binding release];[payload release];[entry release];[web release];[session release];[super dealloc];
}
- (void)userContentController:(WKUserContentController*)c didReceiveScriptMessage:(WKScriptMessage*)msg replyHandler:(void (^)(id,NSString*))reply {
    if(!panel||!msg.frameInfo.isMainFrame||![web.URL isEqual:entry]||![msg.body isKindOfClass:NSDictionary.class]){reply(nil,@"请求无效");return;}
    NSDictionary *job=msg.body;
    NSString *op=job[@"op"];
    if(!mdx_account_ready || mdx_account_locked){
        reply(nil,chinese?@"请先在账号菜单中检查钥匙串状态":@"Check Keychain access in the account menu first.");return;
    }
    NSString *token=mdx_device;
    NSUInteger epoch=mdx_account_epoch;
    if([op isEqual:@"initial"]){
        BOOL legacy=mdx_share_hex(mdx_share_read(@"Share.owner"));
        reply(@{@"content":payload?:@"",@"loginOnly":@(loginOnly),@"legacy":@(legacy),
            @"first":@(!loginOnly&&!token&&legacy&&![NSUserDefaults.standardUserDefaults boolForKey:@"MDX.PairedBefore"])},nil);return;
    }
    if([op isEqual:@"cancel"] && loginOnly){
        reply(@YES,nil);[panel close];return;
    }
    if([op isEqual:@"confirm"]){
        NSAlert *alert=[[[NSAlert alloc]init]autorelease];
        alert.messageText=job[@"message"];
        [alert addButtonWithTitle:chinese?@"继续":@"Continue"];
        NSButton *cancel=[alert addButtonWithTitle:chinese?@"取消":@"Cancel"];
        cancel.keyEquivalent=@"\033";
        alert.buttons.firstObject.keyEquivalent=@"";
        alert.window.defaultButtonCell=cancel.cell;
        reply(@([alert runModal]==NSAlertFirstButtonReturn),nil);return;
    }
    if([op isEqual:@"accountCenter"]){
        reply(@([NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"https://share.markdocx.app/read"]]),nil);return;
    }
    if([op isEqual:@"copy"]){
        [NSPasteboard.generalPasteboard clearContents];
        BOOL copied=[NSPasteboard.generalPasteboard setString:job[@"text"] forType:NSPasteboardTypeString];
        reply(@(copied),nil);return;
    }
    if([op isEqual:@"open"]){
        NSString *value=job[@"challenge"]?:job[@"id"];
        if(!mdx_share_hex(value)){reply(nil,@"地址无效");return;}
        NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"https://share.markdocx.app/#%@%@",job[@"challenge"]?@"mac-":@"",value]];
        reply(@([NSWorkspace.sharedWorkspace openURL:url]),nil);return;
    }
    if(![op isEqual:@"api"]||![job[@"body"] isKindOfClass:NSDictionary.class]){reply(nil,@"无效操作");return;}
    NSMutableDictionary *body=[[job[@"body"] mutableCopy] autorelease];
    NSString *cmd=body[@"op"];
    if(token && [cmd isEqual:@"logout"]){
        reply(@{@"status":@200,@"data":@{}},nil);
        dispatch_async(dispatch_get_main_queue(), ^{ if(epoch==mdx_account_epoch)mdx_sign_out(chinese); });
        return;
    }
    if(token && ([@[@"legacy",@"pair",@"claim"] containsObject:cmd])){
        reply(nil,chinese?@"请先退出当前账号":@"Sign out before changing accounts.");return;
    }
    if([cmd isEqual:@"legacy"]){
        NSString *old=mdx_share_read(@"Share.owner");
        if(!mdx_share_hex(old)){reply(@{@"status":@403,@"data":@{}},nil);return;}
        body[@"owner"]=old;
    }
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://share.markdocx.app/api"] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:25];
    req.HTTPMethod=@"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"mac" forHTTPHeaderField:@"X-MarkDocX"];
    if(mdx_share_hex(token))[req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    req.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [[session dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        if(error||!panel||epoch!=mdx_account_epoch){reply(nil,(chinese?@"连接失败，请检查网络后重试":@"Check your connection and try again."));return;}
        NSInteger status=[(NSHTTPURLResponse*)response statusCode];
        NSMutableDictionary *result=[NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
        if(![result isKindOfClass:NSDictionary.class]){reply(nil,(chinese?@"服务暂不可用":@"Service unavailable."));return;}
        NSString *key=[[result[@"token"] copy] autorelease];
        [result removeObjectForKey:@"token"];
        BOOL issued=status==200 && ([cmd isEqual:@"legacy"] || ([cmd isEqual:@"claim"] && ![result[@"pending"] boolValue]));
        if(issued){
            if(!mdx_share_hex(key)||!mdx_change_device(key,result[@"account"],panel)){
                reply(nil,chinese?@"无法保存到钥匙串，请检查访问权限":@"Could not save this sign-in to Keychain.");return;
            }
            mdx_check_account();
            if(loginOnly){
                reply(@{@"status":@200,@"data":result},nil);
                dispatch_async(dispatch_get_main_queue(), ^{ [panel close]; });
                return;
            }
        }else if([cmd isEqual:@"status"]&&status==403&&token){
            if(!mdx_change_device(nil,nil,panel)){
                reply(nil,chinese?@"无法清除钥匙串中的登录信息":@"Could not remove this sign-in from Keychain.");return;
            }
            reply(nil,chinese?@"登录已过期，请重新登录":@"Sign in again.");
            dispatch_async(dispatch_get_main_queue(), ^{[panel close];});
            return;
        }
        if(status==200 && [cmd isEqual:@"status"] && [mdx_identity isEqual:result[@"account"]]){
            NSDictionary *cloud=result[@"profile"];
            if([cloud isKindOfClass:NSDictionary.class]){
                result[@"nickname"]=cloud[@"nickname"];
                result[@"avatar"]=cloud[@"avatar"];
            }else{
                result[@"nickname"]=mdx_profile()[@"name"]?:mdx_identity;
                const char *photo=mdx_avatar_path();
                if(photo[0]){
                    NSData *png=[NSData dataWithContentsOfFile:@(photo)];
                    if(png.length && png.length<=524288)
                        result[@"avatar"]=[@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]];
                }
            }
            [result removeObjectForKey:@"profile"];
        }
        if(status==200 && mdx_share_hex(body[@"id"])){
            NSString *name=[@"ShareReview." stringByAppendingString:body[@"id"]];
            if([cmd isEqual:@"create"] && binding.length){
                if(![NSFileManager.defaultManager createFileAtPath:[mdx_share_home() stringByAppendingPathComponent:name] contents:[binding dataUsingEncoding:NSUTF8StringEncoding] attributes:@{NSFilePosixPermissions:@0600}])
                    result[@"warning"]=(chinese?@"无法记录原稿，稍后不能从此设备同步":@"Could not link the original for review sync.");
            }
            if([cmd isEqual:@"pull"] && mdx_sync_review){
                mdx_review_generation++;
                result=[@{@"summary":mdx_review_apply(result,body[@"id"],NO)} mutableCopy];
                [result autorelease];
            }
        }
        reply(@{@"status":@(status),@"data":result},nil);
    }] resume];
}
@end

static void mdx_open_share(const unsigned char *data,int len,const char *digest,const char *(*syncReview)(const char*),bool zh){
    mdx_sync_review=syncReview;
    MDXShareController *controller=[[[MDXShareController alloc]init]autorelease];
    controller->binding=[[NSString alloc]initWithUTF8String:digest];
    [controller present:len?[NSData dataWithBytes:data length:len]:nil chinese:zh];
}

#include "account_panel_darwin.h"
