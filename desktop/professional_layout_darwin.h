#pragma once
#import <AppKit/AppKit.h>

static const char *vmd_design_result(NSDictionary *result) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}

@interface VMDStyleForm : NSView {
@public
    NSPopUpButton *list;
    NSMutableDictionary *fields;
    NSArray *styles;
    BOOL zh;
    NSTextField *warning;
}
- (void)choose:(id)sender;
@end

@implementation VMDStyleForm
- (void)choose:(id)sender {
    NSDictionary *d = styles[MAX(0,list.indexOfSelectedItem)];
    for (NSString *key in fields) {
        id value = d[key];
        if ([key isEqual:@"tabs"]) value = [value componentsJoinedByString:@", "];
        if ([key isEqual:@"name"] && !list.indexOfSelectedItem) value = @"";
        [(NSTextField *)fields[key] setStringValue:value ? [value description] : @""];
    }
    warning.stringValue = @"";
}
@end

static bool vmd_layout_number(NSString *s, double *out) {
    NSScanner *scanner = [NSScanner scannerWithString:[s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
    return [scanner scanDouble:out] && scanner.isAtEnd && isfinite(*out);
}

static const char *vmd_paragraph_form(const char *json,bool manage,bool zh,const char *ruleJSON) {
    NSDictionary *rule=ruleJSON && *ruleJSON ? [NSJSONSerialization JSONObjectWithData:[@(ruleJSON) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] : nil;
    NSArray *styles = [NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (!styles.count) return NULL;
    NSAlert *panel = [[[NSAlert alloc] init] autorelease];
    panel.messageText = manage ? (zh ? @"样式管理器" : @"Paragraph Styles") : (zh ? @"段落" : @"Paragraph");
    panel.informativeText = manage ? (zh ? @"输入新名称并应用，或选择已有样式更新全文。解除关联将保留各段的外观。" : @"Apply a new name or update all uses of an existing style. Unlink keeps the formatting.") :
        (zh ? @"单位为磅。首行负值为悬挂缩进。行距为倍数，字号和行距为 0 时沿用默认值。" : @"Points. Use negative first-line values for hanging indent. Line spacing is a multiplier. Zero size or spacing uses defaults.");
    VMDStyleForm *form = [[[VMDStyleForm alloc] initWithFrame:NSMakeRect(0,0,414,rule?404:(manage?310:236))] autorelease];
    form->styles=styles;
    form->fields=[NSMutableDictionary dictionary];
    if (manage) {
        form->list=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,273,414,30)] autorelease];
        form->list.identifier=@"vmd-style-list";
        [form->list addItemWithTitle:zh ? @"基于当前段落新建…" : @"New from current paragraph…"];
        for (NSUInteger i=1;i<styles.count;i++) {
            [form->list.menu addItemWithTitle:styles[i][@"name"] action:nil keyEquivalent:@""];
        }
        form->list.target=form;
        form->list.action=@selector(choose:);
        [form addSubview:form->list];
    }
    NSArray *keys=@[@"left",@"right",@"first",@"size",@"before",@"after",@"leading",@"tabs",@"name"];
    NSArray *labels=zh ? @[@"左缩进",@"右缩进",@"首行偏移",@"字号",@"段前加距",@"段后加距",@"行距倍数",@"左制表位",@"样式名称"] :
        @[@"Left",@"Right",@"First line",@"Font size",@"Space before",@"Space after",@"Line spacing",@"Tab stops",@"Style name"];
    for (NSUInteger i=0;i<((manage||rule)?9:8);i++) {
        CGFloat x=i<6 ? (i%2)*214 : 0, y=i==8?241:i==7?60:i==6?96:204-36*(i/2);
        NSTextField *label=[NSTextField labelWithString:labels[i]];
        label.frame=NSMakeRect(x,y,105,22);
        [form addSubview:label];
        NSTextField *input=[NSTextField textFieldWithString:@""];
        input.identifier=[@"vmd-format-" stringByAppendingString:keys[i]];
        [input setAccessibilityLabel:labels[i]];
        input.frame=NSMakeRect(x+106,y,i>=7?306:92,25);
        input.usesSingleLineMode=YES;
        if (i==7) input.placeholderString=@"72, 144, 216";
        form->fields[keys[i]]=input;
        [form addSubview:input];
    }
    form->warning=[NSTextField labelWithString:@""];
    form->warning.frame=NSMakeRect(0,0,414,50);
    form->warning.textColor=NSColor.systemRedColor;
    form->warning.maximumNumberOfLines=2;
    [form addSubview:form->warning];
    [form choose:nil];
    NSPopUpButton *parent=nil;
    NSArray *inheritKeys=@[@"size",@"leading",@"spacing",@"indent",@"tabs"];
    NSMutableArray *checks=[NSMutableArray array];
    if (rule) {
        panel.messageText=zh?@"编辑段落样式":@"Edit Paragraph Style";
        panel.informativeText=zh?@"勾选的属性沿用基准样式，未勾选的属性使用下方数值（磅）。保存后更新全文。":@"Checked properties follow the base style. Other values are in points. Saving updates the document.";
        [form->fields[@"name"] setStringValue:rule[@"design"][@"name"]];
        NSTextField *label=[NSTextField labelWithString:zh?@"基准样式":@"Based on"];
        label.frame=NSMakeRect(0,370,105,23);
        [form addSubview:label];
        parent=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(106,368,306,29)] autorelease];
        parent.identifier=@"style-parent";
        [parent addItemWithTitle:zh?@"无":@"None"];
        for (NSUInteger i=1;i<styles.count;i++) {
            if (![styles[i][@"name"] isEqual:rule[@"design"][@"name"]])
                [parent.menu addItemWithTitle:styles[i][@"name"] action:NULL keyEquivalent:@""];
        }
        if ([rule[@"parent"] length]) [parent selectItemWithTitle:rule[@"parent"]];
        [form addSubview:parent];
        NSArray *labels=zh?@[@"字号",@"行距",@"段间距",@"缩进",@"制表位"]:@[@"Font size",@"Line spacing",@"Spacing",@"Indents",@"Tabs"];
        for (int i=0;i<5;i++) {
            NSButton *b=[NSButton checkboxWithTitle:labels[i] target:nil action:NULL];
            b.identifier=[@"style-inherit-" stringByAppendingString:inheritKeys[i]];
            b.frame=NSMakeRect(136*(i%3),333-30*(i/3),134,25);
            b.state=[rule[@"inherit"] containsObject:inheritKeys[i]];
            [checks addObject:b];
            [form addSubview:b];
        }
    }
    panel.accessoryView=form;
    panel.window.initialFirstResponder=form->fields[(manage||rule)?@"name":@"left"];
    [panel addButtonWithTitle:rule?(zh?@"保存样式":@"Save Style"):(zh?@"应用":@"Apply")];
    [panel addButtonWithTitle:zh?@"取消":@"Cancel"];
    if (!rule) [panel addButtonWithTitle:manage?(zh?@"更新全文":@"Update All"):(zh?@"清除格式":@"Clear")];
    if (manage) [panel addButtonWithTitle:zh?@"解除关联":@"Unlink All"];
    for (;;) {
        NSInteger action=[panel runModal]-NSAlertFirstButtonReturn;
        if (action<0 || action==1) return NULL;
        if (!manage && action==2) return vmd_design_result(@{@"operation":@"clear"});
        NSInteger selected=manage ? form->list.indexOfSelectedItem : 0;
        NSString *old=selected>0 ? styles[selected][@"name"] : @"";
        NSString *name=(manage||rule) ? [[form->fields[@"name"] stringValue] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
        if (manage && ((action>=2 && !old.length) || !name.length || [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>120)) {
            form->warning.stringValue=zh?@"请输入样式名。更新或解除关联前请先选择样式。":@"Enter a name. Select a style to update or unlink it.";
            continue;
        }
        BOOL collision=NO;
        for (NSUInteger j=1;manage && j<styles.count;j++) if (j!=selected && [styles[j][@"name"] isEqual:name]) collision=YES;
        if (collision) { form->warning.stringValue=zh?@"名称已存在，请从列表选择。":@"Choose the existing name from the list."; continue; }
        if (action==3) return vmd_design_result(@{@"operation":@"unlink",@"original":old});
        NSMutableDictionary *d=[NSMutableDictionary dictionaryWithObject:name forKey:@"name"];
        BOOL valid=YES;
        double limit[]={1000,1000,1000,72,360,360,4};
        for (NSUInteger i=0;i<7;i++) {
            double n=0;
            if (!vmd_layout_number([form->fields[keys[i]] stringValue],&n) || n>limit[i] ||
                n<(i==2?-[d[@"left"] doubleValue]:0) || (i==3 && n && n<6) || (i==6 && n && n<1)) valid=NO;
            d[keys[i]]=@(n);
        }
        NSMutableArray *tabs=[NSMutableArray array];
        for (NSString *part in [[form->fields[@"tabs"] stringValue] componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",，; "]]){
            if (!part.length) continue;
            double value=0;
            if (!vmd_layout_number(part,&value) || value<1 || value>1200 || tabs.count>=32) { valid=NO; break; }
            if (![tabs containsObject:@(value)]) [tabs addObject:@(value)];
        }
        d[@"tabs"]=[tabs sortedArrayUsingSelector:@selector(compare:)];
        if (!valid) {
            form->warning.stringValue=zh?@"请检查缩进、字号 (6–72)、行距 (1–4) 和制表位 (1–1200)。":@"Check indents, size (6–72), spacing (1–4) and tabs (1–1200).";
            continue;
        }
        if (rule) {
            NSMutableArray *inherit=[NSMutableArray array];
            for (int i=0;i<5;i++) if ([checks[i] state]==NSControlStateValueOn) [inherit addObject:inheritKeys[i]];
            NSString *base=parent.indexOfSelectedItem>0?parent.titleOfSelectedItem:@"";
            if (!name.length || (!base.length && inherit.count)) {
                form->warning.stringValue=zh?@"请输入名称，并为继承属性选择基准样式。":@"Enter a name and choose a base for inherited values.";
                continue;
            }
            return vmd_design_result(@{@"design":d,@"parent":base,@"inherit":inherit,@"role":rule[@"role"]?:@""});
        }
        if (manage && !action && [name isEqual:old] && ![d isEqualToDictionary:styles[selected]]) {
            form->warning.stringValue=zh?@"修改已有样式请点“更新全文”，或输入新名称后应用。":@"Choose Update All to modify this style, or enter a new name to apply a copy.";
            continue;
        }
        const char *result=vmd_design_result(@{@"operation":action==2?@"update":@"apply",@"design":d,@"original":old});
        return result;
    }
}

static const char *vmd_section_form(const char *current,bool linked,bool header,bool zh) {
    NSAlert *dialog=[[[NSAlert alloc] init] autorelease];
    dialog.messageText=header?(zh?@"本节页眉":@"Section Header"):(zh?@"本节页脚":@"Section Footer");
    dialog.informativeText=zh?@"输入本节内容，留空隐藏。可使用 {title}、{page}、{pages}。":@"Enter text or leave blank to hide. Use {title}, {page}, {pages}.";
    NSTextField *input=[NSTextField textFieldWithString:@(current)];
    input.identifier=@"vmd-section-field";
    input.usesSingleLineMode=YES;
    input.frame=NSMakeRect(0,0,336,26);
    dialog.accessoryView=input;
    [dialog addButtonWithTitle:zh?@"仅设本节":@"Set for Section"];
    [dialog addButtonWithTitle:zh?@"取消":@"Cancel"];
    NSButton *link=[dialog addButtonWithTitle:zh?@"链接到上一节":@"Link to Previous"];
    link.enabled=!linked;
    dialog.window.initialFirstResponder=input;
    NSInteger code=[dialog runModal];
    if (code==NSAlertFirstButtonReturn) return vmd_design_result(@{@"value":input.stringValue,@"linked":@(NO)});
    if (code==NSAlertThirdButtonReturn) return vmd_design_result(@{@"value":@"",@"linked":@(YES)});
    return NULL;
}

static const char *vmd_template_form(const char *raw,bool create,bool existing,bool zh) {
    NSDictionary *d=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSAlert *panel=[[[NSAlert alloc] init] autorelease];
    panel.messageText=create?(zh?@"从模板新建":@"New from Template"):(zh?@"封面设计":@"Cover Design");
    panel.informativeText=create?(zh?@"在新标签页创建草稿，原文档保持不变。":@"Create an unsaved document in a new tab."):(zh?@"封面独立分页，不计入目录。主题配色适用于全文。":@"The cover occupies its own page outside the contents. The theme applies throughout.");
    NSView *form=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,410,create?273:235)] autorelease];
    NSArray *labels=zh?@[@"文档模板",@"封面版式",@"主题配色",@"标题",@"副标题",@"作者 / 单位",@"日期"]:@[@"Template",@"Cover layout",@"Theme",@"Title",@"Subtitle",@"Author",@"Date"];
    NSArray *keys=@[@"kind",@"layout",@"theme",@"title",@"subtitle",@"author",@"date"];
    NSArray *options=zh?@[@[@"公文",@"合同",@"学术论文",@"技术报告"],@[@"经典 · 标准",@"紧凑 · 简洁",@"海报 · 大标题"],@[@"海蓝",@"松绿",@"酒红",@"紫罗兰",@"墨灰"]]:
        @[@[@"Official letter",@"Contract",@"Academic paper",@"Technical report"],@[@"Classic",@"Compact",@"Display"],@[@"Ocean",@"Pine",@"Wine",@"Violet",@"Ink"]];
    NSMutableDictionary *inputs=[NSMutableDictionary dictionary];
    for (NSInteger i=create?0:1;i<7;i++) {
        CGFloat y=8+38*(6-i);
        NSTextField *label=[NSTextField labelWithString:labels[i]];
        label.frame=NSMakeRect(0,y,103,23);
        [form addSubview:label];
        NSControl *input;
        if (i<3) {
            NSPopUpButton *popup=[[[NSPopUpButton alloc] initWithFrame:NSZeroRect] autorelease];
            [popup addItemsWithTitles:options[i]];
            [popup selectItemAtIndex:[d[keys[i]] integerValue]];
            input=popup;
        } else {
            NSTextField *field=[NSTextField textFieldWithString:d[keys[i]]?:@""];
            field.usesSingleLineMode=YES;
            input=field;
        }
        input.identifier=[@"cover-" stringByAppendingString:keys[i]];
        [input setAccessibilityLabel:labels[i]];
        input.frame=NSMakeRect(104,y,304,27);
        inputs[keys[i]]=input;
        [form addSubview:input];
    }
    panel.accessoryView=form;
    panel.window.initialFirstResponder=inputs[@"title"];
    [panel addButtonWithTitle:create?(zh?@"新建":@"Create"):(zh?@"应用":@"Apply")];
    [panel addButtonWithTitle:zh?@"取消":@"Cancel"];
    if (!create && existing) [panel addButtonWithTitle:zh?@"移除封面":@"Remove Cover"];
    for (;;) {
        NSInteger code=[panel runModal];
        if (code==NSAlertThirdButtonReturn) return "remove";
        if (code!=NSAlertFirstButtonReturn) return NULL;
        NSMutableDictionary *result=[NSMutableDictionary dictionaryWithDictionary:d];
        for (NSString *key in inputs) {
            NSControl *input=inputs[key];
            result[key]=[input isKindOfClass:NSPopUpButton.class]?@([(NSPopUpButton *)input indexOfSelectedItem]):[input.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
        if ([result[@"title"] length]) return vmd_design_result(result);
        panel.informativeText=zh?@"请填写封面标题。":@"Enter the cover title.";
    }
}

static int vmd_style_check(const char *raw,int fixes,bool zh) {
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSAlert *panel=[[[NSAlert alloc] init] autorelease];
    panel.messageText=zh?@"排版检查":@"Formatting Check";
    panel.informativeText=[NSString stringWithFormat:zh?@"共 %ld 项，可自动修复 %d 项。其余请手动确认。":@"%ld findings, %d automatic fixes. Review the remaining items manually.",rows.count,fixes];
    NSPopUpButton *picker=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,422,30)] autorelease];
    picker.identifier=@"style-findings";
    for (NSString *row in rows) [picker.menu addItemWithTitle:row action:NULL keyEquivalent:@""];
    [picker selectItemAtIndex:0];
    panel.accessoryView=picker;
    [panel addButtonWithTitle:zh?@"定位":@"Locate"];
    [panel addButtonWithTitle:zh?@"取消":@"Cancel"];
    if (fixes) [panel addButtonWithTitle:zh?@"一键修复":@"Fix All Safe Issues"];
    NSInteger response=[panel runModal];
    if (response==NSAlertThirdButtonReturn && fixes) return -2;
    return response==NSAlertFirstButtonReturn?(int)picker.indexOfSelectedItem:-1;
}
