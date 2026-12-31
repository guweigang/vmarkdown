#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

// Load the packaged app resources with an offline, read-only account stub.
@interface ShareFixture : NSObject <WKScriptMessageHandlerWithReply>
@property(nonatomic,copy) NSString *payload;
@property(nonatomic,strong) WKWebView *web;
@property int attempts;
@end
@implementation ShareFixture
- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id, NSString *))reply {
    NSDictionary *request = message.body;
    if ([request[@"op"] isEqual:@"initial"]) {
        reply(@{@"content":self.payload, @"first":@NO}, nil);
    } else if ([request[@"op"] isEqual:@"api"] && [request[@"body"][@"op"] isEqual:@"status"]) {
        reply(@{@"status":@200, @"data":@{@"account":@"offline"}}, nil);
    } else {
        fprintf(stderr,"Unexpected share operation\n");
        exit(1);
    }
}
- (void)check {
    NSString *test = @"(()=>{const a=document.querySelector('article');"
        "if(!a)return document.body.innerText.slice(0,180);"
        "const imgs=[...a.querySelectorAll('img')];"
        "return imgs.length===2 && imgs.every(i=>i.naturalWidth>0 && i.src.startsWith('data:image/jpeg;'))"
        "&& a.querySelector('h1')?.textContent==='采购报告'"
        "&& a.querySelector('pre')?.textContent.includes('<!-- 示例 -->')"
        "&& a.querySelector('td')?.textContent==='A|B'"
        "&& a.innerText.includes('未保存的采购说明。') && a.innerText.includes('验收后 30 日内付款。')"
        "&& document.body.innerText.includes('有 1 张图片未包含')"
        "&& !/SECRET|vmd-styles1|请确认交付地点/.test(document.body.innerText)"
        "? 'PASS' : document.body.innerText.slice(0,350)})()";
    [self.web evaluateJavaScript:test completionHandler:^(id result, NSError *error) {
        if ([result isEqual:@"PASS"]) {
            puts("PASS offline WKWebView share preview, table, code, missing and repeated images");
            exit(0);
        }
        if (++self.attempts > 60) {
            NSLog(@"Share preview failed %@ %@", result, error);
            exit(1);
        }
        [self performSelector:@selector(check) withObject:nil afterDelay:0.25];
    }];
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) return 2;
        [NSApplication sharedApplication];
        ShareFixture *fixture = [ShareFixture new];
        fixture.payload = [[NSData dataWithContentsOfFile:@(argv[2])] base64EncodedStringWithOptions:0];
        if (!fixture.payload) return 2;
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
        [config.userContentController addScriptMessageHandlerWithReply:fixture contentWorld:WKContentWorld.pageWorld name:@"share"];
        fixture.web = [[WKWebView alloc] initWithFrame:NSMakeRect(0,0,780,690) configuration:config];
        NSURL *dir = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        [fixture.web loadFileURL:[dir URLByAppendingPathComponent:@"index.html"] allowingReadAccessToURL:dir];
        [fixture performSelector:@selector(check) withObject:nil afterDelay:0.5];
        [NSApp run];
    }
}
