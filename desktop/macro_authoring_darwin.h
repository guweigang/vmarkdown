#pragma once
#import <AppKit/AppKit.h>
#import "macro_steps_darwin.h"
#import "macro_inputs_darwin.h"
#import "macro_library_darwin.h"
#import "macro_workbench_darwin.h"

static NSTextField *vmd_macro_label(NSView *parent, NSString *value, CGFloat y, BOOL heading) {
    NSTextField *label = [NSTextField labelWithString:value];
    label.frame = NSMakeRect(20, y, parent.frame.size.width - 40, 21);
    label.font = heading ? [NSFont boldSystemFontOfSize:13] : [NSFont systemFontOfSize:12];
    label.textColor = heading ? NSColor.labelColor : NSColor.secondaryLabelColor;
    [parent addSubview:label];
    return label;
}

typedef bool (*VMDFinishRecording)(const char *, const char *);
@interface VMDRecorder : NSPanel {
    NSMutableArray *steps;
    NSString *documentID;
    NSArray *keys;
    NSMutableArray *buttons;
    NSTextField *nameField, *summary, *hint;
    NSButton *removeStep, *finish;
    BOOL zh;
    VMDFinishRecording generate;
}
- (void)start:(NSString *)identifier chinese:(BOOL)chinese callback:(VMDFinishRecording)callback;
- (void)capture:(NSString *)key document:(NSString *)identifier;
@end

@implementation VMDRecorder
- (NSButton *)button:(NSString *)title rect:(NSRect)frame action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:title target:self action:action];
    button.frame = NSInsetRect(frame, 3, 0);
    [self.contentView addSubview:button];
    return button;
}
- (void)updateSteps {
    BOOL full = steps.count >= 16;
    BOOL headings = vmd_heading_action(vmd_scope_action(steps));
    for (NSButton *button in buttons)
        button.enabled = !full && (!steps.count || (button.tag >= 7) == headings);
    removeStep.enabled = steps.count > 0;
    for (NSDictionary *step in steps)
        if (vmd_control(step[@"action"]) || vmd_variable(step[@"action"])) removeStep.enabled = NO;
    removeStep.toolTip = zh ? @"带变量或分支的宏请在「编辑步骤」中删除" : @"Use Edit Steps to remove items in a parameterized macro";
    finish.enabled = steps.count > 0;
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *step in steps) {
        NSString *title = vmd_action_titles(zh)[[keys indexOfObject:step[@"action"]]];
        if ([step[@"condition"] length]) title = [(zh ? @"若符合条件 · " : @"If matched · ") stringByAppendingString:title];
        if ([step[@"times"] integerValue] > 1) title = [title stringByAppendingFormat:@" ×%@",step[@"times"]];
        [names addObject:title];
    }
    summary.stringValue = names.count ? [names componentsJoinedByString:@" → "] :
        (zh ? @"还没有步骤。试试「转大写」再点「加粗」。" : @"Try Uppercase followed by Bold.");
    summary.toolTip = summary.stringValue;
    hint.stringValue = full ? (zh ? @"已达到 16 步上限" : @"16 step limit reached") :
        [NSString stringWithFormat:zh ? @"%@   ·   %lu 步" : @"%@   ·   %lu steps",
            !steps.count ? (zh ? @"待录制" : @"Ready") :
            headings ? (zh ? @"全文标题" : @"All headings") : (zh ? @"同一选区" : @"Same selection"),
            (unsigned long)steps.count];
}
- (void)addStep:(NSButton *)sender {
    if (sender.enabled) [steps addObject:vmd_step(keys[sender.tag])];
    [self updateSteps];
}
- (void)capture:(NSString *)key document:(NSString *)identifier {
    if (!self.visible || ![documentID isEqualToString:identifier]) return;
    NSUInteger index = [keys indexOfObject:key];
    if (index < buttons.count) [self addStep:buttons[index]];
}
- (void)editSteps:(id)sender {
    NSArray *result = vmd_edit_steps(steps,zh,NO,0);
    if (result) {
        [steps setArray:result];
        [self updateSteps];
    }
}
- (void)remove:(id)sender {
    [steps removeLastObject];
    [self updateSteps];
}
- (void)complete:(id)sender {
    NSString *name = [nameField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length) { hint.stringValue = zh ? @"请输入宏名称" : @"Enter a macro name"; [nameField selectText:nil]; return; }
    if (name.length > 128) { hint.stringValue = zh ? @"名称过长（最多 128 字符）" : @"Name too long (128 max)"; [nameField selectText:nil]; return; }
    if (generate(name.UTF8String, vmd_steps_json(steps).UTF8String)) [self close];
}
- (void)start:(NSString *)identifier chinese:(BOOL)chinese callback:(VMDFinishRecording)callback {
    documentID = [identifier copy];
    zh = chinese;
    generate = callback;
    self.title = zh ? @"录制宏" : @"Record Macro";
    self.floatingPanel = YES;
    self.releasedWhenClosed = NO;
    self.hidesOnDeactivate = YES;
    steps = [NSMutableArray new];
    buttons = [NSMutableArray new];
    keys = [vmd_actions() copy];
    NSView *view = self.contentView;
    vmd_macro_label(view, zh ? @"宏名称" : @"Macro name", 453, YES);
    nameField = [NSTextField textFieldWithString:zh ? @"我的宏" : @"My Macro"];
    nameField.frame = NSMakeRect(20,424,350,25);
    [view addSubview:nameField];
    vmd_macro_label(view, zh ? @"选区操作" : @"Selection actions", 388, YES);
    vmd_macro_label(view, zh ? @"在原文档的编辑模式添加下列格式，也会自动录入。" : @"In Edit mode, these four formats are captured too.", 366, NO);
    NSArray *titles = zh ? @[@"转大写",@"转小写",@"去首尾空白",@"加粗",@"斜体",@"下划线",@"删除线",@"标题升一级",@"标题降一级"] :
        @[@"Uppercase",@"Lowercase",@"Trim spaces",@"Bold",@"Italic",@"Underline",@"Strike",@"Promote headings",@"Demote headings"];
    for (NSInteger i = 0; i < 9; i++) {
        NSInteger column = i < 3 ? i : i < 7 ? i-3 : i-7;
        CGFloat width = i < 3 ? 118 : i < 7 ? 89 : 177;
        CGFloat y = i < 3 ? 297 : i < 7 ? 331 : 225;
        NSButton *b = [self button:titles[i] rect:NSMakeRect(16+column*width,y,width,32) action:@selector(addStep:)];
        b.tag = i;
        [buttons addObject:b];
    }
    vmd_macro_label(view, zh ? @"全文操作（仅 # 标题）" : @"Document actions (# headings only)", 259, YES);
    hint = vmd_macro_label(view, @"", 186, YES);
    hint.frame = NSMakeRect(20,186,220,21);
    removeStep = [self button:zh ? @"移除末步" : @"Remove last" rect:NSMakeRect(248,183,126,30) action:@selector(remove:)];
    summary = [NSTextField wrappingLabelWithString:@""];
    summary.frame = NSMakeRect(20,91,350,88);
    [view addSubview:summary];
    vmd_macro_label(view, zh ? @"生成后可试运行。取消不会撤销文档中的编辑。" : @"Preview after creation. Cancel keeps document edits.", 64, NO);
    [self button:zh ? @"编辑步骤…" : @"Edit Steps…" rect:NSMakeRect(16,16,134,32) action:@selector(editSteps:)];
    [self button:zh ? @"取消" : @"Cancel" rect:NSMakeRect(157,16,90,32) action:@selector(performClose:)];
    finish = [self button:zh ? @"生成宏" : @"Create Macro" rect:NSMakeRect(247,16,127,32) action:@selector(complete:)];
    finish.keyEquivalent = @"\r";
    vmd_style_primary_action(finish);
    [self updateSteps];
    [self makeKeyAndOrderFront:nil];
    [nameField selectText:nil];
}
- (void)dealloc {
    [steps release]; [buttons release]; [keys release]; [documentID release];
    [super dealloc];
}
@end

static VMDRecorder *VMDRecording;
static void vmd_record_macro(void *main, const char *identifier, bool chinese, void *callback) {
    if (VMDRecording.visible) { [VMDRecording makeKeyAndOrderFront:nil]; return; }
    [VMDRecording release];
    NSWindow *owner = main;
    [owner makeKeyAndOrderFront:nil];
    NSRect screen = owner.screen.visibleFrame;
    VMDRecording = [[VMDRecorder alloc] initWithContentRect:NSMakeRect(NSMaxX(screen)-414,NSMaxY(screen)-535,390,490)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    [VMDRecording start:@(identifier) chinese:chinese callback:callback];
}
static void vmd_record_format(const char *identifier, const char *step) {
    [VMDRecording capture:@(step) document:@(identifier)];
}

static const char *vmd_macro_properties(const char *json, const char *commandID, bool zh, int occupied) {
    NSMutableDictionary *manifest = [NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding]
        options:NSJSONReadingMutableContainers error:nil];
    NSMutableDictionary *command = nil;
    for (NSMutableDictionary *item in manifest[@"commands"]) {
        if ([item[@"id"] isEqual:@(commandID)]) command = item;
    }
    if (!command) return NULL;
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = zh ? @"宏属性" : @"Macro Properties";
    alert.informativeText = zh ? @"权限只影响当前命令。修改权限后请重新试运行。" :
        @"Permissions apply to this command. Test it again after changes.";
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0,0,380,326)] autorelease];
    vmd_macro_label(view, zh ? @"插件名称（所有命令共用）" : @"Plugin name (all commands)", 302, YES);
    NSTextField *name = [NSTextField textFieldWithString:manifest[@"name"]];
    name.identifier = @"macro-name";
    name.frame = NSMakeRect(20,273,340,25);
    [view addSubview:name];
    vmd_macro_label(view, zh ? @"命令名称" : @"Command name", 242, YES);
    NSTextField *title = [NSTextField textFieldWithString:command[@"name"]];
    title.identifier = @"macro-title";
    title.frame = NSMakeRect(20,213,340,25);
    [view addSubview:title];
    vmd_macro_label(view, zh ? @"允许读取" : @"Allow reading", 180, YES);
    NSButton *doc = [NSButton checkboxWithTitle:zh ? @"全文及结构" : @"Text and structure" target:nil action:nil];
    NSButton *selection = [NSButton checkboxWithTitle:zh ? @"当前选区" : @"Selection" target:nil action:nil];
    selection.identifier = @"macro-selection";
    doc.state = [command[@"reads"] containsObject:@"document.text"];
    selection.state = [command[@"reads"] containsObject:@"document.selection"];
    doc.frame = NSMakeRect(20,154,185,24);
    selection.frame = NSMakeRect(210,154,150,24);
    [view addSubview:doc];
    [view addSubview:selection];
    vmd_macro_label(view, zh ? @"允许输出" : @"Allow changes", 120, YES);
    NSPopUpButton *output = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(17,89,346,28)] autorelease];
    [output addItemsWithTitles:zh ? @[@"只读（仅显示消息）",@"修改正文",@"添加批注和建议",@"正文或审阅（分次运行）"] :
        @[@"Read only",@"Edit document",@"Comments and suggestions",@"Edit or review (separate runs)"]];
    [output selectItemAtIndex:([command[@"writes"] containsObject:@"document.edit"] ? 1 : 0)
        + ([command[@"writes"] containsObject:@"review.write"] ? 2 : 0)];
    [view addSubview:output];
    vmd_macro_label(view, zh ? @"文档快捷键（安装后生效）" : @"Document shortcut (after installation)", 55, YES);
    NSPopUpButton *shortcut = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(17,24,346,28)] autorelease];
    shortcut.identifier = @"macro-shortcut";
    shortcut.autoenablesItems = NO;
    [shortcut addItemWithTitle:zh ? @"无" : @"None"];
    for (int i=1; i<=9; i++) {
        [shortcut addItemWithTitle:[NSString stringWithFormat:@"⌃ ⌥ ⌘ %d",i]];
        [shortcut itemAtIndex:i].enabled = !(occupied & (1 << i));
    }
    if ([command[@"shortcut"] length]) [shortcut selectItemAtIndex:[[[command[@"shortcut"] componentsSeparatedByString:@"+"] lastObject] integerValue]];
    [view addSubview:shortcut];
    alert.accessoryView = view;
    [alert addButtonWithTitle:zh ? @"确定" : @"OK"];
    [alert addButtonWithTitle:zh ? @"取消" : @"Cancel"];
    alert.window.initialFirstResponder = name;
    while ([alert runModal] == NSAlertFirstButtonReturn) {
        NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        manifest[@"name"] = [name.stringValue stringByTrimmingCharactersInSet:space];
        command[@"name"] = [title.stringValue stringByTrimmingCharactersInSet:space];
        if (![manifest[@"name"] length] || ![command[@"name"] length] || !shortcut.selectedItem.enabled) {
            alert.informativeText = zh ? @"请填写两个名称并选择可用快捷键。" : @"Enter both names and choose an available shortcut.";
            continue;
        }
        NSMutableArray *reads = [NSMutableArray array], *writes = [NSMutableArray array];
        if (doc.state) [reads addObject:@"document.text"];
        if (selection.state) [reads addObject:@"document.selection"];
        if (output.indexOfSelectedItem & 1) [writes addObject:@"document.edit"];
        if (output.indexOfSelectedItem & 2) [writes addObject:@"review.write"];
        command[@"reads"] = reads;
        command[@"writes"] = writes;
        if (shortcut.indexOfSelectedItem)
            command[@"shortcut"] = [NSString stringWithFormat:@"cmd+ctrl+alt+%ld",(long)shortcut.indexOfSelectedItem];
        else [command removeObjectForKey:@"shortcut"];
        NSData *data = [NSJSONSerialization dataWithJSONObject:manifest options:NSJSONWritingWithoutEscapingSlashes error:nil];
        NSString *result = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
        return result.UTF8String;
    }
    return NULL;
}
