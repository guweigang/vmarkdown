#import <AppKit/AppKit.h>

@interface VMDWebImportURLView : NSTextView
@property(assign) NSButton *importButton;
@end

@implementation VMDWebImportURLView

- (void)insertNewline:(id)sender {
    [self.importButton performClick:sender];
}

- (void)insertTab:(id)sender {
    [self.window selectNextKeyView:self];
}

- (void)insertBacktab:(id)sender {
    [self.window selectPreviousKeyView:self];
}

@end

static void *vmd_prompt_web_import_url(void *parentObject, const char *title, const char *hint,
                                      const char *importTitle, const char *cancelTitle) {
    NSWindow *parent = parentObject;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithUTF8String:title];
    alert.informativeText = [NSString stringWithUTF8String:hint];
    NSButton *importButton = [alert addButtonWithTitle:[NSString stringWithUTF8String:importTitle]];
    NSButton *cancel = [alert addButtonWithTitle:[NSString stringWithUTF8String:cancelTitle]];
    cancel.keyEquivalent = @"\e";

    NSScreen *screen = parent.screen ?: NSScreen.mainScreen;
    CGFloat width = screen ? MIN(560, MAX(300, NSWidth(screen.visibleFrame) - 120)) : 560;
    NSRect frame = NSMakeRect(0, 0, width, 112);
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    scroll.borderType = NSBezelBorder;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;

    VMDWebImportURLView *input = [[VMDWebImportURLView alloc]
        initWithFrame:(NSRect){NSZeroPoint, scroll.contentSize}];
    input.importButton = importButton;
    input.richText = NO;
    input.importsGraphics = NO;
    input.allowsUndo = YES;
    input.smartInsertDeleteEnabled = NO;
    input.automaticQuoteSubstitutionEnabled = NO;
    input.automaticDashSubstitutionEnabled = NO;
    input.automaticTextReplacementEnabled = NO;
    input.automaticLinkDetectionEnabled = NO;
    input.automaticSpellingCorrectionEnabled = NO;
    input.continuousSpellCheckingEnabled = NO;
    input.font = [NSFont monospacedSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightRegular];
    input.textContainerInset = NSMakeSize(8, 8);
    input.verticallyResizable = YES;
    input.minSize = NSMakeSize(0, scroll.contentSize.height);
    input.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    input.autoresizingMask = NSViewWidthSizable;
    input.textContainer.containerSize = NSMakeSize(scroll.contentSize.width, CGFLOAT_MAX);
    input.textContainer.widthTracksTextView = YES;
    input.textContainer.heightTracksTextView = NO;

    // URLs can be one long word. Wrap visually without inserting newlines.
    NSMutableParagraphStyle *paragraph = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
    paragraph.lineBreakMode = NSLineBreakByCharWrapping;
    input.defaultParagraphStyle = paragraph;
    [paragraph release];

    scroll.documentView = input;
    alert.accessoryView = scroll;
    if (parent) alert.window.appearance = parent.effectiveAppearance;
    [alert layout];
    NSWindow *dialog = alert.window;
    [dialog recalculateKeyViewLoop];
    dialog.initialFirstResponder = input;
    [dialog makeFirstResponder:input];
    NSString *url = [alert runModal] == NSAlertFirstButtonReturn ? [[input.string copy] autorelease] : nil;

    [input release];
    [scroll release];
    [alert release];
    return url;
}
