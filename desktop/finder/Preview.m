#import <QuickLookUI/QuickLookUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <crt_externs.h>
extern int NSExtensionMain(int, const char **);

typedef void (*Renderer)(const char *, void *);
static Renderer render;
void mdx_copy_preview(void *out, const unsigned char *bytes, int length) {
    *(NSData *__strong *)out = [NSData dataWithBytes:bytes length:length];
}

@interface MDXPreview : QLPreviewProvider <QLPreviewingController>
@end
@implementation MDXPreview
- (void)providePreviewForFileRequest:(QLFilePreviewRequest *)request
                  completionHandler:(void (^)(QLPreviewReply *, NSError *))handler {
    NSURL *url = request.fileURL;
    // Run V on its registered main thread, isolated from Finder and the editor.
    dispatch_async(dispatch_get_main_queue(), ^{
        NSData * __strong content = nil;
        render(url.fileSystemRepresentation, &content);
        if (!content) {
            handler(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil]);
            return;
        }
        QLPreviewReply *reply = [[QLPreviewReply alloc] initWithDataOfContentType:UTTypeHTML
            contentSize:CGSizeMake(780,860) dataCreationBlock:^NSData *(QLPreviewReply *r, NSError **e) {
                return content;
            }];
        reply.stringEncoding = NSUTF8StringEncoding;
        reply.title = url.lastPathComponent;
        handler(reply,nil);
    });
}
@end

int mdx_run_preview(Renderer callback) {
    render = callback;
    return NSExtensionMain(*_NSGetArgc(),(const char **)*_NSGetArgv());
}
