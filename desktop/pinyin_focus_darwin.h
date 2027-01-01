#import <AppKit/AppKit.h>
#import <objc/runtime.h>

// Input-source switchers can flush the raw phonetics on Cmd-Tab release.
// Only guard an existing composition across focus loss, never a user keydown.
static const char VMDSuspendedPinyin;
static void vmd_suspend_pinyin(NSTextView *view) {
    if (view.hasMarkedText) {
        objc_setAssociatedObject(view, &VMDSuspendedPinyin, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL vmd_cancel_pinyin_flush(NSTextView *view, id value) {
    if (!objc_getAssociatedObject(view, &VMDSuspendedPinyin)) return NO;
    objc_setAssociatedObject(view, &VMDSuspendedPinyin, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!view.hasMarkedText || NSApp.currentEvent.type != NSEventTypeAppKitDefined) return NO;
    NSString *text = [value isKindOfClass:NSAttributedString.class] ? [value string] : value;
    NSString *marked = [view.string substringWithRange:view.markedRange];
    NSCharacterSet *letters = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ' "];
    return marked.length && [marked rangeOfCharacterFromSet:letters.invertedSet].location == NSNotFound &&
        [[marked stringByReplacingOccurrencesOfString:@" " withString:@""] isEqualToString:text];
}
