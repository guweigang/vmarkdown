#pragma once
#import <AppKit/AppKit.h>

static NSString *vmdRTFContent(NSData *data) {
    if (!data.length || data.length>1024*1024) return nil;
    NSAttributedString *rtf = [[[NSAttributedString alloc] initWithRTF:data documentAttributes:NULL] autorelease];
    if (!rtf.length || rtf.length>1024*1024) return nil;
    NSMutableString *result = [NSMutableString stringWithString:@"<p>"];
    [rtf enumerateAttributesInRange:NSMakeRange(0,rtf.length) options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
        NSString *text = [rtf.string substringWithRange:range];
        text = [[[text stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"]
            stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"] stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
        NSFont *font = attrs[NSFontAttributeName];
        NSFontTraitMask traits = font ? [NSFontManager.sharedFontManager traitsOfFont:font] : 0;
        NSArray *lines = [text componentsSeparatedByString:@"\n"];
        for (NSUInteger i=0;i<lines.count;i++) {
            if (i) [result appendString:@"</p><p>"];
            NSString *line = lines[i];
            if (!line.length) continue;
            if (traits & NSBoldFontMask) line = [NSString stringWithFormat:@"<b>%@</b>",line];
            if (traits & NSItalicFontMask) line = [NSString stringWithFormat:@"<i>%@</i>",line];
            if ([attrs[NSStrikethroughStyleAttributeName] intValue]) line = [NSString stringWithFormat:@"<s>%@</s>",line];
            [result appendString:line];
        }
    }];
    [result appendString:@"</p>"];
    return result;
}

static const char *vmd_paste_content(bool rtf) {
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    NSString *html = rtf ? vmdRTFContent([board dataForType:NSPasteboardTypeRTF]) : [board stringForType:NSPasteboardTypeHTML];
    if (!html.length || html.length>1024*1024) return NULL;
    NSRange start = [html rangeOfString:@"<!--StartFragment-->"];
    NSRange end = [html rangeOfString:@"<!--EndFragment-->"];
    if (start.location!=NSNotFound && end.location!=NSNotFound && end.location>NSMaxRange(start))
        html = [html substringWithRange:NSMakeRange(NSMaxRange(start),end.location-NSMaxRange(start))];
    return html.UTF8String;
}

static bool vmd_plain_paste(void) {
    NSResponder *responder = NSApp.keyWindow.firstResponder;
    if (![responder isKindOfClass:NSTextView.class] || [(NSTextView *)responder hasMarkedText]) return false;
    [(NSTextView *)responder pasteAsPlainText:nil];
    return true;
}
