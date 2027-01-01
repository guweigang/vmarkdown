#pragma once
#import "utility_panel_darwin.h"
#import "macro_steps_darwin.h"

// Both panels use a selectable list on the left and read-only details on the right.
@interface VMDMacroBrowser : NSPanel <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate> {
    BOOL zh, debugging;
    NSArray *items, *steps;
    NSDictionary *trace;
    NSMutableArray *visibleRows;
    NSTableView *list;
    NSSearchField *search;
    NSSegmentedControl *filter;
    NSTextField *heading, *summary, *caption, *countLabel;
    NSTextView *beforeText, *afterText, *details;
    NSButton *primary, *previous, *next, *last;
    NSInteger choice;
}
- (int)present:(NSArray *)entries trace:(NSDictionary *)execution chinese:(BOOL)chinese;
@end

@implementation VMDMacroBrowser
- (NSTextField *)label:(NSString *)value frame:(NSRect)frame size:(CGFloat)size {
    NSTextField *label = [NSTextField wrappingLabelWithString:value];
    label.frame = frame;
    label.font = [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
    [self.contentView addSubview:label];
    return label;
}
- (NSTextView *)box:(NSRect)frame identifier:(NSString *)identifier {
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:frame] autorelease];
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSNoBorder;
    scroll.wantsLayer = YES;
    scroll.layer.cornerRadius = 10;
    scroll.layer.masksToBounds = YES;
    NSTextView *view = [[[NSTextView alloc] initWithFrame:scroll.contentView.bounds] autorelease];
    view.identifier = identifier;
    view.editable = NO;
    view.selectable = YES;
    view.textContainerInset = NSMakeSize(10,10);
    view.font = [NSFont systemFontOfSize:13];
    view.textColor = NSColor.labelColor;
    view.textContainer.widthTracksTextView = YES;
    view.autoresizingMask = NSViewWidthSizable;
    scroll.documentView = view;
    [self.contentView addSubview:scroll];
    return view;
}
- (NSButton *)button:(NSString *)title x:(CGFloat)x width:(CGFloat)width action:(SEL)selector identifier:(NSString *)identifier {
    NSButton *b = [NSButton buttonWithTitle:title target:self action:selector];
    b.frame = NSMakeRect(x,15,width,33);
    b.identifier = identifier;
    [self.contentView addSubview:b];
    return b;
}
- (NSString *)stepName:(NSDictionary *)step {
    NSUInteger index = [vmd_actions() indexOfObject:step[@"action"]];
    return vmd_action_titles(zh)[index];
}
- (NSString *)comparison:(NSDictionary *)step {
    NSArray *keys = @[@"contains",@"excludes",@"starts",@"ends",@"equals"];
    NSArray *words = zh ? @[@"包含",@"不包含",@"开头是",@"结尾是",@"等于"] :
                          @[@"contains",@"excludes",@"starts with",@"ends with",@"equals"];
    NSUInteger pos = [keys indexOfObject:step[@"condition"]];
    return pos == NSNotFound ? @"" : words[pos];
}
- (NSString *)stepDescription:(NSDictionary *)step {
    NSString *key = step[@"action"];
    NSMutableString *line = [NSMutableString stringWithString:[self stepName:step]];
    if (vmd_variable(key)) [line appendFormat:@" · %@ = %@",step[@"first"],step[@"second"]];
    if ([key isEqual:@"branch"] && [step[@"first"] length]) [line appendFormat:@" %@",step[@"first"]];
    if ([step[@"condition"] length]) [line appendFormat:@" · %@ “%@”",[self comparison:step],vmd_step_value(step[@"operand"])];
    if ([key isEqual:@"replace"]) [line appendFormat:@" · “%@” → “%@”",vmd_step_value(step[@"first"]),vmd_step_value(step[@"second"])];
    if ([key isEqual:@"wrap"]) [line appendFormat:@" · %@…%@",step[@"first"],step[@"second"]];
    if ([key isEqual:@"level"]) [line appendFormat:@" · H%@",step[@"first"]];
    if ([step[@"times"] integerValue]>1) [line appendFormat:@" ×%@",step[@"times"]];
    return line;
}
- (NSString *)state:(NSDictionary *)frame {
    NSString *status = frame[@"status"];
    if ([status isEqual:@"variable"]) return zh ? @"已赋值" : @"Value set";
    if ([status isEqual:@"yes"]) return zh ? @"进入分支" : @"Taken";
    if ([status isEqual:@"no"]) return zh ? @"未进入" : @"Not taken";
    if ([status isEqual:@"skip"]) return zh ? @"跳过分支" : @"Skipped";
    if ([status isEqual:@"stop"]) return zh ? @"条件不满足" : @"False";
    if ([status isEqual:@"end"]) return zh ? @"分支结束" : @"End";
    if ([status isEqual:@"error"]) return zh ? @"执行失败" : @"Error";
    return ![frame[@"changed"] boolValue] ? (zh ? @"无变化" : @"Unchanged") : (zh ? @"已修改" : @"Changed");
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)sender { return visibleRows.count; }
- (id)tableView:(NSTableView *)sender objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)index {
    NSDictionary *entry = items[[visibleRows[index] integerValue]];
    if (!debugging) return [NSString stringWithFormat:@"  %@   %@",[entry[@"headings"] boolValue] ? @"#" : @"Aa",entry[@"name"]];
    NSInteger row = [entry[@"row"] integerValue];
    NSString *turn = [steps[row][@"times"] integerValue]>1 && [entry[@"turn"] integerValue] ? [NSString stringWithFormat:@" · %@",entry[@"turn"]] : @"";
    return [NSString stringWithFormat:@"  %ld   %@%@   ·   %@",(long)row+1,[self stepName:steps[row]],turn,[self state:entry]];
}
- (NSView *)tableView:(NSTableView *)sender viewForTableColumn:(NSTableColumn *)column row:(NSInteger)index {
    NSUserInterfaceItemIdentifier identifier = @"macro-entry";
    NSTableCellView *view = [sender makeViewWithIdentifier:identifier owner:self];
    if (!view) {
        view = [[[NSTableCellView alloc] initWithFrame:NSZeroRect] autorelease];
        view.identifier = identifier;
        NSTextField *label = [NSTextField labelWithString:@""];
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:label];
        view.textField = label;
        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:6],
            [label.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-6],
            [label.centerYAnchor constraintEqualToAnchor:view.centerYAnchor]
        ]];
    }
    NSString *title = [self tableView:sender objectValueForTableColumn:column row:index];
    view.textField.stringValue = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    return view;
}
- (void)showEntry {
    NSInteger index = list.selectedRow;
    BOOL valid = index >= 0 && index < (NSInteger)visibleRows.count;
    primary.enabled = valid;
    previous.enabled = valid && index>0;
    next.enabled = last.enabled = valid && index+1 < (NSInteger)visibleRows.count;
    if (!valid) {
        heading.stringValue = zh ? @"未找到模板" : @"No matching templates";
        summary.stringValue = zh ? @"换个关键词，或选择全部范围。" : @"Try another search or select All.";
        details.string = beforeText.string = afterText.string = @"";
        countLabel.stringValue = @"";
        return;
    }
    NSDictionary *entry = items[[visibleRows[index] integerValue]];
    NSMutableArray *lines = [NSMutableArray array];
    if (debugging) {
        NSInteger row = [entry[@"row"] integerValue];
        NSDictionary *step = steps[row];
        heading.stringValue = [NSString stringWithFormat:zh ? @"第 %ld 步   %@ · %@" : @"Step %ld   %@ · %@",(long)row+1,[self stepName:step],[self state:entry]];
        NSString *status = entry[@"status"];
        NSString *reason = [self stepDescription:step];
        if ([status isEqual:@"variable"]) reason = step[@"first"];
        if ([status isEqual:@"skip"]) reason = zh ? @"判断结果选择了另一组动作，本步未执行。" : @"The other branch was selected. This action was skipped.";
        if ([entry[@"argument"] length]) reason = [NSString stringWithFormat:@"“%@” %@ “%@”  →  %@",vmd_step_value(entry[@"subject"]),[self comparison:step],vmd_step_value(entry[@"argument"]),
            [@[@"no",@"stop"] containsObject:status] ? (zh ? @"否" : @"False") : (zh ? @"是" : @"True")];
        if ([step[@"times"] integerValue]>1 && [entry[@"turn"] integerValue])
            reason = [NSString stringWithFormat:zh ? @"第 %@ / %@ 轮   %@" : @"Pass %@ / %@   %@",entry[@"turn"],step[@"times"],reason];
        if ([status isEqual:@"error"]) reason = trace[@"failure"];
        if ([status isEqual:@"run"] && [entry[@"changed"] boolValue] &&
            [[entry[@"before"] stringByReplacingOccurrencesOfString:@" " withString:@""] isEqual:
             [entry[@"after"] stringByReplacingOccurrencesOfString:@" " withString:@""]]) {
            reason = [NSString stringWithFormat:zh ? @"空格数量 %lu → %lu   ·   %@" : @"Spaces %lu → %lu   ·   %@",
                (unsigned long)[entry[@"before"] componentsSeparatedByString:@" "].count-1,
                (unsigned long)[entry[@"after"] componentsSeparatedByString:@" "].count-1, reason];
        }
        summary.stringValue = reason;
        summary.toolTip = reason;
        for (NSInteger i=0;i<=index;i++) {
            NSDictionary *f = items[i];
            if ([f[@"status"] isEqual:@"variable"])
                [lines addObject:[NSString stringWithFormat:@"%@  =  %@",steps[[f[@"row"] integerValue]][@"first"],f[@"after"]]];
        }
        if (!lines.count) [lines addObject:zh ? @"此时没有已赋值的变量。" : @"No assigned variables yet."];
        countLabel.stringValue = [NSString stringWithFormat:@"%ld / %lu   %@",(long)index+1,(unsigned long)items.count,
            [trace[@"truncated"] boolValue] ? (zh ? @"记录已截断" : @"Trace truncated") : (zh ? @"执行回放" : @"Replay")];
    } else {
        heading.stringValue = entry[@"name"];
        summary.stringValue = entry[@"purpose"];
        NSString *scope = [entry[@"headings"] boolValue] ? (zh ? @"读取全文 · 修改标题" : @"Read document · Edit headings") :
            (zh ? @"仅读取选区 · 修改正文" : @"Read selection · Edit text");
        [lines addObject:scope];
        NSInteger i = 0;
        for (NSDictionary *step in entry[@"steps"])
            [lines addObject:[NSString stringWithFormat:@"%ld   %@",(long)++i,[self stepDescription:step]]];
        countLabel.stringValue = [NSString stringWithFormat:zh ? @"%lu 个模板 · 在新标签中打开，不修改原文" : @"%lu templates · Opens a new draft without editing your document",(unsigned long)visibleRows.count];
    }
    beforeText.string = entry[@"before"];
    afterText.string = entry[@"after"];
    details.string = [lines componentsJoinedByString:@"\n"];
    for (NSTextView *box in @[beforeText,afterText,details]) [box scrollRangeToVisible:NSMakeRange(0,0)];
}
- (void)tableViewSelectionDidChange:(NSNotification *)note { [self showEntry]; }
- (void)selectIndex:(NSInteger)index {
    if (index>=0 && index<(NSInteger)visibleRows.count) {
        [list selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
        [list scrollRowToVisible:index];
    }
    [self showEntry];
}
- (void)navigate:(id)sender {
    [self selectIndex:sender == last ? (NSInteger)visibleRows.count-1 : list.selectedRow+(sender==next ? 1 : -1)];
}
- (void)reloadItems:(id)sender {
    [visibleRows removeAllObjects];
    NSInteger scope = filter.selectedSegment;
    NSString *query = [search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSUInteger i=0; i<items.count; i++) {
        NSDictionary *item = items[i];
        if (!debugging && scope>0 && [item[@"headings"] boolValue] != (scope==2)) continue;
        if (query.length && ![item[@"name"] localizedCaseInsensitiveContainsString:query] &&
            ![item[@"purpose"] localizedCaseInsensitiveContainsString:query]) continue;
        [visibleRows addObject:@(i)];
    }
    [list reloadData];
    [self selectIndex:[trace[@"failure"] length] ? (NSInteger)items.count-1 : 0];
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)text doCommandBySelector:(SEL)sel {
    if (control != search || text.hasMarkedText) return NO;
    if (sel == @selector(cancelOperation:)) { [self cancelOperation:nil]; return YES; }
    if (sel == @selector(insertNewline:)) {
        if (primary.enabled) [primary performClick:nil];
        return YES;
    }
    return mdx_browse_results(list, sel);
}
- (void)controlTextDidChange:(NSNotification *)note { [self reloadItems:nil]; }
- (void)accept:(id)sender {
    if (!primary.enabled || list.selectedRow<0) return;
    NSInteger index = [visibleRows[list.selectedRow] integerValue];
    choice = debugging ? [items[index][@"row"] integerValue] : index;
    [NSApp stopModal];
}
- (void)cancelOperation:(id)sender { [NSApp stopModal]; }
- (int)present:(NSArray *)entries trace:(NSDictionary *)execution chinese:(BOOL)chinese {
    zh = chinese;
    debugging = execution != nil;
    choice = -1;
    trace = [execution retain];
    steps = [entries retain];
    items = [(debugging ? trace[@"frames"] : entries) retain];
    visibleRows = [NSMutableArray new];
    self.releasedWhenClosed = NO;
    self.hidesOnDeactivate = NO;
    self.title = debugging ? (zh ? @"逐步调试" : @"Debug Steps") : (zh ? @"宏模板中心" : @"Macro Templates");
    heading = [self label:@"" frame:NSMakeRect(336,467,447,31) size:19];
    summary = [self label:@"" frame:NSMakeRect(336,413,444,49) size:13];
    summary.textColor = NSColor.secondaryLabelColor;
    [self label:debugging ? (zh ? @"执行前" : @"Before") : (zh ? @"示例原文" : @"Example")
        frame:NSMakeRect(336,389,446,20) size:12];
    beforeText = [self box:NSMakeRect(336,328,444,58) identifier:@"macro-before"];
    [self label:debugging ? (zh ? @"执行后" : @"After") : (zh ? @"使用默认值的结果" : @"Result with defaults")
        frame:NSMakeRect(336,300,446,20) size:12];
    afterText = [self box:NSMakeRect(336,239,444,58) identifier:@"macro-after"];
    caption = [self label:debugging ? (zh ? @"当前变量" : @"Variables") : (zh ? @"权限、参数和步骤" : @"Access, inputs and steps")
        frame:NSMakeRect(336,210,445,20) size:12];
    details = [self box:NSMakeRect(336,67,444,140) identifier:@"macro-detail"];
    countLabel = [self label:@"" frame:NSMakeRect(20,20,debugging ? 230 : 480,21) size:12];
    countLabel.textColor = NSColor.secondaryLabelColor;
    if (debugging) {
        [self label:zh ? @"执行顺序" : @"Execution order" frame:NSMakeRect(20,470,292,24) size:16];
        NSTextField *note = [self label:zh ? @"点击记录查看详情 · 长文字展示节选" : @"Select a row · Long values are shortened"
            frame:NSMakeRect(20,440,300,26) size:12];
        note.textColor = NSColor.secondaryLabelColor;
        previous = [self button:zh ? @"上一步" : @"Previous" x:239 width:90 action:@selector(navigate:) identifier:@"trace-back"];
        next = [self button:zh ? @"下一步" : @"Next" x:330 width:84 action:@selector(navigate:) identifier:@"trace-next"];
        last = [self button:zh ? @"末尾" : @"Last" x:415 width:78 action:@selector(navigate:) identifier:@"trace-last"];
        primary = [self button:zh ? @"编辑这一步…" : @"Edit This Step…" x:506 width:146 action:@selector(accept:) identifier:@"trace-edit"];
    } else {
        search = [[[NSSearchField alloc] initWithFrame:NSMakeRect(20,468,292,28)] autorelease];
        search.identifier = @"templates-search";
        search.placeholderString = zh ? @"搜索名称或用途" : @"Search templates";
        search.delegate = self;
        [self.contentView addSubview:search];
        filter = [NSSegmentedControl segmentedControlWithLabels:zh ? @[@"全部",@"选区",@"标题"] : @[@"All",@"Selection",@"Headings"]
            trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(reloadItems:)];
        filter.frame = NSMakeRect(18,425,296,32);
        filter.identifier = @"templates-filter";
        filter.selectedSegment = 0;
        [self.contentView addSubview:filter];
        primary = [self button:zh ? @"使用模板" : @"Use Template" x:640 width:145 action:@selector(accept:) identifier:@"templates-use"];
        primary.keyEquivalent = @"\r";
    }
    vmd_style_primary_action(primary);
    NSButton *dismiss = [self button:debugging ? (zh ? @"返回预览" : @"Back to Preview") : (zh ? @"取消" : @"Cancel")
        x:debugging ? 654 : 522 width:debugging ? 132 : 114 action:@selector(cancelOperation:) identifier:@"macro-dismiss"];
    dismiss.keyEquivalent = @"\033";
    return [self runList];
}
- (int)runList {
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(20,67,292,debugging ? 365 : 346)] autorelease];
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    list = [[[NSTableView alloc] initWithFrame:scroll.contentView.bounds] autorelease];
    list.identifier = @"macro-rows";
    list.headerView = nil;
    mdx_result_list(scroll, list);
    list.allowsEmptySelection = NO;
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"entry"] autorelease];
    column.width = 258;
    column.resizingMask = NSTableColumnAutoresizingMask;
    column.editable = NO;
    [list addTableColumn:column];
    list.dataSource = self;
    list.delegate = self;
    list.doubleAction = @selector(accept:);
    list.target = self;
    scroll.documentView = list;
    [self.contentView addSubview:scroll];
    [list sizeToFit];
    self.initialFirstResponder = (debugging || !search) ? (NSView *)list : search;
    [self reloadItems:nil];
    [self center];
    [NSApp runModalForWindow:self];
    [self orderOut:nil];
    list.dataSource = nil;
    list.delegate = nil;
    search.delegate = nil;
    return (int)choice;
}
- (void)dealloc {
    [steps release]; [trace release]; [items release]; [visibleRows release];
    [super dealloc];
}
@end

static int vmd_show_macro_browser(const char *entries, const char *execution, bool chinese) {
    NSArray *rows = [NSJSONSerialization JSONObjectWithData:[@(entries) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSDictionary *trace = execution ? [NSJSONSerialization JSONObjectWithData:[@(execution) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    if (!rows.count || (execution && !trace)) return -1;
    VMDMacroBrowser *panel = [[VMDMacroBrowser alloc] initWithContentRect:NSMakeRect(0,0,800,518)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    panel.appearance=NSApp.appearance;
    int row = [panel present:rows trace:trace chinese:chinese];
    [panel release];
    return row;
}
static int vmd_macro_library(const char *entries, bool chinese) {
    return vmd_show_macro_browser(entries,NULL,chinese);
}
static int vmd_macro_trace(const char *steps, const char *trace, bool chinese) {
    return vmd_show_macro_browser(steps,trace,chinese);
}
