#pragma once
#import "macro_library_darwin.h"

static const char *mdx_object_thumb(const unsigned char *bytes, int count) {
    if (!bytes || count<=0) return "";
    NSData *data = [NSData dataWithBytesNoCopy:(void *)bytes length:count freeWhenDone:NO];
    CGImageSourceRef src = CGImageSourceCreateWithData((CFDataRef)data,NULL);
    if (!src) return "";
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                              (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
                              (id)kCGImageSourceThumbnailMaxPixelSize:@160};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(src,0,(CFDictionaryRef)options);
    CFRelease(src);
    if (!image) return "";
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:image] autorelease];
    CGImageRelease(image);
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png base64EncodedStringWithOptions:0].UTF8String ?: "";
}

@interface MDXReturnPanel : VMDMacroBrowser {
    NSMutableArray *decisions;
    NSSegmentedControl *pick;
    NSButton *useSafe, *keepLocal, *undoBatch;
    NSMutableIndexSet *batch;
    NSString *checks;
    NSArray *initial;
}
@end
@implementation MDXReturnPanel
- (void)prepare:(NSArray *)values checks:(NSString *)report {
    initial=values;
    checks=report;
}
- (void)checkCompatibility:(id)sender {
    NSAlert *alert=[[[NSAlert alloc] init] autorelease];
    alert.messageText=zh?@"兼容性检查":@"Compatibility Check";
    alert.informativeText=checks;
    [alert runModal];
}
- (void)reloadItems:(id)sender {
    NSInteger old=list.selectedRow;
    list.enclosingScrollView.frame=NSMakeRect(20,108,292,308);
    [visibleRows removeAllObjects];
    BOOL safe=NO, pending=NO;
    NSInteger yes=0,no=0;
    for (NSInteger i=0;i<items.count;i++) {
        NSInteger d=[decisions[i] integerValue];
        yes+=d==1; no+=d==2;
        if (filter.selectedSegment==1 && ![items[i][@"conflict"] boolValue]) continue;
        if (filter.selectedSegment==2 && d!=0) continue;
        [visibleRows addObject:@(i)];
        if (!d) { pending=YES; safe|=[items[i][@"safe"] boolValue]; }
    }
    useSafe.enabled=safe;
    keepLocal.enabled=pending;
    undoBatch.enabled=batch.count>0;
    countLabel.stringValue=[NSString stringWithFormat:zh?@"采用 %ld   ·   保留 %ld   ·   暂缓 %ld":@"Use %ld   ·   Keep %ld   ·   Defer %ld",yes,no,(long)items.count-yes-no];
    primary.enabled=yes+no>0;
    [list reloadData];
    [self selectIndex:sender==filter?0:MAX(0,MIN(old,(NSInteger)visibleRows.count-1))];
}
- (void)bulk:(id)sender {
    if (sender==undoBatch) {
        [batch enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop){ self->decisions[i]=@0; }];
        [batch removeAllIndexes];
    } else {
        [batch removeAllIndexes];
        for (NSNumber *key in visibleRows) {
            NSInteger i=key.integerValue;
            if ([decisions[i] intValue]!=0) continue;
            if (sender==useSafe && (![items[i][@"safe"] boolValue] || [items[i][@"conflict"] boolValue])) continue;
            decisions[i]=sender==useSafe?@1:@2;
            [batch addIndex:i];
        }
    }
    [self reloadItems:sender];
}
- (id)tableView:(NSTableView *)sender objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)i {
    i=[visibleRows[i] integerValue];
    NSDictionary *row = items[i];
    NSString *mark = @[@"○",@"✓",@"×"][[decisions[i] integerValue]];
    return [NSString stringWithFormat:@"%@  %@%@  ·  %@   %@",mark,[row[@"conflict"] boolValue]?@"⚠ ":@"",
            row[@"line"],row[@"label"],[[row[@"local"] componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "]];
}
- (void)showEntry {
    NSInteger i = list.selectedRow;
    pick.enabled=i>=0 && i<(NSInteger)visibleRows.count;
    if (!pick.enabled) {
        heading.stringValue=zh?@"当前筛选没有变更":@"No matching changes";
        summary.stringValue=details.string=beforeText.string=afterText.string=@"";
        pick.selectedSegment=-1;
        return;
    }
    i=[visibleRows[i] integerValue];
    NSDictionary *row = items[i];
    heading.stringValue = [NSString stringWithFormat:zh?@"第 %@ 行   ·   %@":@"Line %@   ·   %@",row[@"line"],row[@"label"]];
    BOOL conflict = [row[@"conflict"] boolValue];
    summary.textColor = conflict ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
    summary.stringValue = conflict ? (zh?@"存在冲突或涉及公式，请核对后再采用回传。":@"Conflict. Using the returned version will replace the local content below.") :
        (zh?@"逐项选择。暂缓的内容不会写入原稿。":@"Decide each item. Deferred changes stay out of the original.");
    for (NSTextView *box in @[details,beforeText,afterText]) {
        NSString *s = row[box==details ? @"base" : box==beforeText ? @"local" : @"remote"];
        box.string = s.length ? s : (zh?@"（空）":@"(empty)");
        NSInteger index = box==details ? 0 : box==beforeText ? 1 : 2;
        NSArray *pictures = row[@"pictures"];
        if (pictures.count == 3 && [pictures[index] length]) {
            NSData *data = [[[NSData alloc] initWithBase64EncodedString:pictures[index] options:0] autorelease];
            NSImage *image = [[[NSImage alloc] initWithData:data] autorelease];
            if (image.size.width>0 && image.size.height>0) {
                NSTextAttachment *attachment = [[[NSTextAttachment alloc] init] autorelease];
                attachment.image=image;
                CGFloat factor=MIN(110/image.size.width,50/image.size.height);
                attachment.bounds=NSMakeRect(0,-4,image.size.width*factor,image.size.height*factor);
                [box.textStorage insertAttributedString:[NSAttributedString attributedStringWithAttachment:attachment] atIndex:0];
            }
        }
        box.textColor=NSColor.labelColor;
        [box scrollRangeToVisible:NSMakeRange(0,0)];
    }
    pick.selectedSegment = [decisions[i] integerValue];
}
- (void)decide:(id)sender {
    NSInteger row=list.selectedRow;
    if (row<0 || row>=visibleRows.count || pick.selectedSegment<0) return;
    NSInteger i=[visibleRows[row] integerValue];
    [batch removeIndex:i];
    decisions[i]=@(pick.selectedSegment);
    [self reloadItems:sender];
}
- (void)accept:(id)sender {
    if (sender==primary && primary.enabled) { choice=1; [NSApp stopModal]; }
}
- (NSArray *)compare:(NSArray *)rows skipped:(int)n chinese:(BOOL)chinese {
    zh=chinese; items=[rows retain]; choice=-1;
    visibleRows=[NSMutableArray new]; decisions=[NSMutableArray array];
    batch=[NSMutableIndexSet indexSet];
    NSInteger conflicts=0;
    for (NSInteger i=0;i<items.count;i++) {
        conflicts+=[items[i][@"conflict"] boolValue];
        [decisions addObject:initial.count==items.count?initial[i]:@0];
    }
    self.releasedWhenClosed=NO;
    self.title=zh?@"比较并合并回传稿":@"Compare and Merge Returned Document";
    [self label:[NSString stringWithFormat:zh?@"%ld 项变更   ·   跳过 %d 项":@"%ld changes   ·   %d skipped",(long)items.count,n] frame:NSMakeRect(20,466,290,28) size:16];
    NSString *clashes=[NSString stringWithFormat:zh?@"冲突 %ld":@"Conflicts %ld",conflicts];
    filter=[NSSegmentedControl segmentedControlWithLabels:zh?@[@"全部",clashes,@"暂缓项"]:@[@"All",clashes,@"Deferred"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(reloadItems:)];
    filter.frame=NSMakeRect(18,426,296,30);
    filter.selectedSegment=0;
    [self.contentView addSubview:filter];
    useSafe=[self button:zh?@"采用安全项":@"Use Safe" x:16 width:106 action:@selector(bulk:) identifier:@"merge-safe"];
    keepLocal=[self button:zh?@"批量保留":@"Keep All" x:122 width:96 action:@selector(bulk:) identifier:@"merge-keep"];
    undoBatch=[self button:zh?@"撤销批量":@"Undo Bulk" x:218 width:98 action:@selector(bulk:) identifier:@"merge-undo"];
    for (NSButton *b in @[useSafe,keepLocal,undoBatch]) [b setFrameOrigin:NSMakePoint(b.frame.origin.x,61)];
    useSafe.toolTip=zh?@"仅采用当前列表未决定的安全项":@"Use only undecided safe changes in this list";
    keepLocal.toolTip=zh?@"对当前列表所有暂缓项保留本地，包括冲突":@"Keep local for all deferred rows in this list, including conflicts";
    NSButton *check=[self button:zh?@"兼容性检查":@"Compatibility" x:640 width:138 action:@selector(checkCompatibility:) identifier:@"merge-check"];
    [check setFrameOrigin:NSMakePoint(640,61)];
    heading=[self label:@"" frame:NSMakeRect(336,470,440,26) size:16];
    summary=[self label:@"" frame:NSMakeRect(336,429,450,40) size:12];
    [self label:zh?@"共同原稿":@"Original" frame:NSMakeRect(336,408,440,20) size:12];
    details=[self box:NSMakeRect(336,337,442,68) identifier:@"merge-base"];
    [self label:zh?@"本地":@"Local" frame:NSMakeRect(336,312,440,20) size:12];
    beforeText=[self box:NSMakeRect(336,238,442,72) identifier:@"merge-local"];
    [self label:zh?@"回传":@"Returned" frame:NSMakeRect(336,213,440,20) size:12];
    afterText=[self box:NSMakeRect(336,140,442,70) identifier:@"merge-return"];
    pick=[NSSegmentedControl segmentedControlWithLabels:zh?@[@"暂缓",@"采用回传",@"保留本地"]:@[@"Defer",@"Use returned",@"Keep Local"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(decide:)];
    pick.frame=NSMakeRect(333,98,448,32);
    [self.contentView addSubview:pick];
    [self label:zh?@"保存后可在审阅窗格撤销整个批次。":@"Undo the saved batch in Review." frame:NSMakeRect(336,62,300,32) size:12];
    countLabel=[self label:@"" frame:NSMakeRect(20,18,450,25) size:12];
    NSButton *cancel=[self button:zh?@"取消":@"Cancel" x:480 width:120 action:@selector(cancelOperation:) identifier:@"merge-cancel"];
    cancel.keyEquivalent=@"\033";
    primary=[self button:zh?@"预览合并…":@"Preview Merge…" x:606 width:172 action:@selector(accept:) identifier:@"merge-save"];
    return [self runList]==1 ? decisions : nil;
}
@end

static const char *mdx_compare_word(const char *json,int skipped,bool zh,const char *choices,const char *report) {
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if (!rows.count) return NULL;
    MDXReturnPanel *panel=[[MDXReturnPanel alloc] initWithContentRect:NSMakeRect(0,0,800,518) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [panel prepare:[NSJSONSerialization JSONObjectWithData:[@(choices) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] checks:@(report)];
    NSArray *result=[panel compare:rows skipped:skipped chinese:zh];
    [panel release];
    if (!result) return NULL;
    NSData *bytes=[NSJSONSerialization dataWithJSONObject:result options:0 error:NULL];
    return [[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}

// Read-only view of the exact DecisionPoint that will be committed.
@interface MDXMergePreview : VMDMacroBrowser
@end
@implementation MDXMergePreview
- (void)page:(NSSegmentedControl *)sender {
    details.string=items[sender.selectedSegment];
    details.textColor=NSColor.labelColor;
    [details scrollRangeToVisible:NSMakeRange(0,0)];
}
- (void)finish:(id)sender {
    choice=sender==primary?1:2;
    [NSApp stopModal];
}
- (int)preview:(NSArray *)pages chinese:(BOOL)chinese changed:(BOOL)changed {
    items=[pages retain];
    choice=0;
    zh=chinese;
    self.releasedWhenClosed=NO;
    self.title=zh?@"合并预览":@"Merge Preview";
    filter=[NSSegmentedControl segmentedControlWithLabels:zh?@[@"决定清单",@"合并结果",@"本地原稿",@"兼容性检查"]:@[@"Decisions",@"Merged Markdown",@"Original",@"Compatibility"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(page:)];
    filter.frame=NSMakeRect(18,466,764,32);
    [self.contentView addSubview:filter];
    details=[self box:NSMakeRect(20,68,760,386) identifier:@"merge-preview"];
    filter.selectedSegment=0;
    [self page:filter];
    NSString *hint=changed?(zh?@"将保存到原稿，可在审阅窗格撤销。":@"Saves the original. Undo in Review."):(zh?@"没有需要写入的更改。":@"Nothing to save.");
    [self label:hint frame:NSMakeRect(20,16,354,28) size:13];
    NSButton *cancel=[self button:zh?@"取消":@"Cancel" x:380 width:100 action:@selector(cancelOperation:) identifier:@"preview-cancel"];
    cancel.keyEquivalent=@"\033";
    [self button:zh?@"返回调整":@"Back" x:484 width:120 action:@selector(finish:) identifier:@"preview-edit"];
    primary=[self button:zh?@"应用并保存":@"Apply and Save" x:606 width:172 action:@selector(finish:) identifier:@"preview-save"];
    primary.enabled=changed;
    [self center];
    [NSApp runModalForWindow:self];
    [self orderOut:nil];
    return (int)choice;
}
@end

static int mdx_return_preview(const char *choices,const char *merged,const char *local,const char *checks,bool zh,bool changed) {
    @autoreleasepool {
        MDXMergePreview *panel=[[MDXMergePreview alloc] initWithContentRect:NSMakeRect(0,0,800,518) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        int result=[panel preview:@[@(choices),@(merged),@(local),@(checks)] chinese:zh changed:changed];
        [panel release];
        return result;
    }
}
