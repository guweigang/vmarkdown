#pragma once
#import <AppKit/AppKit.h>

@interface VMDCommandPanel : NSPanel <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate> {
    NSArray *commands, *matches;
    NSSearchField *query;
    NSTableView *list;
    NSButton *execute;
    NSTextField *hint;
    BOOL chinese;
}
- (NSInteger)choose:(NSArray *)items chinese:(BOOL)zh;
@end

@implementation VMDCommandPanel
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return matches.count; }
- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)i {
    return matches[i][column.identifier];
}
- (void)runCommand:(id)sender {
    NSInteger i=list.selectedRow;
    if (i>=0 && i<matches.count) [NSApp stopModalWithCode:[matches[i][@"index"] integerValue]+1];
}
- (void)cancelOperation:(id)sender { [NSApp stopModalWithCode:0]; }
- (void)controlTextDidChange:(NSNotification *)note {
    NSString *term=[query.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSArray *filtered=term.length?[commands filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item,NSDictionary *bindings){
        return [item[@"search"] localizedCaseInsensitiveContainsString:term];
    }]]:commands;
    [filtered retain];
    [matches release];
    matches=filtered;
    [list reloadData];
    execute.enabled=matches.count>0;
    hint.stringValue=matches.count?(chinese?@"↑ ↓ 选择    ↩ 执行    Esc 取消":@"↑ ↓ Select    ↩ Run    Esc Cancel"):(chinese?@"没有匹配的可用命令":@"No available commands match");
    if (matches.count) {
        [list selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [list scrollRowToVisible:0];
    }
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)text doCommandBySelector:(SEL)sel {
    if (text.hasMarkedText) return NO;
    if (sel==@selector(insertNewline:)) { [self runCommand:nil]; return YES; }
    if (sel==@selector(cancelOperation:)) { [self cancelOperation:nil]; return YES; }
    if (sel!=@selector(moveDown:) && sel!=@selector(moveUp:)) return NO;
    NSInteger i=list.selectedRow+(sel==@selector(moveDown:)?1:-1);
    if (i>=0 && i<(NSInteger)matches.count) {
        [list selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
        [list scrollRowToVisible:i];
    }
    return YES;
}
- (NSInteger)choose:(NSArray *)items chinese:(BOOL)zh {
    commands=[items retain];
    chinese=zh;
    self.title=zh?@"常用命令":@"Quick Commands";
    self.releasedWhenClosed=NO;
    query=[[[NSSearchField alloc] initWithFrame:NSMakeRect(16,359,528,28)] autorelease];
    query.identifier=@"commands-query";
    query.placeholderString=zh?@"搜索可用命令，例如「段落」「目录」「PDF」":@"Search available commands, e.g. paragraph, contents, PDF";
    query.delegate=self;
    [self.contentView addSubview:query];
    NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(16,54,528,295)] autorelease];
    scroll.hasVerticalScroller=YES;
    list=[[[NSTableView alloc] initWithFrame:scroll.bounds] autorelease];
    list.identifier=@"commands-list";
    list.headerView=nil;
    list.rowHeight=26;
    list.usesAlternatingRowBackgroundColors=YES;
    for (NSString *key in @[@"group",@"title",@"shortcut"]) {
        NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:key] autorelease];
        column.width=[key isEqual:@"title"]?297:96;
        [list addTableColumn:column];
    }
    list.dataSource=self;
    list.delegate=self;
    list.target=self;
    list.doubleAction=@selector(runCommand:);
    scroll.documentView=list;
    [self.contentView addSubview:scroll];
    hint=[NSTextField labelWithString:@""];
    hint.frame=NSMakeRect(18,16,300,22);
    hint.textColor=NSColor.secondaryLabelColor;
    [self.contentView addSubview:hint];
    NSButton *cancel=[NSButton buttonWithTitle:zh?@"取消":@"Cancel" target:self action:@selector(cancelOperation:)];
    cancel.frame=NSMakeRect(332,10,104,32);
    cancel.keyEquivalent=@"\033";
    [self.contentView addSubview:cancel];
    execute=[NSButton buttonWithTitle:zh?@"执行":@"Run" target:self action:@selector(runCommand:)];
    execute.identifier=@"commands-run";
    execute.frame=NSMakeRect(440,10,104,32);
    execute.keyEquivalent=@"\r";
    [self.contentView addSubview:execute];
    [self controlTextDidChange:nil];
    self.initialFirstResponder=query;
    [self center];
    NSInteger code=[NSApp runModalForWindow:self];
    list.dataSource=nil;
    list.delegate=nil;
    query.delegate=nil;
    [self orderOut:nil];
    return code-1;
}
- (void)dealloc {
    [commands release];
    [matches release];
    [super dealloc];
}
@end

static int vmd_pick_command(const char *json,bool zh) {
    NSArray *items=[NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    VMDCommandPanel *panel=[[VMDCommandPanel alloc] initWithContentRect:NSMakeRect(0,0,560,406) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSInteger result=[panel choose:items chinese:zh];
    [panel release];
    return (int)result;
}

static double vmd_context_coordinate(void *raw,bool vertical) {
    NSEvent *event=raw;
    NSView *content=event.window.contentView;
    NSPoint p=[content convertPoint:event.locationInWindow fromView:nil];
    return vertical?(content.isFlipped?p.y:NSHeight(content.bounds)-p.y):p.x;
}
