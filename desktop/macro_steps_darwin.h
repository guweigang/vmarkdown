#pragma once
#import <AppKit/AppKit.h>

// Match the filled action in primary_action_button without changing Return handling.
static void vmd_style_primary_action(NSButton *button) {
    button.bezelColor = [NSColor colorWithSRGBRed:0 green:122.0/255.0 blue:1 alpha:1];
}

static NSArray *vmd_actions(void) {
    return @[@"upper",@"lower",@"trim",@"bold",@"italic",@"underline",@"strike",@"promote",@"demote",@"replace",@"wrap",@"level",@"constant",@"input",@"branch",@"otherwise",@"end"];
}
static NSArray *vmd_action_titles(BOOL zh) {
    return zh ? @[@"转大写",@"转小写",@"去首尾空白",@"加粗",@"斜体",@"下划线",@"删除线",@"标题升一级",@"标题降一级",@"替换文字",@"添加前后缀",@"指定标题级别",@"固定变量",@"运行时输入",@"如果",@"否则",@"结束"] :
        @[@"Uppercase",@"Lowercase",@"Trim spaces",@"Bold",@"Italic",@"Underline",@"Strike",@"Promote headings",@"Demote headings",@"Replace text",@"Prefix and suffix",@"Set heading level",@"Fixed variable",@"Ask at run time",@"If",@"Else",@"End"];
}
static BOOL vmd_heading_action(NSString *action) {
    return [@[@"promote",@"demote",@"level"] containsObject:action];
}
static BOOL vmd_variable(NSString *action) {
    return [@[@"constant",@"input"] containsObject:action];
}
static BOOL vmd_control(NSString *action) {
    return [@[@"branch",@"otherwise",@"end"] containsObject:action];
}
static NSString *vmd_scope_action(NSArray *rows) {
    for (NSDictionary *row in rows)
        if (!vmd_variable(row[@"action"]) && !vmd_control(row[@"action"])) return row[@"action"];
    return nil;
}
static NSMutableDictionary *vmd_step(NSString *action) {
    return [[@{@"action":action,@"first":[action isEqual:@"level"] ? @"2" : @"",
              @"second":@"",@"condition":@"",@"operand":@"",@"times":@1} mutableCopy] autorelease];
}
static NSString *vmd_steps_json(NSArray *steps) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:steps options:0 error:nil];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}
// Whitespace stays literal in the fields. Make it visible in the row summary.
static NSString *vmd_step_value(NSString *text) {
    if (![text length]) return @"";
    if (![text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)
        text = [text stringByReplacingOccurrencesOfString:@" " withString:@"␣"];
    return [[text stringByReplacingOccurrencesOfString:@"\t" withString:@"⇥"]
        stringByReplacingOccurrencesOfString:@"\n" withString:@"↵"];
}
static NSString *const VMDStepPasteboard = @"app.markdocx.macro-step";
@interface VMDStepEditor : NSPanel <NSTableViewDataSource,NSTableViewDelegate,NSTextFieldDelegate> {
    NSMutableArray *rows;
    NSTableView *table;
    NSPopUpButton *actions, *condition, *level, *source;
    NSTextField *first, *second, *operand, *repeatLabel, *notice, *empty, *scope, *detail, *rule, *firstLabel, *secondLabel;
    NSStepper *repeat;
    NSTextField *help, *loopTitle;
    NSButton *business, *insertFirst, *insertSecond, *insertValue, *example, *up, *down, *remove, *done, *add;
    NSArray *conditions, *labels;
    BOOL zh, locked, headings;
}
@property NSInteger initialStep;
- (NSArray *)edit:(NSArray *)steps chinese:(BOOL)chinese locked:(BOOL)fixedScope;
@end

@implementation VMDStepEditor
- (NSTextField *)caption:(NSString *)title x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width {
    NSTextField *label = [NSTextField labelWithString:title];
    label.frame = NSMakeRect(x,y,width,20);
    label.font = [NSFont boldSystemFontOfSize:13];
    [self.contentView addSubview:label];
    return label;
}
- (NSButton *)button:(NSString *)title x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width action:(SEL)action {
    NSButton *b = [NSButton buttonWithTitle:title target:self action:action];
    b.frame = NSMakeRect(x,y,width,32);
    [self.contentView addSubview:b];
    return b;
}
- (NSPopUpButton *)popup:(CGFloat)x y:(CGFloat)y width:(CGFloat)width action:(SEL)action {
    NSPopUpButton *p = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(x,y,width,30)] autorelease];
    p.target = self;
    p.action = action;
    p.autoenablesItems = NO;
    [self.contentView addSubview:p];
    return p;
}
- (NSTextField *)field:(NSString *)identifier y:(CGFloat)y {
    NSTextField *field = [NSTextField textFieldWithString:@""];
    field.frame = NSMakeRect(397,y,312,26);
    field.identifier = identifier;
    field.delegate = self;
    [self.contentView addSubview:field];
    return field;
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)sender { return rows.count; }
- (id)tableView:(NSTableView *)sender objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)index {
    NSDictionary *row = rows[index];
    NSString *name = vmd_action_titles(zh)[[vmd_actions() indexOfObject:row[@"action"]]];
    NSString *detail = @"";
    if (vmd_variable(row[@"action"])) detail = [@" · " stringByAppendingString:row[@"first"]];
    if ([row[@"action"] isEqual:@"branch"]) name = [name stringByAppendingFormat:@" %@",[row[@"first"] length] ? row[@"first"] : (zh ? @"当前文字" : @"current text")];
    if (!vmd_control(row[@"action"])) {
        for (NSInteger i=index-1;i>=0;i--) {
            NSString *key = rows[i][@"action"];
            if ([key isEqual:@"end"]) break;
            if (vmd_control(key)) { name = [@"      ↳ " stringByAppendingString:name]; break; }
        }
    }
    if ([row[@"action"] isEqual:@"level"]) detail = [@"  H" stringByAppendingString:row[@"first"]];
    if ([row[@"action"] isEqual:@"replace"]) detail = [NSString stringWithFormat:@"  “%@” → “%@”",vmd_step_value(row[@"first"]),vmd_step_value(row[@"second"])];
    if ([row[@"action"] isEqual:@"wrap"]) detail = [NSString stringWithFormat:@"  %@…%@",vmd_step_value(row[@"first"]),vmd_step_value(row[@"second"])];
    NSString *rule = [row[@"condition"] length] ? [NSString stringWithFormat:@" · %@ “%@”",labels[[conditions indexOfObject:row[@"condition"]]],vmd_step_value(row[@"operand"])] : @"";
    NSString *times = [row[@"times"] integerValue] > 1 ? [NSString stringWithFormat:@" ×%@",row[@"times"]] : @"";
    return [NSString stringWithFormat:@"  ≡   %ld   %@%@%@%@",(long)index+1,name,times,rule,detail];
}
- (NSArray *)variableNames {
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *row in rows)
        if (vmd_variable(row[@"action"]) && [row[@"first"] length]) [names addObject:row[@"first"]];
    return names;
}
- (NSButton *)insertButton:(CGFloat)y field:(NSTextField *)field {
    NSButton *b = [self button:@"+" x:673 y:y width:40 action:@selector(chooseVariable:)];
    b.identifier = [field.identifier stringByAppendingString:@"-insert"];
    b.toolTip = zh ? @"插入变量" : @"Insert a variable";
    b.accessibilityLabel = b.toolTip;
    return b;
}
- (NSMenu *)variableMenuForButton:(NSButton *)sender {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    for (NSString *name in [self variableNames]) {
        NSMenuItem *item = [menu addItemWithTitle:name action:@selector(insertVariable:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = sender;
    }
    return menu;
}
- (void)chooseVariable:(NSButton *)sender {
    NSMenu *menu = [self variableMenuForButton:sender];
    if (!menu.numberOfItems) {
        notice.stringValue = zh ? @"先从动作列表添加「运行时输入」或「固定变量」" : @"Add a variable or prompt from the actions list first";
        return;
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,0) inView:sender];
}
- (void)insertVariable:(NSMenuItem *)item {
    NSTextField *target = item.representedObject == insertFirst ? first : item.representedObject == insertSecond ? second : operand;
    NSString *value = [NSString stringWithFormat:@"{{%@}}",item.title];
    NSTextView *editor = (NSTextView *)target.currentEditor;
    NSString *text = editor ? editor.string : target.stringValue;
    NSRange range = editor ? editor.selectedRange : NSMakeRange(text.length,0);
    if (range.location == NSNotFound || NSMaxRange(range) > text.length) range = NSMakeRange(text.length,0);
    if (editor) {
        if (![editor shouldChangeTextInRange:range replacementString:value]) return;
        [editor replaceCharactersInRange:range withString:value];
        [editor didChangeText];
    } else {
        target.stringValue = [text stringByReplacingCharactersInRange:range withString:value];
    }
    [self changed:target];
    [self makeFirstResponder:target];
    [target.currentEditor setSelectedRange:NSMakeRange(range.location+value.length,0)];
}
- (void)business:(id)sender {
    if (locked || rows.count) return;
    NSString *client = zh ? @"客户" : @"Client";
    NSString *channel = zh ? @"渠道" : @"Channel";
    NSString *external = zh ? @"外部" : @"External";
    NSArray *exampleRows = @[
        @{@"action":@"input",@"first":client,@"second":zh ? @"星河" : @"Acme"},
        @{@"action":@"input",@"first":channel,@"second":external},
        @{@"action":@"constant",@"first":zh ? @"标记" : @"Label",@"second":zh ? @"内部" : @"Internal"},
        @{@"action":@"branch",@"first":channel,@"condition":@"equals",@"operand":external},
        @{@"action":@"upper"},
        @{@"action":@"wrap",@"first":zh ? @"[{{客户}}] " : @"[{{Client}}] "},
        @{@"action":@"otherwise"},
        @{@"action":@"trim"},
        @{@"action":@"wrap",@"first":zh ? @"[{{标记}}] " : @"[{{Label}}] "},
        @{@"action":@"end"},
        @{@"action":@"bold"}
    ];
    for (NSDictionary *values in exampleRows) {
        NSMutableDictionary *row = vmd_step(values[@"action"]);
        [row addEntriesFromDictionary:values];
        [rows addObject:row];
    }
    [self selectRow:3];
}
- (void)refresh {
    NSInteger index = table.selectedRow;
    BOOL active = index >= 0 && index < (NSInteger)rows.count;
    NSString *scopeAction = vmd_scope_action(rows);
    if (scopeAction) headings = vmd_heading_action(scopeAction);
    BOOL fixed = locked || scopeAction;
    scope.stringValue = !fixed ? (zh ? @"先添加一个动作" : @"Add an action to begin") :
        headings ? (zh ? @"依次处理每个 # 标题" : @"For each # heading") : (zh ? @"依次处理同一选区" : @"On the same selection");
    for (NSMenuItem *item in actions.itemArray)
        item.enabled = item.tag >= 12 || !fixed || headings == vmd_heading_action(vmd_actions()[item.tag]);
    if (!actions.selectedItem.enabled) [actions selectItemAtIndex:headings ? 7 : 0];
    add.enabled = rows.count < 16;
    up.enabled = active && index > 0 && !vmd_control(rows[index][@"action"]);
    down.enabled = active && index+1 < (NSInteger)rows.count && !vmd_control(rows[index][@"action"]);
    remove.enabled = active;
    empty.hidden = rows.count > 0;
    business.hidden = example.hidden = locked || rows.count > 0;
    NSMutableDictionary *row = active ? rows[index] : nil;
    detail.stringValue = active ? vmd_action_titles(zh)[[vmd_actions() indexOfObject:row[@"action"]]] :
        (zh ? @"步骤设置" : @"Step settings");
    rule.stringValue = fixed && headings ? (zh ? @"条件 · 标题名称" : @"Condition · Heading title") :
        (zh ? @"条件 · 当前文字" : @"Condition · Current text");
    BOOL replacing = [row[@"action"] isEqual:@"replace"];
    BOOL wrapping = [row[@"action"] isEqual:@"wrap"];
    BOOL variable = vmd_variable(row[@"action"]);
    BOOL marker = vmd_control(row[@"action"]);
    BOOL branch = [row[@"action"] isEqual:@"branch"];
    first.hidden = second.hidden = !replacing && !wrapping && !variable;
    insertFirst.hidden = insertSecond.hidden = !replacing && !wrapping;
    first.frame = NSMakeRect(470,379,variable ? 239 : 201,26);
    second.frame = NSMakeRect(470,344,variable ? 239 : 201,26);
    firstLabel.hidden = secondLabel.hidden = first.hidden;
    firstLabel.stringValue = replacing ? (zh ? @"查找" : @"Find") : (zh ? @"前缀" : @"Prefix");
    secondLabel.stringValue = replacing ? (zh ? @"替换为" : @"Replace") : (zh ? @"后缀" : @"Suffix");
    level.hidden = ![row[@"action"] isEqual:@"level"];
    first.placeholderString = replacing ? (zh ? @"查找文字" : @"Find text") : (zh ? @"前缀" : @"Prefix");
    second.placeholderString = replacing ? (zh ? @"替换为（留空即删除）" : @"Replace with (blank deletes)") : (zh ? @"后缀" : @"Suffix");
    if (variable) {
        firstLabel.stringValue = zh ? @"变量名" : @"Name";
        first.placeholderString = zh ? @"例如：客户" : @"e.g. Client";
        BOOL input = [row[@"action"] isEqual:@"input"];
        secondLabel.stringValue = input ? (zh ? @"默认值" : @"Default") : (zh ? @"固定值" : @"Value");
        second.placeholderString = input ? (zh ? @"选填，每次运行时询问" : @"Optional, prompted each run") : (zh ? @"输入固定文字" : @"Enter fixed text");
    }
    source.hidden = !branch;
    if (branch) {
        [source removeAllItems];
        [source addItemWithTitle:headings ? (zh ? @"标题名称" : @"Heading title") : (zh ? @"当前文字" : @"Current text")];
        source.lastItem.representedObject = @"";
        for (NSString *key in [self variableNames]) {
            [source addItemWithTitle:[@"◆ " stringByAppendingString:key]];
            source.lastItem.representedObject = key;
        }
        NSInteger pos = [source indexOfItemWithRepresentedObject:row[@"first"]];
        if (pos < 0) {
            [source addItemWithTitle:[@"? " stringByAppendingString:row[@"first"]]];
            source.lastItem.representedObject = row[@"first"];
            pos = source.numberOfItems-1;
        }
        [source selectItemAtIndex:pos];
        rule.stringValue = zh ? @"判断方式" : @"Compare";
    }
    rule.hidden = condition.hidden = variable || (marker && !branch);
    [condition itemAtIndex:0].enabled = !branch;
    loopTitle.hidden = repeatLabel.hidden = repeat.hidden = marker || variable;
    help.stringValue = variable ? (zh ? @"名称和默认值会随脚本保存，勿填密码。" : @"Saved with the script. Avoid secrets.") :
        marker ? (zh ? @"选中「如果」或「否则」后添加动作。" : @"Select If or Else, then add actions.") :
        (zh ? @"条件不满足时，直接继续下一步。" : @"If false, continue to the next step.");
    remove.title = marker ? (zh ? @"解除分支" : @"Ungroup") : (zh ? @"删除" : @"Delete");
    first.accessibilityLabel = first.placeholderString;
    second.accessibilityLabel = second.placeholderString;
    first.stringValue = row[@"first"] ?: @"";
    second.stringValue = row[@"second"] ?: @"";
    [level selectItemAtIndex:level.hidden ? 0 : [row[@"first"] integerValue]-1];
    [condition selectItemAtIndex:active ? [conditions indexOfObject:row[@"condition"]] : 0];
    condition.enabled = repeat.enabled = active;
    insertValue.hidden = operand.hidden = ![row[@"condition"] length];
    operand.stringValue = row[@"operand"] ?: @"";
    repeat.integerValue = active ? [row[@"times"] integerValue] : 1;
    [self validateSteps];
}
- (void)validateSteps {
    repeatLabel.stringValue = [NSString stringWithFormat:zh ? @"最多执行 %ld 次" : @"Run up to %ld times",(long)repeat.integerValue];
    NSString *problem = nil;
    NSArray *names = [self variableNames];
    NSInteger phase = 0, actionCount = 0, start = 0, questions = 0;
    NSMutableSet *seen = [NSMutableSet set];
    NSInteger index = 0;
    for (NSDictionary *row in rows) {
        index++;
        NSString *key = row[@"action"];
        NSString *name = row[@"first"];
        if (vmd_variable(key)) {
            if ([key isEqual:@"input"]) questions++;
            if (phase) problem = zh ? @"变量请放在分支外" : @"Move variables outside the branch";
            else if (!name.length || name.length > 32 || [seen containsObject:name] ||
                ![name isEqual:[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]] ||
                [name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"{}\r\n\t"]].location != NSNotFound)
                problem = zh ? @"请输入唯一的变量名（1–32 字）" : @"Use a unique name (1–32 characters)";
            else if ([key isEqual:@"constant"] && ![row[@"second"] length])
                problem = zh ? @"请填写固定值" : @"Enter a fixed value";
            [seen addObject:name];
            if (seen.count > 6 || questions > 4) problem = zh ? @"最多 6 个变量，其中 4 个可提问" : @"Max 6 variables, including 4 prompts";
        } else {
            if ([key isEqual:@"branch"]) {
                if (phase) problem = zh ? @"请将分支平行排列" : @"Branches cannot nest";
                if (name.length && ![names containsObject:name]) problem = zh ? @"请重新选择判断对象" : @"Choose a valid source";
                phase = 1;
                start = actionCount;
            } else if ([key isEqual:@"otherwise"]) {
                if (phase != 1) problem = zh ? @"请调整分支顺序" : @"Check branch order";
                phase = 2;
            } else if ([key isEqual:@"end"]) {
                if (phase != 2 || actionCount == start) problem = zh ? @"请在分支中添加动作" : @"Add actions inside the branch";
                phase = 0;
            } else actionCount++;
            for (NSString *field in @[@"first",@"second",@"operand"]) {
                NSString *text = row[field];
                NSUInteger references = 0;
                while ([text containsString:@"{{"]) {
                    text = [text substringFromIndex:NSMaxRange([text rangeOfString:@"{{"])];
                    NSRange end = [text rangeOfString:@"}}"];
                    if (end.location == NSNotFound || ![names containsObject:[text substringToIndex:end.location]] || ++references > 8) {
                        problem = zh ? @"检查变量引用，每项最多 8 个" : @"Check variable names (max 8 per field)";
                        break;
                    }
                    text = [text substringFromIndex:NSMaxRange(end)];
                }
            }
        }
        if ([row[@"action"] isEqual:@"replace"] && ![row[@"first"] length]) problem = zh ? @"请填写查找文字" : @"Enter text to find";
        if ([row[@"action"] isEqual:@"wrap"] && ![row[@"first"] length] && ![row[@"second"] length]) problem = zh ? @"请填写前缀或后缀" : @"Enter a prefix or suffix";
        if ([row[@"condition"] length] && ![row[@"operand"] length]) problem = zh ? @"请填写条件" : @"Enter a condition value";
        for (NSString *key in @[@"first",@"second",@"operand"])
            if ([row[key] lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 1024)
                problem = zh ? @"参数超过 1024 字节" : @"Value exceeds 1024 bytes";
        if (problem) break;
    }
    if (!problem && rows.count && (!actionCount || phase)) problem = zh ? @"请补充动作并完成分支" : @"Add an action and complete the branch";
    done.enabled = !problem && (rows.count || !locked);
    notice.textColor = problem ? NSColor.systemRedColor : NSColor.secondaryLabelColor;
    notice.stringValue = problem ? [NSString stringWithFormat:zh ? @"第 %ld 步 · %@" : @"Step %ld · %@",(long)index,problem] :
        [NSString stringWithFormat:zh ? @"%lu / 16 步 · 每次重复前重新判断条件" : @"%lu / 16 steps · Check condition before each repetition",(unsigned long)rows.count];
}
- (void)changed:(id)sender {
    NSInteger index = table.selectedRow;
    if (index < 0) return;
    NSMutableDictionary *row = rows[index];
    if (sender == condition) {
        row[@"condition"] = conditions[condition.indexOfSelectedItem];
        insertValue.hidden = operand.hidden = condition.indexOfSelectedItem == 0;
        if (operand.hidden) operand.stringValue = @"";
    }
    row[@"first"] = !source.hidden ? source.selectedItem.representedObject :
        (level.hidden ? first.stringValue : level.titleOfSelectedItem);
    row[@"second"] = second.stringValue;
    row[@"operand"] = operand.stringValue;
    row[@"times"] = @(repeat.integerValue);
    [table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:index] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
    [self validateSteps];
}
- (void)controlTextDidChange:(NSNotification *)note { [self changed:note.object]; }
- (void)tableViewSelectionDidChange:(NSNotification *)note { [self refresh]; }
- (void)selectRow:(NSInteger)index {
    [table reloadData];
    if (index >= 0) {
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
        [table scrollRowToVisible:index];
    }
    [self refresh];
}
- (void)example:(id)sender {
    if (locked || rows.count) return;
    NSMutableDictionary *spaces = vmd_step(@"replace");
    [spaces addEntriesFromDictionary:@{@"first":@"  ",@"second":@" ",@"condition":@"contains",@"operand":@"  ",@"times":@3}];
    [rows addObjectsFromArray:@[spaces,vmd_step(@"trim")]];
    [self selectRow:0];
}
- (void)append:(id)sender {
    if (!add.enabled || !actions.selectedItem.enabled) return;
    NSString *key = vmd_actions()[actions.indexOfSelectedItem];
    NSInteger index = rows.count;
    if ([key isEqual:@"branch"]) {
        if (rows.count > 13) { notice.stringValue = zh ? @"添加分支需要 3 个空位" : @"A branch needs 3 free rows"; return; }
        NSMutableDictionary *test = vmd_step(key);
        test[@"condition"] = @"contains";
        [rows addObjectsFromArray:@[test,vmd_step(@"otherwise"),vmd_step(@"end")]];
    } else {
        if (vmd_variable(key)) {
            index = 0;
            while (index < (NSInteger)rows.count && vmd_variable(rows[index][@"action"])) index++;
        } else if (table.selectedRow >= 0) {
            for (NSInteger i=table.selectedRow; i>=0; i--) {
                NSString *prev = rows[i][@"action"];
                if ([prev isEqual:@"end"]) break;
                if (vmd_control(prev)) { index=table.selectedRow+1; break; }
            }
        }
        [rows insertObject:vmd_step(key) atIndex:index];
    }
    [self selectRow:index];
    if (!first.hidden) [first selectText:nil];
}
- (void)deleteStep:(id)sender {
    NSInteger index = table.selectedRow;
    if (index < 0) return;
    if (vmd_control(rows[index][@"action"])) {
        NSInteger start=index;
        while (start>0 && ![rows[start][@"action"] isEqual:@"branch"]) start--;
        for (NSInteger i=start; i<(NSInteger)rows.count;) {
            NSString *key = rows[i][@"action"];
            BOOL end = [key isEqual:@"end"];
            if (vmd_control(key)) [rows removeObjectAtIndex:i]; else i++;
            if (end) break;
        }
        index=start;
    } else [rows removeObjectAtIndex:index];
    [self selectRow:MIN(index,(NSInteger)rows.count-1)];
}
- (BOOL)moveFrom:(NSInteger)from to:(NSInteger)to {
    if (from < 0 || to < 0 || from >= (NSInteger)rows.count || to >= (NSInteger)rows.count) return NO;
    if (vmd_control(rows[from][@"action"])) { NSBeep(); return NO; }
    id step = [[rows[from] retain] autorelease];
    [rows removeObjectAtIndex:from];
    [rows insertObject:step atIndex:to];
    [self selectRow:to];
    return YES;
}
- (void)nudge:(id)sender {
    [self moveFrom:table.selectedRow to:table.selectedRow + (sender == up ? -1 : 1)];
}
- (BOOL)tableView:(NSTableView *)sender writeRowsWithIndexes:(NSIndexSet *)indexes toPasteboard:(NSPasteboard *)pasteboard {
    [pasteboard declareTypes:@[VMDStepPasteboard] owner:nil];
    return [pasteboard setString:@(indexes.firstIndex).stringValue forType:VMDStepPasteboard];
}
- (NSDragOperation)tableView:(NSTableView *)sender validateDrop:(id<NSDraggingInfo>)info proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)operation {
    if (info.draggingSource != table || row < 0 || row > (NSInteger)rows.count) return NSDragOperationNone;
    [table setDropRow:row dropOperation:NSTableViewDropAbove];
    return NSDragOperationMove;
}
- (BOOL)tableView:(NSTableView *)sender acceptDrop:(id<NSDraggingInfo>)info row:(NSInteger)row dropOperation:(NSTableViewDropOperation)operation {
    NSString *source = [info.draggingPasteboard stringForType:VMDStepPasteboard];
    if (!source || info.draggingSource != table) return NO;
    NSInteger from = source.integerValue;
    return [self moveFrom:from to:row > from ? row-1 : row];
}
- (void)accept:(id)sender {
    [self makeFirstResponder:nil];
    if (done.enabled) [NSApp stopModalWithCode:NSModalResponseOK];
}
- (void)cancelOperation:(id)sender { [NSApp stopModalWithCode:NSModalResponseCancel]; }
- (NSArray *)edit:(NSArray *)steps chinese:(BOOL)chinese locked:(BOOL)fixedScope {
    zh = chinese;
    locked = fixedScope;
    rows = [[NSMutableArray alloc] initWithArray:steps copyItems:NO];
    for (NSUInteger i=0; i<rows.count; i++) rows[i] = [[rows[i] mutableCopy] autorelease];
    labels = [(zh ? @[@"始终执行",@"包含",@"不包含",@"开头是",@"结尾是",@"等于"] :
              @[@"Always",@"Contains",@"Does not contain",@"Starts with",@"Ends with",@"Equals"]) copy];
    conditions = [@[@"",@"contains",@"excludes",@"starts",@"ends",@"equals"] copy];
    self.releasedWhenClosed = NO;
    self.title = zh ? @"编辑步骤" : @"Edit Steps";
    self.hidesOnDeactivate = NO;
    scope = [self caption:@"" x:20 y:420 width:352];
    actions = [self popup:17 y:378 width:247 action:NULL];
    actions.identifier = @"steps-actions";
    [actions addItemsWithTitles:[vmd_action_titles(zh) subarrayWithRange:NSMakeRange(0,15)]];
    [actions itemAtIndex:14].title = zh ? @"条件分支 · 如果 / 否则" : @"Branch · If / Else";
    for (NSInteger i=0; i<actions.numberOfItems; i++) [actions itemAtIndex:i].tag = i;
    add = [self button:zh ? @"+ 添加" : @"+ Add" x:267 y:377 width:108 action:@selector(append:)];
    add.identifier = @"steps-add";
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(20,128,350,238)] autorelease];
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    table = [[[NSTableView alloc] initWithFrame:scroll.contentView.bounds] autorelease];
    table.identifier = @"steps-list";
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"step"] autorelease];
    column.width = 328;
    column.editable = NO;
    [column.dataCell setLineBreakMode:NSLineBreakByTruncatingTail];
    [table addTableColumn:column];
    table.headerView = nil;
    table.rowHeight = 29;
    table.allowsEmptySelection = NO;
    table.usesAlternatingRowBackgroundColors = YES;
    table.dataSource = self;
    table.delegate = self;
    [table registerForDraggedTypes:@[VMDStepPasteboard]];
    [table setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
    scroll.documentView = table;
    [self.contentView addSubview:scroll];
    empty = [self caption:zh ? @"选择上方动作，点「添加」" : @"Choose an action above and click Add." x:28 y:241 width:334];
    example = [self button:zh ? @"试用示例 · 清理多余空格" : @"Try example · Clean up spaces"
        x:56 y:194 width:276 action:@selector(example:)];
    example.identifier = @"steps-example";
    business = [self button:zh ? @"业务示例 · 客户与渠道" : @"Example · Client and channel" x:56 y:158 width:276 action:@selector(business:)];
    business.identifier = @"steps-business";
    empty.alignment = NSTextAlignmentCenter;
    empty.textColor = NSColor.secondaryLabelColor;
    up = [self button:zh ? @"↑ 上移" : @"↑ Up" x:16 y:88 width:106 action:@selector(nudge:)];
    down = [self button:zh ? @"↓ 下移" : @"↓ Down" x:124 y:88 width:112 action:@selector(nudge:)];
    remove = [self button:zh ? @"删除" : @"Delete" x:267 y:88 width:108 action:@selector(deleteStep:)];
    up.identifier = @"steps-up";
    down.identifier = @"steps-down";
    remove.identifier = @"steps-delete";
    NSTextField *drag = [self caption:zh ? @"拖动行调整顺序 · ␣ 表示空格" : @"Drag rows to reorder · ␣ means space" x:20 y:63 width:345];
    drag.font = [NSFont systemFontOfSize:12];
    drag.textColor = NSColor.secondaryLabelColor;
    detail = [self caption:@"" x:397 y:420 width:312];
    first = [self field:@"steps-first" y:379];
    second = [self field:@"steps-second" y:344];
    firstLabel = [self caption:@"" x:397 y:381 width:72];
    secondLabel = [self caption:@"" x:397 y:346 width:72];
    firstLabel.font = secondLabel.font = [NSFont systemFontOfSize:12];
    first.frame = NSMakeRect(470,379,239,26);
    second.frame = NSMakeRect(470,344,239,26);
    level = [self popup:394 y:378 width:318 action:@selector(changed:)];
    level.identifier = @"steps-level";
    [level addItemsWithTitles:@[@"1",@"2",@"3",@"4",@"5",@"6"]];
    rule = [self caption:@"" x:397 y:297 width:312];
    condition = [self popup:394 y:259 width:318 action:@selector(changed:)];
    condition.identifier = @"steps-condition";
    [condition addItemsWithTitles:labels];
    operand = [self field:@"steps-value" y:224];
    operand.placeholderString = zh ? @"输入文字（区分大小写）" : @"Enter text (case sensitive)";
    source = [self popup:394 y:378 width:318 action:@selector(changed:)];
    source.identifier = @"steps-source";
    operand.frame = NSMakeRect(397,224,274,26);
    insertFirst = [self insertButton:376 field:first];
    insertSecond = [self insertButton:341 field:second];
    insertValue = [self insertButton:221 field:operand];
    loopTitle = [self caption:zh ? @"循环" : @"Repeat" x:397 y:174 width:312];
    repeatLabel = [self caption:@"" x:397 y:138 width:248];
    repeatLabel.font = [NSFont systemFontOfSize:13];
    repeat = [[[NSStepper alloc] initWithFrame:NSMakeRect(657,134,24,29)] autorelease];
    repeat.minValue = 1;
    repeat.maxValue = 10;
    repeat.valueWraps = NO;
    repeat.target = self;
    repeat.action = @selector(changed:);
    repeat.identifier = @"steps-repeat";
    repeat.accessibilityLabel = zh ? @"执行次数" : @"Repetitions";
    [self.contentView addSubview:repeat];
    help = [self caption:zh ? @"条件不满足时，直接继续下一步。" : @"If false, continue to the next step." x:397 y:100 width:312];
    help.font = [NSFont systemFontOfSize:12];
    help.textColor = NSColor.secondaryLabelColor;
    notice = [self caption:@"" x:20 y:23 width:450];
    notice.font = [NSFont systemFontOfSize:12];
    NSButton *cancel = [self button:zh ? @"取消" : @"Cancel" x:484 y:18 width:108 action:@selector(cancelOperation:)];
    cancel.keyEquivalent = @"\033";
    cancel.identifier = @"steps-cancel";
    done = [self button:zh ? @"完成" : @"Done" x:598 y:18 width:115 action:@selector(accept:)];
    done.identifier = @"steps-done";
    done.keyEquivalent = @"\r";
    vmd_style_primary_action(done);
    [self selectRow:rows.count ? self.initialStep : -1];
    [self center];
    NSModalResponse result = [NSApp runModalForWindow:self];
    [self orderOut:nil];
    table.delegate = nil;
    table.dataSource = nil;
    return result == NSModalResponseOK ? [[rows copy] autorelease] : nil;
}
- (void)dealloc {
    [labels release]; [conditions release]; [rows release];
    [super dealloc];
}
@end

static NSArray *vmd_edit_steps(NSArray *steps, BOOL zh, BOOL locked, int initial) {
    VMDStepEditor *panel = [[VMDStepEditor alloc] initWithContentRect:NSMakeRect(0,0,730,460)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    panel.initialStep = initial >= 0 && initial < (NSInteger)steps.count ? initial : 0;
    NSArray *result = [panel edit:steps chinese:zh locked:locked];
    [panel release];
    return result;
}

static const char *vmd_edit_macro_steps(const char *json, bool chinese, int initial) {
    NSArray *input = [NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSArray *output = vmd_edit_steps(input,chinese,YES,initial);
    return output ? vmd_steps_json(output).UTF8String : NULL;
}
