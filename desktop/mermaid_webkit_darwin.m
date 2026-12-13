#import <WebKit/WebKit.h>
#include <stdbool.h>

typedef void (*VMDMermaidCompletion)(double width, double height);

@interface VMDMermaidWebKit : NSObject <WKNavigationDelegate>
@property(nonatomic, retain) WKWebView *view;
@property(nonatomic, copy) void (^waiting)(BOOL);
@property(nonatomic, copy) NSString *temporaryDirectory;
@property(nonatomic) BOOL ready;
@property(nonatomic) BOOL failed;
@end

@implementation VMDMermaidWebKit

- (void)loadRenderer:(NSString *)directory {
    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    configuration.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    self.view = [[[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 1024, 768)
                                  configuration:configuration] autorelease];
    [configuration release];
    self.view.navigationDelegate = self;
    NSURL *root = [NSURL fileURLWithPath:directory isDirectory:YES];
    [self.view loadFileURL:[root URLByAppendingPathComponent:@"index.html"] allowingReadAccessToURL:root];
}

- (void)cleanUp:(NSNotification *)notification {
    if (self.temporaryDirectory) {
        [[NSFileManager defaultManager] removeItemAtPath:self.temporaryDirectory error:NULL];
    }
}

- (void)finishLoading:(BOOL)ready {
    self.ready = ready;
    self.failed = !ready;
    void (^waiting)(BOOL) = [self.waiting copy];
    self.waiting = nil;
    if (waiting) {
        waiting(ready);
        [waiting release];
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [self finishLoading:YES];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation
      withError:(NSError *)error {
    [self finishLoading:NO];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation
      withError:(NSError *)error {
    [self finishLoading:NO];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self finishLoading:NO];
}

@end

static void vmd_render_mermaid(const char *resources, const char *source, bool dark,
                               const char *path, VMDMermaidCompletion completion) {
    static VMDMermaidWebKit *renderer;
    if (@available(macOS 11.0, *)) {
        NSString *output = [NSString stringWithUTF8String:path];
        if (!renderer) {
            renderer = [[VMDMermaidWebKit alloc] init];
            renderer.temporaryDirectory = [output stringByDeletingLastPathComponent];
            [[NSNotificationCenter defaultCenter] addObserver:renderer selector:@selector(cleanUp:)
                                                         name:NSApplicationWillTerminateNotification object:nil];
            [renderer loadRenderer:[NSString stringWithUTF8String:resources]];
        }

        NSString *diagram = [NSString stringWithUTF8String:source];
        if (!diagram || !output) {
            completion(0, 0);
            return;
        }
        void (^render)(BOOL) = ^(BOOL ready) {
            if (!ready) {
                completion(0, 0);
                return;
            }
            [renderer.view callAsyncJavaScript:@"return await window.renderMermaid(source, dark);"
                                     arguments:@{ @"source": diagram, @"dark": @(dark) }
                                       inFrame:nil
                                inContentWorld:WKContentWorld.pageWorld
                             completionHandler:^(id result, NSError *error) {
                if (error || ![result isKindOfClass:[NSDictionary class]]) {
                    completion(0, 0);
                    return;
                }
                NSData *png = [[[NSData alloc] initWithBase64EncodedString:result[@"png"]
                                                                  options:0] autorelease];
                double width = [result[@"width"] doubleValue];
                double height = [result[@"height"] doubleValue];
                if (!png.length || width <= 0 || height <= 0 || ![png writeToFile:output atomically:YES]) {
                    completion(0, 0);
                    return;
                }
                completion(width, height);
            }];
        };
        if (renderer.ready || renderer.failed) {
            render(renderer.ready);
        } else {
            renderer.waiting = render;
        }
        return;
    }
    completion(0, 0);
}
