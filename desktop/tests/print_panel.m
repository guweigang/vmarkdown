#import "../print_panel_darwin.h"

// Do not send a job or interact with the user's printer. Exercise the same
// operation and atomic write as the native buttons with a temporary file.
static void vmd_test_paper(const char *path, bool reopened) {
    NSURL *url = [NSURL fileURLWithPath:@(path)];
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.18 repeats:NO block:^(NSTimer *unused) {
        VMDPaperPanel *panel = (VMDPaperPanel *)NSApp.modalWindow;
        NSCAssert([panel isKindOfClass:VMDPaperPanel.class],@"No page window");
        NSView *root = panel.contentView;
        PDFView *view = (PDFView *)vmd_test_view(root,@"paper-preview");
        NSButton *save = (NSButton *)vmd_test_view(root,@"paper-export");
        NSPopUpButton *paper = (NSPopUpButton *)vmd_test_view(root,@"paper-size");
        NSPopUpButton *orientation = (NSPopUpButton *)vmd_test_view(root,@"paper-orientation");
        NSButton *first = (NSButton *)vmd_test_view(root,@"paper-first");
        NSTextField *left = (NSTextField *)vmd_test_view(root,@"paper-margin-3");
        NSCAssert(save.enabled && view.document.pageCount==2,@"Expected two pages: %@",view.document.string);
        if (reopened) {
            NSCAssert(orientation.indexOfSelectedItem==1 && paper.indexOfSelectedItem==3 && left.intValue==17,@"Options did not persist");
            [panel cancelOperation:nil];
            return;
        }
        PDFPage *a = [view.document pageAtIndex:0], *b = [view.document pageAtIndex:1];
        NSCAssert(fabs([a boundsForBox:kPDFDisplayBoxMediaBox].size.width-595.276)<0.1,@"Wrong A4 media box");
        NSCAssert([a.string containsString:@"Alpha"] && ![a.string containsString:@"Beta"] &&
            [b.string containsString:@"Beta"] && [b.string containsString:@"中文"],@"Page split: %@",view.document.string);
        left.stringValue = @"390";
        [panel render];
        NSCAssert(!save.enabled && ![panel operation] && ![panel writePDF:url error:NULL],@"Stale output allowed");
        [paper selectItemAtIndex:3];
        [orientation selectItemAtIndex:1];
        left.stringValue = @"17";
        NSTextField *header = (NSTextField *)vmd_test_view(root,@"paper-header");
        header.stringValue = @"Proof ";
        [panel makeFirstResponder:header];
        [header.currentEditor setSelectedRange:NSMakeRange(6,0)];
        [(NSButton *)vmd_test_view(root,@"paper-field-0") performClick:nil];
        [panel makeFirstResponder:nil];
        NSCAssert([header.stringValue isEqual:@"Proof {title}"],@"Header insertion: %@",header.stringValue);
        ((NSTextField *)vmd_test_view(root,@"paper-footer")).stringValue = @"Page {page} of {pages}";
        ((NSTextField *)vmd_test_view(root,@"paper-start")).stringValue = @"7";
        [first performClick:nil];
        NSCAssert(!save.enabled,@"Invalidation missing");
        NSTimer *settled = [NSTimer timerWithTimeInterval:0.38 repeats:NO block:^(NSTimer *t) {
            PDFPage *one = [view.document pageAtIndex:0], *two = [view.document pageAtIndex:1];
            NSSize size = [one boundsForBox:kPDFDisplayBoxMediaBox].size;
            NSCAssert(save.enabled && size.width==792 && size.height==612,@"Wrong Letter landscape dimensions");
            NSCAssert(![one.string containsString:@"Proof"] && [two.string containsString:@"Proof"] &&
                [two.string containsString:@"Page 8 of 2"],@"Page fields: %@",view.document.string);
            NSError *error = nil;
            NSCAssert([panel writePDF:url error:&error],@"Export: %@",error);
            NSData *written = [NSData dataWithContentsOfURL:url];
            PDFDocument *disk = [[[PDFDocument alloc] initWithData:written] autorelease];
            NSCAssert([written isEqual:[panel valueForKey:@"output"]] &&
                disk.pageCount==2 && [disk.string isEqual:view.document.string],@"Export differs from preview");
            NSPrintOperation *job = [panel operation];
            NSCAssert(job && fabs(job.printInfo.paperSize.width-792)<0.01,@"Missing print operation or wrong paper");
            [panel cancelOperation:nil];
        }];
        [NSRunLoop.mainRunLoop addTimer:settled forMode:NSModalPanelRunLoopMode];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static NSEvent *vmd_page_mouse(VMDPageCanvas *canvas,NSPoint point,int clicks,NSEventType type) {
    return [NSEvent mouseEventWithType:type location:[canvas convertPoint:point toView:nil] modifierFlags:0
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:canvas.window.windowNumber context:nil eventNumber:1 clickCount:clicks pressure:1];
}
static NSEvent *vmd_page_key(NSWindow *window,NSString *key,unsigned short code,NSEventModifierFlags mods) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:code];
}
static void vmd_test_paged_edit(void) {
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *unused) {
        VMDPaperPanel *panel=(VMDPaperPanel *)NSApp.modalWindow;
        NSCAssert([panel isKindOfClass:VMDPaperPanel.class],@"No page window");
        VMDPageCanvas *c=(VMDPageCanvas *)vmd_test_view(panel.contentView,@"paper-canvas");
        NSCAssert(c && !c.hidden && c->map && c->preview.document.pageCount>=3,@"No editable pages");
        NSCAssert(panel.firstResponder==c,@"Not focused: %@",panel.firstResponder);
        [NSApp sendEvent:vmd_page_key(panel,@"a",0,0)];
        NSCAssert([c->map->text hasPrefix:@"aWrite"],@"Native key did not reach the page");
        [NSApp sendEvent:vmd_page_key(panel,@"z",6,NSEventModifierFlagCommand)];
        NSCAssert([c->map->text hasPrefix:@"Write"],@"Native undo failed");
        const VMDPageRun *runs=c->map->runs.bytes;
        NSUInteger count=c->map->runs.length/sizeof(*runs);
        NSUInteger second=0;
        for (NSUInteger i=0;i<count;i++) if (runs[i].page==1) {second=i;break;}
        NSCAssert(second>0,@"No natural page transition");
        VMDPageRun last=runs[second-1], next=runs[second];
        [c moveTo:last.start extend:NO];
        [c keyDown:vmd_page_key(panel,@"\uf701",125,NSEventModifierFlagShift)];
        NSCAssert([c at:c->caret].page==1 && c.selectedRange.length,@"No shift down across page");
        [c keyDown:vmd_page_key(panel,@"\uf700",126,0)];
        NSCAssert([c at:c->caret].page==0,@"Up failed");
        NSRect r=[c screenRun:next], l=[c screenRun:last];
        [c mouseDown:vmd_page_mouse(c,NSMakePoint(NSMidX(r),NSMidY(r)),1,NSEventTypeLeftMouseDown)];
        [c mouseDragged:vmd_page_mouse(c,NSMakePoint(NSMidX(l),NSMidY(l)),1,NSEventTypeLeftMouseDragged)];
        NSCAssert(c->anchor>c->caret && [c at:c->anchor].page==1 && [c at:c->caret].page==0,@"Drag selection %lu %lu",c->anchor,c->caret);
        NSString *original=[[c->map->text copy] autorelease];
        [c insertText:@"跨页" replacementRange:NSMakeRange(NSNotFound,0)];
        NSCAssert([c->map->text containsString:@"跨页"],@"Cross-page replacement rejected");
        [c keyDown:vmd_page_key(panel,@"z",6,NSEventModifierFlagCommand)];
        NSCAssert([c->map->text isEqual:original],@"Cannot undo cross-page edit");
        [c moveTo:0 extend:NO];
        [c setMarkedText:@"zhong" selectedRange:NSMakeRange(5,0) replacementRange:NSMakeRange(NSNotFound,0)];
        NSCAssert(c.hasMarkedText && [c->map->text isEqual:original],@"Composition committed early");
        [c insertText:@"中文🙂" replacementRange:NSMakeRange(NSNotFound,0)];
        NSCAssert(!c.hasMarkedText && c->caret==4 && [c->map->text hasPrefix:@"中文🙂"],@"IME position %lu",c->caret);
        [c keyDown:vmd_page_key(panel,@"\r",36,NSEventModifierFlagCommand)];
        NSCAssert(c->map->breaks.length==2*sizeof(VMDPageRun),@"Missing inserted break");
        VMDPageRun br=((VMDPageRun *)c->map->breaks.bytes)[0];
        [c moveTo:4 extend:NO];
        [c keyDown:vmd_page_key(panel,@"\uf703",124,0)];
        NSCAssert([c at:c->caret].page==1 && c->caret>br.start,@"Right across manual break");
        [c deleteDirection:NO];
        NSCAssert(c->map->breaks.length==sizeof(VMDPageRun),@"Backspace at page boundary");
        [c keyDown:vmd_page_key(panel,@"z",6,NSEventModifierFlagCommand)];
        [c moveTo:0 extend:NO];
        br=((VMDPageRun *)c->map->breaks.bytes)[0];
        NSRect rect=[c screenRun:br];
        [c mouseDown:vmd_page_mouse(c,NSMakePoint(NSMidX(rect),NSMidY(rect)),1,NSEventTypeLeftMouseDown)];
        NSCAssert(c.selectedRange.length==1,@"Break not selected");
        [c deleteDirection:NO];
        NSCAssert(c->map->breaks.length==sizeof(VMDPageRun),@"Break not removed");
        [c moveTo:0 extend:NO];
        for (int i=0;i<2;i++) {
            PDFPage *page=[c->preview.document pageAtIndex:0];
            NSPoint pt=NSMakePoint(c->map->width/2,i ? c->map->bottom/2 : c->map->height-c->map->top/2);
            [c->preview goToRect:NSMakeRect(pt.x-10,pt.y-10,20,20) onPage:page];
            NSPoint local=[c convertPoint:[c->preview convertPoint:pt fromPage:page] fromView:c->preview];
            [c mouseDown:vmd_page_mouse(c,local,2,NSEventTypeLeftMouseDown)];
            NSTextField *field=(NSTextField *)vmd_test_view(panel.contentView,@"paper-inline-field");
            NSCAssert(field.currentEditor,@"Double click %d at %@ did not open field %@ responder %@",i,NSStringFromPoint(local),field,panel.firstResponder);
            [(NSTextView *)field.currentEditor insertText:i ? @"Discard me" : @"Editorial {page}" replacementRange:field.currentEditor.selectedRange];
            [panel control:field textView:(NSTextView *)field.currentEditor doCommandBySelector:i ? @selector(cancelOperation:) : @selector(insertNewline:)];
        }
        NSString *pdf=c->preview.document.string;
        NSCAssert([pdf containsString:@"Editorial 1"] && [pdf containsString:@"中文"] &&
            ![pdf containsString:@"Discard me"] && ![pdf containsString:@"pagebreak"],@"Unexpected PDF: %@",[pdf substringToIndex:MIN(120,pdf.length)]);
        [panel cancelOperation:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_main_margin(void) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *unused) {
        NSTextField *input = (NSTextField *)vmd_test_view(NSApp.modalWindow.contentView,@"main-paper-field");
        NSCAssert(input,@"Missing margin editor");
        input.stringValue = @"Report {page}/{pages}";
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static bool vmd_test_margin_events(void *handle,const char *identifier,bool global) {
    NSWindow *window = handle;
    NSView *view = vmd_test_view(window.contentView,@(identifier));
    if (!view) return false;
    NSPoint pt = [view convertPoint:NSMakePoint(NSMidX(view.bounds),NSMidY(view.bounds)) toView:nil];
    for (NSInteger i=0;i<4;i++) {
        NSEvent *event = [NSEvent mouseEventWithType:i%2 ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
            location:pt modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
            context:nil eventNumber:i clickCount:1+i/2 pressure:i%2 ? 0 : 1];
        if (i==2 && global) vmd_test_main_margin();
        if (i%2) [view mouseUp:event]; else [view mouseDown:event];
    }
    return true;
}

static bool vmd_test_double_margin(void *handle,const char *identifier) {
    return vmd_test_margin_events(handle,identifier,true);
}

static void vmd_test_professional_panel(int step) {
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *unused) {
        NSView *root = NSApp.modalWindow.contentView;
        if (step==2) {
            PDFView *view=(PDFView *)vmd_test_view(root,@"paper-preview");
            PDFDocument *doc=view.document;
            NSCAssert(doc.pageCount==2 && ![[doc pageAtIndex:0].string containsString:@"Section B"]
                && [[doc pageAtIndex:1].string containsString:@"Section B 2"],@"Wrong section output %@",doc.string);
            [(VMDPaperPanel *)NSApp.modalWindow cancelOperation:nil];
            return;
        }
        if (step==3) {
            NSPopUpButton *list=(NSPopUpButton *)vmd_test_view(root,@"vmd-style-list");
            [list selectItemWithTitle:@"正文"];
            [list sendAction:list.action to:list.target];
            NSTextField *field=(NSTextField *)vmd_test_view(root,@"vmd-format-after");
            NSCAssert(field && list.indexOfSelectedItem>0,@"Missing document style");
            field.stringValue=@"8";
            [NSApp stopModalWithCode:NSAlertThirdButtonReturn];
            return;
        }
        NSDictionary *values=step==0 ? @{@"format-left":@"24",@"format-leading":@"1.5",@"format-tabs":@"80, 160",@"format-name":@"正文"} :
            @{@"section-field":@"Section B {page}"};
        for (NSString *key in values) {
            NSTextField *input=(NSTextField *)vmd_test_view(root,[@"vmd-" stringByAppendingString:key]);
            NSCAssert(input,@"Missing %@",key);
            input.stringValue=values[key];
        }
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_publication(int step,const char *path) {
    NSURL *url=[NSURL fileURLWithPath:@(path)];
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.28 repeats:NO block:^(NSTimer *t) {
        NSView *root=NSApp.modalWindow.contentView;
        if (step==0) {
            NSTextField *restart=(NSTextField *)vmd_test_view(root,@"publish-restart");
            NSCAssert(restart,@"No numbering form");
            restart.stringValue=@"4";
            [(NSPopUpButton *)vmd_test_view(root,@"publish-style") selectItemAtIndex:2];
            [(NSButton *)vmd_test_view(root,@"publish-facing") setState:NSControlStateValueOn];
            [(NSTextField *)vmd_test_view(root,@"publish-even_header") setStringValue:@"Even {page}"];
            [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
        } else if (step==1) {
            NSPopUpButton *picker=(NSPopUpButton *)vmd_test_view(root,@"publish-fields");
            NSCAssert(picker.numberOfItems==2,@"Unexpected field count %ld",picker.numberOfItems);
            [picker selectItemAtIndex:1];
            [NSApp stopModalWithCode:NSAlertFirstButtonReturn+3];
        } else {
            VMDPaperPanel *panel=(VMDPaperPanel *)NSApp.modalWindow;
            NSCAssert([panel writePDF:url error:NULL],@"Export failed");
            PDFDocument *doc=[[[PDFDocument alloc] initWithURL:url] autorelease];
            NSCAssert(doc.pageCount==2 && [[doc pageAtIndex:1].string containsString:@"Even iv"],@"Unexpected PDF %@",doc.string);
            NSCAssert(doc.outlineRoot.numberOfChildren==2 && [[doc.outlineRoot childAtIndex:1].label containsString:@"Beta"],@"Missing PDF outline");
            NSCAssert([doc.outlineRoot childAtIndex:0].numberOfChildren==1,@"Missing nested heading");
            BOOL found=NO;
            for (PDFAnnotation *a in [doc pageAtIndex:0].annotations) {
                PDFDestination *dest=a.destination;
                if ([a.action isKindOfClass:PDFActionGoTo.class]) dest=[(PDFActionGoTo *)a.action destination];
                if (dest && [doc indexForPage:dest.page]==1) found=YES;
            }
            NSCAssert(found && ![doc.string containsString:@"PAGE"],@"Missing page links or stale placeholders: %@",doc.string);
            [panel cancelOperation:nil];
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

void vmd_test_style_form(int step) {
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *timer) {
        NSView *root=NSApp.modalWindow.contentView;
        [NSApp.modalWindow makeFirstResponder:nil];
        if (step==1) {
            NSTextField *size=(NSTextField *)vmd_test_view(root,@"vmd-format-size");
            NSCAssert(size && vmd_test_view(root,@"style-parent"),@"Missing style editor");
            size.stringValue=@"17";
        } else if (step==2) {
            NSCAssert(vmd_test_view(root,@"style-findings"),@"Missing findings");
        } else {
            NSTextField *title=(NSTextField *)vmd_test_view(root,@"cover-title");
            NSCAssert(title,@"Missing cover form");
            title.stringValue=@"Native report";
        }
        [NSApp stopModalWithCode:step==2?NSAlertThirdButtonReturn:step==3?NSAlertSecondButtonReturn:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_style_pdf(const char *path) {
    NSURL *url=[NSURL fileURLWithPath:@(path)];
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.35 repeats:NO block:^(NSTimer *t) {
        VMDPaperPanel *panel=(VMDPaperPanel *)NSApp.modalWindow;
        NSCAssert([panel writePDF:url error:NULL],@"Style PDF export failed");
        PDFDocument *pdf=[[[PDFDocument alloc] initWithURL:url] autorelease];
        NSCAssert(pdf.pageCount>=2 && [[pdf pageAtIndex:0].string containsString:@"Native report"],@"Missing cover %@",pdf.string);
        NSCAssert(![[pdf pageAtIndex:0].string containsString:@"概述"] && [[pdf pageAtIndex:1].string containsString:@"概述"],@"Unexpected body location %@",pdf.string);
        // Rasterize both pages in sRGB. The wine theme has a dominant red channel.
        for (NSUInteger page=0;page<2;page++) {
            CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef context=CGBitmapContextCreate(NULL,640,900,8,640*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
            CGColorSpaceRelease(space);
            CGContextDrawPDFPage(context,[pdf pageAtIndex:page].pageRef);
            unsigned char *pixels=CGBitmapContextGetData(context);
            int colored=0;
            for (int i=0;i<640*900*4;i+=4) {
                if (pixels[i+3]>200 && pixels[i]>pixels[i+1]+45 && pixels[i]>pixels[i+2]+30) colored++;
            }
            CGContextRelease(context);
            NSCAssert(colored>20,@"No theme color on PDF page %lu",(unsigned long)page);
        }
        [panel cancelOperation:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_grid_input(int step, const char *path, const char *formula) {
    NSString *expression = @(formula);
    NSURL *url=[NSURL fileURLWithPath:@(path)];
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *t) {
        NSView *root=NSApp.modalWindow.contentView;
        if (step<0) {
            VMDPaperPanel *panel=(VMDPaperPanel *)NSApp.modalWindow;
            NSCAssert([panel writePDF:url error:NULL],@"Grid PDF export failed");
            PDFDocument *pdf=[[[PDFDocument alloc] initWithURL:url] autorelease];
            NSCAssert(pdf.pageCount>1,@"Expected multiple pages");
            for (NSUInteger i=0;i<pdf.pageCount;i++)
                NSCAssert([[pdf pageAtIndex:i].string containsString:@"Name"],@"No header on page %lu %@",(unsigned long)i,[pdf pageAtIndex:i].string);
            NSCAssert([pdf.string containsString:@"Item64"],@"Missing last record");
            [panel cancelOperation:nil];
            return;
        }
        NSPopUpButton *ops=(NSPopUpButton *)vmd_test_view(root,@"grid-op");
        NSCAssert(ops.numberOfItems==9,@"Missing table form");
        [ops selectItemAtIndex:step];
        [ops sendAction:ops.action to:ops.target];
        NSCAssert([(NSControl *)vmd_test_view(root,@"grid-formula") isEnabled]==(step==3),@"Wrong formula state");
        [(NSButton *)vmd_test_view(root,@"grid-repeat") setState:NSControlStateValueOn];
        [(NSPopUpButton *)vmd_test_view(root,@"grid-shade") selectItemAtIndex:2];
        [(NSTextField *)vmd_test_view(root,@"grid-formula") setStringValue:expression];
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_grid(int step, const char *path) {
    vmd_test_grid_input(step, path, "=B2*C2");
}

static NSInteger vmd_test_grid_function_index(NSPopUpButton *functions, NSString *name) {
    for (NSMenuItem *item in functions.menu.itemArray) {
        if ([item.representedObject[@"name"] isEqualToString:name]) return [functions.menu indexOfItem:item];
    }
    return -1;
}

static void vmd_test_grid_pick_function(const char *name, const char *example, bool cancel) {
    NSString *functionName=@(name);
    NSString *expected=@(example);
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *unused) {
        NSView *root=NSApp.modalWindow.contentView;
        NSPopUpButton *operation=(NSPopUpButton *)vmd_test_view(root,@"grid-op");
        NSPopUpButton *functions=(NSPopUpButton *)vmd_test_view(root,@"grid-functions");
        NSTextField *field=(NSTextField *)vmd_test_view(root,@"grid-formula");
        NSCAssert(operation.indexOfSelectedItem==3 && field.enabled && functions.enabled, @"Expected direct formula editing");
        NSInteger index=vmd_test_grid_function_index(functions,functionName);
        NSCAssert(index>=0, @"Function %@ is missing",functionName);
        NSMenuItem *item=[functions.menu itemAtIndex:index];
        NSCAssert(item.enabled, @"Function %@ is unavailable",functionName);
        [functions.menu performActionForItemAtIndex:index];
        NSString *draft=field.currentEditor.string ?: field.stringValue;
        NSCAssert([draft isEqualToString:expected],@"Expected draft %@, got %@",expected,draft);
        [NSApp stopModalWithCode:cancel ? NSAlertSecondButtonReturn : NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_grid_missing_function(const char *name) {
    NSString *functionName=@(name);
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *unused) {
        NSView *root=NSApp.modalWindow.contentView;
        NSTextField *note=(NSTextField *)vmd_test_view(root,@"grid-formula-note");
        NSPopUpButton *functions=(NSPopUpButton *)vmd_test_view(root,@"grid-functions");
        NSCAssert(!note.hidden && [note.stringValue containsString:functionName],@"Missing unavailable-function notice");
        NSCAssert(vmd_test_grid_function_index(functions,functionName)==-1,@"Unavailable function is still offered");
        [NSApp stopModalWithCode:NSAlertSecondButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_grid_report_choice(NSInteger index, const char *label, bool edit) {
    NSString *expected=@(label);
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *unused) {
        NSView *root=NSApp.modalWindow.contentView;
        NSTableView *list=(NSTableView *)vmd_test_view(root,@"grid-report-list");
        NSCAssert(index<list.numberOfRows,@"Missing grid report row");
        [list selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
        NSTableCellView *cell=[list viewAtColumn:0 row:index makeIfNecessary:YES];
        NSCAssert([cell.textField.stringValue containsString:expected],@"Expected grid report entry %@",expected);
        NSButton *button=(NSButton *)vmd_test_view(root,edit?@"grid-report-edit":@"grid-report-jump");
        NSCAssert(button.enabled,@"Missing grid report action");
        [button performClick:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_grid_repair_draft(const char *draft, const char *replacement) {
    NSString *expected=@(draft);
    NSString *updated=@(replacement);
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.35 repeats:NO block:^(NSTimer *unused) {
        NSTextField *field=(NSTextField *)vmd_test_view(NSApp.modalWindow.contentView,@"grid-formula");
        NSCAssert([(field.currentEditor.string ?: field.stringValue) isEqualToString:expected],@"Failed draft was not restored");
        [NSApp.modalWindow makeFirstResponder:nil];
        field.stringValue=updated;
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_delivery(const char *path) {
    NSURL *url=[NSURL fileURLWithPath:@(path)];
    NSTimer *timer=[NSTimer timerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *t) {
        VMDPaperPanel *panel=(VMDPaperPanel *)NSApp.modalWindow;
        NSCAssert([panel writePDF:url error:NULL],@"Cannot write delivery PDF");
        PDFDocument *pdf=[[[PDFDocument alloc] initWithURL:url] autorelease];
        NSString *text=[[pdf.string componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
        BOOL valid=pdf.pageCount>=2 && [text containsString:@"河岸书店"] && [text containsString:@"已确认"] &&
            [text containsString:@"2400"] && [text containsString:@"4200"] && [text containsString:@"执行与复盘"] &&
            ![text containsString:@"vmd-grid"] && ![text containsString:@"3400"];
        fprintf(stderr,"Delivery PDF: %lu pages, verified=%d\n",(unsigned long)pdf.pageCount,valid);
        if (!valid) { NSLog(@"Unexpected delivery PDF: %@",text); abort(); }
        [panel cancelOperation:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_figure_pdf_at(const char *path, int expectedPage, double width, double height, double xExpected) {
    NSURL *url = [NSURL fileURLWithPath:@(path)];
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.35 repeats:NO block:^(NSTimer *unused) {
        VMDPaperPanel *panel = (VMDPaperPanel *)NSApp.modalWindow;
        NSCAssert([panel writePDF:url error:NULL], @"Purchase report PDF export failed");
        PDFDocument *pdf = [[[PDFDocument alloc] initWithURL:url] autorelease];
        PDFPage *page = [pdf pageAtIndex:expectedPage];
        NSCAssert(page && [page.string containsString:@"定稿包装图"], @"Figure caption is on a different PDF page");
        CGRect box = CGPDFPageGetBoxRect(page.pageRef, kCGPDFMediaBox);
        size_t w = (size_t)ceil(box.size.width), h = (size_t)ceil(box.size.height);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w*4, space, kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(space);
        CGContextDrawPDFPage(ctx, page.pageRef);
        const unsigned char *data = CGBitmapContextGetData(ctx);
        int x0 = (int)w, x1 = -1, y0 = (int)h, y1 = -1;
        for (int y = 0; y < (int)h; ++y) {
            for (int x = 0; x < (int)w; ++x) {
                const unsigned char *p = data + (y*w+x)*4;
                if (p[3] > 200 && p[1] > 150 && p[0] < 75 && p[2] < 90) {
                    x0=MIN(x0,x); x1=MAX(x1,x); y0=MIN(y0,y); y1=MAX(y1,y);
                }
            }
        }
        CGContextRelease(ctx);
        NSCAssert(fabs(x1-x0+1-width) <= 2 && fabs(y1-y0+1-height) <= 2,
            @"PDF replacement drawn at %d×%d, expected %.1f×%.1f", x1-x0+1, y1-y0+1, width, height);
        if (xExpected >= 0) {
            NSCAssert(fabs(x0-xExpected) <= 2 && [page.string containsString:@"续页验收说明"],
                      @"Wrapped image or anchor paragraph is misplaced in the PDF");
            BOOL linked = NO;
            for (PDFAnnotation *a in [pdf pageAtIndex:0].annotations) {
                PDFDestination *dest = a.destination;
                if ([a.action isKindOfClass:PDFActionGoTo.class]) dest = [(PDFActionGoTo *)a.action destination];
                if (dest && [pdf indexForPage:dest.page] == (NSUInteger)expectedPage) linked = YES;
            }
            NSCAssert(linked, @"A reference on page one must link to the figure's new page");
        }
        [panel cancelOperation:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
}

static void vmd_test_figure_pdf(const char *path, int page, double width, double height) {
    vmd_test_figure_pdf_at(path, page, width, height, -1);
}
