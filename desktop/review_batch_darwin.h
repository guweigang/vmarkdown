#pragma once
#import "macro_library_darwin.h"

// Reuse the read-only two-column AppKit browser and its keyboard navigation.
@interface VMDDecisionPanel : VMDMacroBrowser {
    NSMutableSet *excluded;
    NSButton *toggle;
    NSTextField *scope;
    NSArray *picked;
    BOOL voting;
}
@end
@implementation VMDDecisionPanel
- (BOOL)blocked:(NSDictionary *)row {
    return filter.selectedSegment==0 && [row[@"blocked"] boolValue];
}
- (NSDictionary *)current {
    NSInteger i = list.selectedRow;
    return i<0 || i>=(NSInteger)visibleRows.count ? nil : items[[visibleRows[i] integerValue]];
}
- (id)tableView:(NSTableView *)sender objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)i {
    NSDictionary *row = items[[visibleRows[i] integerValue]];
    NSString *symbol = [self blocked:row] ? @"⚠" : @"";
    NSString *line = [row[@"line"] intValue] ? [NSString stringWithFormat:zh?@"第 %@ 行":@"Line %@",row[@"line"]] : (zh?@"未定位":@"Missing");
    return [NSString stringWithFormat:@" %@  %@  ·  %@   %@",symbol,line,row[@"author"],
        [row[@"before"] length] ? row[@"before"] : row[@"after"]];
}
- (NSView *)tableView:(NSTableView *)sender viewForTableColumn:(NSTableColumn *)column row:(NSInteger)i {
    NSTableCellView *cell = (NSTableCellView *)[super tableView:sender viewForTableColumn:column row:i];
    NSButton *check = (NSButton *)[cell viewWithTag:712];
    if (!check) {
        check = [NSButton checkboxWithTitle:@"" target:self action:@selector(toggleRow:)];
        check.tag = 712;
        check.translatesAutoresizingMaskIntoConstraints = NO;
        [cell addSubview:check];
        for (NSLayoutConstraint *constraint in cell.constraints)
            if (constraint.firstItem == cell.textField && constraint.firstAttribute == NSLayoutAttributeLeading)
                constraint.constant = 30;
        [NSLayoutConstraint activateConstraints:@[
            [check.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:5],
            [check.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor]
        ]];
    }
    NSDictionary *row = items[[visibleRows[i] integerValue]];
    check.enabled = ![self blocked:row];
    check.state = check.enabled && ![excluded containsObject:row[@"id"]] ? NSControlStateValueOn : NSControlStateValueOff;
    check.accessibilityLabel = cell.textField.stringValue;
    return cell;
}
- (void)toggleRow:(NSButton *)sender {
    NSInteger i = [list rowForView:sender];
    if (i < 0) return;
    [self selectIndex:i];
    [self mark:sender];
    [self makeFirstResponder:list];
}
- (void)sendEvent:(NSEvent *)event {
    // With full keyboard access disabled, AppKit can keep tabbing within the table.
    if (event.type == NSEventTypeKeyDown && event.keyCode == 48 && !NSApp.fullKeyboardAccessEnabled &&
        !(event.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption))) {
        NSArray *sections = @[list, details, beforeText, afterText];
        NSUInteger i = [sections indexOfObjectIdenticalTo:self.firstResponder];
        if (i != NSNotFound) {
            NSUInteger delta = (event.modifierFlags & NSEventModifierFlagShift) ? sections.count - 1 : 1;
            if ([self makeFirstResponder:sections[(i + delta) % sections.count]]) return;
        }
    }
    if (event.type == NSEventTypeKeyDown && self.firstResponder == list &&
        event.keyCode == 49 && !(event.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption))) {
        if (!event.isARepeat) [self mark:list];
        return;
    }
    [super sendEvent:event];
}
- (void)showEntry {
    NSDictionary *row = [self current];
    BOOL reject = filter.selectedSegment==1;
    NSMutableArray *ids = [NSMutableArray array];
    NSUInteger conflicts = 0, divided = 0;
    for (NSDictionary *item in items) {
        if ([self blocked:item]) conflicts++;
        else if (![excluded containsObject:item[@"id"]]) [ids addObject:item[@"id"]];
        else if ([item[@"divided"] boolValue]) divided++;
    }
    primary.enabled = ids.count>0;
    primary.title = [NSString stringWithFormat:reject ? (zh?@"拒绝 %lu 处":@"Reject %lu") : (zh?@"接受 %lu 处":@"Accept %lu"),(unsigned long)ids.count];
    countLabel.stringValue = [NSString stringWithFormat:zh?@"共 %lu 处   ·   已选 %lu   ·   冲突跳过 %lu":@"%lu total   ·   %lu selected   ·   %lu conflicts skipped",
        (unsigned long)items.count,(unsigned long)ids.count,(unsigned long)conflicts];
    if (divided) countLabel.stringValue = [countLabel.stringValue stringByAppendingFormat:zh?@"   ·   分歧未选 %lu":@"   ·   %lu disputed not selected",(unsigned long)divided];
    scope.stringValue = reject ? (zh?@"拒绝只更新审阅记录，保留正文和讨论。":@"Reject keeps the original text and discussion.") :
        (zh?@"接受会立即保存正文，可用「撤销审阅」恢复。":@"Accept saves the file immediately. Use Undo Review to restore it.");
    if (voting) {
        scope.stringValue = zh?@"只记录意见，不改正文。回传后由原稿作者决定。":@"Records opinions only. The author makes the final decision.";
        primary.title = [NSString stringWithFormat:@"%@ %lu", [filter labelForSegment:filter.selectedSegment], (unsigned long)ids.count];
    }
    toggle.enabled = row && ![self blocked:row];
    if (!row) return;
    toggle.title = [excluded containsObject:row[@"id"]] ? (zh?@"勾选":@"Include") : (zh?@"取消勾选":@"Exclude");
    heading.stringValue = row[@"author"];
    details.textColor = ([self blocked:row] || [row[@"divided"] boolValue]) ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
    if ([self blocked:row]) details.string = [row[@"line"] intValue] ?
        (zh?@"与其他修订重叠，已跳过。请返回卡片逐条决定。":@"Overlapping changes skipped. Review each card separately.") :
        (zh?@"原文位置已失效。请选中正文，在卡片上重新定位。":@"Text not found. Select the passage and relocate this change on its card.");
    else if([row[@"reason"] length]) details.string=row[@"reason"];
    else details.string = reject ? (zh?@"保留原文，拒绝下方建议。":@"Keep the original and reject this proposal.") :
        (zh?@"确认后将原文替换为下方建议。":@"Replace the original with the proposed text.");
    [details scrollRangeToVisible:NSMakeRange(0,0)];
    beforeText.string = [row[@"before"] length] ? row[@"before"] : (zh?@"（插入位置）":@"(Insertion point)");
    afterText.string = [row[@"after"] length] ? row[@"after"] : (zh?@"（删除）":@"(Deletion)");
    [beforeText scrollRangeToVisible:NSMakeRange(0,0)];
    [afterText scrollRangeToVisible:NSMakeRange(0,0)];
}
- (void)reloadItems:(id)sender {
    NSInteger index = MAX(0,list.selectedRow);
    [visibleRows removeAllObjects];
    for (NSUInteger i=0;i<items.count;i++) [visibleRows addObject:@(i)];
    [list reloadData];
    [self selectIndex:index];
}
- (void)selectGroup:(NSButton *)sender {
    [excluded removeAllObjects];
    for (NSDictionary *row in items) {
        if (sender.tag == 1 || [row[@"divided"] boolValue]) [excluded addObject:row[@"id"]];
    }
    [self reloadItems:nil];
}
- (void)mark:(id)sender {
    NSDictionary *row = [self current];
    if (!row || [self blocked:row]) return;
    NSString *key = row[@"id"];
    if ([excluded containsObject:key]) [excluded removeObject:key]; else [excluded addObject:key];
    [self reloadItems:nil];
}
- (void)accept:(id)sender {
    if (sender==list) { [self mark:sender]; return; }
    NSMutableArray *ids = [NSMutableArray array];
    for (NSDictionary *row in items) if (![self blocked:row] && ![excluded containsObject:row[@"id"]]) [ids addObject:row[@"id"]];
    if (!ids.count) return;
    picked = [ids copy];
    [NSApp stopModal];
}
- (NSDictionary *)choose:(NSArray *)entries chinese:(BOOL)chinese {
    zh = chinese;
    items = [entries retain];
    visibleRows = [NSMutableArray new];
    excluded = [NSMutableSet set];
    voting = [entries.firstObject[@"vote"] boolValue];
    for (NSDictionary *row in entries) if ([row[@"divided"] boolValue]) [excluded addObject:row[@"id"]];
    self.releasedWhenClosed = NO;
    self.hidesOnDeactivate = NO;
    self.title = zh ? @"批量审阅 · 当前筛选中的待审修订" : @"Review Pending Changes in Current Filter";
    filter = [NSSegmentedControl segmentedControlWithLabels:zh?@[@"接受",@"拒绝"]:@[@"Accept",@"Reject"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(reloadItems:)];
    if (voting) {
        [filter setLabel:zh?@"赞成":@"Agree" forSegment:0];
        [filter setLabel:zh?@"反对":@"Disagree" forSegment:1];
    }
    filter.selectedSegment = 0;
    filter.identifier = @"decision-mode";
    filter.frame = NSMakeRect(18,464,296,32);
    [self.contentView addSubview:filter];
    [self label:zh?@"空格或双击切换勾选":@"Space or double-click to toggle" frame:NSMakeRect(20,424,290,24) size:12];
    heading = [self label:@"" frame:NSMakeRect(336,468,440,28) size:18];
    heading.maximumNumberOfLines = 1;
    details = [self box:NSMakeRect(336,414,442,52) identifier:@"decision-reason"];
    details.textContainerInset = NSMakeSize(0,1);
    details.textContainer.lineFragmentPadding = 0;
    details.font = [NSFont systemFontOfSize:12];
    details.drawsBackground = NO;
    details.enclosingScrollView.drawsBackground = NO;
    details.enclosingScrollView.autohidesScrollers = YES;
    [self label:zh?@"− 原文":@"− Original" frame:NSMakeRect(336,392,440,20) size:13];
    beforeText = [self box:NSMakeRect(336,278,442,110) identifier:@"decision-before"];
    [self label:zh?@"+ 建议":@"+ Proposed" frame:NSMakeRect(336,250,440,20) size:13];
    afterText = [self box:NSMakeRect(336,136,442,110) identifier:@"decision-after"];
    scope = [self label:@"" frame:NSMakeRect(336,62,442,34) size:12];
    toggle = [self button:@"" x:332 width:130 action:@selector(mark:) identifier:@"decision-toggle"];
    [toggle setFrameOrigin:NSMakePoint(332,98)];
    NSButton *all = [self button:zh?@"全选":@"Select All" x:470 width:130 action:@selector(selectGroup:) identifier:@"decision-all"];
    if (excluded.count) all.title = zh ? @"选无分歧项" : @"Select Undisputed";
    [all setFrameOrigin:NSMakePoint(470,98)];
    NSButton *none = [self button:zh?@"取消全选":@"Deselect All" x:608 width:166 action:@selector(selectGroup:) identifier:@"decision-none"];
    none.tag = 1;
    [none setFrameOrigin:NSMakePoint(608,98)];
    countLabel = [self label:@"" frame:NSMakeRect(20,18,455,25) size:12];
    NSButton *close = [self button:zh?@"取消":@"Cancel" x:486 width:120 action:@selector(cancelOperation:) identifier:@"decision-cancel"];
    close.keyEquivalent = @"\033";
    primary = [self button:@"" x:610 width:175 action:@selector(accept:) identifier:@"decision-commit"];
    [self runList];
    return picked ? @{@"ids":[picked autorelease],@"reject":[NSNumber numberWithBool:filter.selectedSegment==1]} : nil;
}
@end

static const char *vmd_revision_batch(const char *data, bool chinese) {
    NSArray *rows = [NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (!rows.count) return NULL;
    VMDDecisionPanel *panel = [[VMDDecisionPanel alloc] initWithContentRect:NSMakeRect(0,0,800,518)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSDictionary *answer = [panel choose:rows chinese:chinese];
    [panel release];
    if (!answer) return NULL;
    NSData *encoded = [NSJSONSerialization dataWithJSONObject:answer options:0 error:nil];
    return [[[NSString alloc] initWithData:encoded encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}

static bool vmd_reanchor(const char *old, const char *location, const char *replacement, bool zh) {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = zh ? @"将修订定位到这里？" : @"Move this change here?";
    alert.informativeText = zh ? @"只更新位置，正文不会改变。" : @"Only the target changes. The document stays unchanged.";
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,440,210)] autorelease];
    scroll.hasVerticalScroller = YES;
    NSTextView *text = [[[NSTextView alloc] initWithFrame:scroll.contentView.bounds] autorelease];
    text.editable = NO;
    text.identifier = @"relocate-details";
    text.font = [NSFont systemFontOfSize:14];
    text.string = [NSString stringWithFormat:zh?@"旧引文\n%@\n\n新位置\n%@\n\n建议\n%@":@"Original quote\n%@\n\nNew target\n%@\n\nProposed\n%@",
        *old?@(old):(zh?@"（插入）":@"(Insertion)"),@(location),*replacement?@(replacement):(zh?@"（删除）":@"(Deletion)")];
    scroll.documentView = text;
    alert.accessoryView = scroll;
    [alert addButtonWithTitle:zh?@"重新定位":@"Relocate"];
    [alert addButtonWithTitle:zh?@"取消":@"Cancel"];
    return [alert runModal]==NSAlertFirstButtonReturn;
}
