#pragma once
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "formula_preview_darwin.h"

@interface VMDObjectEditor : NSPanel <NSTextFieldDelegate> {
    NSArray *rows;
    NSPopUpButton *picker, *wrap;
    NSScrollView *scroll;
    NSTextView *body;
    NSView *form;
    NSTextField *alt, *width, *height, *caption;
    NSButton *center, *lock;
    NSString *replacement;
    CGFloat aspect;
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
- (void)dealloc {
    [replacement release];
    [super dealloc];
}
- (BOOL)validDimension:(NSTextField *)field {
    NSString *value = field.stringValue;
    return value.length <= 5 && [value rangeOfCharacterFromSet:
        [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location == NSNotFound;
}
- (void)resizePreview:(id)sender {
    CGFloat w = width.intValue, h = height.intValue;
    CGFloat ratio = aspect > 0 ? aspect : 1;
    if (w <= 0) w = h > 0 ? h * ratio : preview.image.size.width;
    if (h <= 0) h = w / ratio;
    if (w <= 0 || h <= 0) {
        preview.frame = NSZeroRect;
        return;
    }
    CGFloat scale = MIN(1, MIN(568 / w, 148 / h));
    w *= scale;
    h *= scale;
    preview.frame = NSMakeRect(center.state ? (568-w)/2 : 0, 145 + (148-h)/2, w, h);
}
- (void)updateDimension:(NSTextField *)field {
    if (lock.state == NSControlStateValueOn && aspect > 0 && [self validDimension:field]) {
        NSTextField *other = field == width ? height : width;
        int value = field.intValue;
        if (value > 0) {
            CGFloat derived = field == width ? value / aspect : value * aspect;
            other.integerValue = MAX(1, (NSInteger)round(derived));
        } else {
            other.stringValue = @"";
        }
    }
    [self resizePreview:nil];
}
- (void)dimensionAction:(NSTextField *)field { [self updateDimension:field]; }
- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == width || notification.object == height) [self updateDimension:notification.object];
}
- (void)toggleLock:(id)sender {
    if (lock.state == NSControlStateValueOn) {
        if (width.intValue > 0 && height.intValue > 0) aspect = width.doubleValue / height.doubleValue;
        else if (preview.image.size.height > 0) aspect = preview.image.size.width / preview.image.size.height;
    }
    [self resizePreview:nil];
}
- (void)replaceImage:(id)sender {
    NSOpenPanel *open = NSOpenPanel.openPanel;
    open.allowedContentTypes = @[UTTypeImage];
    open.canChooseDirectories = NO;
    open.allowsMultipleSelection = NO;
    NSString *currentPath = replacement ?: rows[selected][@"path"];
    if (currentPath.length) {
        open.directoryURL = [NSURL fileURLWithPath:currentPath.stringByDeletingLastPathComponent isDirectory:YES];
    }
    if ([open runModal] != NSModalResponseOK) return;
    NSString *path = open.URL.path;
    NSImage *image = [[[NSImage alloc] initWithContentsOfFile:path] autorelease];
    if (image.size.width <= 0 || image.size.height <= 0) { NSBeep(); return; }
    [replacement release];
    replacement = [path copy];
    preview.image = image;
    aspect = image.size.width / image.size.height;
    if (lock.state == NSControlStateValueOn) {
        if (width.intValue > 0) [self updateDimension:width];
        else if (height.intValue > 0) [self updateDimension:height];
    }
    [self resizePreview:nil];
}
- (void)chooseWrap:(id)sender {
    center.enabled = wrap.indexOfSelectedItem == 0;
    if (!center.enabled) center.state = NSControlStateValueOff;
    [self resizePreview:nil];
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
        NSString *side = row[@"wrap"];
        [wrap selectItemAtIndex:[side isEqualToString:@"left"] ? 1 : [side isEqualToString:@"right"] ? 2 : 0];
        [self chooseWrap:nil];
        width.stringValue = [row[@"width"] intValue] ? [row[@"width"] stringValue] : @"";
        height.stringValue = [row[@"height"] intValue] ? [row[@"height"] stringValue] : @"";
        caption.stringValue = row[@"caption"] ?: @"";
        lock.state = [row[@"ratio_free"] boolValue] ? NSControlStateValueOff : NSControlStateValueOn;
        [replacement release];
        replacement = nil;
        NSString *path = row[@"path"];
        preview.image = path.length ? [[[NSImage alloc] initWithContentsOfFile:path] autorelease] : nil;
        aspect = width.intValue > 0 && height.intValue > 0 ? width.doubleValue / height.doubleValue :
            (preview.image.size.height > 0 ? preview.image.size.width / preview.image.size.height : 0);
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
        || width.intValue != [row[@"width"] intValue] || height.intValue != [row[@"height"] intValue]
        || (lock.state == NSControlStateValueOff) != [row[@"ratio_free"] boolValue]
        || ![caption.stringValue isEqualToString:row[@"caption"] ?: @""] || replacement != nil
        || ![@[@"", @"left", @"right"][wrap.indexOfSelectedItem] isEqualToString:row[@"wrap"]];
}
- (void)accept:(id)sender {
    if ([self.firstResponder respondsToSelector:@selector(hasMarkedText)] &&
        [(id)self.firstResponder hasMarkedText]) return;
    if (form.hidden == NO) {
        NSTextField *invalid = ![self validDimension:width] ? width : ![self validDimension:height] ? height : nil;
        if (invalid) { [self makeFirstResponder:invalid]; NSBeep(); return; }
        NSDictionary *row = rows[selected];
        if ([row[@"caption"] length] && ![caption.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length) {
            [self makeFirstResponder:caption];
            NSBeep();
            return;
        }
    }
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
    form = [[[NSView alloc] initWithFrame:NSMakeRect(26,57,568,300)] autorelease];
    [self.contentView addSubview:form];
    preview = [[[NSImageView alloc] init] autorelease];
    preview.imageScaling = NSImageScaleAxesIndependently;
    [form addSubview:preview];
    alt = [NSTextField textFieldWithString:@""];
    alt.identifier = @"object-alt";
    alt.placeholderString = zh ? @"替代文字" : @"Alternative text";
    alt.frame = NSMakeRect(0,111,568,24);
    [form addSubview:alt];
    caption = [NSTextField textFieldWithString:@""];
    caption.identifier = @"object-caption";
    caption.placeholderString = zh ? @"图题" : @"Figure caption";
    [caption setAccessibilityLabel:caption.placeholderString];
    caption.frame = NSMakeRect(0,78,568,24);
    [form addSubview:caption];
    NSArray *dimensionLabels = zh ? @[@"宽 (px)", @"高 (px)"] : @[@"W (px)", @"H (px)"];
    for (int i = 0; i < 2; i++) {
        CGFloat x = i * 139;
        NSTextField *label = [NSTextField labelWithString:dimensionLabels[i]];
        label.frame = NSMakeRect(x,43,45,22);
        [form addSubview:label];
        NSTextField *field = [NSTextField textFieldWithString:@""];
        field.identifier = i == 0 ? @"object-width" : @"object-height";
        field.placeholderString = zh ? @"自动" : @"Auto";
        field.frame = NSMakeRect(x+50,41,78,24);
        field.delegate = self;
        field.target = self;
        field.action = @selector(dimensionAction:);
        [field setAccessibilityLabel:dimensionLabels[i]];
        [form addSubview:field];
        if (i == 0) width = field; else height = field;
    }
    lock = [NSButton checkboxWithTitle:zh ? @"锁定宽高比" : @"Lock aspect ratio" target:self action:@selector(toggleLock:)];
    lock.identifier = @"object-aspect";
    lock.frame = NSMakeRect(280,41,156,24);
    [form addSubview:lock];
    center = [NSButton checkboxWithTitle:zh ? @"居中" : @"Center" target:self action:@selector(resizePreview:)];
    center.identifier = @"object-center";
    center.frame = NSMakeRect(442,41,110,24);
    [form addSubview:center];
    NSButton *replace = [NSButton buttonWithTitle:zh ? @"替换图片…" : @"Replace Image…" target:self action:@selector(replaceImage:)];
    replace.identifier = @"object-replace";
    replace.frame = NSMakeRect(0,0,148,28);
    [form addSubview:replace];
    wrap = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(168,0,246,28)] autorelease];
    wrap.identifier = @"object-wrap";
    [wrap setAccessibilityLabel:zh ? @"文字环绕" : @"Text wrapping"];
    [wrap addItemsWithTitles:zh ? @[@"独占一行", @"图片靠左，文字环绕", @"图片靠右，文字环绕"] :
        @[@"In line with text", @"Image left, wrap text", @"Image right, wrap text"]];
    wrap.target = self;
    wrap.action = @selector(chooseWrap:);
    [form addSubview:wrap];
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
             @"width":@(width.intValue), @"height":@(height.intValue),
             @"ratio_free":[NSNumber numberWithBool:lock.state==NSControlStateValueOff],
             @"caption":caption.stringValue, @"replacement":replacement ?: @"",
             @"wrap":@[@"", @"left", @"right"][MAX(0, wrap.indexOfSelectedItem)],
             @"center":[NSNumber numberWithBool:center.state==NSControlStateValueOn]};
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
