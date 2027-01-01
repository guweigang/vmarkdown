#pragma once
#import <AppKit/AppKit.h>

static const char *vmd_structure_input(const char *title, bool zh) {
    NSAlert *alert=[[[NSAlert alloc] init] autorelease];
    alert.messageText=@(title);
    NSTextField *text=[NSTextField textFieldWithString:@""];
    text.identifier=@"structure-text";
    text.usesSingleLineMode=YES;
    text.frame=NSMakeRect(0,0,340,26);
    text.placeholderString=zh?@"输入内容，编号自动生成":@"Enter text without a number";
    alert.accessoryView=text;
    [alert addButtonWithTitle:zh?@"插入":@"Insert"];
    [alert addButtonWithTitle:zh?@"取消":@"Cancel"];
    alert.window.initialFirstResponder=text;
    if ([alert runModal]!=NSAlertFirstButtonReturn) return NULL;
    return text.stringValue.UTF8String;
}

static int vmd_structure_pick(const char *items, bool zh) {
    NSAlert *alert=[[[NSAlert alloc] init] autorelease];
    alert.messageText=zh?@"插入交叉引用":@"Insert Cross-Reference";
    alert.informativeText=zh?@"选择引用目标。更新域时将同步标题和编号。":@"Choose a target. Updating fields refreshes labels and numbers.";
    NSPopUpButton *picker=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,380,28)] autorelease];
    picker.identifier=@"structure-target";
    NSArray *names=[NSJSONSerialization JSONObjectWithData:[@(items) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    for (NSString *name in names) [picker.menu addItemWithTitle:name action:nil keyEquivalent:@""];
    [picker selectItemAtIndex:0];
    alert.accessoryView=picker;
    [alert addButtonWithTitle:zh?@"插入":@"Insert"];
    [alert addButtonWithTitle:zh?@"取消":@"Cancel"];
    return [alert runModal]==NSAlertFirstButtonReturn ? (int)picker.indexOfSelectedItem : -1;
}

static const char *vmd_publication_form(const char *raw,bool zh) {
    NSDictionary *d=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSAlert *a=[[[NSAlert alloc] init] autorelease];
    a.messageText=zh?@"本节页码与奇偶页":@"Section Page Numbers & Facing Pages";
    a.informativeText=zh?@"起始页码填 0 沿用前节。双面模式下，常规页眉页脚用于奇数页，偶数页可留空。支持 {page}、{pages}、{title}。":@"Zero continues numbering. Regular headers and footers apply to odd sheets when facing pages are enabled. Use {page}, {pages}, {title}.";
    NSView *form=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,402,194)] autorelease];
    NSArray *names=zh?@[@"起始页码",@"页码格式",@"偶数页眉",@"偶数页脚"]:@[@"Start at",@"Format",@"Even header",@"Even footer"];
    NSArray *keys=@[@"restart",@"style",@"even_header",@"even_footer"];
    NSMutableArray *fields=[NSMutableArray array];
    for (int i=0;i<4;i++) {
        CGFloat y=162-i*35-(i>1?39:0);
        NSTextField *label=[NSTextField labelWithString:names[i]];
        label.frame=NSMakeRect(0,y,104,23);
        [form addSubview:label];
        NSControl *input;
        if (i==1) {
            NSPopUpButton *popup=[[[NSPopUpButton alloc] initWithFrame:NSZeroRect] autorelease];
            [popup addItemsWithTitles:@[zh?@"沿用前节":@"Continue previous format",@"1, 2, 3",@"i, ii, iii",@"I, II, III"]];
            [popup selectItemAtIndex:[d[keys[i]] integerValue]];
            input=popup;
        } else {
            NSTextField *text=[NSTextField textFieldWithString:[d[keys[i]] description] ?: @""];
            text.usesSingleLineMode=YES;
            input=text;
        }
        [input setAccessibilityLabel:names[i]];
        input.frame=NSMakeRect(105,y,294,26);
        input.identifier=[@"publish-" stringByAppendingString:keys[i]];
        [form addSubview:input];
        [fields addObject:input];
    }
    NSButton *facing=[NSButton checkboxWithTitle:zh?@"奇偶页使用不同的页眉页脚":@"Different odd and even headers and footers" target:nil action:NULL];
    facing.frame=NSMakeRect(0,88,400,27);
    facing.identifier=@"publish-facing";
    facing.state=[d[@"facing"] boolValue];
    [form addSubview:facing];
    a.accessoryView=form;
    [a addButtonWithTitle:zh?@"应用":@"Apply"];
    [a addButtonWithTitle:zh?@"取消":@"Cancel"];
    while ([a runModal]==NSAlertFirstButtonReturn) {
        NSString *num=[fields[0] stringValue];
        if (!num.length || num.length>5 || [num rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound) {
            a.informativeText=zh?@"起始页码应为 0 至 99999。":@"Enter a number between 0 and 99999.";
            continue;
        }
        NSDictionary *out=@{@"restart":@(num.integerValue),@"style":@([(NSPopUpButton *)fields[1] indexOfSelectedItem]),
            @"facing":[NSNumber numberWithBool:facing.state==NSControlStateValueOn],@"even_header":[fields[2] stringValue],@"even_footer":[fields[3] stringValue]};
        NSData *data=[NSJSONSerialization dataWithJSONObject:out options:0 error:NULL];
        return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease].UTF8String;
    }
    return NULL;
}

static int vmd_field_form(const char *raw,bool zh) {
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSAlert *a=[[[NSAlert alloc] init] autorelease];
    a.messageText=zh?@"域管理器":@"Field Manager";
    a.informativeText=zh?@"选择域进行定位。锁定引用可固定当前文字或页码，再次操作可解锁。自动目录通过更新全部域重新生成。":@"Select a field to locate it. Toggle locking to freeze a reference or page number. Update All refreshes directories.";
    NSPopUpButton *popup=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,420,28)] autorelease];
    popup.identifier=@"publish-fields";
    for (NSString *name in rows) [popup.menu addItemWithTitle:name action:nil keyEquivalent:@""];
    [popup selectItemAtIndex:0];
    a.accessoryView=popup;
    [a addButtonWithTitle:zh?@"定位":@"Locate"];
    [a addButtonWithTitle:zh?@"取消":@"Cancel"];
    [a addButtonWithTitle:zh?@"更新全部":@"Update All"];
    [a addButtonWithTitle:zh?@"锁定 / 解锁引用":@"Toggle Reference Lock"];
    NSInteger code=[a runModal]-NSAlertFirstButtonReturn;
    return (code==0 || code==2 || code==3) ? (int)(popup.indexOfSelectedItem*4+code) : -1;
}

// Keep AppKit's original mouse-down view alive until mouseUp. Rebuilding the
// outline mid-gesture detaches the grip that owns subsequent drag events.
static NSView *vmd_chapter_grip(NSView *view, NSString *identifier) {
    if ([view.identifier isEqualToString:identifier]) return view;
    for (NSView *child in view.subviews) {
        NSView *grip = vmd_chapter_grip(child, identifier);
        if (grip) return grip;
    }
    return nil;
}

static void vmd_chapter_marker(void *handle, int from, int target) {
    static NSBox *marker;
    [marker removeFromSuperview];
    if (target < 0 || target == from) return;
    NSWindow *window = (NSWindow *)handle;
    NSView *grip = vmd_chapter_grip(window.contentView,
        [NSString stringWithFormat:@"chapter:%d", target]);
    if (!grip) return;
    if (!marker) {
        marker = [[NSBox alloc] init];
        marker.boxType = NSBoxCustom;
        marker.borderWidth = 0;
        marker.fillColor = NSColor.controlAccentColor;
    }
    BOOL top = (target < from) == grip.superview.isFlipped;
    CGFloat y = top ? NSMinY(grip.frame) : NSMaxY(grip.frame) - 2;
    marker.frame = NSMakeRect(12, y, MAX(1, NSMaxX(grip.frame)-12), 2);
    [grip.superview addSubview:marker];
}
