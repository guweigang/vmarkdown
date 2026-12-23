#pragma once
#import <AppKit/AppKit.h>
#import "formula_preview_darwin.h"

@interface VMDObjectEditor : NSPanel {
    NSArray *rows;
    NSPopUpButton *picker;
    NSScrollView *scroll;
    NSTextView *body;
    NSView *form;
    NSTextField *alt, *pixels;
    NSButton *center;
    NSSlider *width;
    NSImageView *preview;
    WKWebView *mathView;
    NSInteger selected;
    BOOL zh;
}
@end

@implementation VMDObjectEditor
- (void)renderFormula {
    if (!mathView || mathView.hidden || body.hasMarkedText) return;
    NSString *markup = [[[[VMDMathReader alloc] init] autorelease] parse:body.string];
    NSString *content = markup ? [NSString stringWithFormat:@"<math display='block'>%@</math>",markup] :
        (zh ? @"公式尚未完成或含有暂不支持的命令" : @"Incomplete formula or unsupported command");
    NSString *page = [@"<meta charset='utf-8'><meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; style-src 'unsafe-inline'\"><style>:root{color-scheme:light dark}body{font:14px system-ui;text-align:center;padding:12px}math{font-size:26px}</style>" stringByAppendingString:content];
    [mathView loadHTMLString:page baseURL:nil];
}
- (void)formulaChanged:(NSNotification *)note {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(renderFormula) object:nil];
    if (mathView && !mathView.hidden)
        [self performSelector:@selector(renderFormula) withObject:nil afterDelay:0.12 inModes:@[NSModalPanelRunLoopMode]];
}
- (void)resizePreview:(id)sender {
    int w = width.intValue;
    pixels.stringValue = w ? [NSString stringWithFormat:@"%d px",w] : (zh ? @"自动" : @"Auto");
    CGFloat size = MIN(568, (w ?: preview.image.size.width) * 0.5);
    preview.frame = NSMakeRect(center.state ? (568-size)/2 : 0, 98, size, 180);
    preview.imageAlignment = NSImageAlignLeft;
}
- (void)choose:(id)sender {
    if (sender && [self changed]) {
        [picker selectItemAtIndex:selected];
        NSBeep();
        return;
    }
    selected = picker.indexOfSelectedItem;
    NSDictionary *row = rows[selected];
    BOOL image = [row[@"kind"] isEqual:@"image"];
    BOOL formula = [row[@"kind"] isEqual:@"formula"];
    if (formula && !mathView) {
        WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
        config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
        config.defaultWebpagePreferences.allowsContentJavaScript = NO;
        mathView = [[[WKWebView alloc] initWithFrame:NSMakeRect(24,64,572,118) configuration:config] autorelease];
        mathView.identifier = @"formula-preview";
        [self.contentView addSubview:mathView];
    }
    mathView.hidden = !formula;
    scroll.frame = formula ? NSMakeRect(24,192,572,158) : NSMakeRect(24,64,572,286);
    scroll.hidden = image;
    form.hidden = !image;
    if (image) {
        alt.stringValue = row[@"body"];
        center.state = [row[@"center"] boolValue];
        width.maxValue = MAX(1600,[row[@"width"] integerValue]);
        width.integerValue = [row[@"width"] integerValue];
        NSString *path = row[@"path"];
        preview.image = path.length ? [[[NSImage alloc] initWithContentsOfFile:path] autorelease] : nil;
        [self resizePreview:nil];
        [self makeFirstResponder:alt];
    } else {
        body.string = row[@"body"];
        if (formula) [self renderFormula];
        [body.undoManager removeAllActions];
        [self makeFirstResponder:body];
        [body setSelectedRange:NSMakeRange(0,0)];
        [body scrollRangeToVisible:NSMakeRange(0,0)];
    }
}
- (BOOL)changed {
    NSDictionary *row = rows[selected];
    if (form.hidden) return ![body.string isEqual:row[@"body"]];
    return ![alt.stringValue isEqual:row[@"body"]] || center.state != [row[@"center"] boolValue]
        || width.intValue != [row[@"width"] intValue];
}
- (void)accept:(id)sender {
    if ([self.firstResponder respondsToSelector:@selector(hasMarkedText)] &&
        [(id)self.firstResponder hasMarkedText]) return;
    if ([self makeFirstResponder:nil]) [NSApp stopModalWithCode:NSModalResponseOK];
}
- (void)cancelOperation:(id)sender { [NSApp stopModalWithCode:NSModalResponseCancel]; }
- (NSDictionary *)edit:(NSArray *)input initial:(NSInteger)index chinese:(BOOL)chinese {
    rows = input;
    zh = chinese;
    self.releasedWhenClosed = NO;
    self.title = zh ? @"编辑图片、公式或代码" : @"Edit Image, Formula or Code";
    picker = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(22,362,576,30)] autorelease];
    picker.identifier = @"object-picker";
    picker.target = self;
    picker.action = @selector(choose:);
    picker.toolTip = zh ? @"请先应用或取消当前修改，再切换对象" : @"Apply or cancel changes before switching objects";
    for (NSDictionary *row in rows) {
        NSString *kind = row[@"kind"];
        NSString *label = [kind isEqual:@"code"] ? (zh ? @"代码" : @"Code") :
            [kind isEqual:@"image"] ? (zh ? @"图片" : @"Image") : (zh ? @"公式" : @"Formula");
        NSString *sample = [kind isEqual:@"image"] ? row[@"url"] : row[@"body"];
        sample = [[sample substringToIndex:MIN(80,sample.length)] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
        [picker addItemWithTitle:[NSString stringWithFormat:@"%ld   %@ %@   %@",(long)picker.numberOfItems+1,label,row[@"title"],sample]];
    }
    [self.contentView addSubview:picker];
    scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(24,64,572,286)] autorelease];
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    body = [[[NSTextView alloc] initWithFrame:scroll.contentView.bounds] autorelease];
    body.identifier = @"object-body";
    body.richText = NO;
    body.allowsUndo = YES;
    body.font = [NSFont monospacedSystemFontOfSize:14 weight:NSFontWeightRegular];
    body.textContainerInset = NSMakeSize(8,8);
    body.automaticQuoteSubstitutionEnabled = NO;
    body.automaticDashSubstitutionEnabled = NO;
    body.automaticTextReplacementEnabled = NO;
    body.automaticSpellingCorrectionEnabled = NO;
    scroll.documentView = body;
    [self.contentView addSubview:scroll];
    form = [[[NSView alloc] initWithFrame:NSMakeRect(26,64,568,286)] autorelease];
    [self.contentView addSubview:form];
    preview = [[[NSImageView alloc] init] autorelease];
    preview.imageScaling = NSImageScaleProportionallyUpOrDown;
    [form addSubview:preview];
    alt = [NSTextField textFieldWithString:@""];
    alt.identifier = @"object-alt";
    alt.placeholderString = zh ? @"替代文字" : @"Alternative text";
    alt.frame = NSMakeRect(0,62,568,24);
    [form addSubview:alt];
    width = [NSSlider sliderWithValue:0 minValue:0 maxValue:1600 target:self action:@selector(resizePreview:)];
    width.identifier = @"object-width";
    width.frame = NSMakeRect(0,30,336,24);
    [width setAccessibilityLabel:zh ? @"图片宽度" : @"Image width"];
    [form addSubview:width];
    pixels = [NSTextField labelWithString:@""];
    pixels.frame = NSMakeRect(350,30,90,22);
    [form addSubview:pixels];
    center = [NSButton checkboxWithTitle:zh ? @"居中" : @"Center" target:self action:@selector(resizePreview:)];
    center.identifier = @"object-center";
    center.frame = NSMakeRect(458,30,110,24);
    [form addSubview:center];
    NSTextField *note = [NSTextField labelWithString:zh ? @"最左为自动宽度。调整尺寸或居中将使用 HTML 图片标签。" : @"Slide left for auto width. Resizing or centering uses HTML image tags."];
    note.frame = NSMakeRect(0,0,568,22);
    note.textColor = NSColor.secondaryLabelColor;
    [form addSubview:note];
    for (int i=0;i<2;i++) {
        NSButton *button = [NSButton buttonWithTitle:i ? (zh ? @"应用" : @"Apply") : (zh ? @"取消" : @"Cancel")
            target:self action:i ? @selector(accept:) : @selector(cancelOperation:)];
        button.identifier = i ? @"object-save" : @"object-cancel";
        button.frame = NSMakeRect(390+106*i,14,104,34);
        button.keyEquivalent = i ? @"\r" : @"\033";
        button.keyEquivalentModifierMask = i ? NSEventModifierFlagCommand : 0;
        [self.contentView addSubview:button];
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(formulaChanged:) name:NSTextDidChangeNotification object:body];
    [picker selectItemAtIndex:index];
    [self choose:nil];
    [self center];
    NSInteger result = [NSApp runModalForWindow:self];
    [NSNotificationCenter.defaultCenter removeObserver:self name:NSTextDidChangeNotification object:body];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(renderFormula) object:nil];
    [self orderOut:nil];
    if (result != NSModalResponseOK || ![self changed]) return nil;
    return @{@"index":@(selected),@"body":form.hidden ? body.string : alt.stringValue,
             @"width":@(width.intValue),@"center":[NSNumber numberWithBool:center.state==NSControlStateValueOn]};
}
@end

static const char *vmd_edit_object(const char *data, int index, bool chinese) {
    NSArray *input = [NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (index < 0 || index >= input.count) return NULL;
    VMDObjectEditor *panel = [[VMDObjectEditor alloc] initWithContentRect:NSMakeRect(0,0,620,410)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSDictionary *result = [panel edit:input initial:index chinese:chinese];
    NSData *encoded = result ? [NSJSONSerialization dataWithJSONObject:result options:0 error:nil] : nil;
    [panel release];
    return encoded ? [[[NSString alloc] initWithData:encoded encoding:NSUTF8StringEncoding] autorelease].UTF8String : NULL;
}
