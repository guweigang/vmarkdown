#pragma once
#import "macro_library_darwin.h"
#import "agent_panel_darwin.h"

@interface MDXProofCenter : VMDMacroBrowser {
    NSMutableSet *ignored;
    NSButton *mark,*jump,*rank;
    NSTextField *status,*hint;
    NSString *result,*ticket;
    NSTimer *timer;
    NSInteger priority;
}
@end

@implementation MDXProofCenter
- (NSInteger)selectedIssue {
    NSInteger i=list.selectedRow;
    return i>=0 && i<(NSInteger)visibleRows.count ? [visibleRows[i] integerValue] : -1;
}
- (id)tableView:(NSTableView *)sender objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)i {
    NSNumber *index=visibleRows[i];
    NSDictionary *r=items[index.integerValue];
    NSString *flag=[ignored containsObject:index]?@"已忽略":index.integerValue==priority?@"优先":r[@"group"];
    return [NSString stringWithFormat:@"%@   %@   ·   第 %@ 行",flag,r[@"title"],r[@"line"]];
}
- (void)showEntry {
    NSInteger i=[self selectedIssue];
    NSDictionary *r=i<0?nil:items[i];
    BOOL hidden=[ignored containsObject:@(i)],queued=[r[@"pending"] boolValue];
    primary.enabled=r && !hidden && !queued && [r[@"after"] length];
    primary.bezelColor=primary.enabled ? NSColor.systemBlueColor : nil;
    primary.title=queued?@"已加入审阅":@"加入审阅";
    mark.enabled=jump.enabled=r!=nil;
    mark.title=hidden?@"恢复检查":@"忽略此项";
    heading.stringValue=r?r[@"title"]:@"当前分类没有问题";
    heading.toolTip=heading.stringValue;
    status.stringValue=r?[NSString stringWithFormat:@"%@    /    第 %@ 行    ·    %@",r[@"group"],r[@"line"],hidden?@"已忽略":queued?@"等待审阅":[r[@"after"] length]?@"可提交修订":@"请人工核实"]:@"";
    summary.stringValue=r?r[@"reason"]:@"可以切换分类或重新核查。";
    summary.toolTip=summary.stringValue;
    beforeText.string=r?r[@"context"]:@"";
    afterText.string=!r?@"":[r[@"after"] length]?[NSString stringWithFormat:@"%@    →    %@",r[@"before"],r[@"after"]]:@"请定位到正文核对，暂不自动替换。";
    [beforeText scrollRangeToVisible:NSMakeRange(0,0)];
    [afterText scrollRangeToVisible:NSMakeRange(0,0)];
}
- (void)reloadItems:(id)sender {
    [visibleRows removeAllObjects];
    NSInteger n=filter.selectedSegment;
    for(NSUInteger i=0;i<items.count;i++){
        BOOL skip=[ignored containsObject:@(i)];
        if(n==7 ? skip : !skip && (!n || [items[i][@"group"] isEqual:[filter labelForSegment:n]])){
            if(i==priority)[visibleRows insertObject:@(i) atIndex:0];
            else [visibleRows addObject:@(i)];
        }
    }
    [list reloadData];
    [self selectIndex:0];
    countLabel.stringValue=[NSString stringWithFormat:@"共 %lu 项     ·     当前 %lu 项     ·     已忽略 %lu 项",(unsigned long)items.count,(unsigned long)visibleRows.count,(unsigned long)ignored.count];
    rank.enabled=items.count>ignored.count || ticket!=nil;
}
- (void)stopRanking {
    [timer invalidate]; timer=nil;
    if(ticket)mdx_agent_stop(ticket.UTF8String);
    [ticket release]; ticket=nil;
    rank.title=@"AI 排序";
    mark.enabled=[self selectedIssue]>=0;
}
- (void)poll:(NSTimer *)sender {
    const char *raw=mdx_agent_take(ticket.UTF8String);
    if(!raw)return;
    NSDictionary *reply=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    [self stopRanking];
    priority=-1;
    if([reply isKindOfClass:NSDictionary.class] && [reply[@"tool"] isEqual:@"read_passages"] && ![reply[@"excerpt"] boolValue]){
        NSInteger i=[reply[@"line"] integerValue]-1;
        if(i>=0 && i<(NSInteger)items.count && ![ignored containsObject:@(i)])priority=i;
    }
    hint.stringValue=priority<0?@"未获得有效排序，保留本地核查结果。":[NSString stringWithFormat:@"AI 建议先复核第 %@ 行 · %@",items[priority][@"line"],items[priority][@"title"]];
    filter.selectedSegment=0;
    [self reloadItems:nil];
}
- (void)rankIssues:(id)sender {
    if(ticket){[self stopRanking];hint.stringValue=@"已停止排序";return;}
    if(!mdx_agent_enabled()){hint.stringValue=@"请先启用模型";return;}
    NSMutableArray *rows=[NSMutableArray array];
    for(NSUInteger i=0;i<items.count && rows.count<12;i++){
        if([ignored containsObject:@(i)])continue;
        NSDictionary *r=items[i];
        NSString *text=[NSString stringWithFormat:@"%@ · %@ · %@",r[@"group"],r[@"title"],r[@"reason"]];
        [rows addObject:@{@"line":@(i+1),@"text":[text substringToIndex:NSMaxRange([text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,MIN(text.length,120))])],@"score":@0}];
    }
    NSDictionary *request=@{@"mode":@0,@"tool":@"read_passages",@"model":@(mdx_agent_model()),@"port":@(mdx_agent_port()),@"rows":rows,@"history":@[],@"offline":@NO,@"stream":@NO,@"prompt":@"从问题中选择对交付影响最大的一项，优先考虑金额偏差的源头。line 只能取输入的 line 编号，answer 仅写类别，不含数字。"};
    NSData *data=[NSJSONSerialization dataWithJSONObject:request options:0 error:nil];
    NSString *key=NSUUID.UUID.UUIDString;
    if(!mdx_agent_start(key.UTF8String,[[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding]autorelease].UTF8String)){hint.stringValue=@"模型暂不可用";return;}
    ticket=[key copy];rank.title=@"停止排序";hint.stringValue=@"正在分析核查依据…";
    timer=[NSTimer timerWithTimeInterval:.15 target:self selector:@selector(poll:) userInfo:nil repeats:YES];
    [[NSRunLoop currentRunLoop]addTimer:timer forMode:NSModalPanelRunLoopMode];
}
- (void)toggleIssue:(id)sender {
    NSInteger i=[self selectedIssue];if(i<0)return;
    [self stopRanking];
    if([ignored containsObject:@(i)])[ignored removeObject:@(i)];else [ignored addObject:@(i)];
    priority=-1;hint.stringValue=@"忽略仅对当前标签的此版本有效";
    [self reloadItems:nil];
}
- (void)accept:(id)sender {
    choice=[self selectedIssue];
    result=sender==list?@"locate":[sender identifier];
    [NSApp stopModal];
}
- (NSDictionary *)openIssues:(NSArray *)rows {
    items=[rows retain];visibleRows=[NSMutableArray new];ignored=[NSMutableSet set];
    priority=-1;result=@"close";self.releasedWhenClosed=NO;self.title=@"AI 专业审校中心";
    for(NSUInteger i=0;i<rows.count;i++)if([rows[i][@"ignored"] boolValue])[ignored addObject:@(i)];
    filter=[NSSegmentedControl segmentedControlWithLabels:@[@"全部",@"金额",@"合同",@"术语",@"日期",@"引用",@"格式",@"已忽略"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(reloadItems:)];
    filter.frame=NSMakeRect(17,479,586,34);filter.selectedSegment=0;
    [self.contentView addSubview:filter];
    rank=[self button:@"AI 排序" x:610 width:100 action:@selector(rankIssues:) identifier:@"rank"];
    [rank setFrameOrigin:NSMakePoint(610,479)];
    NSButton *refresh=[self button:@"重新核查" x:716 width:110 action:@selector(accept:) identifier:@"refresh"];
    [refresh setFrameOrigin:NSMakePoint(716,479)];
    countLabel=[self label:@"" frame:NSMakeRect(22,429,300,22) size:12];
    hint=[self label:!strcmp(mdx_agent_model(),"opencode-zen-free/deepseek-v4.1-flash-free")?@"DeepSeek V4.1 Flash · AI 排序将发送最多 12 条依据":@"AI 排序将向当前模型发送最多 12 条依据" frame:NSMakeRect(336,429,480,22) size:12];
    hint.textColor=countLabel.textColor=NSColor.secondaryLabelColor;
    heading=[self label:@"" frame:NSMakeRect(336,380,482,30) size:20];
    heading.maximumNumberOfLines=1;
    status=[self label:@"" frame:NSMakeRect(336,350,482,24) size:13];status.textColor=NSColor.systemBlueColor;
    summary=[self label:@"" frame:NSMakeRect(336,282,482,64) size:14];
    [self label:@"原文" frame:NSMakeRect(336,258,460,20) size:12];
    beforeText=[self box:NSMakeRect(336,172,482,82) identifier:@"proof-original"];
    [self label:@"建议" frame:NSMakeRect(336,141,460,20) size:12];
    afterText=[self box:NSMakeRect(336,67,482,70) identifier:@"proof-change"];
    afterText.textColor=NSColor.labelColor;
    NSButton *close=[self button:@"关闭" x:16 width:86 action:@selector(cancelOperation:) identifier:@"close"];
    close.keyEquivalent=@"\033";
    [self button:@"导出报告…" x:108 width:132 action:@selector(accept:) identifier:@"export"];
    mark=[self button:@"忽略此项" x:436 width:114 action:@selector(toggleIssue:) identifier:@"ignore"];
    jump=[self button:@"定位正文" x:554 width:120 action:@selector(accept:) identifier:@"locate"];
    primary=[self button:@"加入审阅" x:678 width:148 action:@selector(accept:) identifier:@"review"];
    vmd_style_primary_action(primary);
    [self runList];[self stopRanking];
    return @{@"action":result,@"index":@(choice),@"ignored":ignored.allObjects};
}
@end

static const char *mdx_proof_center(const char *data){
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    MDXProofCenter *panel=[[MDXProofCenter alloc]initWithContentRect:NSMakeRect(0,0,842,530) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSDictionary *response=[panel openIssues:rows];
    NSData *json=[NSJSONSerialization dataWithJSONObject:response options:0 error:nil];
    [panel release];
    return [[[NSString alloc]initWithData:json encoding:NSUTF8StringEncoding]autorelease].UTF8String;
}
