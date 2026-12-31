#pragma once
#import "paged_canvas_darwin.h"

@interface VMDPaperPanel : NSPanel <NSTextFieldDelegate,VMDPageHost> {
    VMDPageChange changeBody;
    VMDPageCanvas *canvas;
    NSTextField *inlineField, *inlineTarget, *note;
    BOOL startEditing;
    void *source;
    VMDPaperLayout engine;
    BOOL zh;
    NSString *documentName, *preferenceKey;
    PDFView *preview;
    NSView *side;
    NSPopUpButton *paper, *orientation, *preset, *numbers;
    NSTextField *margins[4], *header, *footer, *initial, *message, *counter;
    NSButton *first, *savePDF, *printPDF;
    NSTextField *fieldTarget;
    NSData *output;
    NSSize sheetSize;
    NSDictionary *validOptions;
}
- (void)render;
@end

@implementation VMDPaperPanel
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [output release];
    [validOptions release];
    [super dealloc];
}
- (NSTextField *)label:(NSString *)s x:(int)x y:(int)y width:(int)w {
    NSTextField *f = [NSTextField labelWithString:s];
    f.frame = NSMakeRect(x,y,w,20);
    [side addSubview:f];
    return f;
}
- (NSTextField *)field:(NSString *)key x:(int)x y:(int)y width:(int)w {
    NSTextField *f = [NSTextField textFieldWithString:@""];
    f.identifier = key;
    f.frame = NSMakeRect(x,y,w,24);
    f.delegate = self;
    f.usesSingleLineMode = YES;
    [side addSubview:f];
    return f;
}
- (NSPopUpButton *)popup:(NSString *)key labels:(NSArray *)labels x:(int)x y:(int)y width:(int)w {
    NSPopUpButton *f = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(x,y,w,28)] autorelease];
    f.identifier = key;
    [f addItemsWithTitles:labels];
    f.target = self;
    f.action = @selector(change:);
    [side addSubview:f];
    return f;
}
- (NSButton *)button:(NSString *)label action:(SEL)action in:(NSView *)view x:(int)x y:(int)y width:(int)w {
    NSButton *b = [NSButton buttonWithTitle:label target:self action:action];
    b.frame = NSMakeRect(x,y,w,32);
    [view addSubview:b];
    return b;
}
- (void)pageChanged:(NSNotification *)note {
    PDFDocument *doc = preview.document;
    if (!doc || !preview.currentPage) { counter.stringValue = @"—"; return; }
    counter.stringValue = [NSString stringWithFormat:@"%lu / %lu",
        (unsigned long)[doc indexForPage:preview.currentPage]+1,(unsigned long)doc.pageCount];
}
- (void)navigate:(NSButton *)b {
    switch (b.tag) {
        case 0: [preview goToPreviousPage:nil]; break;
        case 1: [preview goToNextPage:nil]; break;
        case 2: [preview zoomOut:nil]; break;
        case 3: [preview zoomIn:nil]; break;
        case 4: preview.autoScales = YES; break;
    }
}
- (void)toggleEditing:(NSButton *)sender {
    [self makeFirstResponder:nil];
    canvas.hidden = sender.state!=NSControlStateValueOn;
    note.stringValue = canvas.hidden ? (zh ? @"预览含当前编辑内容，不含批注。" : @"Includes current edits. Comments are hidden.") :
        (zh ? @"点击正文输入，双击页眉或页脚编辑。返回时保留正文修改。" : @"Click to type. Double-click a margin for headers or footers. Edits return to your draft.");
    if (!canvas.hidden) { [self makeFirstResponder:canvas]; [canvas reveal]; }
}
- (NSInteger)replaceBody:(NSRange)range text:(NSString *)text command:(int)command {
    if (canvas.hidden || !canvas->map || NSMaxRange(range)>canvas->map->text.length) return -1;
    if (!savePDF.enabled) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(render) object:nil];
        [self render];
        if (!savePDF.enabled) return -1;
    }
    int result=changeBody(source,(int)range.location,(int)range.length,text.UTF8String,command);
    if (result<0) {
        message.stringValue=command>=2 ? (zh ? @"没有更多历史记录" : @"No more changes") :
            (zh ? @"此处无法安全修改，请缩小选区或使用源码。" : @"Select a smaller text range or edit the markup in Source.");
        return -1;
    }
    [self render];
    return result;
}
- (void)editMargin:(BOOL)isHeader rect:(NSRect)rect page:(NSUInteger)index {
    if (inlineField) [self makeFirstResponder:canvas];
    if (first.state && index==0) {
        message.stringValue=zh ? @"首页已隐藏页眉和页脚，请先取消勾选。" : @"Disable first-page hiding to edit here.";
        return;
    }
    inlineTarget=isHeader ? header : footer;
    inlineField=[NSTextField textFieldWithString:inlineTarget.stringValue];
    inlineField.identifier=@"paper-inline-field";
    inlineField.placeholderString=isHeader ? (zh ? @"页眉" : @"Header") : (zh ? @"页脚" : @"Footer");
    rect.origin.y=MAX(0,MIN(NSMaxY(canvas.frame)-26,NSMidY(rect)-13));
    rect.size.height=26;
    rect=NSIntersectionRect(canvas.frame,rect);
    inlineField.frame=rect;
    inlineField.delegate=self;
    [self.contentView addSubview:inlineField];
    [self makeFirstResponder:inlineField];
    [inlineField.currentEditor setSelectedRange:NSMakeRange(0,inlineField.stringValue.length)];
}
- (void)finishMargin:(BOOL)apply {
    if (!inlineField) return;
    NSTextField *field=inlineField;
    inlineField=nil;
    field.delegate=nil;
    if (apply) inlineTarget.stringValue=field.stringValue;
    [field removeFromSuperview];
    if (apply) [self render];
}
- (void)controlTextDidEndEditing:(NSNotification *)note {
    if (note.object==inlineField) [self finishMargin:YES];
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (control!=inlineField || (command!=@selector(cancelOperation:) && command!=@selector(insertNewline:))) return NO;
    [self finishMargin:command==@selector(insertNewline:)];
    [self makeFirstResponder:canvas];
    return YES;
}
- (void)controlTextDidBeginEditing:(NSNotification *)note {
    if (note.object==header || note.object==footer) fieldTarget = note.object;
}
- (void)insertField:(NSButton *)sender {
    NSTextField *target = inlineField ?: (header.currentEditor ? header : footer.currentEditor ? footer : (fieldTarget ?: footer));
    NSString *token = @[@"{title}",@"{page}",@"{pages}"][sender.tag];
    NSText *editor = target.currentEditor;
    NSRange range = editor ? editor.selectedRange : NSMakeRange(target.stringValue.length,0);
    if (range.location==NSNotFound || NSMaxRange(range)>target.stringValue.length) return;
    [self makeFirstResponder:target];
    [(NSTextView *)target.currentEditor insertText:token replacementRange:range];
    [target.currentEditor setSelectedRange:NSMakeRange(range.location+token.length,0)];
    if (target!=inlineField) [self change:target];
}
- (void)controlTextDidChange:(NSNotification *)note {
    if (note.object==inlineField) return;
    for (int i=0;i<4;i++) if (note.object==margins[i]) [preset selectItemAtIndex:3];
    [self change:note.object];
}
- (void)change:(id)sender {
    if (sender==preset && preset.indexOfSelectedItem<3) {
        NSString *value = @[@"25",@"12.7",@"32"][preset.indexOfSelectedItem];
        for (int i=0;i<4;i++) margins[i].stringValue=value;
    }
    printPDF.enabled = savePDF.enabled = NO;
    message.stringValue = zh ? @"正在分页…" : @"Updating pages…";
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(render) object:nil];
    [self performSelector:@selector(render) withObject:nil afterDelay:0.18 inModes:@[NSModalPanelRunLoopMode]];
}
- (NSDictionary *)options {
    return @{@"paper":@(paper.indexOfSelectedItem), @"horizontal":@(orientation.indexOfSelectedItem),
        @"preset":@(preset.indexOfSelectedItem), @"margins":@[margins[0].stringValue,margins[1].stringValue,
        margins[2].stringValue,margins[3].stringValue], @"header":header.stringValue, @"footer":footer.stringValue,
        @"numbers":@(numbers.indexOfSelectedItem), @"initial":initial.stringValue, @"first":@(first.state)};
}
- (void)restore:(NSDictionary *)values {
    [paper selectItemAtIndex:MIN(4, [values[@"paper"] unsignedIntegerValue])];
    [orientation selectItemAtIndex:[values[@"horizontal"] boolValue]];
    [preset selectItemAtIndex:MIN(3,[values[@"preset"] unsignedIntegerValue])];
    NSArray *edges = values[@"margins"];
    for (int i=0;i<4;i++) margins[i].stringValue = edges.count==4 ? edges[i] : @"25";
    header.stringValue = values[@"header"] ?: @"";
    footer.stringValue = values[@"footer"] ?: @"";
    [numbers selectItemAtIndex:values[@"numbers"] ? MIN(2,[values[@"numbers"] unsignedIntegerValue]) : 2];
    initial.stringValue = values[@"initial"] ?: @"1";
    first.state = [values[@"first"] boolValue];
}
- (void)render {
    @autoreleasepool {
        printPDF.enabled = savePDF.enabled = NO;
        NSSize sizes[] = {{210,297},{297,420},{148,210},{215.9,279.4},{215.9,355.6}};
        NSSize mm = sizes[paper.indexOfSelectedItem];
        if (orientation.indexOfSelectedItem) mm = NSMakeSize(mm.height,mm.width);
        CGFloat unit = 72.0/25.4;
        sheetSize = NSMakeSize(mm.width*unit,mm.height*unit);
        CGFloat m[4];
        message.stringValue = zh ? @"每个边距至少 6 mm，正文宽高至少 50 mm。" : @"Margins ≥ 6 mm. Leave at least 50 mm for text in each direction.";
        for (int i=0;i<4;i++) {
            NSString *input = [margins[i].stringValue stringByReplacingOccurrencesOfString:@"," withString:@"."];
            NSScanner *scanner = [NSScanner scannerWithString:input];
            double n;
            if (![scanner scanDouble:&n] || !scanner.isAtEnd || !isfinite(n) || n<6 || n>420) return;
            m[i] = n;
        }
        if (mm.width-m[1]-m[3]<50 || mm.height-m[0]-m[2]<50) return;
        if (!initial.stringValue.length || initial.stringValue.length>5 || initial.integerValue<1 ||
            [initial.stringValue rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound) {
            message.stringValue = zh ? @"起始页码应为 1 至 99999。" : @"Start numbering between 1 and 99999.";
            return;
        }
        VMDPaperWriter *writer = [[[VMDPaperWriter alloc] init] autorelease];
        writer->width = sheetSize.width; writer->height = sheetSize.height;
        writer->top = m[0]*unit; writer->right = m[1]*unit;
        writer->bottom = m[2]*unit; writer->left = m[3]*unit;
        writer->heading = header.stringValue; writer->footer = footer.stringValue;
        writer->filename = documentName; writer->numbering = numbers.indexOfSelectedItem;
        writer->startNumber = initial.integerValue; writer->skipFirst = first.state==NSControlStateValueOn;
        writer->chinese = zh;
        NSData *data = vmdPaperData(writer,source,engine);
        PDFDocument *doc = data ? [[[PDFDocument alloc] initWithData:data] autorelease] : nil;
        if (!doc.pageCount) {
            message.stringValue = zh ? @"分页失败，请检查文档和纸张设置。" : @"Could not paginate this document. Check the paper settings.";
            return;
        }
        NSUInteger index = preview.currentPage ? [preview.document indexForPage:preview.currentPage] : 0;
        [output release];
        output = [data retain];
        NSClipView *clip = preview.documentView.enclosingScrollView.contentView;
        NSPoint oldOrigin = clip.bounds.origin;
        BOOL keepPosition = preview.document && !canvas.hidden;
        preview.document = doc;
        [canvas install:writer->map];
        [preview goToPage:[doc pageAtIndex:MIN(index,doc.pageCount-1)]];
        if (keepPosition) {
            NSClipView *next = preview.documentView.enclosingScrollView.contentView;
            [next scrollToPoint:oldOrigin];
        }
        [self pageChanged:nil];
        [validOptions release];
        validOptions = [[self options] copy];
        message.stringValue = [NSString stringWithFormat:@"%.1f × %.1f mm   ·   %lu %@",mm.width,mm.height,(unsigned long)doc.pageCount,zh ? @"页" : @"pages"];
        printPDF.enabled = savePDF.enabled = YES;
    }
}
- (BOOL)writePDF:(NSURL *)url error:(NSError **)error {
    if (!savePDF.enabled || !output.length) return NO;
    return [output writeToURL:url options:NSDataWritingAtomic error:error];
}
- (void)exportFile:(id)sender {
    [self finishMargin:YES];
    if (!savePDF.enabled) return;
    NSSavePanel *panel = NSSavePanel.savePanel;
    panel.allowedFileTypes = @[@"pdf"];
    panel.nameFieldStringValue = [[documentName stringByDeletingPathExtension] stringByAppendingPathExtension:@"pdf"];
    if ([panel runModal] != NSModalResponseOK) return;
    NSError *err = nil;
    if (![self writePDF:panel.URL error:&err] && err) [self presentError:err];
}
- (NSPrintOperation *)operation {
    if (!printPDF.enabled) return nil;
    NSPrintInfo *info = [[NSPrintInfo.sharedPrintInfo copy] autorelease];
    info.orientation = sheetSize.width>sheetSize.height ? NSPaperOrientationLandscape : NSPaperOrientationPortrait;
    info.paperSize = sheetSize;
    info.leftMargin = info.rightMargin = info.topMargin = info.bottomMargin = 0;
    info.scalingFactor = 1;
    NSPrintOperation *op = [preview.document printOperationForPrintInfo:info scalingMode:kPDFPrintPageScaleNone autoRotate:NO];
    op.jobTitle = documentName;
    return op;
}
- (void)printFile:(id)sender {
    [self finishMargin:YES];
    NSPrintOperation *operation = [self operation];
    if (operation) [operation runOperation];
    else message.stringValue = zh ? @"无法创建打印任务。" : @"Could not prepare the print job.";
}
- (void)cancelOperation:(id)sender {
    if (inlineField) { [self finishMargin:NO]; [self makeFirstResponder:canvas]; return; }
    if (canvas.hasMarkedText) { [canvas doCommandBySelector:@selector(cancelOperation:)]; return; }
    [NSApp stopModal];
}
- (void)close { if (NSApp.modalWindow==self) [NSApp stopModal]; [super close]; }
- (NSString *)show:(void *)snapshot layout:(VMDPaperLayout)layout change:(VMDPageChange)change edit:(BOOL)edit title:(NSString *)name
           key:(NSString *)key previous:(NSString *)previous chinese:(BOOL)chinese tracking:(BOOL)tracking {
    changeBody=change; startEditing=edit && !tracking;
    source = snapshot; engine = layout; zh = chinese; documentName = name; preferenceKey = key;
    self.releasedWhenClosed = NO;
    self.title = [NSString stringWithFormat:@"%@ — %@",name,zh ? @"页面布局与打印" : @"Page Layout & Print"];
    self.contentMinSize = NSMakeSize(785,656);
    NSView *root = self.contentView;
    preview = [[[PDFView alloc] initWithFrame:NSMakeRect(0,0,640,606)] autorelease];
    preview.identifier = @"paper-preview";
    preview.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    preview.displayMode = kPDFDisplaySinglePageContinuous;
    preview.displaysPageBreaks = YES;
    preview.autoScales = YES;
    [root addSubview:preview];
    canvas = [[[VMDPageCanvas alloc] initWithFrame:preview.frame] autorelease];
    canvas->preview=preview; canvas->host=self; canvas->zh=zh;
    canvas.identifier=@"paper-canvas";
    canvas.autoresizingMask=preview.autoresizingMask;
    canvas.hidden=!startEditing;
    [root addSubview:canvas];
    NSButton *editButton=[NSButton checkboxWithTitle:zh ? @"编辑正文" : @"Edit pages" target:self action:@selector(toggleEditing:)];
    editButton.frame=NSMakeRect(396,617,110,26);
    editButton.autoresizingMask=NSViewMinYMargin;
    editButton.identifier=@"paper-edit";
    editButton.enabled=!tracking;
    editButton.state=startEditing;
    [root addSubview:editButton];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pageChanged:) name:PDFViewPageChangedNotification object:preview];
    NSArray *tools = @[@"‹",@"›",@"−",@"+",zh ? @"适合窗口" : @"Fit"];
    NSArray *labels = zh ? @[@"上一页",@"下一页",@"缩小",@"放大",@"适合窗口"] : @[@"Previous page",@"Next page",@"Zoom out",@"Zoom in",@"Fit"];
    // Keep a six-point gutter between the three independent zoom controls.
    int positions[] = {12,138,196,244,292};
    for (int i=0;i<5;i++) {
        NSButton *b = [self button:tools[i] action:@selector(navigate:) in:root x:positions[i] y:614 width:i==4 ? 96 : 42];
        b.tag=i; b.toolTip=labels[i]; [b setAccessibilityLabel:labels[i]];
        b.autoresizingMask = NSViewMinYMargin;
    }
    counter = [NSTextField labelWithString:@"—"];
    counter.identifier=@"paper-counter";
    counter.alignment=NSTextAlignmentCenter;
    counter.frame=NSMakeRect(52,620,86,20);
    counter.autoresizingMask=NSViewMinYMargin;
    [root addSubview:counter];
    side = [[[NSView alloc] initWithFrame:NSMakeRect(640,0,316,656)] autorelease];
    side.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    [root addSubview:side];
    [self label:zh ? @"纸张" : @"Paper" x:18 y:618 width:136].font = [NSFont boldSystemFontOfSize:14];
    [self label:zh ? @"方向" : @"Orientation" x:164 y:618 width:132];
    paper = [self popup:@"paper-size" labels:@[@"A4",@"A3",@"A5",@"Letter",@"Legal"] x:14 y:584 width:140];
    orientation = [self popup:@"paper-orientation" labels:zh ? @[@"纵向",@"横向"] : @[@"Portrait",@"Landscape"] x:160 y:584 width:140];
    [self label:zh ? @"页边距 (mm)" : @"Margins (mm)" x:18 y:543 width:140].font = [NSFont boldSystemFontOfSize:14];
    preset = [self popup:@"paper-preset" labels:zh ? @[@"常规",@"窄",@"宽",@"自定义"] : @[@"Normal",@"Narrow",@"Wide",@"Custom"] x:160 y:538 width:140];
    NSArray *edgeNames = zh ? @[@"上",@"右",@"下",@"左"] : @[@"Top",@"Right",@"Bottom",@"Left"];
    for (int i=0;i<4;i++) {
        int x = 18+146*(i%2), y = 502-34*(i/2);
        [self label:edgeNames[i] x:x y:y width:60];
        margins[i] = [self field:[NSString stringWithFormat:@"paper-margin-%d",i] x:x+60 y:y-2 width:72];
        [margins[i] setAccessibilityLabel:edgeNames[i]];
    }
    header = [self field:@"paper-header" x:18 y:395 width:278];
    footer = [self field:@"paper-footer" x:18 y:337 width:278];
    [self label:zh ? @"页眉" : @"Header" x:18 y:422 width:278];
    [self label:zh ? @"页脚" : @"Footer" x:18 y:364 width:278];
    header.placeholderString = zh ? @"例如 {title}" : @"Example  {title}";
    footer.placeholderString = zh ? @"例如 第 {page} 页，共 {pages} 页" : @"Example  Page {page} of {pages}";
    NSArray *fields = zh ? @[@"文档名称",@"当前页码",@"总页数"] : @[@"File name",@"Page",@"Pages"];
    for (int i=0;i<3;i++) {
        NSButton *b = [self button:fields[i] action:@selector(insertField:) in:side x:12+i*97 y:302 width:96];
        b.tag=i;
        b.identifier=[NSString stringWithFormat:@"paper-field-%d",i];
        b.toolTip=zh ? @"插入到页眉或页脚的光标位置" : @"Insert at the caret in the header or footer";
    }
    [header setAccessibilityLabel:zh ? @"页眉" : @"Header"];
    [footer setAccessibilityLabel:zh ? @"页脚" : @"Footer"];
    [self label:zh ? @"页码位置" : @"Page numbers" x:18 y:273 width:136];
    [self label:zh ? @"起始页码" : @"Start at" x:164 y:273 width:132];
    numbers = [self popup:@"paper-numbers" labels:zh ? @[@"隐藏",@"居中",@"右侧"] : @[@"Off",@"Center",@"Right"] x:14 y:238 width:140];
    initial = [self field:@"paper-start" x:164 y:240 width:132];
    first = [NSButton checkboxWithTitle:zh ? @"首页隐藏页眉、页脚和页码" : @"Hide header and footer on first page" target:self action:@selector(change:)];
    first.frame = NSMakeRect(18,202,282,24);
    first.identifier=@"paper-first";
    [side addSubview:first];
    message = [NSTextField wrappingLabelWithString:@""];
    message.frame=NSMakeRect(18,149,280,42);
    message.identifier=@"paper-message";
    [side addSubview:message];
    note=[NSTextField wrappingLabelWithString:tracking ?
        (zh ? @"修订模式下仅输出已接受的正文。" : @"Tracking is on. Only accepted text is printed.") :
        (zh ? @"预览含当前编辑内容，不含批注。" : @"Includes current edits. Comments are hidden.")];
    note.frame=NSMakeRect(18,100,280,44);
    note.textColor=NSColor.secondaryLabelColor;
    [side addSubview:note];
    savePDF=[self button:zh ? @"导出 PDF…" : @"Export PDF…" action:@selector(exportFile:) in:side x:12 y:61 width:142];
    savePDF.identifier=@"paper-export";
    printPDF=[self button:zh ? @"打印…" : @"Print…" action:@selector(printFile:) in:side x:160 y:61 width:142];
    printPDF.identifier=@"paper-print";
    printPDF.keyEquivalent=@"p"; printPDF.keyEquivalentModifierMask=NSEventModifierFlagCommand;
    NSButton *done=[self button:zh ? @"返回文档" : @"Back to Document" action:@selector(cancelOperation:) in:side x:12 y:17 width:290];
    done.identifier=@"paper-done";
    done.keyEquivalent=@"\033";
    NSDictionary *saved = previous.length ? [NSJSONSerialization JSONObjectWithData:[previous dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] :
        (key.length ? [NSUserDefaults.standardUserDefaults dictionaryForKey:key] : nil);
    [self restore:saved];
    fieldTarget=footer;
    [self center];
    [self render];
    if (startEditing) { [self setInitialFirstResponder:canvas]; [self toggleEditing:editButton]; }
    [NSApp runModalForWindow:self];
    [self finishMargin:YES];
    [self makeFirstResponder:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    if (!savePDF.enabled) [self render];
    [self orderOut:nil];
    if (!validOptions) return nil;
    if (preferenceKey.length) [NSUserDefaults.standardUserDefaults setObject:validOptions forKey:preferenceKey];
    NSData *json = [NSJSONSerialization dataWithJSONObject:validOptions options:0 error:nil];
    return [[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] autorelease];
}
@end

static const char *vmd_show_paper(void *snapshot,void *engine,void *change,const char *title,const char *key,
                                  const char *settings,bool chinese,bool tracking,bool edit) {
    VMDPaperPanel *panel = [[VMDPaperPanel alloc] initWithContentRect:NSMakeRect(0,0,956,656)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    NSString *value = [panel show:snapshot layout:(VMDPaperLayout)engine change:(VMDPageChange)change edit:edit title:@(title) key:@(key)
        previous:settings ? @(settings) : @"" chinese:chinese tracking:tracking];
    [panel release];
    return value.UTF8String;
}

// Use the same dictionary as the print panel, including fields the editor
// does not change (custom margins, presets and page numbering).
static void vmd_store_sheet_preferences(const char *key, const char *raw) {
    if (!key || !*key) return;
    NSDictionary *settings = [NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if ([settings isKindOfClass:NSDictionary.class]) [NSUserDefaults.standardUserDefaults setObject:settings forKey:@(key)];
}
static const char *vmd_main_paper(const char *key,const char *raw,int field,bool zh) {
    NSString *name = @(key);
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = raw && *raw ? [NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] :
        (name.length ? [prefs dictionaryForKey:name] : nil);
    if (!field && !saved) return NULL;
    NSMutableDictionary *values = saved ? [[saved mutableCopy] autorelease] : [NSMutableDictionary dictionary];
    if (field) {
        NSString *property = field == 1 ? @"header" : @"footer";
        NSAlert *dialog = [[[NSAlert alloc] init] autorelease];
        dialog.messageText = field == 1 ? (zh ? @"编辑页眉" : @"Edit Header") : (zh ? @"编辑页脚" : @"Edit Footer");
        dialog.informativeText = zh ? @"应用到所有显示此栏的页面。可用 {title}、{page}、{pages}。" :
            @"Applies to all visible headers or footers. Use {title}, {page} or {pages}.";
        NSTextField *input = [[[NSTextField alloc] initWithFrame:NSMakeRect(0,0,336,26)] autorelease];
        input.stringValue = values[property] ?: @"";
        input.identifier = @"main-paper-field";
        dialog.accessoryView = input;
        [dialog addButtonWithTitle:zh ? @"完成" : @"Done"];
        [dialog addButtonWithTitle:zh ? @"取消" : @"Cancel"];
        dialog.window.initialFirstResponder = input;
        if ([dialog runModal] != NSAlertFirstButtonReturn) return NULL;
        values[property] = input.stringValue;
        if (name.length) [prefs setObject:values forKey:name];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:values options:0 error:nil];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}
