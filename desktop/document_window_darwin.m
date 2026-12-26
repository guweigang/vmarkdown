#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#include <errno.h>
#include <stdio.h>
#import "window_observers_darwin.h"
#import "studio_window_darwin.h"
#include <stdbool.h>
#import "macro_authoring_darwin.h"
#import "review_batch_darwin.h"
#import "local_objects_darwin.h"
#import "paste_darwin.h"

static int vmd_publish_new_document(const char *temporary, const char *destination) {
    if (renamex_np(temporary, destination, RENAME_EXCL) == 0) return 0;
    return errno;
}

static void vmd_reveal_workspace_index(const char *path) {
    NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path]];
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[url]];
}

typedef bool (*VMDConfirmWindowClose)(void);
static VMDConfirmWindowClose VMDConfirmClose;
static BOOL VMDClosingWindow;
static BOOL VMDConfirmingClose;

static BOOL vmd_confirm_window_close(void) {
    if (VMDConfirmingClose) {
        return NO;
    }
    VMDConfirmingClose = YES;
    BOOL allowed = VMDConfirmClose();
    VMDConfirmingClose = NO;
    return allowed;
}

static BOOL vmd_window_should_close(id delegate, SEL selector, NSWindow *window) {
    VMDClosingWindow = vmd_confirm_window_close();
    return VMDClosingWindow;
}

static NSApplicationTerminateReply vmd_application_should_terminate(id delegate, SEL selector, NSApplication *app) {
    if (!VMDClosingWindow && !vmd_confirm_window_close()) return NSTerminateCancel;
    for (NSWindow *window in app.windows) {
        VMDWindowObservers *observers = objc_getAssociatedObject(window, @selector(vmdWindowObservers));
        [observers stop];
    }
    return NSTerminateNow;
}

static void vmd_configure_document_window(void *object, double minWidth, double minHeight, void *confirmClose) {
    NSWindow *window = object;
    if (!window) {
        return;
    }
    window.contentMinSize = NSMakeSize(minWidth, minHeight);
    [window setFrameUsingName:@"VMDDocumentWindow"];
    [window setFrameAutosaveName:@"VMDDocumentWindow"];
    VMDConfirmClose = (VMDConfirmWindowClose)confirmClose;

    // Keep the vlang/ui delegate so its existing resizing and launch callbacks
    // continue to run. Supply the optional close hooks the app owns.
    id windowDelegate = window.delegate;
    if (windowDelegate && class_addMethod(object_getClass(windowDelegate), @selector(windowShouldClose:),
                                         (IMP)vmd_window_should_close, @encode(BOOL)[0] == 'B' ? "B@:@" : "c@:@")) {
        window.delegate = nil;
        window.delegate = windowDelegate;
    }
    id appDelegate = NSApp.delegate;
    if (appDelegate && class_addMethod(object_getClass(appDelegate), @selector(applicationShouldTerminate:),
                                      (IMP)vmd_application_should_terminate, "Q@:@")) {
        NSApp.delegate = nil;
        NSApp.delegate = appDelegate;
    }
}

typedef bool (*VMDEditHistory)(bool);
typedef int (*VMDEditHistoryState)(bool);
static VMDEditHistory VMDRunEditHistory;
static VMDEditHistoryState VMDGetEditHistoryState;
static bool (*VMDCanEditPassage)(void);
static bool (*VMDRunPassageEdit)(int, bool);
static bool (*VMDCanCopyDocumentSelection)(void);
static bool (*VMDCanPasteTableSelection)(void);

static NSUndoManager *vmd_text_history(NSResponder *responder) {
    return [responder isKindOfClass:[NSTextView class]] ? responder.undoManager : nil;
}

static bool vmd_run_text_history(NSResponder *responder, bool redo) {
    NSUndoManager *history = vmd_text_history(responder);
    if (redo ? history.canRedo : history.canUndo) {
        if (redo) {
            [history redo];
        } else {
            [history undo];
        }
        return true;
    }
    return false;
}

@interface VMDEditHistoryMenu : NSObject <NSMenuItemValidation>
@end

@implementation VMDEditHistoryMenu
- (void)undo:(id)sender {
    if ((!VMDRunEditHistory || !VMDRunEditHistory(false))
        && !vmd_run_text_history(NSApp.keyWindow.firstResponder, false)) {
        [NSApp sendAction:@selector(undo:) to:nil from:sender];
    }
}
- (void)redo:(id)sender {
    if ((!VMDRunEditHistory || !VMDRunEditHistory(true))
        && !vmd_run_text_history(NSApp.keyWindow.firstResponder, true)) {
        [NSApp sendAction:@selector(redo:) to:nil from:sender];
    }
}
- (void)cut:(id)sender {
    if (!VMDRunPassageEdit || !VMDRunPassageEdit('x', false)) {
        [NSApp sendAction:@selector(cut:) to:nil from:sender];
    }
}
- (void)copy:(id)sender {
    if (!VMDRunPassageEdit || !VMDRunPassageEdit('c', false)) {
        [NSApp sendAction:@selector(copy:) to:nil from:sender];
    }
}
- (void)paste:(id)sender {
    if (!VMDRunPassageEdit || !VMDRunPassageEdit('v', false)) {
        [NSApp sendAction:@selector(paste:) to:nil from:sender];
    }
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(copy:) || item.action == @selector(cut:) || item.action == @selector(paste:)) {
        if (VMDCanEditPassage && VMDCanEditPassage()) return YES;
        if (item.action == @selector(copy:) && VMDCanCopyDocumentSelection && VMDCanCopyDocumentSelection()) return YES;
        if (item.action == @selector(paste:) && VMDCanPasteTableSelection && VMDCanPasteTableSelection()) return YES;
        id target = [NSApp targetForAction:item.action to:nil from:item];
        return [target respondsToSelector:@selector(validateMenuItem:)] ? [target validateMenuItem:item] : target != nil;
    }
    int state = VMDGetEditHistoryState ? VMDGetEditHistoryState(item.action == @selector(redo:)) : -1;
    if (state >= 0) {
        return state == 1;
    }
    NSUndoManager *history = vmd_text_history(NSApp.keyWindow.firstResponder);
    if (history) {
        return item.action == @selector(redo:) ? history.canRedo : history.canUndo;
    }
    id target = [NSApp targetForAction:item.action to:nil from:item];
    return [target respondsToSelector:@selector(validateMenuItem:)] ? [target validateMenuItem:item] : target != nil;
}
@end

static void vmd_insert_edit_menu(void *object, bool (*canEdit)(void), bool (*canCopy)(void), bool (*canPasteTable)(void), bool (*passageEdit)(int, bool)) {
    NSMenu *menu = object;
    VMDCanEditPassage = canEdit;
    VMDCanCopyDocumentSelection = canCopy;
    VMDCanPasteTableSelection = canPasteTable;
    VMDRunPassageEdit = passageEdit;
    static VMDEditHistoryMenu *historyMenu;
    if (!historyMenu) {
        historyMenu = [[VMDEditHistoryMenu alloc] init];
    }
    for (NSMenuItem *action in menu.itemArray) {
        if (action.action == @selector(undo:) || action.action == @selector(redo:) ||
            action.action == @selector(copy:) || action.action == @selector(cut:) || action.action == @selector(paste:)) {
            action.target = historyMenu;
        }
    }
    [NSApp.mainMenu itemAtIndex:2].submenu = menu;
}

static void vmd_localize_app_menu(const char *helpTitle, const char *aboutTitle, const char *settingsTitle, const char *quitTitle, const char *downloadTitle) {
    NSMenu *bar = NSApp.mainMenu;
    if (bar.numberOfItems == 0) return;
    NSMenu *application = [bar itemAtIndex:0].submenu;
    for (NSMenuItem *item in application.itemArray) {
        if (item.action == @selector(terminate:)) {
            item.title = [NSString stringWithUTF8String:quitTitle];
        }
    }
    NSMenuItem *help = [bar itemWithTitle:[NSString stringWithUTF8String:helpTitle]];
    NSMenuItem *about = [help.submenu itemWithTitle:[NSString stringWithUTF8String:aboutTitle]];
    if (!about) return;
    // Keep the vlang/ui menu item so its target still dispatches the action.
    [about retain];
    [help.submenu removeItem:about];
    [application insertItem:about atIndex:0];
    [about release];
    [application insertItem:[NSMenuItem separatorItem] atIndex:1];
    NSMenuItem *settings = [help.submenu itemWithTitle:[NSString stringWithUTF8String:settingsTitle]];
    if (settings) {
        [settings retain];
        [help.submenu removeItem:settings];
        settings.keyEquivalent = @",";
        settings.keyEquivalentModifierMask = NSEventModifierFlagCommand;
        [application insertItem:settings atIndex:2];
        [application insertItem:[NSMenuItem separatorItem] atIndex:3];
        [settings release];
    }
    NSMenuItem *download = [help.submenu itemWithTitle:[NSString stringWithUTF8String:downloadTitle]];
    if (download) {
        [download retain];
        [help.submenu removeItem:download];
        [application insertItem:download atIndex:1];
        [download release];
    }
    if (help.submenu.numberOfItems == 0) [bar removeItem:help];
}

// vlang/ui claims Command key equivalents when a string key handler is
// installed. Give the focused native text editor its editing keys first.
static bool vmd_forward_text_key_down(void *object) {
    static BOOL forwarding;
    NSWindow *window = object;
    NSEvent *event = NSApp.currentEvent;
    NSResponder *responder = window.firstResponder;
    if (forwarding || event.type != NSEventTypeKeyDown || event.window != window ||
        ![responder isKindOfClass:[NSTextView class]]) {
        return false;
    }
    forwarding = YES;
    [responder keyDown:event];
    forwarding = NO;
    return true;
}

typedef bool (*VMDPreviewHistory)(bool);
static VMDPreviewHistory VMDRunPreviewHistory;
static VMDPreviewHistory VMDCanRunPreviewHistory;

static void vmd_preview_undo(id view, SEL selector, id sender) {
    VMDRunPreviewHistory(selector == @selector(redo:));
}

static BOOL vmd_validate_preview_menu_item(id view, SEL selector, NSMenuItem *item) {
    if (item.action == @selector(undo:) || item.action == @selector(redo:)) {
        return VMDCanRunPreviewHistory(item.action == @selector(redo:));
    }
    return YES;
}

static BOOL vmd_preview_focusable(id view, SEL selector) {
    return YES;
}

static void vmd_focus_document_preview(void *object) {
    NSScrollView *scroll = object;
    if (![scroll isKindOfClass:objc_getClass("VMDPreviewScrollView")]) {
        Class reader = objc_getClass("VMDPreviewScrollView");
        if (reader == Nil) {
            Class base = object_getClass(scroll);
            reader = objc_allocateClassPair(base, "VMDPreviewScrollView", 0);
            if (reader == Nil) {
                return;
            }
            for (NSString *name in @[@"acceptsFirstResponder", @"becomeFirstResponder"]) {
                SEL selector = NSSelectorFromString(name);
                class_addMethod(reader, selector, (IMP)vmd_preview_focusable,
                    method_getTypeEncoding(class_getInstanceMethod(base, selector)));
            }
            class_addMethod(reader, @selector(undo:), (IMP)vmd_preview_undo, "v@:@");
            class_addMethod(reader, @selector(redo:), (IMP)vmd_preview_undo, "v@:@");
            class_addMethod(reader, @selector(validateMenuItem:), (IMP)vmd_validate_preview_menu_item,
                @encode(BOOL)[0] == 'B' ? "B@:@" : "c@:@");
            objc_registerClassPair(reader);
        }
        object_setClass(scroll, reader);
    }
    [scroll.window makeFirstResponder:scroll];
}

typedef bool (*VMDMoveBetweenBlocks)(int, bool);
typedef bool (*VMDReviewShortcut)(int);
typedef bool (*VMDSlashKey)(int, bool);
typedef bool (*VMDTabCycleKey)(bool);
typedef bool (*VMDWorkspaceSearchKey)(int);

static void vmd_observe_document_keys(void *object, void *handler, void *reviewHandler,
    void *slashHandler, void *formatHandler, void *tabHandler,
    void *previewHistory, void *canPreviewHistory, void *searchHandler, void *editHistory, void *editHistoryState, void *studioHandler) {
    VMDRunPreviewHistory = (VMDPreviewHistory)previewHistory;
    VMDCanRunPreviewHistory = (VMDPreviewHistory)canPreviewHistory;
    NSWindow *window = object;
    VMDMoveBetweenBlocks move = (VMDMoveBetweenBlocks)handler;
    VMDReviewShortcut review = (VMDReviewShortcut)reviewHandler;
    VMDSlashKey slash = (VMDSlashKey)slashHandler;
    VMDSlashKey format = (VMDSlashKey)formatHandler;
    VMDTabCycleKey cycleTab = (VMDTabCycleKey)tabHandler;
    VMDWorkspaceSearchKey search = (VMDWorkspaceSearchKey)searchHandler;
    VMDRunEditHistory = (VMDEditHistory)editHistory;
    VMDGetEditHistoryState = (VMDEditHistoryState)editHistoryState;
    NSEventModifierFlags modifiers = NSEventModifierFlagControl | NSEventModifierFlagOption
        | NSEventModifierFlagCommand;
    vmd_add_event_monitor(window, NSEventMaskKeyDown, ^NSEvent *(NSEvent *event) {
        if (event.window != window) {
            return event;
        }
        NSString *keys = event.charactersIgnoringModifiers;
        unichar key = keys.length == 1 ? [keys characterAtIndex:0] : 0;
        NSResponder *responder = window.firstResponder;
        BOOL composing = [responder isKindOfClass:[NSTextView class]]
            && [(NSTextView *)responder hasMarkedText];
        bool shift = (event.modifierFlags & NSEventModifierFlagShift) != 0;
        NSEventModifierFlags held = event.modifierFlags & modifiers;
        if (held) {
            if (held == NSEventModifierFlagCommand && !shift && !composing &&
                (event.keyCode == 36 || event.keyCode == 76) &&
                ((VMDReviewShortcut)studioHandler)('\r')) return nil;
            if (held == NSEventModifierFlagCommand && (key == 'z' || key == 'Z')
                && !composing && (VMDRunEditHistory(shift)
                    || vmd_run_text_history(responder, shift)
                    || (window != VMDStudio && ![responder isKindOfClass:[NSTextView class]] && VMDRunPreviewHistory(shift)))) {
                return nil;
            }
            if (held == NSEventModifierFlagControl && event.keyCode == 48 && !composing && cycleTab(shift)) {
                return nil;
            }
            if (window != VMDStudio && held == NSEventModifierFlagCommand && !composing && format(key, shift)) {
                return nil;
            }
            return event;
        }
        if (!composing && event.characters.length == 1 &&
            [@"()[]{}'\"`" containsString:event.characters] &&
            ((VMDReviewShortcut)studioHandler)([event.characters characterAtIndex:0])) {
            return nil;
        }
        if (window != VMDStudio && !composing &&
            (event.keyCode == 51 || event.keyCode == 117) && format(127, shift)) return nil;
        // These values are the corresponding vlang/ui KeyCode values.
        int navigationKey = 0;
        switch (event.keyCode) {
            case 53: navigationKey = 256; break;
            case 36: case 76: navigationKey = 257; break;
            case 48: navigationKey = 258; break;
            case 124: navigationKey = 262; break;
            case 123: navigationKey = 263; break;
            case 125: navigationKey = 264; break;
            case 126: navigationKey = 265; break;
        }
        if (!composing && navigationKey &&
            ((!shift && search(navigationKey)) || (window != VMDStudio && slash(navigationKey, shift)))) {
            return nil;
        }
        if (shift || window == VMDStudio) {
            return event;
        }
        if (!composing && (key == 27 || (key >= 'A' && key <= 'Z') ||
            (key >= 'a' && key <= 'z')) && review(key)) {
            return nil;
        }
        bool vertical = key == NSUpArrowFunctionKey || key == NSDownArrowFunctionKey;
        bool horizontal = key == NSLeftArrowFunctionKey || key == NSRightArrowFunctionKey;
        if (!composing && (vertical || horizontal) &&
            move(key == NSUpArrowFunctionKey || key == NSLeftArrowFunctionKey ? -1 : 1, vertical)) {
            return nil;
        }
        return event;
    });
}

@interface VMDGlassBackdrop : NSView
- (void)showHighlightInRect:(NSRect)target radius:(CGFloat)radius intensity:(CGFloat)intensity;
@end

@implementation VMDGlassBackdrop {
    CAGradientLayer *_highlight;
}

- (NSView *)hitTest:(NSPoint)point {
    return nil;
}

- (void)showHighlightInRect:(NSRect)target radius:(CGFloat)radius intensity:(CGFloat)intensity {
    BOOL visible = !NSIsEmptyRect(target);
    if (!_highlight && !visible) {
        return;
    }
    if (!_highlight) {
        self.wantsLayer = YES;
        _highlight = [CAGradientLayer layer];
        _highlight.opacity = 0;
        _highlight.zPosition = 1;
        _highlight.borderWidth = 0.5;
        [self.layer addSublayer:_highlight];
    }
    BOOL moving = _highlight.opacity > 0;
    if (visible == moving && (!visible || NSEqualRects(_highlight.frame, target))) {
        return;
    }
    BOOL reduceMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    CALayer *current = _highlight.presentationLayer ?: _highlight;
    NSPoint oldPosition = current.position;
    NSRect oldBounds = current.bounds;
    float oldOpacity = current.opacity;
    [_highlight removeAllAnimations];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (visible) {
        BOOL dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:
            @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
        NSColor *top = [NSColor colorWithWhite:(dark ? 1 : 0) alpha:intensity * (dark ? 0.25 : 0.10)];
        NSColor *bottom = [NSColor colorWithWhite:(dark ? 1 : 0) alpha:intensity * (dark ? 0.10 : 0.045)];
        _highlight.colors = @[ (id)top.CGColor, (id)bottom.CGColor ];
        _highlight.borderColor = top.CGColor;
        _highlight.frame = target;
        _highlight.cornerRadius = radius;
    }
    _highlight.opacity = visible ? 1 : 0;
    [CATransaction commit];
    if (reduceMotion) {
        return;
    }
    NSMutableArray<CABasicAnimation *> *animations = [NSMutableArray array];
    if (moving && visible) {
        CABasicAnimation *position = [CABasicAnimation animationWithKeyPath:@"position"];
        position.fromValue = [NSValue valueWithPoint:oldPosition];
        [animations addObject:position];
        CABasicAnimation *bounds = [CABasicAnimation animationWithKeyPath:@"bounds"];
        bounds.fromValue = [NSValue valueWithRect:oldBounds];
        [animations addObject:bounds];
    }
    CABasicAnimation *opacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
    opacity.fromValue = @(oldOpacity);
    [animations addObject:opacity];
    CAAnimationGroup *transition = [CAAnimationGroup animation];
    transition.animations = animations;
    transition.duration = moving && visible ? 0.19 : 0.12;
    transition.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    for (CABasicAnimation *animation in animations) {
        animation.duration = transition.duration;
    }
    [_highlight addAnimation:transition forKey:@"hover"];
}
@end

@interface VMDSelectionGlass : VMDGlassBackdrop
- (void)updateHoverAtWindowPoint:(NSPoint)windowPoint;
@end

@implementation VMDSelectionGlass
- (void)updateHoverAtWindowPoint:(NSPoint)windowPoint {
    NSView *menu = self.superview.superview;
    NSPoint point = [menu convertPoint:windowPoint fromView:nil];
    for (NSView *child in menu.subviews) {
        if ([child isKindOfClass:[NSButton class]] && ((NSButton *)child).enabled &&
            !child.hidden && NSMouseInRect(point, child.frame, menu.flipped)) {
            NSRect rect = [self convertRect:child.frame fromView:menu];
            [self showHighlightInRect:NSInsetRect(rect, 2, 0) radius:NSHeight(rect) / 2 intensity:1.0];
            return;
        }
    }
    [self showHighlightInRect:NSZeroRect radius:0 intensity:1.0];
}

@end

static NSView *vmd_selection_glass_host(NSWindow *window) {
    for (NSView *menu in window.contentView.subviews) {
        if ([menu.identifier isEqualToString:@"selection-actions"]) {
            for (NSView *host in menu.subviews) {
                if ([host.identifier isEqualToString:@"selection-actions-glass"]) {
                    return host;
                }
            }
        }
    }
    return nil;
}

static void vmd_observe_selection_hover(NSWindow *window) {
    VMDWindowObservers *observers = vmd_window_observers(window);
    if (!observers || observers->selectionHover) return;
    observers->selectionHover = YES;
    vmd_add_event_monitor(window,
        NSEventMaskMouseMoved | NSEventMaskMouseExited | NSEventMaskLeftMouseDragged |
        NSEventMaskRightMouseDown, ^NSEvent *(NSEvent *event) {
        if (event.window != window) return event;
        VMDSelectionGlass *glass = (VMDSelectionGlass *)vmd_selection_glass_host(window).subviews.firstObject;
        if ([glass isKindOfClass:[VMDSelectionGlass class]]) {
            [glass updateHoverAtWindowPoint:event.locationInWindow];
        }
        return event;
    });
}

static void vmd_install_glass_material(NSView *host, CGFloat radius, BOOL selectionMenu, BOOL subdued) {
    Class backdropClass = selectionMenu ? [VMDSelectionGlass class] : [VMDGlassBackdrop class];
    NSView *existing = host.subviews.firstObject;
    if ([existing isMemberOfClass:backdropClass]) {
        if (selectionMenu) {
            [(VMDSelectionGlass *)existing updateHoverAtWindowPoint:host.window.mouseLocationOutsideOfEventStream];
        }
        return;
    }
    if ([existing isKindOfClass:[VMDGlassBackdrop class]]) {
        [existing removeFromSuperview];
    }
    NSRect frame = host.bounds;
    VMDGlassBackdrop *backdrop = [[backdropClass alloc] initWithFrame:frame];
    backdrop.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [backdrop setAccessibilityElement:NO];
    NSView *effect = nil;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (!subdued) {
        if (@available(macOS 26.0, *)) {
            NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:frame];
            glass.cornerRadius = radius;
            effect = glass;
        }
    }
#endif
    if (!effect) {
        NSVisualEffectView *frost = [[NSVisualEffectView alloc] initWithFrame:frame];
        frost.material = NSVisualEffectMaterialTitlebar;
        frost.blendingMode = NSVisualEffectBlendingModeWithinWindow;
        frost.wantsLayer = YES;
        frost.layer.cornerRadius = radius;
        frost.layer.masksToBounds = YES;
        if (subdued) {
            frost.alphaValue = 0.65;
        }
        effect = frost;
    }
    effect.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [backdrop addSubview:effect];
    [host addSubview:backdrop positioned:NSWindowBelow relativeTo:nil];
    if (selectionMenu) {
        vmd_observe_selection_hover(host.window);
        [(VMDSelectionGlass *)backdrop updateHoverAtWindowPoint:host.window.mouseLocationOutsideOfEventStream];
    }
    [effect release];
    [backdrop release];
}

static void vmd_install_glass(NSView *host, CGFloat radius, BOOL selectionMenu) {
    vmd_install_glass_material(host, radius, selectionMenu, NO);
}

static void vmd_install_search_panel_material(NSView *host) {
    if ([host.subviews.firstObject isKindOfClass:[VMDGlassBackdrop class]]) {
        return;
    }
    NSRect frame = host.bounds;
    VMDGlassBackdrop *backdrop = [[VMDGlassBackdrop alloc] initWithFrame:frame];
    backdrop.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [backdrop setAccessibilityElement:NO];
    NSVisualEffectView *material = [[NSVisualEffectView alloc] initWithFrame:frame];
    material.material = NSVisualEffectMaterialPopover;
    material.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    material.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    material.wantsLayer = YES;
    material.layer.cornerRadius = 16;
    material.layer.masksToBounds = YES;
    [backdrop addSubview:material];
    [host addSubview:backdrop positioned:NSWindowBelow relativeTo:nil];
    [material release];
    [backdrop release];
}

static void vmd_install_visible_review_glass(NSView *view) {
    if ([view.identifier isEqualToString:@"review-panel-list"] && [view isKindOfClass:[NSScrollView class]]) {
        NSView *document = ((NSScrollView *)view).documentView;
        NSRect visible = document.visibleRect;
        for (NSView *card in document.subviews) {
            if (![card.identifier hasPrefix:@"review-card:"]) {
                continue;
            }
            if (!NSIntersectsRect(card.frame, visible)) {
                NSView *host = card.subviews.firstObject;
                NSView *backdrop = host.subviews.firstObject;
                if ([host.identifier hasPrefix:@"review-card-glass:"] &&
                    [backdrop isKindOfClass:[VMDGlassBackdrop class]]) {
                    [backdrop removeFromSuperview];
                }
                continue;
            }
            for (NSView *host in card.subviews) {
                if ([host.identifier hasPrefix:@"review-card-glass:"]) {
                    vmd_install_glass_material(host, 12, NO, YES);
                    break;
                }
            }
        }
        return;
    }
    for (NSView *child in view.subviews) {
        vmd_install_visible_review_glass(child);
    }
}

static NSView *vmd_review_sidebar(NSWindow *window) {
    for (NSView *child in window.contentView.subviews) {
        if ([child.identifier isEqualToString:@"right-sidebar"]) {
            return child;
        }
    }
    return nil;
}

static void vmd_update_review_hover(NSWindow *window, NSView *sidebar, NSPoint point, BOOL active) {
    static char hoverKey;
    VMDGlassBackdrop *previous = objc_getAssociatedObject(window, &hoverKey);
    VMDGlassBackdrop *next = nil;
    if (active && sidebar && NSMouseInRect([sidebar convertPoint:point fromView:nil], sidebar.bounds, sidebar.flipped)) {
        NSView *content = window.contentView;
        NSPoint hitPoint = [content.superview convertPoint:point fromView:nil];
        for (NSView *hit = [content hitTest:hitPoint]; hit && hit != sidebar; hit = hit.superview) {
            if ([hit.identifier hasPrefix:@"review-card:"]) {
                NSView *host = hit.subviews.firstObject;
                NSView *backdrop = host.subviews.firstObject;
                if ([host.identifier hasPrefix:@"review-card-glass:"] &&
                    [backdrop isKindOfClass:[VMDGlassBackdrop class]]) {
                    next = (VMDGlassBackdrop *)backdrop;
                }
                break;
            }
        }
    }
    if (previous != next) {
        [previous showHighlightInRect:NSZeroRect radius:0 intensity:0.45];
        objc_setAssociatedObject(window, &hoverKey, next, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (next) {
        [next showHighlightInRect:NSInsetRect(next.bounds, 1, 1) radius:11 intensity:0.45];
    }
}

static void vmd_update_review_glass(void *object) {
    NSWindow *window = object;
    if (!window) {
        return;
    }
    NSView *sidebar = vmd_review_sidebar(window);
    if (sidebar) {
        vmd_install_visible_review_glass(sidebar);
    }
    vmd_update_review_hover(window, sidebar, window.mouseLocationOutsideOfEventStream, window.isKeyWindow);
}

typedef void (*VMDTablePointer)(double, double);

static void vmd_observe_table_pointer(void *object, void *handler) {
    NSWindow *window = object;
    VMDTablePointer pointer = (VMDTablePointer)handler;
    if (!window) {
        return;
    }
    window.acceptsMouseMovedEvents = YES;
    NSView *content = window.contentView;
    NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
        owner:content userInfo:nil];
    [content addTrackingArea:area];
    [area release];
    vmd_add_event_monitor(window, NSEventMaskMouseMoved | NSEventMaskMouseExited, ^NSEvent *(NSEvent *event) {
        if (event.window == window) {
            NSView *view = window.contentView;
            NSPoint point = [view convertPoint:event.locationInWindow fromView:nil];
            pointer(point.x, view.isFlipped ? point.y : NSHeight(view.bounds) - point.y);
            vmd_update_review_hover(window, vmd_review_sidebar(window), event.locationInWindow, window.isKeyWindow);
        }
        return event;
    });
    vmd_add_window_notification(window, NSWindowDidResignKeyNotification, ^(NSNotification *notification) {
        pointer(-1, -1);
        vmd_update_review_hover(window, nil, NSZeroPoint, NO);
    });
}

static void vmd_update_toolbar_glass(void *object) {
    NSWindow *window = object;
    vmd_update_review_glass(window);
    NSView *selectionHost = vmd_selection_glass_host(window);
    if (selectionHost) {
        vmd_install_glass(selectionHost, 18, YES);
    }
    for (NSView *bar in window.contentView.subviews) {
        if ([bar.identifier isEqualToString:@"visual-table-menu"]) {
            for (NSView *surface in bar.subviews) {
                if ([surface.identifier isEqualToString:@"visual-table-menu:component:menu:0"]) {
                    for (NSView *host in surface.subviews) {
                        if ([host.identifier isEqualToString:@"table-menu-glass"]) {
                            vmd_install_glass(host, 14, NO);
                            break;
                        }
                    }
                    break;
                }
            }
            continue;
        }
        if ([bar.identifier isEqualToString:@"slash-menu"]) {
            for (NSView *host in bar.subviews) {
                if ([host.identifier isEqualToString:@"slash-menu-glass"]) {
                    vmd_install_glass(host, 14, NO);
                    break;
                }
            }
            continue;
        }
        if (![bar.identifier isEqualToString:@"document-header"] &&
            ![bar.identifier isEqualToString:@"document-footer"] &&
            ![bar.identifier isEqualToString:@"welcome-actions"] &&
            ![bar.identifier isEqualToString:@"workspace-search"] &&
            ![bar.identifier isEqualToString:@"plugin-studio"] &&
            ![bar.identifier isEqualToString:@"table-menu-trigger"] &&
            ![bar.identifier isEqualToString:@"right-sidebar"]) {
            continue;
        }
        for (NSView *host in bar.subviews) {
            if ([host.identifier isEqualToString:@"review:track"]) {
                [host setAccessibilityElement:YES];
            } else if ([bar.identifier isEqualToString:@"workspace-search"] &&
                       [host.identifier isEqualToString:@"workspace-search-material"]) {
                vmd_install_search_panel_material(host);
            } else if ([host.identifier hasPrefix:@"toolbar-glass-"]) {
                vmd_install_glass(host, NSHeight(host.bounds) / 2, NO);
            }
        }
    }
}

@interface VMDMenuSelection : NSObject {
@public
    NSInteger selectedTag;
}
- (void)selectItem:(NSMenuItem *)item;
@end

@implementation VMDMenuSelection
- (void)selectItem:(NSMenuItem *)item {
    selectedTag = item.tag;
}
@end

static void vmd_bind_menu_selection(NSMenu *menu, VMDMenuSelection *selection) {
    menu.autoenablesItems = NO;
    for (NSMenuItem *item in menu.itemArray) {
        if (item.submenu) {
            vmd_bind_menu_selection(item.submenu, selection);
        } else if (!item.isSeparatorItem) {
            item.target = selection;
            item.action = @selector(selectItem:);
        }
    }
}

static NSInteger vmd_run_workspace_menu(void *windowObject, void *menuObject, double x, double y) {
    NSWindow *window = windowObject;
    NSView *view = window.contentView;
    NSMenu *menu = menuObject;
    if (!view) {
        return 0;
    }
    VMDMenuSelection *selection = [[VMDMenuSelection alloc] init];
    vmd_bind_menu_selection(menu, selection);
    NSRect bounds = view.bounds;
    NSPoint anchor = NSMakePoint(NSMinX(bounds) + x, view.isFlipped ? NSMinY(bounds) + y : NSMaxY(bounds) - y);
    [menu popUpMenuPositioningItem:nil atLocation:anchor inView:view];
    NSInteger tag = selection->selectedTag;
    [selection release];
    return tag;
}

typedef bool (*VMDTabContextClick)(void *, void *);

static void vmd_observe_tab_context_clicks(void *windowObject, void *handler) {
    NSWindow *window = windowObject;
    VMDTabContextClick contextClick = (VMDTabContextClick)handler;
    if (!window) {
        return;
    }
    vmd_add_event_monitor(window, NSEventMaskRightMouseDown | NSEventMaskLeftMouseDown, ^NSEvent *(NSEvent *event) {
        if (event.window != window || (event.type == NSEventTypeLeftMouseDown &&
                                      !(event.modifierFlags & NSEventModifierFlagControl))) {
            return event;
        }
        NSView *content = window.contentView;
        NSPoint point = [content.superview convertPoint:event.locationInWindow fromView:nil];
        for (NSView *hit = [content hitTest:point]; hit && hit != content; hit = hit.superview) {
            if (hit.identifier.length && contextClick(event, hit.identifier)) {
                return nil;
            }
        }
        return event;
    });
}

static NSInteger vmd_run_tab_context_menu(void *eventObject, void *menuObject) {
    NSEvent *event = eventObject;
    NSMenu *menu = menuObject;
    VMDMenuSelection *selection = [[VMDMenuSelection alloc] init];
    vmd_bind_menu_selection(menu, selection);
    NSView *root=event.window.contentView;
    NSPoint p=[root.superview convertPoint:event.locationInWindow fromView:nil];
    for (NSView *hit=[root hitTest:p];hit && hit!=root;hit=hit.superview) {
        if (![hit isKindOfClass:NSTextView.class]) continue;
        NSMenu *standard=[hit menuForEvent:event];
        if (standard.numberOfItems) {
            [menu addItem:[NSMenuItem separatorItem]];
            for (NSMenuItem *action in standard.itemArray) {
                [menu addItem:[[action copy] autorelease]];
            }
        }
        break;
    }
    [NSMenu popUpContextMenu:menu withEvent:event forView:root];
    NSInteger tag = selection->selectedTag;
    [selection release];
    return tag;
}

static double vmd_seconds_since_input(void) {
    return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,
                                                  kCGAnyInputEventType);
}

static void vmd_schedule_memory_release(void (*release_memory)(void)) {
    static BOOL pending;
    if (pending) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        pending = NO;
        release_memory();
    });
}
