static NSMenu *vmd_test_menu(NSString *title) {
    return [NSApp.mainMenu itemWithTitle:title].submenu;
}

static bool vmd_test_run_plugin_item(NSMenu *menu, NSString *title) {
    for (NSMenuItem *item in menu.itemArray) {
        if (!item.enabled) continue;
        if (item.submenu) {
            if (vmd_test_run_plugin_item(item.submenu, title)) return true;
        } else if ([item.title isEqualToString:title]) {
            [menu performActionForItemAtIndex:[menu indexOfItem:item]];
            return true;
        }
    }
    return false;
}

static bool vmd_test_run_plugin(const char *title) {
    NSMenu *menu = vmd_test_menu(@"Plugins") ?: vmd_test_menu(@"插件");
    return vmd_test_run_plugin_item(menu, [NSString stringWithUTF8String:title]);
}

static bool vmd_test_view_command(const char *english, const char *chinese) {
    NSMenu *menu = vmd_test_menu(@"View") ?: vmd_test_menu(@"视图");
    NSMenuItem *item = [menu itemWithTitle:[NSString stringWithUTF8String:english]]
        ?: [menu itemWithTitle:[NSString stringWithUTF8String:chinese]];
    if (!item || !item.enabled) {
        return false;
    }
    [menu performActionForItemAtIndex:[menu indexOfItem:item]];
    return true;
}

static bool vmd_test_select_language(bool english) {
    NSMenu *menu = vmd_test_menu(@"Language") ?: vmd_test_menu(@"语言");
    NSMenuItem *item = [menu itemWithTitle:english ? @"English" : @"简体中文"];
    if (!item) {
        return false;
    }
    [menu performActionForItemAtIndex:[menu indexOfItem:item]];
    return true;
}

static bool vmd_test_open_about(bool english) {
    NSMenu *bar = NSApp.mainMenu;
    if (bar.numberOfItems == 0) return false;
    NSMenu *appMenu = [bar itemAtIndex:0].submenu;
    NSMenuItem *item = [appMenu itemWithTitle:english ? @"About MarkDocX" : @"关于 MarkDocX"];
    if (!item || !item.enabled || [appMenu indexOfItem:item] != 0) return false;
    [appMenu performActionForItemAtIndex:0];
    return true;
}

static bool vmd_test_about_contents(void *handle, const char *version, const char *date) {
    NSWindow *window = handle;
    NSView *page = vmd_test_view(window.contentView, @"about-page");
    if (!page) {
        fprintf(stderr, "Missing About page view.\n");
        return false;
    }
    NSImageView *logo = (NSImageView *)vmd_test_view(page, @"about-logo");
    NSView *back = vmd_test_view(page, @"about-back");
    NSButton *zoom = [window standardWindowButton:NSWindowZoomButton];
    if (!back || (zoom && !zoom.hiddenOrHasHiddenAncestor &&
        NSMinX([back convertRect:back.bounds toView:nil]) <= NSMaxX([zoom convertRect:zoom.bounds toView:nil]))) return false;
    NSImageView *backArrow = nil;
    NSTextField *backLabel = nil;
    for (NSView *child in back.subviews) {
        if ([child isKindOfClass:NSImageView.class]) backArrow = (NSImageView *)child;
        if ([child isKindOfClass:NSTextField.class]) backLabel = (NSTextField *)child;
    }
    NSTextField *product = (NSTextField *)vmd_test_view(page, @"about-wordmark");
    NSTextField *build = (NSTextField *)vmd_test_view(page, @"about-version");
    NSTextField *release = (NSTextField *)vmd_test_view(page, @"about-release");
    NSTextField *powered = (NSTextField *)vmd_test_view(page, @"about-powered");
    NSTextField *copyright = (NSTextField *)vmd_test_view(page, @"about-copyright");
    BOOL valid = [logo isKindOfClass:NSImageView.class] && logo.image.isValid
        && backArrow.image.isValid && backLabel.stringValue.length
        && NSMaxX(backArrow.frame) <= NSMinX(backLabel.frame)
        && [product.stringValue isEqualToString:@"MarkDocX"]
        && [build.stringValue isEqualToString:[NSString stringWithUTF8String:version]]
        && (*date ? [release.stringValue isEqualToString:[NSString stringWithUTF8String:date]] : release == nil)
        && [powered.stringValue isEqualToString:@"Powered by vlang & ui"]
        && [copyright.stringValue isEqualToString:@"© Bullsoft.org"]
        && NSMinY(copyright.frame) > NSMaxY(powered.frame);
    if (!valid) {
        NSLog(@"About image %@; wordmark %@; version %@; date %@; credits %@; copyright %@ at %.1f (after %.1f)",
            logo.image, product.stringValue, build.stringValue, release.stringValue, powered.stringValue,
            copyright.stringValue, NSMinY(copyright.frame), NSMaxY(powered.frame));
    }
    return valid;
}

// Capture what AppKit hands to the browser without launching it in CI.
static bool vmd_test_browser_destination(NSString *expected, void (^action)(void)) {
    __block BOOL openedExpected = NO;
    Method method = class_getInstanceMethod(NSWorkspace.class, @selector(openURL:));
    if (!method) return false;
    IMP intercept = imp_implementationWithBlock(^BOOL(NSWorkspace *workspace, NSURL *url) {
        openedExpected = [url.absoluteString isEqualToString:expected];
        return YES;
    });
    IMP original = method_setImplementation(method, intercept);
    action();
    method_setImplementation(method, original);
    imp_removeBlock(intercept);
    return openedExpected;
}

static bool vmd_test_download_cli(bool english) {
    NSMenu *bar = NSApp.mainMenu;
    NSMenu *application = [bar itemAtIndex:0].submenu;
    NSString *title = english ? @"Download MarkDocX CLI…" : @"下载 MarkDocX CLI…";
    NSString *otherTitle = english ? @"下载 MarkDocX CLI…" : @"Download MarkDocX CLI…";
    NSMenuItem *item = [application itemWithTitle:title];
    NSMenu *help = vmd_test_menu(english ? @"Help" : @"帮助");
    if (!item.enabled || [application itemWithTitle:otherTitle] || [help itemWithTitle:title]) return false;
    return vmd_test_browser_destination(@"https://github.com/guweigang/vmarkdown/releases/latest#assets", ^{
        [application performActionForItemAtIndex:[application indexOfItem:item]];
    });
}

static bool vmd_test_download_model(void *handle, bool english) {
    NSWindow *window = handle;
    NSView *card = vmd_test_view(window.contentView, @"settings-model-card");
    NSButton *button = (NSButton *)vmd_test_view(card, @"settings-download-model");
    NSString *title = english ? @"Download models on Hugging Face ↗" : @"在 Hugging Face 下载模型 ↗";
    if (![button isKindOfClass:NSButton.class] || !button.enabled ||
        ![button.attributedTitle.string isEqualToString:title]) return false;
    return vmd_test_browser_destination(@"https://huggingface.co/unsloth/embeddinggemma-300m-GGUF/tree/main", ^{
        [button performClick:nil];
    });
}

static bool vmd_test_mode_labels(void *handle, bool english) {
    NSWindow *window = handle;
    NSView *modes = vmd_test_view(window.contentView, @"modes");
    NSMenu *menu = vmd_test_menu(english ? @"View" : @"视图");
    NSString *readTitle = english ? @"Read Only" : @"只读";
    NSString *sourceTitle = english ? @"Source" : @"源码";
    NSView *control = vmd_test_view(modes, @"read-only");
    NSMenuItem *read = [menu itemWithTitle:readTitle];
    NSMenuItem *source = [menu itemWithTitle:sourceTitle];
    return [control.accessibilityLabel isEqualToString:readTitle]
        && !vmd_test_view(modes, @"source") && !vmd_test_view(modes, @"preview")
        && ![menu itemWithTitle:english ? @"Read" : @"浏览"]
        && [read.keyEquivalent isEqualToString:@"2"]
        && [source.keyEquivalent isEqualToString:@"3"]
        && read.keyEquivalentModifierMask == NSEventModifierFlagCommand;
}

static bool vmd_test_click_studio_button(void *handle, const char *action) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, [NSString stringWithUTF8String:action]);
    if ([view isKindOfClass:NSButton.class]) {
        if (![(NSButton *)view isEnabled]) return false;
        [(NSButton *)view performClick:nil];
        return true;
    }
    return view && [view accessibilityPerformPress];
}

static bool vmd_test_select_fill_column(void *handle, const char *name, const char *title) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView, @(name));
    if (![view isKindOfClass:NSPopUpButton.class]) return false;
    NSPopUpButton *popup = (NSPopUpButton *)view;
    if ([popup indexOfItemWithTitle:@(title)] < 0) return false;
    [popup selectItemWithTitle:@(title)];
    return [popup sendAction:popup.action to:popup.target];
}

static bool vmd_test_template_cancel_button(void *handle, const char *button) {
    __block BOOL seen = NO;
    const NSTimeInterval limit = NSProcessInfo.processInfo.systemUptime + 8;
    NSTimer *watch = [NSTimer timerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer) {
        NSWindow *modal = NSApp.modalWindow;
        if ([modal isKindOfClass:NSSavePanel.class]) {
            seen = YES;
            [timer invalidate];
            [(NSSavePanel *)modal cancel:nil];
        } else if (NSProcessInfo.processInfo.systemUptime > limit) {
            [timer invalidate];
            if (modal) [NSApp stopModalWithCode:NSModalResponseCancel];
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:watch forMode:NSModalPanelRunLoopMode];
    bool clicked = vmd_test_click_studio_button(handle, button);
    [watch invalidate];
    return clicked && seen;
}

static bool vmd_test_template_cancel(void *handle) {
    return vmd_test_template_cancel_button(handle, "inspector:form:save");
}

static bool vmd_test_click_mode(void *handle, const char *mode) {
    NSWindow *window = handle;
    [window makeKeyAndOrderFront:nil];
    NSMenu *menu = vmd_test_menu(@"View") ?: vmd_test_menu(@"视图");
    NSString *shortcut = strcmp(mode, "source") == 0 ? @"3" :
        strcmp(mode, "preview") == 0 ? @"2" : @"1";
    for (NSMenuItem *item in menu.itemArray) {
        if (![item.keyEquivalent isEqualToString:shortcut] || !item.enabled) continue;
        if (item.state != NSControlStateValueOn || [shortcut isEqualToString:@"1"]) {
            [menu performActionForItemAtIndex:[menu indexOfItem:item]];
        }
        if ([shortcut isEqualToString:@"1"]) {
            NSMenu *updated = vmd_test_menu(@"View") ?: vmd_test_menu(@"视图");
            for (NSMenuItem *entry in updated.itemArray) {
                if ([entry.keyEquivalent isEqualToString:@"2"] && entry.state == NSControlStateValueOn) {
                    [updated performActionForItemAtIndex:[updated indexOfItem:entry]];
                    break;
                }
            }
        }
        return true;
    }
    return false;
}

static void vmd_test_press_command_key(void *handle, const char *keyText, unsigned short keyCode, bool shift) {
    NSWindow *window = handle;
    if (!NSApp.isActive) [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    NSString *characters = [NSString stringWithUTF8String:keyText];
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:(NSEventModifierFlagCommand | (shift ? NSEventModifierFlagShift : 0))
        timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:window.windowNumber context:nil characters:characters
        charactersIgnoringModifiers:characters isARepeat:NO keyCode:keyCode];
    [NSApp sendEvent:key];
}

static void vmd_test_press_command(void *handle, const char *keyText, unsigned short keyCode) {
    vmd_test_press_command_key(handle, keyText, keyCode, false);
}

static bool vmd_test_macro_shortcut(int digit) {
    NSString *key = @(digit).stringValue;
    NSWindow *window = NSApp.keyWindow;
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:digit == 3 ? 20 : 21];
    return [NSApp.mainMenu performKeyEquivalent:event];
}

static void vmd_test_review_proof(void) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *unused) {
        NSView *view = NSApp.modalWindow.contentView;
        NSTextView *text = (NSTextView *)vmd_test_view(view,@"proof-text");
        NSSegmentedControl *mode = (NSSegmentedControl *)vmd_test_view(view,@"proof-mode");
        NSCAssert(text && !text.editable && mode.selectedSegment==1,@"Missing final preview");
        [(NSButton *)vmd_test_view(view,@"proof-markdown") performClick:nil];
        NSCAssert([text.string isEqual:@"Keep . New\n"],@"Final text");
        mode.selectedSegment = 0;
        [mode sendAction:mode.action to:mode.target];
        NSCAssert([text.string isEqual:@"Keep .\n"],@"Original text");
        [(NSButton *)vmd_test_view(view,@"proof-close") performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_card_press(void *handle) {
    NSWindow *window = handle;
    NSView *card = vmd_test_view(window.contentView,@"review-card:talk");
    NSCAssert(card,@"Missing discussion card");
    NSPoint point = [card convertPoint:NSMakePoint(36,NSMidY(card.bounds)) toView:nil];
    for (NSInteger up = 0; up<2; up++) {
        NSEvent *event = [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
            location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime + up*0.01
            windowNumber:window.windowNumber context:nil eventNumber:up+1 clickCount:1 pressure:up ? 0 : 1];
        [NSApp sendEvent:event];
    }
}

static void vmd_test_decisions(int mode) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.12 repeats:NO block:^(NSTimer *unused) {
        NSView *root = NSApp.modalWindow.contentView;
        if (mode==3) {
            NSTextView *text = (NSTextView *)vmd_test_view(root,@"relocate-details");
            NSCAssert([text.string containsString:@"Gone"] && [text.string containsString:@"Keep"],@"Missing quote or target");
            [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
            return;
        }
        NSTableView *rows = (NSTableView *)vmd_test_view(root,@"macro-rows");
        NSCAssert(rows.numberOfRows==3,@"Filter should list three pending changes");
        NSButton *apply = (NSButton *)vmd_test_view(root,@"decision-commit");
        NSButton *toggle = (NSButton *)vmd_test_view(root,@"decision-toggle");
        NSTextView *before = (NSTextView *)vmd_test_view(root,@"decision-before");
        NSCAssert(before.string.length && [apply.title containsString:@"2"],@"Conflict should be excluded");
        if (mode==0) {
            [toggle performClick:nil];
            NSCAssert([apply.title containsString:@"1"],@"Expected one remaining change");
            [(NSButton *)vmd_test_view(root,@"decision-none") performClick:nil];
            NSCAssert(!apply.enabled,@"No selection must disable commit");
            [(NSButton *)vmd_test_view(root,@"decision-all") performClick:nil];
            NSCAssert(apply.enabled && [apply.title containsString:@"2"],@"Select all cannot include conflicts");
            [(NSButton *)vmd_test_view(root,@"decision-cancel") performClick:nil];
            return;
        }
        if (mode==2) {
            NSSegmentedControl *filter = (NSSegmentedControl *)vmd_test_view(root,@"decision-mode");
            filter.selectedSegment=1;
            [filter sendAction:filter.action to:filter.target];
            NSCAssert([apply.title containsString:@"3"],@"Reject should include missing targets");
        }
        [apply performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

#import "../formula_preview_darwin.h"
#import "../paste_darwin.h"

static void vmd_test_edit_object(int mode) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.12 repeats:NO block:^(NSTimer *unused) {
        NSView *root = NSApp.modalWindow.contentView;
        NSPopUpButton *picker = (NSPopUpButton *)vmd_test_view(root,@"object-picker");
        if (mode==0) {
            VMDMathReader *reader = [[[VMDMathReader alloc] init] autorelease];
            NSString *valid = [reader parse:@"\\frac{x_1^2}{\\sqrt{y}}"];
            NSCAssert([valid containsString:@"<mfrac>"] && [valid containsString:@"<msqrt>"] &&
                [valid containsString:@"<msubsup>"],@"Missing math structure");
            NSCAssert(![reader parse:@"\\frac{x}{"] && ![reader parse:@"\\unknown"],@"Invalid formula accepted");
            NSCAssert([[reader parse:@"<"] containsString:@"&lt;"],@"Unescaped markup");
        }
        NSCAssert(picker.numberOfItems==3,@"Missing object");
        [picker selectItemAtIndex:mode%3];
        [picker sendAction:picker.action to:picker.target];
        if (mode==1) {
            NSTextField *width = (NSTextField *)vmd_test_view(root,@"object-width");
            width.intValue = 280;
            [width sendAction:width.action to:width.target];
            NSButton *center = (NSButton *)vmd_test_view(root, @"object-center");
            NSCAssert([center isKindOfClass:NSButton.class] && center.enabled, @"Missing image alignment control");
            if (center.state != NSControlStateValueOn) [center performClick:nil];
        } else {
            NSTextView *body = (NSTextView *)vmd_test_view(root,@"object-body");
            NSCAssert([body isKindOfClass:NSTextView.class],@"Missing local editor");
            if (mode==0) NSCAssert(!vmd_test_view(root,@"formula-preview").hidden && vmd_test_view(root,@"formula-preview"),@"Missing preview");
            body.string = mode==2 ? @"println(42)" : @"y+1";
        }
        [(NSButton *)vmd_test_view(root,mode==3 ? @"object-cancel" : @"object-save") performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool vmd_test_grip_motion_from(void *handle, const char *identifier, int delta, int dy, bool edge) {
    NSWindow *window = handle;
    NSView *content = window.contentView;
    NSView *grip = vmd_test_view(content,@(identifier));
    if (!grip) return false;
    NSRect bounds = grip.bounds;
    NSPoint start = NSMakePoint(7,8);
    if (edge) {
        if (NSWidth(bounds) < 22) return false;
        start = NSMakePoint(NSMinX(bounds)+2,NSMidY(bounds));
        NSView *hit = [content hitTest:[grip convertPoint:start toView:content.superview]];
        if (hit != grip && ![hit isDescendantOf:grip]) return false;
        // The expanded area must stop before the nearby cell content.
        NSPoint outside = dy != 0 ? NSMakePoint(NSMaxX(bounds)+4,NSMidY(bounds)) :
            NSMakePoint(NSMidX(bounds),grip.isFlipped ? NSMaxY(bounds)+4 : NSMinY(bounds)-4);
        hit = [content hitTest:[grip convertPoint:outside toView:content.superview]];
        if (hit == grip || [hit isDescendantOf:grip]) return false;
    }
    NSPoint point = [grip convertPoint:start toView:nil];
    NSEventType types[] = {NSEventTypeLeftMouseDown,NSEventTypeLeftMouseDragged,NSEventTypeLeftMouseUp};
    for (int i=0;i<3;i++) {
        grip = vmd_test_view(window.contentView,@(identifier));
        if (!grip) return false;
        NSEvent *event = [NSEvent mouseEventWithType:types[i] location:NSMakePoint(point.x+(i?delta:0),point.y-(i?dy:0))
            modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
            context:nil eventNumber:i clickCount:1 pressure:1];
        if (i==0) [grip mouseDown:event];
        else if (i==1) [grip mouseDragged:event];
        else [grip mouseUp:event];
    }
    return true;
}

static bool vmd_test_grip_motion(void *handle, const char *identifier, int delta, int dy) {
    return vmd_test_grip_motion_from(handle, identifier, delta, dy, false);
}

static bool vmd_test_grip_edge_motion(void *handle, const char *identifier, int delta, int dy) {
    return vmd_test_grip_motion_from(handle, identifier, delta, dy, true);
}

static bool vmd_test_drag_grip(void *handle, const char *identifier, int delta) {
    return vmd_test_grip_motion(handle,identifier,delta,0);
}

static void vmd_test_structure_sheet(bool reference) {
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *unused) {
        NSView *root=NSApp.modalWindow.contentView;
        if (reference) {
            NSPopUpButton *picker=(NSPopUpButton *)vmd_test_view(root,@"structure-target");
            NSCAssert(picker.numberOfItems>=3,@"Missing references");
            [picker selectItemAtIndex:0];
        } else {
            NSTextField *input=(NSTextField *)vmd_test_view(root,@"structure-text");
            NSCAssert(input,@"Missing text input");
            input.stringValue=@"示例内容";
        }
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static const char *vmd_test_rtf_content(void) {
    NSData *rtf = [@"{\\rtf1\\ansi Plain {\\b Bold} text}" dataUsingEncoding:NSASCIIStringEncoding];
    return vmdRTFContent(rtf).UTF8String;
}

static bool vmd_test_figure_png(const char *path, int width, int height, bool green) {
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width
        pixelsHigh:height bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:width*4 bitsPerPixel:32] autorelease];
    if (!bitmap) return false;
    unsigned char *p = bitmap.bitmapData;
    for (int i = 0; i < width*height; i++) {
        p[i*4] = green ? 18 : 224;
        p[i*4+1] = green ? 210 : 24;
        p[i*4+2] = 32;
        p[i*4+3] = 255;
    }
    return [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(path) atomically:YES];
}

static void vmd_test_image_form(int step, const char *directory) {
    NSString *folder = @(directory);
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.12 repeats:NO block:^(NSTimer *unused) {
        NSWindow *panel = NSApp.modalWindow;
        NSView *root = panel.contentView;
        NSTextField *width = (NSTextField *)vmd_test_view(root, @"object-width");
        NSTextField *height = (NSTextField *)vmd_test_view(root, @"object-height");
        NSTextField *caption = (NSTextField *)vmd_test_view(root, @"object-caption");
        NSButton *lock = (NSButton *)vmd_test_view(root, @"object-aspect");
        NSCAssert(width && height && caption && lock && lock.state == NSControlStateValueOn, @"Missing image fields");
        if (step == 0) {
            NSCAssert([caption.stringValue isEqualToString:@"原包装样图"], @"Caption is not linked");
            width.stringValue = @"260";
            [width sendAction:width.action to:width.target];
            NSCAssert(height.intValue == 130, @"Width did not update locked height");
            caption.stringValue = @"定稿包装图";
        } else {
            NSCAssert(width.intValue == 260 && height.intValue == 130, @"Dimensions were not restored");
            NSCAssert(vmd_test_open_picker(vmd_test_view(root, @"object-replace"), folder.UTF8String,
                "替换.png"), @"Image replacement picker did not accept the file");
            NSCAssert(width.intValue == 260 && height.intValue == 260, @"Replacement did not update locked height");
            [lock performClick:nil];
            height.stringValue = @"164";
            [height sendAction:height.action to:height.target];
            NSCAssert(width.intValue == 260, @"Unlocked height changed width");
        }
        [(NSButton *)vmd_test_view(root, step == 2 ? @"object-cancel" : @"object-save") performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool vmd_test_figure_view(NSView *view, NSString *alt, double w, double h) {
    if ([view isKindOfClass:NSImageView.class] && [view.accessibilityLabel isEqualToString:alt]) {
        return [(NSImageView *)view imageScaling] == NSImageScaleAxesIndependently
            && fabs(NSWidth(view.frame) - w) < 1 && fabs(NSHeight(view.frame) - h) < 1;
    }
    for (NSView *child in view.subviews) {
        if (vmd_test_figure_view(child, alt, w, h)) return true;
    }
    return false;
}

static bool vmd_test_figure_native_view(void *window, const char *alt, double w, double h) {
    return vmd_test_figure_view([(NSWindow *)window contentView], @(alt), w, h);
}

static void vmd_test_wrap_form(int side) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.12 repeats:NO block:^(NSTimer *unused) {
        NSView *root = NSApp.modalWindow.contentView;
        NSPopUpButton *wrap = (NSPopUpButton *)vmd_test_view(root, @"object-wrap");
        NSCAssert(wrap.numberOfItems == 3, @"Missing text wrapping modes");
        [wrap selectItemAtIndex:side];
        [wrap sendAction:wrap.action to:wrap.target];
        [(NSButton *)vmd_test_view(root, @"object-save") performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

// Respond only inside this test process, to the fixture's local data read alert.
static bool vmd_test_data_prompt_matches(NSView *view, NSString *path) {
    if ([view isKindOfClass:NSTextField.class] &&
        [[(NSTextField *)view stringValue] containsString:path]) return YES;
    for (NSView *child in view.subviews)
        if (vmd_test_data_prompt_matches(child, path)) return YES;
    return NO;
}
static void vmd_test_data_prompt(const char *file, bool accept) {
    NSString *path = [NSString stringWithUTF8String:file];
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.25 repeats:NO block:^(NSTimer *t) {
        NSWindow *modal = NSApp.modalWindow;
        BOOL matches = modal && vmd_test_data_prompt_matches(modal.contentView, path);
        if (modal) [NSApp stopModalWithCode:matches && accept ? NSAlertFirstButtonReturn : NSAlertSecondButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}
