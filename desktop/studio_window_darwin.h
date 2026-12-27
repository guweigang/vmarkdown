#pragma once
#import "studio_display_darwin.h"
#import <AppKit/AppKit.h>

// Each tab owns its view tree, including TextKit's undo manager. Only the
// selected tree participates in layout and event registration.
@interface VMDStudioRoot : NSView
@end
@implementation VMDStudioRoot
- (BOOL)isFlipped { return YES; }
@end

static NSWindow *VMDStudio;
static NSMutableDictionary *VMDStudioRoots;
static void (*VMDStudioEvent)(int);

@interface VMDStudioDelegate : NSObject <NSWindowDelegate>
@end
@implementation VMDStudioDelegate
- (BOOL)windowShouldClose:(NSWindow *)window {
    VMDStudioEvent(0);
    return NO; // Hide the session. Closing individual tabs discards their buffers.
}
- (void)windowDidBecomeKey:(NSNotification *)note { VMDStudioEvent(1); }
- (void)windowDidResignKey:(NSNotification *)note { [VMDHover dismiss]; VMDStudioEvent(1); }
- (void)windowDidResize:(NSNotification *)note { [VMDHover dismiss]; VMDStudioEvent(2); }
@end

static void *vmd_studio_window(void) { return VMDStudio; }
static bool vmd_studio_key(void) { return VMDStudio.isKeyWindow; }
static void *vmd_studio_create(void *event) {
    VMDStudioEvent = event;
    VMDStudioRoots = [NSMutableDictionary new];
    VMDStudio = [[NSClassFromString(@"UI2Window") alloc] initWithContentRect:NSMakeRect(0, 0, 1160, 760)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
            NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    VMDStudio.appearance = NSApp.appearance;
    VMDStudio.releasedWhenClosed = NO;
    VMDStudio.tabbingMode = NSWindowTabbingModeDisallowed;
    VMDStudio.contentMinSize = NSMakeSize(800, 470);
    [VMDStudio center];
    [VMDStudio setFrameUsingName:@"VMDPluginStudio"];
    [VMDStudio setFrameAutosaveName:@"VMDPluginStudio"];
    static VMDStudioDelegate *delegate;
    delegate = [VMDStudioDelegate new];
    VMDStudio.delegate = delegate;
    return VMDStudio;
}
static void vmd_studio_select(int number) {
    NSView *root = VMDStudioRoots[@(number)];
    if (!root) {
        root = [[[VMDStudioRoot alloc] initWithFrame:VMDStudio.contentView.bounds] autorelease];
        VMDStudioRoots[@(number)] = root;
    }
    if (VMDStudio.contentView != root) {
        vmd_code_watch(nil);
        [VMDStudio makeFirstResponder:nil];
        VMDStudio.contentView = root;
    }
    [VMDStudio makeKeyAndOrderFront:nil];
}
static void vmd_studio_forget(int number) { [VMDStudioRoots removeObjectForKey:@(number)]; }
static void vmd_studio_title(const char *title, bool dirty) {
    VMDStudio.title = [NSString stringWithUTF8String:title];
    VMDStudio.documentEdited = dirty;
}
static void vmd_studio_return(void *mainWindow, bool hide) {
    if (hide) { vmd_code_watch(nil); [VMDStudio orderOut:nil]; }
    [(NSWindow *)mainWindow makeKeyAndOrderFront:nil];
}
