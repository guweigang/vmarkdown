#pragma once
#import <AppKit/AppKit.h>
#import <zlib.h>

// Read a single UTF-16BE ActualText character. Quartz octal-escapes
// control bytes in PDF literals, including the low byte of U+FF0C.
static BOOL vmdTrailingPunctuation(NSString *block) {
    NSRange bom=[block rangeOfString:@"(\u00fe\u00ff"];
    if (bom.location==NSNotFound) return NO;
    NSUInteger pos=NSMaxRange(bom);
    int code=0;
    for (int i=0;i<2;i++) {
        if (pos>=block.length) return NO;
        int byte=[block characterAtIndex:pos++];
        if (byte=='\\') {
            byte=0;
            for (int k=0;k<3;k++) {
                if (pos>=block.length) return NO;
                int digit=[block characterAtIndex:pos++]-'0';
                if (digit<0 || digit>7) return NO;
                byte=byte*8+digit;
            }
        }
        code=code*256+byte;
    }
    return pos<block.length && [block characterAtIndex:pos]==')' &&
        [@"，。、！？；：" rangeOfString:[NSString stringWithFormat:@"%C",(unichar)code]].location!=NSNotFound;
}

// Quartz splits a single CTLine into independent BT/ET blocks for alternate
// glyphs. Only join its horizontal, single-font, same-origin literal runs.
// Require a complete ToUnicode replacement before removing ActualText spans.
static NSString *vmdJoinRuns(NSString *src, NSSet *fonts) {
    if (!fonts.count || ![src containsString:@"/ActualText"]) return nil;
    static NSRegularExpression *runs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        runs = [[NSRegularExpression alloc] initWithPattern:
            @"(?:/Span\\s*<<\\s*/ActualText\\s*\\((?:\\\\.|[^\\\\)])*\\)\\s*>>\\s*BDC\\s*)?"
            @"q\\s+([0-9.]+\\s+0\\s+0\\s+1\\s+[0-9.]+\\s+[0-9.]+)\\s+cm\\s+BT\\s+"
            @"((?:[.0-9-]+\\s+Tc\\s+)?)([0-9.]+)\\s+0\\s+0\\s+([0-9.]+)\\s+([0-9.]+)\\s+0\\s+Tm\\s+"
            @"(/Ty[0-9]+)\\s+1\\s+Tf\\s+(\\((?:\\\\.|[^\\\\()])*\\))\\s+Tj\\s+ET\\s+Q(?:\\s+EMC)?"
            options:NSRegularExpressionDotMatchesLineSeparators error:NULL];
    });
    NSArray *matches = [runs matchesInString:src options:0 range:NSMakeRange(0,src.length)];
    NSString *(^part)(NSUInteger,NSUInteger) = ^NSString *(NSUInteger i, NSUInteger group) {
        return [src substringWithRange:[matches[i] rangeAtIndex:group]];
    };
    NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSMutableString *out = [NSMutableString string];
    NSUInteger last = 0;
    for (NSUInteger i=0; i<matches.count;) {
        NSUInteger start=i++;
        NSString *font=part(start,6);
        if (![fonts containsObject:font]) continue;
        NSString *origin=[[part(start,1) componentsSeparatedByCharactersInSet:ws] componentsJoinedByString:@" "];
        while (i<matches.count) {
            NSUInteger end=NSMaxRange([matches[i-1] range]);
            NSRange gap=NSMakeRange(end,[matches[i] range].location-end);
            if ([[src substringWithRange:gap] stringByTrimmingCharactersInSet:ws].length ||
                ![font isEqual:part(i,6)] || ![part(start,3) isEqual:part(i,3)] ||
                ![part(start,4) isEqual:part(i,4)] || part(i,5).doubleValue<=part(i-1,5).doubleValue ||
                ![origin isEqual:[[part(i,1) componentsSeparatedByCharactersInSet:ws] componentsJoinedByString:@" "]]) break;
            i++;
        }
        if (i-start<2) continue;
        BOOL tagged=NO, valid=YES;
        for (NSUInteger j=start;j<i;j++) {
            NSString *block=part(j,0);
            BOOL span=[block hasPrefix:@"/Span"];
            tagged |= span;
            if (span != [block hasSuffix:@"EMC"]) valid=NO;
        }
        if (!valid || !tagged) continue;
        [out appendString:[src substringWithRange:NSMakeRange(last,[matches[start] range].location-last)]];
        [out appendFormat:@"q %@ cm BT %@ 1 Tf ",origin,font];
        for (NSUInteger j=start;j<i;j++) {
            // PDF.js infers word breaks above 0.102 text units. Inside a
            // split Chinese line allow up to a half-em punctuation bearing.
            // Reciprocal Tz and Tm factors leave glyph positions unchanged.
            // Restore normal tracking at the boundary with the next cell.
            BOOL internal=j+1<i;
            if (!internal && [part(j-1,0) hasPrefix:@"/Span"]) {
                internal=vmdTrailingPunctuation(part(j-1,0));
            }
            NSString *tc=part(j,2);
            [out appendFormat:@"%@%@ Tz %.12g 0 0 %@ %@ 0 Tm %@ Tj ",
                tc.length?tc:@"0 Tc ",internal?@"12.5":@"100",
                part(j,3).doubleValue*(internal?8:1),part(j,4),part(j,5),part(j,7)];
        }
        [out appendString:@"ET Q"];
        last=NSMaxRange([matches[i-1] range]);
    }
    if (!last) return nil;
    [out appendString:[src substringFromIndex:last]];
    return out;
}

// Only consume page content streams from our own classic Quartz writer.
// Skip unsupported streams, large pages, or incomplete decompression.
static NSData *vmdPageStream(NSData *obj, long number, NSSet *fonts) {
    if (!fonts.count || obj.length<64) return nil;
    const unsigned char *bytes=obj.bytes;
    int start=0;
    long size=0,ref=0;
    if (sscanf((const char *)bytes,"%ld 0 obj\n<< /Length %ld /Filter /FlateDecode >>\nstream%n",&ref,&size,&start)!=2 ||
        ref!=number || !start || start>=obj.length || bytes[start]!='\n' || size<=0 || size>obj.length-start-1) return nil;
    NSMutableData *raw=[NSMutableData dataWithLength:MAX(4096,MIN(size*4,8388608))];
    uLongf length;
    for (;;) {
        length=raw.length;
        int status=uncompress(raw.mutableBytes,&length,bytes+start+1,size);
        if (status==Z_OK) break;
        if (status!=Z_BUF_ERROR || raw.length>=8388608) return nil;
        raw.length*=2;
    }
    NSString *src=[[[NSString alloc] initWithBytes:raw.bytes length:length encoding:NSISOLatin1StringEncoding] autorelease];
    NSData *updated=[vmdJoinRuns(src,fonts) dataUsingEncoding:NSISOLatin1StringEncoding];
    if (!updated) return nil;
    uLongf bound=compressBound(updated.length);
    NSMutableData *packed=[NSMutableData dataWithLength:bound];
    if (compress(packed.mutableBytes,&bound,updated.bytes,updated.length)!=Z_OK) return nil;
    packed.length=bound;
    NSString *head=[NSString stringWithFormat:@"%ld 0 obj\n<< /Length %lu /Filter /FlateDecode >>\nstream\n",number,bound];
    NSMutableData *result=[NSMutableData dataWithData:[head dataUsingEncoding:NSASCIIStringEncoding]];
    [result appendData:packed];
    [result appendData:[@"\nendstream\nendobj\n" dataUsingEncoding:NSASCIIStringEncoding]];
    return result;
}
