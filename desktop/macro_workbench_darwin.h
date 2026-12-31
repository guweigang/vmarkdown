#pragma once
#import "macro_library_darwin.h"

@interface VMDWorkbench : VMDMacroBrowser {
    NSInteger phase; // library, document selection, preview
    NSMutableSet *marked, *removed;
    NSButton *toggle, *batch, *remove;
    NSString *operation;
}
@end

@implementation VMDWorkbench
- (id)tableView:(NSTableView *)sender objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)i {
    NSDictionary *row = items[[visibleRows[i] integerValue]];
    BOOL on = [marked containsObject:row[@"key"]];
    NSString *symbol = phase ? ([row[@"enabled"] boolValue] ? (on ? @"☑" : @"☐") : @"—") : (on ? @"★" : @"☆");
    return [NSString stringWithFormat:@"  %@   %@",symbol,row[@"name"]];
}
- (void)reloadItems:(id)sender {
    [visibleRows removeAllObjects];
    NSInteger scope = filter.selectedSegment;
    NSString *query = [search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSUInteger i=0; i<items.count; i++) {
        NSDictionary *row = items[i];
        if ([removed containsObject:row[@"key"]]) continue;
        if (!phase && ((scope==1 && ![marked containsObject:row[@"key"]]) ||
            (scope>1 && [row[@"kind"] integerValue]!=scope))) continue;
        if (query.length && ![row[@"name"] localizedCaseInsensitiveContainsString:query] &&
            ![row[@"info"] localizedCaseInsensitiveContainsString:query]) continue;
        [visibleRows addObject:@(i)];
    }
    [list reloadData];
    [self selectIndex:0];
}
- (NSDictionary *)currentRow {
    NSInteger i = list.selectedRow;
    return i>=0 && i<(NSInteger)visibleRows.count ? items[[visibleRows[i] integerValue]] : nil;
}
- (void)showEntry {
    NSDictionary *row = [self currentRow];
    BOOL on = row && [marked containsObject:row[@"key"]];
    heading.stringValue = row[@"name"] ?: (zh ? @"没有匹配的条目" : @"No matches");
    details.string = row[@"info"] ?: (zh ? @"清空搜索或选择全部。" : @"Clear the search or choose All.");
    [details scrollRangeToVisible:NSMakeRange(0,0)];
    primary.enabled = phase ? marked.count>0 : [row[@"enabled"] boolValue];
    toggle.enabled = phase ? (on || (marked.count<12 && [row[@"enabled"] boolValue])) : row!=nil;
    if (phase) {
        toggle.title = on ? (zh ? @"取消勾选" : @"Deselect") : (zh ? @"勾选文档" : @"Select");
        countLabel.stringValue = [NSString stringWithFormat:zh ? @"已选 %lu / 12" : @"Selected %lu / 12",(unsigned long)marked.count];
    } else {
        primary.title = [row[@"kind"] integerValue]==3 ? (zh ? @"运行宏" : @"Run Macro") : (zh ? @"使用模板" : @"Use Template");
        toggle.title = on ? (zh ? @"取消收藏" : @"Unfavorite") : (zh ? @"收藏" : @"Favorite");
        batch.enabled = [row[@"batch"] boolValue];
        remove.hidden = [row[@"kind"] integerValue]!=2;
    }
}
- (void)mark:(id)sender {
    if (!toggle.enabled) return;
    NSString *key = [self currentRow][@"key"];
    if ([marked containsObject:key]) [marked removeObject:key]; else [marked addObject:key];
    if (!phase && filter.selectedSegment==1) [self reloadItems:nil];
    else { [list reloadData]; [self showEntry]; }
}
- (void)trash:(id)sender {
    NSDictionary *row = [self currentRow];
    if ([row[@"kind"] integerValue]!=2) return;
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = zh ? @"删除个人模板？" : @"Delete personal template?";
    alert.informativeText = row[@"name"];
    [alert addButtonWithTitle:zh ? @"取消" : @"Cancel"];
    [alert addButtonWithTitle:zh ? @"删除" : @"Delete"];
    if ([alert runModal]!=NSAlertSecondButtonReturn) return;
    [removed addObject:row[@"key"]];
    [marked removeObject:row[@"key"]];
    [self reloadItems:nil];
}
- (void)accept:(id)sender {
    if (phase && sender==list) { [self mark:sender]; return; }
    if (!phase && ![self currentRow]) return;
    if (sender==batch ? !batch.enabled : !primary.enabled) return;
    operation = sender==batch ? @"batch" : @"use";
    if (!phase) choice = [visibleRows[list.selectedRow] integerValue];
    [NSApp stopModal];
}
- (NSDictionary *)openRows:(NSArray *)entries phase:(NSInteger)mode chinese:(BOOL)chinese {
    zh = chinese;
    phase = mode;
    choice = -1;
    items = [entries retain];
    visibleRows = [NSMutableArray new];
    marked = [NSMutableSet set];
    removed = [NSMutableSet set];
    for (NSDictionary *row in items) if ([row[@"marked"] boolValue]) [marked addObject:row[@"key"]];
    self.releasedWhenClosed = NO;
    self.hidesOnDeactivate = NO;
    self.title = (zh ? @[@"宏工作台",@"选择打开的文档",@"逐篇预览"] : @[@"Macro Workbench",@"Select Open Documents",@"Review Changes"])[phase];
    heading = [self label:@"" frame:NSMakeRect(336,463,444,33) size:18];
    heading.maximumNumberOfLines = 1;
    heading.lineBreakMode = NSLineBreakByTruncatingTail;
    details = [self box:NSMakeRect(336,111,444,342) identifier:@"workbench-details"];
    toggle = [self button:@"" x:332 width:130 action:@selector(mark:) identifier:@"workbench-toggle"];
    [toggle setFrameOrigin:NSMakePoint(332,67)];
    search = [[[NSSearchField alloc] initWithFrame:NSMakeRect(20,468,292,28)] autorelease];
    search.identifier = @"workbench-search";
    search.placeholderString = zh ? @"搜索名称或说明" : @"Search names or descriptions";
    search.delegate = self;
    [self.contentView addSubview:search];
    if (phase) {
        [self label:zh ? @"双击勾选 · 仅修改内存，不保存文件" : @"Double-click to toggle · No files saved" frame:NSMakeRect(20,422,294,32) size:12];
        countLabel = [self label:@"" frame:NSMakeRect(20,18,190,27) size:13];
    } else {
        NSArray *groups=zh ? @[@"全部",@"收藏",@"个人",@"安装",@"内置"] : @[@"All",@"Stars",@"Mine",@"Local",@"Built-in"];
        for(NSDictionary *row in items)if([row[@"kind"] integerValue]==5){groups=[groups arrayByAddingObject:zh?@"文档":@"File"];break;}
        filter = [NSSegmentedControl segmentedControlWithLabels:groups
            trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(reloadItems:)];
        filter.frame = NSMakeRect(18,425,296,32);
        filter.identifier = @"workbench-filter";
        filter.selectedSegment = marked.count ? 1 : 0;
        [self.contentView addSubview:filter];
        remove = [self button:zh ? @"删除模板…" : @"Delete Template…" x:18 width:165 action:@selector(trash:) identifier:@"workbench-remove"];
        batch = [self button:zh ? @"批量处理…" : @"Batch…" x:470 width:130 action:@selector(accept:) identifier:@"workbench-batch"];
        [batch setFrameOrigin:NSMakePoint(470,67)];
    }
    NSButton *close = [self button:phase ? (zh ? @"取消" : @"Cancel") : (zh ? @"关闭" : @"Close")
        x:490 width:115 action:@selector(cancelOperation:) identifier:@"workbench-close"];
    close.keyEquivalent = @"\033";
    primary = [self button:phase==2 ? (zh ? @"应用所选" : @"Apply Selected") : (zh ? @"预览" : @"Preview")
        x:610 width:175 action:@selector(accept:) identifier:@"workbench-use"];
    NSTextField *hint = [self label:zh ? @"↑ ↓ 选择    ↩ 确认    Esc 关闭" : @"↑ ↓ Select    ↩ Confirm    Esc Close" frame:NSMakeRect(phase ? 220 : 196,22,268,20) size:12];
    hint.textColor = NSColor.secondaryLabelColor;
    primary.keyEquivalent = @"\r";
    vmd_style_primary_action(primary);
    [self runList];
    return @{@"action":operation ?: @"", @"index":@(choice), @"marked":marked.allObjects, @"removed":removed.allObjects};
}
@end

static const char *vmd_workbench(const char *data, int phase, bool zh) {
    NSArray *rows = [NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (!rows.count) return NULL;
    VMDWorkbench *panel = [[VMDWorkbench alloc] initWithContentRect:NSMakeRect(0,0,800,518) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    panel.appearance = NSApp.appearance;
    NSDictionary *result = [panel openRows:rows phase:phase chinese:zh];
    NSData *encoded = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
    [panel release];
    return [[[NSString alloc] initWithData:encoded encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}

static const char *vmd_personal_name(const char *name, bool zh) {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = zh ? @"保存为个人模板" : @"Save as Personal Template";
    alert.informativeText = zh ? @"请检查步骤中的固定文字和默认值。它们会保存在本机，运行时填写的答案不会保存。" :
        @"Check for sensitive text in steps and defaults. These are stored locally. Run-time answers are excluded.";
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0,0,330,26)] autorelease];
    field.stringValue = @(name);
    field.identifier = @"personal-name";
    alert.accessoryView = field;
    alert.window.initialFirstResponder = field;
    [alert addButtonWithTitle:zh ? @"保存" : @"Save"];
    [alert addButtonWithTitle:zh ? @"取消" : @"Cancel"];
    return [alert runModal]==NSAlertFirstButtonReturn ? field.stringValue.UTF8String : NULL;
}
