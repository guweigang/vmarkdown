#pragma once
#import "macro_library_darwin.h"

// Rank short evidence passages without a network request or a persistent index.
static NSInteger mdx_relevance(NSString *source, NSString *query) {
    NSString *s=source.lowercaseString, *q=query.lowercaseString;
    if ([s containsString:q]) return 1000;
    NSInteger score=0;
    for (NSString *word in [q componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet])
        if (word.length>2 && [s containsString:word]) score+=10;
    for (NSUInteger i=0;i+1<q.length;i++) {
        if ([q characterAtIndex:i]<0x4e00 || [q characterAtIndex:i]>0x9fff) continue;
        if ([s containsString:[q substringWithRange:NSMakeRange(i,2)]]) score+=2;
    }
    return score;
}

@interface MDXWorkbench : VMDMacroBrowser {
    NSSegmentedControl *scope;
    NSButton *engine,*run;
    NSTextField *question,*port,*model;
    NSArray *evidence,*edits;
    NSTask *task;
    NSTimer *timer;
    NSTimeInterval deadline;
    BOOL writable;
    NSInteger target;
    NSDictionary *result;
}
@end
@implementation MDXWorkbench
- (void)resetOutput {
    details.string=@""; countLabel.stringValue=@"";
    primary.enabled=NO;
    target=0;
    [edits release]; edits=nil;
    [evidence release]; evidence=nil;
}
- (void)configure:(id)sender {
    [self resetOutput];
    BOOL ask=filter.selectedSegment==0, rewrite=filter.selectedSegment==1, ai=engine.state==NSControlStateValueOn;
    model.enabled=port.enabled=ai;
    question.enabled=ask || (ai && rewrite);
    if (sender==filter) question.stringValue=@"";
    question.placeholderString=ask?(zh?@"例如，纸箱的采购金额是多少？":@"Ask about this document"):
        rewrite?(ai?(zh?@"例如，改写成正式的采购说明":@"Describe the rewrite"):(zh?@"本地规则 · 精简常见冗余表达":@"Rules · Simplify common phrases")):
        (zh?@"检查错别字、重复词和标点":@"Check typos, repetition and punctuation");
    primary.title=ask?(zh?@"定位来源":@"Show Source"):(zh?@"加入审阅…":@"Send to Review…");
    summary.stringValue=ai?(zh?@"匹配片段会发送到所选模型，网关可能转发至外部服务。":@"The gateway may forward matching excerpts to an external model."):
        (zh?@"本地规则 · 问答显示原文摘录，改写与校对仅处理普通正文。":@"Offline rules · Extracts matching passages and checks plain paragraphs.");
}
- (void)controlTextDidChange:(NSNotification *)note { [self resetOutput]; }
- (void)busy:(BOOL)value {
    filter.enabled=scope.enabled=!value;
    engine.enabled=!value && [NSUserDefaults.standardUserDefaults boolForKey:@"MDXChatModelEnabled"];
    port.enabled=model.enabled=!value && engine.state==NSControlStateValueOn;
    question.enabled=!value && (filter.selectedSegment==0 || (model.enabled && filter.selectedSegment==1));
    run.title=value?(zh?@"停止":@"Stop"):(zh?@"运行":@"Run");
}
- (void)stopRequest {
    [timer invalidate]; timer=nil;
    if (task.running) [task terminate];
    [task release]; task=nil;
    [self busy:NO];
}
- (void)display:(NSDictionary *)reply {
    NSMutableString *text=[NSMutableString string];
    if (filter.selectedSegment==0) {
        NSString *answer=reply[@"answer"];
        NSInteger cited=[reply[@"line"] isKindOfClass:NSNumber.class]?[reply[@"line"] integerValue]:0;
        if ([answer isKindOfClass:NSString.class] && answer.length && ![answer isEqual:question.stringValue] && cited>0) {
            for (NSDictionary *row in evidence) if ([row[@"line"] integerValue]==cited) target=cited;
            if (target) [text appendFormat:@"%@\n\n",answer];
        }
        BOOL generated=target>0;
        if (!target) target=[evidence.firstObject[@"line"] integerValue];
        for (NSDictionary *row in evidence)
            [text appendFormat:@"%@ L%@    %@\n\n",[row[@"line"] integerValue]==target?@"→":@"  ",row[@"line"],row[@"text"]];
        primary.enabled=target>0;
        summary.stringValue=generated?(zh?@"已配置模型 · 请核对下方引用":@"Configured model · Verify the evidence below"):
            (zh?@"原文摘录 · 定位箭头所指来源":@"Document excerpts · Show the marked source");
    } else {
        NSMutableArray *valid=[NSMutableArray array];
        NSArray *changes=reply[@"edits"];
        if ([changes isKindOfClass:NSArray.class]) for (id edit in changes) {
            if (![edit isKindOfClass:NSDictionary.class] || ![edit[@"line"] isKindOfClass:NSNumber.class] ||
                ![edit[@"before"] isKindOfClass:NSString.class] || ![edit[@"after"] isKindOfClass:NSString.class]) continue;
            NSString *a=edit[@"before"], *b=edit[@"after"];
            if (!a.length || !b.length || [a isEqual:b] || b.length>2000) continue;
            NSString *reason=[edit[@"reason"] isKindOfClass:NSString.class]?edit[@"reason"]:@"";
            if (!reason.length) reason=filter.selectedSegment==1?(zh?@"内容改写":@"Rewrite"):(zh?@"校对建议":@"Proofreading");
            for (NSDictionary *row in evidence) {
                if (![row[@"line"] isEqual:edit[@"line"]] || ![row[@"text"] containsString:a]) continue;
                [valid addObject:@{@"line":row[@"line"],@"before":a,@"after":b,@"reason":reason}];
                [text appendFormat:@"L%@    %@\n−  %@\n+  %@\n\n",row[@"line"],reason,a,b];
                break;
            }
            if (valid.count>=40) break;
        }
        edits=[valid copy];
        primary.enabled=writable && edits.count>0;
        summary.stringValue=[NSString stringWithFormat:zh?@"%@ · %ld 条候选建议，加入审阅后逐条接受或拒绝。":@"%@ · %ld candidates. Accept or reject individually in Review.",
            engine.state?(zh?@"已配置模型":@"Configured model"):(zh?@"本地规则":@"Offline rules"),(long)edits.count];
        if (!text.length) [text appendString:zh?@"没有可匹配原文的建议。可缩小选区后重试。":@"No matching suggestions. Try a smaller selection."];
    }
    details.string=text;
    [details scrollRangeToVisible:NSMakeRange(0,0)];
}
- (void)poll:(id)sender {
    if (task.running && NSProcessInfo.processInfo.systemUptime<deadline) return;
    NSDictionary *reply=nil;
    if (!task.running && !task.terminationStatus) {
        NSData *data=[[task.standardOutput fileHandleForReading] readDataToEndOfFile];
        if (data.length && data.length<65536) reply=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    }
    [self stopRequest];
    if ([reply isKindOfClass:NSDictionary.class]) [self display:reply];
    else summary.stringValue=zh?@"已配置模型未返回有效结果。请检查端口、模型名或切换本地规则。":@"No valid response. Check port and model or switch to offline rules.";
}
- (void)generate:(id)sender {
    if (task) { [self stopRequest]; summary.stringValue=zh?@"已停止":@"Stopped"; return; }
    [self resetOutput];
    NSInteger mode=filter.selectedSegment;
    NSString *prompt=[question.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!mode && !prompt.length) {summary.stringValue=zh?@"请先输入问题。":@"Enter a question.";return;}
    if (prompt.length>240) {summary.stringValue=zh?@"请将要求精简到 240 字以内。":@"Limit the request to 240 characters.";return;}
    NSMutableArray *matches=[NSMutableArray array];
    NSString *header=nil;
    for (NSDictionary *row in items) {
        NSString *s=row[scope.selectedSegment?@"selected":@"text"];
        if (!s.length || (mode && ![row[@"editable"] boolValue])) continue;
        // Pair numeric rows with the column names even when the question
        // only contains the product name. Never expand beyond a selection.
        NSInteger score=mode?1:mdx_relevance(s,prompt);
        if (!mode && [s hasPrefix:@"|"]) {
            if (![s containsString:@"---"] && [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location==NSNotFound)
                header=s;
            if (score && [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound) {
                score+=100;
                if (header && !scope.selectedSegment) s=[NSString stringWithFormat:@"%@  %@",header,s];
            }
        } else header=nil;
        if (mode==2 && engine.state && [s rangeOfString:@"([一-龥，。])\\1" options:NSRegularExpressionSearch].location!=NSNotFound) score+=10;
        if (score>0) [matches addObject:@{@"line":row[@"line"],@"text":s,@"score":@(score)}];
    }
    if (!mode || mode==2) [matches sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"score" ascending:NO]]];
    NSMutableArray *rows=[NSMutableArray array];
    NSInteger budget=engine.state?1400:100000;
    for (NSDictionary *row in matches) {
        if (!mode && rows.count && [matches.firstObject[@"score"] integerValue]>=100 &&
            [row[@"score"] integerValue]<100) break;
        if ([row[@"text"] length]>budget) continue;
        budget-=[row[@"text"] length]+20;
        [rows addObject:@{@"line":row[@"line"],@"text":row[@"text"]}];
        if (rows.count>=(!mode?5:engine.state?12:1000)) break;
    }
    evidence=[rows copy];
    countLabel.stringValue=[NSString stringWithFormat:zh?@"本次取用 %ld / %ld 条匹配片段":@"Using %ld of %ld matching excerpts",(long)rows.count,(long)matches.count];
    if (!rows.count) {summary.stringValue=zh?@"没有匹配片段。请换关键词或选择一小段普通正文。":@"No evidence. Try another keyword or select a short plain passage.";return;}
    if (!engine.state) {
        if (!mode) { [self display:@{}];return; }
        NSArray *rules=mode==1?@[@[@"进行核对",@"核对"],@[@"进行确认",@"确认"],@[@"请务必",@"请"],@[@"为了能够",@"为"],@[@"在此期间内",@"期间"],@[@"一并归档",@"归档"],@[@"in order to",@"to"],@[@"due to the fact that",@"because"]]:
            @[@[@"采购购",@"采购"],@[@"的的",@"的"],@[@"请请",@"请"],@[@"。。",@"。"],@[@"，，",@"，"],@[@"金额额",@"金额"],@[@"帐户",@"账户"],@[@"记彔",@"记录"],@[@"the the ",@"the "],@[@"recieve",@"receive"]];
        NSMutableArray *changes=[NSMutableArray array];
        for (NSDictionary *row in evidence) for (NSArray *rule in rules) {
            if ([row[@"text"] containsString:rule[0]])
                [changes addObject:@{@"line":row[@"line"],@"before":rule[0],@"after":rule[1],@"reason":mode==1?(zh?@"精简表达":@"Conciseness"):(zh?@"疑似错字或重复":@"Possible typo or repetition")}];
        }
        [self display:@{@"edits":changes}];return;
    }
    if (port.integerValue<1024 || port.integerValue>65535 || !model.stringValue.length || model.stringValue.length>100) {
        summary.stringValue=zh?@"请输入本机端口和模型名。":@"Enter local port and model name.";return;
    }
    if (mode==1) {
        NSRegularExpression *linePattern=[NSRegularExpression regularExpressionWithPattern:@"第\\s*([0-9]+)\\s*行|\\bL([0-9]+)\\b" options:NSRegularExpressionCaseInsensitive error:NULL];
        NSTextCheckingResult *match=[linePattern firstMatchInString:prompt options:0 range:NSMakeRange(0,prompt.length)];
        if (match) {
            NSRange number=[match rangeAtIndex:1];
            if (number.location==NSNotFound) number=[match rangeAtIndex:2];
            NSInteger requested=[[prompt substringWithRange:number] integerValue];
            NSArray *specific=[matches filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"line == %@",@(requested)]];
            if (specific.count!=1 || [specific.firstObject[@"text"] length]>1400) {
                summary.stringValue=zh?@"指定行不在可改写范围内。请重新选取正文。":@"That line is outside the editable scope.";return;
            }
            [rows removeAllObjects];
            [rows addObject:@{@"line":@(requested),@"text":specific.firstObject[@"text"]}];
            [evidence release]; evidence=[rows copy];
            countLabel.stringValue=[NSString stringWithFormat:zh?@"仅取用第 %ld 行":@"Using line %ld only",(long)requested];
        }
    }
    NSData *input=[NSJSONSerialization dataWithJSONObject:@{@"mode":@(mode),@"prompt":prompt,@"port":@(port.integerValue),@"model":model.stringValue,@"rows":rows} options:0 error:NULL];
    task=[[NSTask alloc] init];
    task.executableURL=[NSBundle.mainBundle.executableURL.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"markdocx-ai"];
    task.standardOutput=[NSPipe pipe];
    task.standardError=[NSFileHandle fileHandleWithNullDevice];
    NSPipe *pipe=[NSPipe pipe];
    task.standardInput=pipe;
    if (![task launchAndReturnError:NULL]) { [self stopRequest];summary.stringValue=zh?@"无法启动 VJSX 助手。":@"VJSX helper unavailable.";return; }
    @try { [pipe.fileHandleForWriting writeData:input]; } @catch (NSException *error) {}
    [pipe.fileHandleForWriting closeFile];
    [self busy:YES];
    summary.stringValue=zh?@"Pi Durable · 正在请求已配置模型…":@"Pi Durable · Waiting for model…";
    deadline=NSProcessInfo.processInfo.systemUptime+60;
    timer=[NSTimer timerWithTimeInterval:0.2 target:self selector:@selector(poll:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}
- (void)accept:(id)sender {
    if (!primary.enabled) return;
    // The modal event pool drains before runModalForWindow returns.
    result=[@{@"locate":@(target),@"selection":scope.selectedSegment?@YES:@NO,
              @"model":engine.state?@YES:@NO,@"model_name":engine.state?model.stringValue:@"",@"edits":edits?:@[]} copy];
    [NSApp stopModal];
}
- (NSDictionary *)openRows:(NSArray *)rows chinese:(BOOL)chinese writable:(BOOL)canWrite {
    zh=chinese; items=[rows retain]; writable=canWrite;
    self.releasedWhenClosed=NO;
    self.title=zh?@"智能文档工作台":@"Intelligent Document Workbench";
    filter=[NSSegmentedControl segmentedControlWithLabels:zh?@[@"文档问答",@"内容改写",@"智能校对"]:@[@"Ask",@"Rewrite",@"Proofread"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(configure:)];
    filter.frame=NSMakeRect(18,487,422,34);
    filter.selectedSegment=0;
    [self.contentView addSubview:filter];
    BOOL selected=NO;
    for (NSDictionary *row in rows) if ([row[@"selected"] length]) {selected=YES;break;}
    scope=[NSSegmentedControl segmentedControlWithLabels:zh?@[@"全文",@"选区"]:@[@"Document",@"Selection"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(configure:)];
    scope.frame=NSMakeRect(523,487,198,34);
    [scope setEnabled:selected forSegment:1];
    scope.selectedSegment=selected?1:0;
    [self.contentView addSubview:scope];
    engine=[NSButton checkboxWithTitle:zh?@"使用已配置的模型 · VJSX + Pi Durable":@"Configured model · VJSX + Pi Durable" target:self action:@selector(configure:)];
    engine.enabled=[NSUserDefaults.standardUserDefaults boolForKey:@"MDXChatModelEnabled"];
    engine.frame=NSMakeRect(22,443,284,28);
    [self.contentView addSubview:engine];
    [self label:@"127.0.0.1" frame:NSMakeRect(312,442,76,25) size:12];
    port=[NSTextField textFieldWithString:[NSUserDefaults.standardUserDefaults stringForKey:@"MDXLocalModelPort"]?:@""];
    port.frame=NSMakeRect(389,445,76,24);
    [self label:zh?@"模型":@"Model" frame:NSMakeRect(482,442,60,25) size:12];
    model=[NSTextField textFieldWithString:[NSUserDefaults.standardUserDefaults stringForKey:@"MDXLocalModelName"]?:@""];
    model.frame=NSMakeRect(542,445,176,24);
    port.editable=model.editable=NO;
    question=[NSTextField textFieldWithString:@""];
    question.frame=NSMakeRect(22,399,573,29);
    question.target=self; question.action=@selector(generate:);
    for (NSTextField *field in @[question,port,model]) {
        field.delegate=self;
        [self.contentView addSubview:field];
    }
    run=[self button:zh?@"运行":@"Run" x:606 width:116 action:@selector(generate:) identifier:@"workbench-run"];
    [run setFrameOrigin:NSMakePoint(606,397)];
    summary=[self label:@"" frame:NSMakeRect(22,356,698,32) size:13];
    summary.textColor=NSColor.secondaryLabelColor;
    details=[self box:NSMakeRect(22,98,696,254) identifier:@"workbench-result"];
    details.font=[NSFont systemFontOfSize:14];
    countLabel=[self label:@"" frame:NSMakeRect(22,58,690,28) size:12];
    [self label:writable?(zh?@"生成建议不会改动正文。":@"Generation does not edit your document."):(zh?@"仅查看 · 加入审阅请先保存并关闭只读和修订。":@"View only. Save and disable tracking and read-only to review.") frame:NSMakeRect(22,12,435,32) size:12];
    NSButton *close=[self button:zh?@"关闭":@"Close" x:460 width:100 action:@selector(cancelOperation:) identifier:@"workbench-close"];
    close.keyEquivalent=@"\033";
    primary=[self button:@"" x:562 width:160 action:@selector(accept:) identifier:@"workbench-submit"];
    [self configure:nil];
    self.initialFirstResponder=question;
    [self center];
    [NSApp runModalForWindow:self];
    [self stopRequest];
    [self orderOut:nil];
    [self resetOutput];
    return [result autorelease];
}
@end

static const char *mdx_workbench(const char *data,bool zh,bool writable) {
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(data) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    MDXWorkbench *panel=[[MDXWorkbench alloc] initWithContentRect:NSMakeRect(0,0,740,540) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSDictionary *answer=[panel openRows:rows chinese:zh writable:writable];
    [panel release];
    if (!answer) return NULL;
    NSData *bytes=[NSJSONSerialization dataWithJSONObject:answer options:0 error:NULL];
    return [[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}
