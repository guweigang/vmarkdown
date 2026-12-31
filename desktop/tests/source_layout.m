#import "../source_layout_darwin.h"
#include <assert.h>

@interface SourceFlipped : NSView
@end
@implementation SourceFlipped
- (BOOL)isFlipped { return YES; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,550,300)];
        NSView *doc = [[SourceFlipped alloc] initWithFrame:scroll.bounds];
        scroll.documentView = doc;
        NSView *body = [[SourceFlipped alloc] initWithFrame:NSMakeRect(58,0,492,300)];
        body.identifier = @"markdown-editor:1:component:body";
        [doc addSubview:body];
        NSView *gutter = [[SourceFlipped alloc] initWithFrame:NSMakeRect(0,0,58,300)];
        gutter.identifier = @"markdown-editor:1:component:gutter";
        [doc addSubview:gutter];
        NSView *number = [[NSView alloc] initWithFrame:NSMakeRect(0,0,58,20)];
        number.identifier = @"markdown-editor:1:component:line:369";
        [gutter addSubview:number];
        NSTextView *editor = [[NSTextView alloc] initWithFrame:NSMakeRect(0,8,492,292)];
        editor.verticallyResizable = YES;
        editor.horizontallyResizable = NO;
        editor.font = [NSFont systemFontOfSize:15];
        [body addSubview:editor];
        NSMutableString *source = [NSMutableString string];
        for (int i=1;i<370;i++) [source appendFormat:@"第 %d 行，保留中文和英文 Markdown 🙂。\n",i];
        NSUInteger start = source.length;
        [source appendString:@"![中文图片说明](https://example.org/"];
        for (int i=0;i<120;i++) [source appendString:@"long-unbroken-component%20"];
        [source appendString:@")"];
        for (NSString *tail in @[@"",@"\n"]) {
            editor.string = [source stringByAppendingString:tail];
            editor.selectedRange = NSMakeRange(start,3);
            for (NSNumber *width in @[@550,@1100,@620]) {
                CGFloat w = width.doubleValue;
                [scroll setFrameSize:NSMakeSize(w,300)];
                [doc setFrameSize:NSMakeSize(w,300)];
                [body setFrameSize:NSMakeSize(w-58,300)];
                [editor setFrameSize:NSMakeSize(w-58,292)];
                vmd_fit_source_text(editor);
                NSLayoutManager *manager = editor.layoutManager;
                NSRect line = [manager lineFragmentRectForGlyphAtIndex:[manager glyphIndexForCharacterAtIndex:start] effectiveRange:NULL];
                assert(fabs(NSMinY(number.frame)-NSMinY(line)-8-editor.textContainerOrigin.y)<0.01);
                NSRect last = tail.length ? manager.extraLineFragmentRect :
                    [manager lineFragmentRectForGlyphAtIndex:manager.numberOfGlyphs-1 effectiveRange:NULL];
                CGFloat bottom = NSMaxY(last)+8+editor.textContainerOrigin.y;
                assert(bottom > 300 && NSHeight(doc.frame) >= bottom+11);
                assert(NSHeight(body.frame) == NSHeight(doc.frame) && NSHeight(gutter.frame) == NSHeight(doc.frame));
                [scroll.contentView scrollToPoint:NSMakePoint(0,NSHeight(doc.frame)-300)];
                assert(NSMaxY(scroll.documentVisibleRect) >= bottom);
                assert([editor.string isEqual:[source stringByAppendingString:tail]]);
                assert(NSEqualRanges(editor.selectedRange,NSMakeRange(start,3)));
            }
        }
        puts("PASS: Wrapped Markdown source, line 370, selection and trailing newline at three widths.");
    }
}
