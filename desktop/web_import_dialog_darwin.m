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

typedef void (*VMDWebImportCompletion)(const char *);

static void vmd_prompt_web_import_url(void *parentObject, const char *title, const char *hint,
                                      const char *importTitle, const char *cancelTitle,
                                      VMDWebImportCompletion completion) {
    NSWindow *parent = parentObject;
    if (!parent || parent.attachedSheet) {
        completion(NULL);
        return;
    }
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
    input.insertionPointColor = NSColor.controlAccentColor;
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
    // A modal sheet keeps the application's normal event loop running, so
    // NSTextView can update its insertion indicator as soon as the sheet opens.
    // AppKit can restore the panel itself as responder during sheet animation.
    // Repair only an empty responder, and only before the first user action.
    __block BOOL finished = NO;
    __block BOOL started = NO;
    void (^focusInput)(void) = ^{
        if (finished || parent.attachedSheet != dialog || !dialog.isKeyWindow) return;
        NSResponder *current = dialog.firstResponder;
        if (current && current != dialog && current != input) {
            finished = YES;
            return;
        }
        if (current == input) return;
        [dialog makeFirstResponder:input];
        if (dialog.firstResponder == input) {
            [input.layoutManager ensureLayoutForTextContainer:input.textContainer];
            [input updateInsertionPointStateAndRestartTimer:YES];
        }
    };
    void (^beginFocus)(void) = ^{
        if (finished || started || !dialog.isKeyWindow || parent.attachedSheet != dialog) return;
        started = YES;
        focusInput();
        for (int ms = 100; ms <= 400; ms += 100) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms * NSEC_PER_MSEC),
                           dispatch_get_main_queue(), focusInput);
        }
    };
    id monitor = [NSEvent addLocalMonitorForEventsMatchingMask:
        NSEventMaskKeyDown | NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
        handler:^NSEvent *(NSEvent *event) {
            if (event.window == dialog && !finished) {
                if (event.type == NSEventTypeKeyDown) focusInput();
                finished = YES;
            }
            return event;
        }];
    NSNotificationCenter *notifications = NSNotificationCenter.defaultCenter;
    id observer = [notifications addObserverForName:NSWindowDidBecomeKeyNotification
        object:dialog queue:nil usingBlock:^(NSNotification *notification) {
            dispatch_async(dispatch_get_main_queue(), beginFocus);
        }];
    [alert beginSheetModalForWindow:parent completionHandler:^(NSModalResponse result) {
        finished = YES;
        [NSEvent removeMonitor:monitor];
        [notifications removeObserver:observer];
        completion(result == NSAlertFirstButtonReturn ? input.string.UTF8String : NULL);
    }];
    dispatch_async(dispatch_get_main_queue(), beginFocus);

    [input release];
    [scroll release];
    [alert release];
}
