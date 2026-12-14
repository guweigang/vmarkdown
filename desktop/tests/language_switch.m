static NSMenu *vmd_test_menu(NSString *title) {
    return [NSApp.mainMenu itemWithTitle:title].submenu;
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
    NSMenuItem *item = [appMenu itemWithTitle:english ? @"About VMarkdown" : @"关于 VMarkdown"];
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
    NSTextField *product = (NSTextField *)vmd_test_view(page, @"about-wordmark");
    NSTextField *build = (NSTextField *)vmd_test_view(page, @"about-version");
    NSTextField *release = (NSTextField *)vmd_test_view(page, @"about-release");
    NSTextField *powered = (NSTextField *)vmd_test_view(page, @"about-powered");
    NSTextField *copyright = (NSTextField *)vmd_test_view(page, @"about-copyright");
    BOOL valid = [logo isKindOfClass:NSImageView.class] && logo.image.isValid
        && [product.stringValue isEqualToString:@"VMarkdown"]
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

static bool vmd_test_mode_labels(void *handle, bool english) {
    NSWindow *window = handle;
    NSView *modes = vmd_test_view(window.contentView, @"modes");
    NSMenu *menu = vmd_test_menu(english ? @"View" : @"视图");
    NSArray<NSString *> *labels = english ? @[@"Edit", @"Read", @"Source"] : @[@"编辑", @"浏览", @"源码"];
    NSArray<NSString *> *actions = @[@"edit", @"preview", @"source"];
    // AppKit can insert system items in the View menu. Check the relative
    // order of VMD's three commands among those items.
    NSInteger previous = -1;
    for (NSUInteger i = 0; i < labels.count; i++) {
        NSView *view = vmd_test_view(modes, actions[i]);
        NSString *footerTitle = [view isKindOfClass:[NSButton class]]
            ? [(NSButton *)view attributedTitle].string : nil;
        NSInteger position = [menu indexOfItemWithTitle:labels[i]];
        if (![footerTitle isEqualToString:labels[i]] || !menu || position <= previous) {
            fprintf(stderr, "Expected %s in the footer and View menu (footer: %s, menu index: %ld).\n",
                    labels[i].UTF8String, footerTitle ? footerTitle.UTF8String : "<missing>", (long)position);
            return false;
        }
        previous = position;
    }
    NSMenuItem *read = [menu itemWithTitle:labels[1]];
    return [read.keyEquivalent isEqualToString:@"2"] &&
        read.keyEquivalentModifierMask == NSEventModifierFlagCommand;
}

static bool vmd_test_click_mode(void *handle, const char *mode) {
    NSWindow *window = handle;
    [window makeKeyAndOrderFront:nil];
    NSView *modes = vmd_test_view(window.contentView, @"modes");
    NSView *view = vmd_test_view(modes, [NSString stringWithUTF8String:mode]);
    if (![view isKindOfClass:[NSButton class]]) {
        return false;
    }
    [(NSButton *)view performClick:nil];
    return true;
}

static void vmd_test_press_command_key(void *handle, const char *keyText, unsigned short keyCode, bool shift) {
    NSWindow *window = handle;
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
