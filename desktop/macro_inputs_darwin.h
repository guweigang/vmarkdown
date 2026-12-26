#pragma once
#import <AppKit/AppKit.h>

// Keep responses in the modal invocation only. The script receives JSON data.
static const char *vmd_prompt_inputs(const char *name, const char *schema, bool zh) {
    NSArray *fields = [NSJSONSerialization JSONObjectWithData:[@(schema) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (!fields.count || fields.count > 4) return NULL;
    NSAlert *dialog = [[[NSAlert alloc] init] autorelease];
    dialog.messageText = [NSString stringWithFormat:zh ? @"运行宏「%@」" : @"Run “%@”",@(name)];
    dialog.informativeText = zh ? @"本次运行使用以下内容。请勿输入密码或密钥。" :
        @"Values are for this run. Do not enter passwords or keys.";
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0,0,364,fields.count*62)] autorelease];
    NSMutableArray *inputs = [NSMutableArray array];
    for (NSUInteger i=0; i<fields.count; i++) {
        CGFloat y = (fields.count-i-1)*62;
        NSTextField *label = [NSTextField labelWithString:fields[i][@"first"]];
        label.frame = NSMakeRect(0,y+33,364,20);
        [view addSubview:label];
        NSTextField *field = [NSTextField textFieldWithString:fields[i][@"second"] ?: @""];
        field.frame = NSMakeRect(0,y+4,364,26);
        field.placeholderString = zh ? @"必填" : @"Required";
        field.identifier = [NSString stringWithFormat:@"macro-input-%lu",(unsigned long)i];
        field.accessibilityLabel = label.stringValue;
        [view addSubview:field];
        [inputs addObject:field];
    }
    dialog.accessoryView = view;
    [dialog addButtonWithTitle:zh ? @"运行" : @"Run"];
    [dialog addButtonWithTitle:zh ? @"取消" : @"Cancel"];
    dialog.window.initialFirstResponder = inputs.firstObject;
    while ([dialog runModal] == NSAlertFirstButtonReturn) {
        NSMutableDictionary *answers = [NSMutableDictionary dictionary];
        for (NSUInteger i=0; i<fields.count; i++) {
            NSTextField *field = inputs[i];
            NSString *value = field.stringValue;
            if (![value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length ||
                [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 1024) {
                dialog.informativeText = zh ? @"每项都必须填写，最多 1024 字节。请勿输入密码。" :
                    @"Each field requires 1–1024 bytes. Do not enter passwords.";
                dialog.window.initialFirstResponder = field;
                break;
            }
            answers[fields[i][@"first"]] = value;
        }
        if (answers.count != fields.count) continue;
        NSData *data = [NSJSONSerialization dataWithJSONObject:answers options:0 error:nil];
        return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease].UTF8String;
    }
    return NULL;
}
