#import <AppKit/AppKit.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#import <crt_externs.h>
extern int NSExtensionMain(int, const char **);

typedef void (*Renderer)(const char *, void *);
static Renderer render;
void mdx_copy_preview(void *out, const unsigned char *bytes, int length) {
    *(NSData *__strong *)out = [NSData dataWithBytes:bytes length:length];
}

@interface MDXThumbnail : QLThumbnailProvider
@end
@implementation MDXThumbnail
- (void)provideThumbnailForFileRequest:(QLFileThumbnailRequest *)request
                    completionHandler:(void (^)(QLThumbnailReply *, NSError *))handler {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSData *__strong data = nil;
        render(request.fileURL.fileSystemRepresentation, &data);
        NSImage *page = data ? [[NSImage alloc] initWithData:data] : nil;
        if (!page) {
            handler(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil]);
            return;
        }
        CGFloat h = MIN(request.maximumSize.height,request.maximumSize.width * 1.4);
        CGSize size = CGSizeMake(h / 1.4,h);
        handler([QLThumbnailReply replyWithContextSize:size currentContextDrawingBlock:^BOOL{
            [page drawInRect:NSMakeRect(0,0,size.width,size.height)];
            return YES;
        }],nil);
    });
}
@end

int mdx_run_preview(Renderer callback) {
    render = callback;
    return NSExtensionMain(*_NSGetArgc(),(const char **)*_NSGetArgv());
}
