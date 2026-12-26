#pragma once
#import <AppKit/AppKit.h>

static const char *vmd_grid_json(id value) {
    NSData *bytes=[NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    return [[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}

@interface VMDGridForm : NSView
@property(nonatomic, assign) NSTextField *formulaField;
- (void)choose:(NSPopUpButton *)sender;
- (void)insertFunction:(NSMenuItem *)sender;
@end

@implementation VMDGridForm
- (void)choose:(NSPopUpButton *)sender {
    NSInteger action=sender.indexOfSelectedItem;
    for (NSControl *control in self.subviews) {
        NSString *key=control.identifier;
        if (![key hasPrefix:@"grid-"] || [key isEqual:@"grid-op"]) continue;
        if ([key isEqual:@"grid-formula-note"]) {
            control.hidden=action!=3 && action!=4;
            continue;
        }
        BOOL merge=[key isEqual:@"grid-down"] || [key isEqual:@"grid-across"];
        BOOL formula=[key isEqual:@"grid-formula"] || [key isEqual:@"grid-functions"];
        control.enabled=merge?action==1:(formula?action==3:action==0);
    }
}
- (void)insertFunction:(NSMenuItem *)sender {
    NSString *formula=sender.representedObject[@"example"];
    if (!formula.length || !self.formulaField.enabled) return;
    [self.window makeFirstResponder:self.formulaField];
    NSTextView *editor=(NSTextView *)self.formulaField.currentEditor;
    if (editor) {
        [editor insertText:formula replacementRange:NSMakeRange(0,editor.string.length)];
    } else {
        self.formulaField.stringValue=formula;
    }
}
@end

static void vmd_grid_function_group(NSMenu *menu, VMDGridForm *form, NSArray *options,
                                    BOOL installed, NSString *title) {
    BOOL started=NO;
    for (NSDictionary *option in options) {
        NSString *provider=option[@"provider"];
        if ((provider.length>0)!=installed) continue;
        if (!started) {
            [menu addItem:NSMenuItem.separatorItem];
            NSMenuItem *heading=[[[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""] autorelease];
            heading.enabled=NO;
            [menu addItem:heading];
            started=YES;
        }
        NSString *caption=installed ? [NSString stringWithFormat:@"%@ · %@",option[@"signature"],provider] : option[@"signature"];
        NSMenuItem *item=[[[NSMenuItem alloc] initWithTitle:caption action:@selector(insertFunction:) keyEquivalent:@""] autorelease];
        item.target=form;
        item.representedObject=option;
        item.enabled=[option[@"example"] length]>0;
        item.toolTip=option[@"example"];
        [menu addItem:item];
    }
}

static const char *vmd_grid_form(const char *raw,const char *address,const char *functions,bool zh,bool startFormula) {
    NSDictionary *d=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSDictionary *catalog=[NSJSONSerialization JSONObjectWithData:[@(functions) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSAlert *panel=[[[NSAlert alloc] init] autorelease];
    NSString *title=startFormula ? (zh?@"设置公式 · %@":@"Set Formula · %@") : (zh?@"表格属性与数据 · %@":@"Table & Data · %@");
    panel.messageText=[NSString stringWithFormat:title,@(address)];
    panel.informativeText=startFormula
        ? (zh?@"输入公式，或从下方选一个函数示例。":@"Enter a formula or choose a function example.")
        : (zh?@"选择要执行的操作。合并从当前格向右、向下扩展。公式示例  =B2*C2  或  =SUM(B2:B8)。首行是标题，排序固定首行。":@"Choose one action. Merge extends right and down. Try =B2*C2 or =SUM(B2:B8). Sorting keeps the first row.");
    VMDGridForm *form=[[[VMDGridForm alloc] initWithFrame:NSMakeRect(0,0,432,startFormula ? 138 : 370)] autorelease];
    NSArray *ops=@[@"design",@"merge",@"split",@"formula",@"recalc",@"clear",@"asc",@"desc",@"sum"];
    NSArray *keys=@[@"op",@"shade",@"border",@"height",@"across",@"down",@"formula"];
    NSArray *labels=zh?@[@"操作",@"样式与底纹",@"边框",@"最小行高 (0 自动)",@"合并列数",@"合并行数",@"当前格公式"]:@[@"Action",@"Shading",@"Borders",@"Height (0 auto)",@"Columns",@"Rows",@"Formula"];
    NSArray *options=zh?@[@[@"应用样式、行高和续页设置",@"合并单元格",@"拆分单元格",@"设置公式并计算",@"重新计算整表",@"公式转为值",@"按此列升序",@"按此列降序",@"在末行汇总此列"],@[@"默认 · 隔行",@"纯白",@"海蓝 · 隔行",@"松绿 · 隔行"],@[@"全部网格",@"仅横线",@"无边框"]]:
        @[@[@"Apply style, height and header",@"Merge cells",@"Split cells",@"Set formula",@"Recalculate table",@"Convert formula to value",@"Sort ascending",@"Sort descending",@"Sum column at bottom"],@[@"Default stripes",@"Plain",@"Blue stripes",@"Green stripes"],@[@"All",@"Horizontal",@"None"]];
    NSMutableDictionary *inputs=[NSMutableDictionary dictionary];
    for (int i=0;i<7;i++) {
        NSString *key=keys[i];
        NSTextField *label=[NSTextField labelWithString:labels[i]];
        CGFloat y=startFormula ? 104 : 336-37*i;
        label.frame=NSMakeRect(0,y+2,142,23);
        label.hidden=startFormula && i!=6;
        [form addSubview:label];
        NSControl *input;
        if (i<3) {
            NSPopUpButton *popup=[[[NSPopUpButton alloc] initWithFrame:NSZeroRect] autorelease];
            [popup addItemsWithTitles:options[i]];
            [popup selectItemAtIndex:i?[d[key] integerValue]:0];
            input=popup;
        } else {
            input=[NSTextField textFieldWithString:[d[key] description]?:@""];
        }
        input.identifier=[@"grid-" stringByAppendingString:key];
        [input setAccessibilityLabel:labels[i]];
        input.frame=NSMakeRect(144,y,284,26);
        input.hidden=label.hidden;
        [form addSubview:input];
        inputs[key]=input;
    }
    form.formulaField=inputs[@"formula"];
    NSTextField *functionLabel=[NSTextField labelWithString:zh?@"函数示例":@"Function examples"];
    CGFloat pickerY=startFormula ? 67 : 77;
    functionLabel.frame=NSMakeRect(0,pickerY+2,142,23);
    [form addSubview:functionLabel];
    NSPopUpButton *picker=[[[NSPopUpButton alloc] initWithFrame:NSMakeRect(144,pickerY,284,26) pullsDown:YES] autorelease];
    picker.identifier=@"grid-functions";
    picker.accessibilityLabel=functionLabel.stringValue;
    picker.menu.autoenablesItems=NO;
    [picker addItemWithTitle:zh?@"填入函数示例…":@"Fill with a function example…"];
    vmd_grid_function_group(picker.menu,form,catalog[@"options"],NO,zh?@"内置函数":@"Built-in functions");
    vmd_grid_function_group(picker.menu,form,catalog[@"options"],YES,zh?@"已安装函数":@"Installed functions");
    [form addSubview:picker];
    NSArray *unavailable=catalog[@"unavailable"];
    NSString *guidance=unavailable.count
        ? [NSString stringWithFormat:zh?@"已保存的公式引用了不可用的函数：%@。现有结果会保留。":@"The saved formula uses unavailable functions: %@. The cached value is kept.",[unavailable componentsJoinedByString:@", "]]
        : (zh?@"示例会填入公式草稿。请检查单元格引用，再点应用。":@"Check the cell references in the example before applying it.");
    NSTextField *note=[NSTextField wrappingLabelWithString:guidance];
    note.identifier=@"grid-formula-note";
    note.frame=NSMakeRect(144,startFormula ? 20 : 32,284,42);
    note.textColor=NSColor.secondaryLabelColor;
    note.toolTip=guidance;
    [form addSubview:note];
    NSButton *repeat=[NSButton checkboxWithTitle:zh?@"跨页重复标题行":@"Repeat header on subsequent pages" target:nil action:NULL];
    repeat.identifier=@"grid-repeat";
    repeat.state=[d[@"repeat_head"] boolValue];
    repeat.frame=NSMakeRect(144,6,282,28);
    repeat.hidden=startFormula;
    [form addSubview:repeat];
    NSPopUpButton *operation=inputs[@"op"];
    if (startFormula) [operation selectItemAtIndex:3];
    operation.target=form;
    operation.action=@selector(choose:);
    [form choose:operation];
    panel.accessoryView=form;
    [panel addButtonWithTitle:zh?@"应用":@"Apply"];
    [panel addButtonWithTitle:zh?@"取消":@"Cancel"];
    if (startFormula) panel.window.initialFirstResponder=form.formulaField;
    while (true) {
        if ([panel runModal]!=NSAlertFirstButtonReturn) return NULL;
        [panel.window makeFirstResponder:nil];
        NSArray *numbers=operation.indexOfSelectedItem==0?@[@"height"]:(operation.indexOfSelectedItem==1?@[@"across",@"down"]:@[]);
        BOOL valid=YES;
        for (NSString *key in numbers) {
            NSScanner *scanner=[NSScanner scannerWithString:[inputs[key] stringValue]];
            NSInteger value=0;
            BOOL height=[key isEqual:@"height"];
            if (![scanner scanInteger:&value] || !scanner.isAtEnd || value<(height?0:1) || value>(height?480:10000)) valid=NO;
        }
        if (valid) break;
        panel.informativeText=zh?@"请填写整数。行高为 0 到 480，合并的行数、列数至少为 1。":@"Use whole numbers. Height is 0 to 480. Rows and columns must be positive.";
    }
    NSMutableDictionary *result=[NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        NSControl *input=inputs[key];
        if ([input isKindOfClass:NSPopUpButton.class]) {
            NSInteger index=[(NSPopUpButton *)input indexOfSelectedItem];
            result[key]=[key isEqual:@"op"]?ops[index]:@(index);
        } else result[key]=[key isEqual:@"formula"]?input.stringValue:@(input.integerValue);
    }
    result[@"repeat_head"]=[NSNumber numberWithBool:repeat.state==NSControlStateValueOn];
    return vmd_grid_json(result);
}

static const char *vmd_grid_file(void) {
    NSOpenPanel *p=[NSOpenPanel openPanel];
    p.allowedFileTypes=@[@"xlsx",@"csv",@"tsv"];
    return [p runModal]==NSModalResponseOK?p.URL.path.UTF8String:NULL;
}

// Stream individual, fixed workbook parts. No extraction to disk or execution
// of cell contents. Bound decompressed XML before handing it to Foundation.
static NSXMLDocument *vmd_grid_xml(NSString *path,NSString *part) {
    NSTask *task=[[[NSTask alloc] init] autorelease];
    task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/unzip"];
    task.arguments=@[@"-p",path,part];
    task.standardInput=[NSFileHandle fileHandleWithNullDevice];
    task.standardError=[NSFileHandle fileHandleWithNullDevice];
    NSPipe *pipe=[NSPipe pipe];
    task.standardOutput=pipe;
    if (![task launchAndReturnError:NULL]) return nil;
    NSMutableData *xml=[NSMutableData data];
    while (1) {
        NSData *data=[pipe.fileHandleForReading readDataOfLength:65536];
        if (!data.length) break;
        if (xml.length+data.length>8388608) {
            [pipe.fileHandleForReading closeFile];
            [task terminate];
            [task waitUntilExit];
            return nil;
        }
        [xml appendData:data];
    }
    [task waitUntilExit];
    if (task.terminationStatus || !xml.length) return nil;
    NSString *text=[[[NSString alloc] initWithData:xml encoding:NSUTF8StringEncoding] autorelease];
    if (!text || [text containsString:@"<!"] || [text rangeOfString:@"\0"].location!=NSNotFound) return nil;
    return [[[NSXMLDocument alloc] initWithXMLString:text options:NSXMLNodeLoadExternalEntitiesNever error:NULL] autorelease];
}

static const char *vmd_grid_xlsx(const char *file) {
    NSString *path=@(file);
    NSXMLDocument *book=vmd_grid_xml(path,@"xl/workbook.xml");
    NSXMLElement *sheet=[[book nodesForXPath:@"//*[local-name()='sheet']" error:NULL] firstObject];
    NSString *rid=[sheet attributeForName:@"r:id"].stringValue;
    NSXMLDocument *rels=vmd_grid_xml(path,@"xl/_rels/workbook.xml.rels");
    NSString *part=nil;
    for (NSXMLElement *link in rels.rootElement.children) {
        if (link.kind!=NSXMLElementKind || ![[link attributeForName:@"Id"].stringValue isEqual:rid]) continue;
        NSString *target=[link attributeForName:@"Target"].stringValue;
        if ([target hasPrefix:@"/xl/"]) target=[target substringFromIndex:4];
        if (![target hasPrefix:@"worksheets/"] || ![target hasSuffix:@".xml"] || [target containsString:@".."] || [target rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"*?[]\\"]].location!=NSNotFound) return NULL;
        part=[@"xl/" stringByAppendingString:target];
        break;
    }
    if (!part) return NULL;
    NSXMLDocument *ws=vmd_grid_xml(path,part);
    NSArray *shared=[vmd_grid_xml(path,@"xl/sharedStrings.xml") nodesForXPath:@"//*[local-name()='si']" error:NULL];
    NSMutableDictionary *cells=[NSMutableDictionary dictionary];
    NSUInteger bytes=0;
    for (NSXMLElement *cell in [ws nodesForXPath:@"//*[local-name()='sheetData']/*[local-name()='row']/*[local-name()='c']" error:NULL]) {
        NSString *key=[cell attributeForName:@"r"].stringValue;
        NSString *type=[cell attributeForName:@"t"].stringValue;
        NSString *v=[[cell elementsForName:@"v"] firstObject].stringValue;
        if ([type isEqual:@"inlineStr"]) v=[[cell elementsForName:@"is"] firstObject].stringValue;
        if (!key.length || cells[key] || cells.count>=100000) return NULL;
        if (!v && [cell elementsForName:@"f"].count) return NULL;
        if ([type isEqual:@"s"]) {
            if (!v.length || v.integerValue<0 || v.integerValue>=shared.count) return NULL;
            v=[shared[v.integerValue] stringValue];
        }
        bytes+=[v lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (bytes>4194304) return NULL;
        cells[key]=v?:@"";
    }
    return cells.count?vmd_grid_json(cells):NULL;
}

@interface VMDGridReport : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property(nonatomic, assign) NSArray<NSDictionary *> *rows;
@property(nonatomic, assign) NSButton *jumpButton;
@property(nonatomic, assign) NSButton *editButton;
@end

@implementation VMDGridReport
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table {
    return self.rows.count;
}
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTableCellView *cell=[table makeViewWithIdentifier:@"grid-report-row" owner:self];
    if (!cell) {
        cell=[[[NSTableCellView alloc] initWithFrame:NSZeroRect] autorelease];
        cell.identifier=@"grid-report-row";
        NSTextField *label=[NSTextField labelWithString:@""];
        label.translatesAutoresizingMaskIntoConstraints=NO;
        label.lineBreakMode=NSLineBreakByTruncatingTail;
        [cell addSubview:label];
        cell.textField=label;
        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:8],
            [label.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-8],
            [label.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor]
        ]];
    }
    cell.textField.stringValue=self.rows[row][@"label"];
    return cell;
}
- (void)updateButtons:(NSTableView *)table {
    NSDictionary *row=table.selectedRow>=0 ? self.rows[table.selectedRow] : nil;
    self.jumpButton.enabled=[row[@"address"] length]>0;
    self.editButton.enabled=self.jumpButton.enabled && [row[@"edit"] boolValue];
}
- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    [self updateButtons:notification.object];
}
@end

static const char *vmd_grid_report(const char *raw, bool zh) {
    NSDictionary *data=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSAlert *alert=[[[NSAlert alloc] init] autorelease];
    alert.messageText=data[@"title"];
    alert.informativeText=data[@"detail"];
    VMDGridReport *report=[[[VMDGridReport alloc] init] autorelease];
    report.rows=data[@"rows"];
    NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,432,156)] autorelease];
    scroll.borderType=NSBezelBorder;
    scroll.hasVerticalScroller=YES;
    NSTableView *table=[[[NSTableView alloc] initWithFrame:scroll.contentView.bounds] autorelease];
    table.identifier=@"grid-report-list";
    table.headerView=nil;
    table.rowHeight=25;
    table.usesAlternatingRowBackgroundColors=YES;
    NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:@"label"] autorelease];
    column.width=scroll.contentSize.width;
    [table addTableColumn:column];
    table.dataSource=report;
    table.delegate=report;
    scroll.documentView=table;
    alert.accessoryView=scroll;
    report.jumpButton=[alert addButtonWithTitle:zh?@"定位单元格":@"Go to Cell"];
    report.jumpButton.identifier=@"grid-report-jump";
    report.editButton=[alert addButtonWithTitle:zh?@"编辑公式…":@"Edit Formula…"];
    report.editButton.identifier=@"grid-report-edit";
    NSButton *close=[alert addButtonWithTitle:zh?@"关闭":@"Close"];
    close.identifier=@"grid-report-close";
    close.keyEquivalent=@"\033";
    [table reloadData];
    for (NSUInteger i=0; i<report.rows.count; i++) {
        if ([report.rows[i][@"address"] length]) {
            [table selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
            break;
        }
    }
    [report updateButtons:table];
    NSInteger response=[alert runModal];
    NSInteger selected=table.selectedRow;
    table.delegate=nil;
    table.dataSource=nil;
    if (selected<0 || selected>=report.rows.count) return NULL;
    NSDictionary *row=report.rows[selected];
    BOOL edit=response==NSAlertSecondButtonReturn;
    if ((response!=NSAlertFirstButtonReturn && !edit) || ![row[@"address"] length] || (edit && ![row[@"edit"] boolValue])) return NULL;
    return vmd_grid_json(@{@"address":row[@"address"],@"edit":@(edit)});
}
