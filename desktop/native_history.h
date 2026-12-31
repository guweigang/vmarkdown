#pragma once
#import "macro_library_darwin.h"

static const char *mdx_version_review(const char *name,const char *file) {
    NSAlert *alert=[[[NSAlert alloc]init]autorelease];
    alert.window.appearance=NSApp.appearance;
    alert.messageText=@"登记回传版本";
    alert.informativeText=[NSString stringWithFormat:@"%@\n请核对审阅人。名称只保存在本机，归档不会改动正文。",@(file)];
    NSTextField *field=[[[NSTextField alloc]initWithFrame:NSMakeRect(0,0,360,26)]autorelease];
    field.placeholderString=@"审阅人或部门";
    field.stringValue=@(name);
    alert.accessoryView=field;
    alert.window.initialFirstResponder=field;
    [alert addButtonWithTitle:@"归档并比较"];
    [alert addButtonWithTitle:@"仅归档"];
    [alert addButtonWithTitle:@"取消"].keyEquivalent=@"\033";
    NSInteger button=[alert runModal];
    if(button!=NSAlertFirstButtonReturn && button!=NSAlertSecondButtonReturn)return NULL;
    return [[(button==NSAlertFirstButtonReturn?@"1":@"0") stringByAppendingString:field.stringValue] UTF8String];
}

@interface MDXVersionPanel : VMDMacroBrowser {
    NSPopUpButton *reference;
    NSButton *restoreButton,*mergeButton;
    NSInteger selected, initialSelection;
    BOOL canEdit;
    NSMutableDictionary *roundNames;
}
@end
@implementation MDXVersionPanel
- (void)dealloc { [roundNames release]; [super dealloc]; }
- (NSString *)titleFor:(NSInteger)i {
    NSDictionary *e=items[i];
    NSDate *date=[NSDate dateWithTimeIntervalSince1970:[e[@"stamp"] doubleValue]/1000];
    NSString *stamp=[NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle];
    return [NSString stringWithFormat:@"#%ld   %@ · %@   %@",(long)(items.count-i),e[@"kind"],e[@"who"],stamp];
}
- (id)tableView:(NSTableView *)sender objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSInteger i=[visibleRows[row] integerValue];
    NSDictionary *e=items[i];
    return [NSString stringWithFormat:@"#%ld   %@   %@\n%@    %@",(long)(items.count-i),e[@"kind"],e[@"who"],roundNames[e[@"round_id"]],[[self titleFor:i] componentsSeparatedByString:@"   "].lastObject];
}
- (void)showEntry {
    NSInteger r=list.selectedRow;
    BOOL ok=r>=0 && r<(NSInteger)visibleRows.count;
    primary.enabled=ok;
    restoreButton.enabled=ok && canEdit;
    mergeButton.enabled=NO;
    if(!ok){ heading.stringValue=@"没有匹配的版本";summary.stringValue=caption.stringValue=@"";return; }
    selected=[visibleRows[r] integerValue];
    NSDictionary *e=items[selected];
    heading.stringValue=[self titleFor:selected];
    summary.stringValue=[NSString stringWithFormat:@"%@   ·   %@",roundNames[e[@"round_id"]],e[@"summary"]];
    BOOL incoming=[e[@"kind"] isEqual:@"回传"];
    mergeButton.hidden=!incoming;
    mergeButton.enabled=canEdit && incoming;
    [restoreButton setFrameOrigin:NSMakePoint(incoming?452:632,restoreButton.frame.origin.y)];
    BOOL used=NO;
    if(incoming)for(NSDictionary *x in items)if([x[@"kind"] isEqual:@"合并"]&&[x[@"source"] isEqual:e[@"source"]])used=YES;
    caption.stringValue=incoming?(used?@"已合并过此稿件。再次审阅时请逐项核对剩余差异。":@"已归档。可使用本轮分享时的原稿进行三方比较。"):@"恢复前会自动备份当前稿，文档宏沿用本地版本。";
}
- (void)reloadItems:(id)sender {
    [visibleRows removeAllObjects];
    for(NSInteger i=0;i<items.count;i++) {
        NSString *s=[[self titleFor:i] stringByAppendingString:roundNames[items[i][@"round_id"]]];
        if(!search.stringValue.length || [s localizedCaseInsensitiveContainsString:search.stringValue])[visibleRows addObject:@(i)];
    }
    [list reloadData];
    [self selectIndex:sender?0:initialSelection];
}
- (void)accept:(id)sender {
    if(list.selectedRow<0)return;
    choice=sender==restoreButton?3:sender==mergeButton?2:1;
    [NSApp stopModal];
}
- (const char *)presentRows:(NSArray *)rows index:(int)idx other:(int)other edit:(BOOL)edit {
    items=[rows retain]; visibleRows=[NSMutableArray new]; initialSelection=idx;selected=idx;canEdit=edit;choice=0;
    self.releasedWhenClosed=NO;self.hidesOnDeactivate=NO;self.title=@"版本历史";
    roundNames=[NSMutableDictionary new];
    for(NSDictionary *entry in rows.reverseObjectEnumerator) {
        NSString *key=entry[@"round_id"];
        if(!roundNames[key])roundNames[key]=[NSString stringWithFormat:@"第 %ld 轮",(long)roundNames.count+1];
    }
    [self label:@"本机历史" frame:NSMakeRect(20,466,270,30) size:18];
    search=[[[NSSearchField alloc]initWithFrame:NSMakeRect(20,423,292,28)]autorelease];
    search.placeholderString=@"搜索审阅人、轮次或版本类型";search.delegate=self;
    [self.contentView addSubview:search];
    heading=[self label:@"" frame:NSMakeRect(340,434,436,62) size:16];
    summary=[self label:@"" frame:NSMakeRect(340,366,436,64) size:13];summary.textColor=NSColor.secondaryLabelColor;
    [self label:@"对比参照" frame:NSMakeRect(340,304,430,24) size:13];
    reference=[[[NSPopUpButton alloc]initWithFrame:NSMakeRect(336,268,438,30) pullsDown:NO]autorelease];
    [reference addItemWithTitle:@"当前稿"];
    for(NSInteger i=0;i<items.count;i++)[reference addItemWithTitle:[self titleFor:i]];
    [reference selectItemAtIndex:other+1];
    [self.contentView addSubview:reference];
    primary=[self button:@"查看差异" x:340 width:120 action:@selector(accept:) identifier:@"history-diff"];
    [primary setFrameOrigin:NSMakePoint(340,222)];
    caption=[self label:@"" frame:NSMakeRect(340,107,430,72) size:13];caption.textColor=NSColor.secondaryLabelColor;
    NSButton *close=[self button:@"关闭" x:16 width:96 action:@selector(cancelOperation:) identifier:@"history-close"];
    close.keyEquivalent=@"\033";
    restoreButton=[self button:@"恢复此版本…" x:452 width:144 action:@selector(accept:) identifier:@"history-restore"];
    mergeButton=[self button:@"审阅回传稿…" x:606 width:170 action:@selector(accept:) identifier:@"history-review"];
    [self runList];
    if(!choice || selected<0 || selected>=(NSInteger)items.count)return NULL;
    return [NSString stringWithFormat:@"{\"action\":%ld,\"index\":%ld,\"other\":%ld}",(long)choice,(long)selected,(long)reference.indexOfSelectedItem-1].UTF8String;
}
@end

static const char *mdx_version_list(const char *json,int selected,int other,bool edit) {
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if(!rows.count)return NULL;
    MDXVersionPanel *p=[[MDXVersionPanel alloc]initWithContentRect:NSMakeRect(0,0,800,518) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    p.appearance=NSApp.appearance;
    const char *result=[p presentRows:rows index:selected other:other edit:edit];
    [p release];return result;
}
static bool mdx_version_diff(const char *title,const char *body,bool restore) {
    NSAlert *alert=[[[NSAlert alloc]init]autorelease];
    alert.window.appearance=NSApp.appearance;
    alert.messageText=restore?@"恢复此版本？":@"版本对比";
    alert.informativeText=[@(title) stringByAppendingString:restore?@"\n将备份当前稿，再恢复正文、图片、页面与审阅记录。保留当前文档宏。":@"\n− 参照版本     + 所选版本"];
    NSScrollView *scroll=[[[NSScrollView alloc]initWithFrame:NSMakeRect(0,0,566,330)]autorelease];
    scroll.hasVerticalScroller=YES;scroll.borderType=NSBezelBorder;
    NSTextView *box=[[[NSTextView alloc]initWithFrame:scroll.contentView.bounds]autorelease];
    box.editable=NO;box.textContainerInset=NSMakeSize(10,8);box.font=[NSFont systemFontOfSize:14];
    box.string=@(body);box.textColor=NSColor.labelColor;scroll.documentView=box;alert.accessoryView=scroll;
    [alert addButtonWithTitle:restore?@"取消":@"返回历史"].keyEquivalent=@"\033";
    if(restore)[alert addButtonWithTitle:@"备份并恢复"].keyEquivalent=@"";
    return [alert runModal]==NSAlertSecondButtonReturn;
}

static const char *mdx_backup_directory(const char *name) {
    NSSavePanel *p=NSSavePanel.savePanel;
    p.title=@"备份审阅项目";
    p.nameFieldStringValue=@(name);
    p.message=@"将新建一个文件夹，包含原稿、所有历史版本、批注和宏。备份未加密，请仅供本人保管。";
    p.prompt=@"备份";
    return [p runModal]==NSModalResponseOK?p.URL.path.UTF8String:NULL;
}
static int mdx_confirm_versions(const char *json) {
    NSArray *choices=[NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if(!choices.count)return -1;
    NSAlert *alert=[[[NSAlert alloc]init]autorelease];
    alert.window.appearance=NSApp.appearance;
    alert.messageText=@"在这里继续审阅？";
    alert.informativeText=@"找到相同文档标识的历史。确认后复制到本机，保留原记录，正文不变。只导入可信备份。";
    NSPopUpButton *picker=[[[NSPopUpButton alloc]initWithFrame:NSMakeRect(0,0,420,28) pullsDown:NO]autorelease];
    for(NSString *s in choices)[picker addItemWithTitle:[NSString stringWithFormat:@"%ld. %@",(long)picker.numberOfItems+1,s]];
    alert.accessoryView=picker;
    [alert addButtonWithTitle:@"导入历史"];
    [alert addButtonWithTitle:@"取消"].keyEquivalent=@"\033";
    return [alert runModal]==NSAlertFirstButtonReturn?(int)picker.indexOfSelectedItem:-1;
}
