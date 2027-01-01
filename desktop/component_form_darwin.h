#pragma once
#import <Cocoa/Cocoa.h>

@interface MDXBindingPicker : NSPopUpButton
@property(nonatomic,copy) NSDictionary *values;
@property(nonatomic,assign) NSTextField *editor;
-(void)changed:(id)sender;
@end
@implementation MDXBindingPicker
-(void)changed:(id)sender {
    self.editor.stringValue=self.values[self.titleOfSelectedItem] ?: @"";
}
-(void)dealloc { self.values=nil; [super dealloc]; }
@end

static const char *mdx_binding_form(const char *raw, bool zh, const char *capture) {
    NSDictionary *form=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSArray *refs=form[@"refs"];
    NSDictionary *vars=form[@"vars"];
    if(!refs.count || refs.count>16) return NULL;
    NSAlert *alert=[[[NSAlert alloc] init] autorelease];
    alert.messageText=zh?@"数据绑定":@"Data bindings";
    alert.informativeText=zh?@"更换引用只影响当前看板。修改变量值会更新文稿中所有使用它的看板。":@"References apply to this dashboard. Variable values are shared across this document.";
    [alert addButtonWithTitle:zh?@"应用":@"Apply"];
    [alert addButtonWithTitle:zh?@"取消":@"Cancel"].keyEquivalent=@"\033";
    CGFloat height=refs.count*40+8;
    NSView *panel=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,352,height)] autorelease];
    NSMutableArray *pickers=[NSMutableArray array];
    for(NSUInteger i=0;i<refs.count;i++){
        NSString *ref=refs[i], *key=[ref componentsSeparatedByString:@" "].lastObject;
        BOOL variable=[ref hasPrefix:@"@var "],cell=[ref hasPrefix:@"@cell "];
        CGFloat y=height-36-i*40;
        NSTextField *label=[NSTextField labelWithString:variable?(zh?@"变量":@"Variable"):cell?(zh?@"单元格":@"Cell"):(zh?@"表格":@"Table")];
        label.frame=NSMakeRect(0,y+4,76,20);
        [panel addSubview:label];
        MDXBindingPicker *picker=[[[MDXBindingPicker alloc] initWithFrame:NSMakeRect(78,y,variable||cell?147:274,28) pullsDown:NO] autorelease];
        [picker addItemsWithTitles:variable?[vars.allKeys sortedArrayUsingSelector:@selector(compare:)]:form[@"tables"]];
        [picker selectItemWithTitle:[key componentsSeparatedByString:@"."].firstObject];
        [panel addSubview:picker];
        [pickers addObject:picker];
        if(variable||cell){
            NSTextField *field=[NSTextField textFieldWithString:variable?vars[key]:[key componentsSeparatedByString:@"."].lastObject];
            field.frame=NSMakeRect(234,y+2,116,24);
            field.accessibilityLabel=variable?(zh?@"变量值":@"Value"):(zh?@"地址":@"Address");
            [panel addSubview:field];
            picker.editor=field;
            if(variable){
                picker.values=vars;
                picker.target=picker;
                picker.action=@selector(changed:);
            }
        }
    }
    if(height>320){
        NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,370,320)] autorelease];
        scroll.hasVerticalScroller=YES;
        scroll.documentView=panel;
        [panel scrollPoint:NSMakePoint(0,height-320)];
        alert.accessoryView=scroll;
    } else alert.accessoryView=panel;
    #ifdef MDX_TEST_BINDING_FORM
    if(capture && *capture){
        [alert layout];
        NSView *view=alert.window.contentView;
        [view layoutSubtreeIfNeeded];
        [view displayIfNeeded];
        NSBitmapImageRep *bitmap=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
        [view.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext *ctx=[NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
        [NSGraphicsContext setCurrentContext:ctx];
        [[NSColor windowBackgroundColor] setFill];
        NSRectFill(view.bounds);
        [view displayRectIgnoringOpacity:view.bounds inContext:ctx];
        [NSGraphicsContext restoreGraphicsState];
        }];
        [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(capture) atomically:YES];
        if(pickers.count!=2)return NULL;
        [pickers[0] selectItemWithTitle:@"rush"];
        ((MDXBindingPicker*)pickers[1]).editor.stringValue=@"1700";
    } else
#endif
    if([alert runModal]!=NSAlertFirstButtonReturn) return NULL;
    NSMutableArray *selected=[NSMutableArray array];
    NSMutableDictionary *values=[NSMutableDictionary dictionary];
    for(NSUInteger i=0;i<refs.count;i++){
        MDXBindingPicker *p=pickers[i];
        NSString *key=p.titleOfSelectedItem, *kind=[refs[i] componentsSeparatedByString:@" "].firstObject;
        if(!key) return NULL;
        if([kind isEqual:@"@var"]) values[key]=p.editor.stringValue;
        if([kind isEqual:@"@cell"]) key=[key stringByAppendingFormat:@".%@",p.editor.stringValue.uppercaseString];
        [selected addObject:[NSString stringWithFormat:@"%@ %@",kind,key]];
    }
    NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"refs":selected,@"vars":values} options:0 error:nil];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}
