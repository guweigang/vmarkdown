#import <AppKit/AppKit.h>

static NSString *const VMDPluginErrorSourceLink = @"vmarkdown-plugin-source";

@interface VMDPluginErrorLinkHandler : NSObject <NSTextViewDelegate>
@end

@implementation VMDPluginErrorLinkHandler
- (BOOL)textView:(NSTextView *)view clickedOnLink:(id)link atIndex:(NSUInteger)index {
    if (![link isEqual:VMDPluginErrorSourceLink]) return NO;
    [NSApp stopModalWithCode:NSAlertSecondButtonReturn];
    return YES;
}
@end

static bool vmd_show_plugin_error(void *parentObject, const char *title, const char *location,
                                  const char *detail, const char *closeTitle, bool sourceLink) {
    NSWindow *parent = parentObject;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = [NSString stringWithUTF8String:title];
    [alert addButtonWithTitle:[NSString stringWithUTF8String:closeTitle]];

    NSScreen *screen = parent.screen ?: NSScreen.mainScreen;
    CGFloat width = screen ? MIN(570, MAX(270, NSWidth(screen.visibleFrame) - 100)) : 570;
    NSScrollView *scroll = [NSTextView scrollableTextView];
    scroll.frame = NSMakeRect(0, 0, width, 250);
    scroll.borderType = NSLineBorder;
    scroll.hasHorizontalScroller = NO;
    NSTextView *text = (NSTextView *)scroll.documentView;
    text.identifier = @"plugin-error-detail";
    text.editable = NO;
    text.selectable = YES;
    text.textContainerInset = NSMakeSize(14, 12);
    text.horizontallyResizable = NO;
    text.textContainer.widthTracksTextView = YES;
    text.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    NSString *source = [NSString stringWithUTF8String:location];
    text.string = [NSString stringWithFormat:@"%@\n\n%@", source, [NSString stringWithUTF8String:detail]];
    [text.textStorage addAttribute:NSFontAttributeName
                             value:[NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightSemibold]
                             range:NSMakeRange(0, source.length)];
    VMDPluginErrorLinkHandler *handler = nil;
    if (sourceLink && source.length) {
        handler = [[VMDPluginErrorLinkHandler alloc] init];
        text.delegate = handler;
        [text.textStorage addAttribute:NSLinkAttributeName value:VMDPluginErrorSourceLink
                                 range:NSMakeRange(0, source.length)];
    }

    alert.accessoryView = scroll;
    if (parent) alert.window.appearance = parent.effectiveAppearance;
    [alert layout];
    alert.window.initialFirstResponder = text;
    NSInteger result = [alert runModal];
    text.delegate = nil;
    [handler release];
    [alert release];
    return result == NSAlertSecondButtonReturn && sourceLink;
}
