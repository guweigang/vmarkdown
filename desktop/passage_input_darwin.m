#import "document_selection_darwin.h"
#import "pinyin_focus_darwin.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

typedef void (*VMDPassageInputCommit)(const char *, const char *);
static VMDPassageInputCommit VMDCommitPassageInput;
static const char VMDResumedPassageComposition;

@interface VMDPassageInputView : NSTextView
- (void)resumePassageInput:(NSNotification *)notification;
@end

@implementation VMDPassageInputView

// The proxy sits below the highlighted passage. AppKit adds its own
// insertion indicator there even with no marked text. Keep the responder
// and its IME geometry live, but only show the proxy while composing.
- (void)unmarkText {
    [super unmarkText];
    self.alphaValue = 0;
}

- (void)selectAll:(id)sender {
    if (!vmd_select_body(self)) [super selectAll:sender];
}

- (void)resumePassageInput:(NSNotification *)notification {
    if (self.hasMarkedText && self.window.firstResponder == self) {
        objc_setAssociatedObject(self, &VMDResumedPassageComposition, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self.inputContext invalidateCharacterCoordinates];
    }
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [super dealloc];
}

- (void)setMarkedText:(id)value selectedRange:(NSRange)selection replacementRange:(NSRange)replacement {
    NSString *text = [value isKindOfClass:NSAttributedString.class] ? [value string] : value;
    NSRange marked = self.markedRange;
    if (!self.hasMarkedText || ![[self.string substringWithRange:marked] isEqualToString:text]) {
        objc_setAssociatedObject(self, &VMDResumedPassageComposition, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [super setMarkedText:value selectedRange:selection replacementRange:replacement];
    self.alphaValue = self.hasMarkedText ? 1 : 0;
}

- (void)insertText:(id)value replacementRange:(NSRange)range {
    self.alphaValue = 0;
    if (vmd_cancel_pinyin_flush(self, value)) {
        [super insertText:@"" replacementRange:range];
        if (VMDCommitPassageInput) VMDCommitPassageInput(self.identifier.UTF8String, NULL);
        return;
    }
    if (!self.window.isKeyWindow || self.window.firstResponder != self) {
        [super insertText:@"" replacementRange:range];
        return;
    }
    NSString *text = [value isKindOfClass:NSAttributedString.class] ? [value string] : value;
    NSEvent *event = NSApp.currentEvent;
    NSString *key = event.type == NSEventTypeKeyDown ? event.charactersIgnoringModifiers : nil;
    BOOL choosing = event.type == NSEventTypeKeyDown &&
        !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption)) &&
        key.length == 1 && [@" 0123456789" containsString:key];
    BOOL resumed = [objc_getAssociatedObject(self, &VMDResumedPassageComposition) boolValue];
    if (choosing && resumed && self.hasMarkedText) {
        NSString *marked = [self.string substringWithRange:self.markedRange];
        NSCharacterSet *phonetic = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ' "];
        // After switching apps Pinyin can close its candidate list and
        // explicitly insert the phonetics on a candidate-selection key.
        // That must not replace the highlighted document passage.
        if (marked.length && [marked rangeOfCharacterFromSet:phonetic.invertedSet].location == NSNotFound &&
            [[marked stringByReplacingOccurrencesOfString:@" " withString:@""] isEqualToString:text]) {
            objc_setAssociatedObject(self, &VMDResumedPassageComposition, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [super insertText:@"" replacementRange:range];
            if (VMDCommitPassageInput) VMDCommitPassageInput(self.identifier.UTF8String, NULL);
            return;
        }
    }
    objc_setAssociatedObject(self, &VMDResumedPassageComposition, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [super insertText:value replacementRange:range];
    if (text.length && !self.hasMarkedText && self.window.isKeyWindow &&
        self.window.firstResponder == self && VMDCommitPassageInput) {
        // A marked-text change can briefly expose phonetics. Use the text
        // AppKit explicitly inserted rather than reading the field's buffer.
        VMDCommitPassageInput(self.identifier.UTF8String, text.UTF8String);
    }
}

@end

static void vmd_prepare_passage_input(void *view, VMDPassageInputCommit commit) {
    VMDCommitPassageInput = commit;
    NSTextView *editor = view;
    editor.alphaValue = editor.hasMarkedText ? 1 : 0;
    if (object_getClass(editor) != VMDPassageInputView.class) {
        object_setClass(editor, VMDPassageInputView.class);
        [NSNotificationCenter.defaultCenter addObserver:editor selector:@selector(resumePassageInput:)
            name:NSWindowDidBecomeKeyNotification object:editor.window];
    }
}
