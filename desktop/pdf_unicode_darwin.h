#pragma once
#import "pdf_runs_darwin.h"
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>

// Quartz may reverse-map a PingFang glyph to a radical, or omit contextual
// punctuation. Capture the actual source character before drawing each line.
static void vmdRecordGlyphs(NSMutableDictionary *fonts, CTLineRef line, NSString *text) {
    if (!fonts) return; // navigator bitmaps
    for (id item in (NSArray *)CTLineGetGlyphRuns(line)) {
        CTRunRef run = (CTRunRef)item;
        CTFontRef font = (CTFontRef)[(NSDictionary *)CTRunGetAttributes(run) objectForKey:(id)kCTFontAttributeName];
        if (!font) continue;
        NSString *name = [(NSString *)CTFontCopyPostScriptName(font) autorelease];
        if (![name containsString:@"PingFang"]) continue;
        NSMutableDictionary *map = fonts[name];
        if (!map) fonts[name] = map = [NSMutableDictionary dictionary];
        CFIndex n = CTRunGetGlyphCount(run);
        CFRange range = CTRunGetStringRange(run);
        if (range.length != n || CTRunGetStatus(run) & (kCTRunStatusRightToLeft | kCTRunStatusNonMonotonic)) continue;
        for (CFIndex i=0; i<n; ++i) {
            CGGlyph glyph;
            CFIndex index;
            CTRunGetGlyphs(run,CFRangeMake(i,1),&glyph);
            CTRunGetStringIndices(run,CFRangeMake(i,1),&index);
            if (!glyph || index != range.location+i || (NSUInteger)index >= text.length) continue;
            unichar ch = [text characterAtIndex:index];
            if (ch >= 0xd800 && ch <= 0xdfff) continue;
            NSNumber *old = map[@(glyph)];
            if (!old) map[@(glyph)] = @(ch);
            else if (old.unsignedShortValue != ch) map[@(glyph)] = @0;
        }
    }
}

// Only handle the simple, sequential /gid... subsets emitted by our Quartz
// writer. Never guess a missing or ambiguous mapping or touch imported PDFs.
static NSString *vmdGlyphCMap(NSString *differences, NSDictionary *glyphs) {
    NSScanner *s = [NSScanner scannerWithString:differences];
    NSInteger code;
    if (![s scanInteger:&code] || code < 0) return nil;
    NSMutableArray *pairs = [NSMutableArray array];
    while (!s.atEnd) {
        NSInteger gid;
        if (code>255 || ![s scanString:@"/gid" intoString:nil] || ![s scanInteger:&gid]) return nil;
        int ch = [glyphs[@(gid)] intValue];
        if (!ch) return nil;
        [pairs addObject:[NSString stringWithFormat:@"<%02x> <%04x>\n",(int)code++,ch]];
    }
    if (!pairs.count) return nil;
    NSMutableString *map = [NSMutableString stringWithString:
        @"/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n"
        @"/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n"
        @"/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n"
        @"1 begincodespacerange\n<00> <FF>\nendcodespacerange\n"];
    for (NSUInteger i=0;i<pairs.count;i+=100) {
        NSUInteger count = MIN(100,pairs.count-i);
        [map appendFormat:@"%lu beginbfchar\n",(unsigned long)count];
        for (NSUInteger j=0;j<count;j++) [map appendString:pairs[i+j]];
        [map appendString:@"endbfchar\n"];
    }
    [map appendString:@"endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n"];
    return map;
}

// Rebuild the single classic xref emitted by Quartz. Keep original object
// numbers and copy untouched objects byte for byte. Never parse imported PDFs.
static void vmdUpdateUnicode(NSMutableData *data, NSDictionary *fonts) {
    if (data.length < 64) return;
    NSData *marker = [@"startxref\n" dataUsingEncoding:NSASCIIStringEncoding];
    NSRange pos = [data rangeOfData:marker options:NSDataSearchBackwards range:NSMakeRange(data.length-64,64)];
    if (pos.location == NSNotFound) return;
    const char *bytes = data.bytes;
    long offset = 0, count = 0;
    int header = 0;
    if (sscanf(bytes+NSMaxRange(pos),"%ld",&offset)!=1 || offset<=0 || offset>=pos.location) return;
    if (sscanf(bytes+offset,"xref\n0 %ld%n",&count,&header)!=1 || count<=0 || !header) return;
    NSUInteger base = offset+header+1;
    if (base>=pos.location || count>(pos.location-base)/20 ||
        memcmp(bytes+base+count*20,"trailer",7)) return;
    NSMutableDictionary *locations=[NSMutableDictionary dictionary];
    NSMutableDictionary *numbers=[NSMutableDictionary dictionary];
    NSMutableDictionary *changes=[NSMutableDictionary dictionary];
    NSMutableDictionary *pages=[NSMutableDictionary dictionary];
    NSMutableSet *mapped=[NSMutableSet set];
    NSMutableData *xref=[NSMutableData dataWithData:[data subdataWithRange:NSMakeRange(offset,NSMaxRange(pos)-offset)]];
    // Quartz reserves ids for unused fonts as in-use entries at byte zero.
    // Put those slots on the free list rooted at object zero.
    long freeHead=0;
    for (long i=count-1;i>=0;i--) {
        const char *row=bytes+base+i*20;
        long start=0;
        if (sscanf(row,"%10ld",&start)!=1 || start<0 || start>=offset) return;
        if (!start) {
            NSString *entry=[NSString stringWithFormat:@"%010ld %05d f \n",freeHead,i?0:65535];
            [xref replaceBytesInRange:NSMakeRange(base-offset+i*20,20) withBytes:entry.UTF8String];
            freeHead=i;
            continue;
        }
        if (row[17]!='n' || numbers[@(start)]) return;
        NSString *prefix=[NSString stringWithFormat:@"%ld 0 obj",i];
        if (prefix.length>offset-start || memcmp(bytes+start,prefix.UTF8String,prefix.length)) return;
        locations[@(i)]=@(start);
        numbers[@(start)]=@(i);
    }
    if (!numbers.count) return;
    NSRegularExpression *pagePattern=[NSRegularExpression regularExpressionWithPattern:
        @"^\\d+ 0 obj\\s*<< /Type /Page /Parent \\d+ 0 R /Resources (\\d+) 0 R /Contents (\\d+) 0 R"
        options:0 error:NULL];
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:
        @"^\\d+ 0 obj\\s*<<\\s*/Type /Font /Subtype /Type1 /BaseFont /[A-Z]{6}\\+([^\\s]+)\\s+"
        @"/FontDescriptor\\s+\\d+ 0 R\\s*/Encoding << /Type /Encoding /Differences \\[([^\\]]+)\\] >> /ToUnicode\\s+(\\d+) 0 R"
        options:0 error:nil];
    for (long i=1;i<count;i++) {
        long start = 0;
        if (sscanf(bytes+base+i*20,"%10ld",&start)!=1 || start<=0 || start>=offset) continue;
        NSUInteger len = MIN(8192,offset-start);
        if (memmem(bytes+start,MIN(80,len),"/Type /Page ",12)) {
            NSString *page=[[[NSString alloc] initWithBytes:bytes+start length:MIN(256,len) encoding:NSISOLatin1StringEncoding] autorelease];
            NSTextCheckingResult *match=[pagePattern firstMatchInString:page options:0 range:NSMakeRange(0,page.length)];
            if (match) pages[@([[page substringWithRange:[match rangeAtIndex:2]] integerValue])]=@([[page substringWithRange:[match rangeAtIndex:1]] integerValue]);
        }
        if (!memmem(bytes+start,MIN(96,len),"/Subtype /Type1 ",16)) continue;
        NSString *obj = [[[NSString alloc] initWithBytes:bytes+start length:len encoding:NSISOLatin1StringEncoding] autorelease];
        NSTextCheckingResult *m = [pattern firstMatchInString:obj options:0 range:NSMakeRange(0,obj.length)];
        if (!m) continue;
        NSDictionary *glyphs = fonts[[obj substringWithRange:[m rangeAtIndex:1]]];
        if (!glyphs) continue;
        NSString *map = vmdGlyphCMap([obj substringWithRange:[m rangeAtIndex:2]],glyphs);
        NSInteger ref = [[obj substringWithRange:[m rangeAtIndex:3]] integerValue];
        if (!map || ref<=0 || ref>=count) continue;
        long original=0;
        if (sscanf(bytes+base+ref*20,"%10ld",&original)!=1 || original<=0 || original>=offset) continue;
        NSString *prefix = [NSString stringWithFormat:@"%ld 0 obj\n<< /Length ",(long)ref];
        if (prefix.length>offset-original || memcmp(bytes+original,prefix.UTF8String,prefix.length)) continue;
        NSString *stream = [NSString stringWithFormat:@"%@%lu >>\nstream\n%@endstream\nendobj\n",prefix,(unsigned long)map.length,map];
        changes[@(ref)]=[stream dataUsingEncoding:NSASCIIStringEncoding];
        [mapped addObject:@(i)];
    }
    NSArray *order=[numbers.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableData *out=[NSMutableData dataWithBytes:bytes length:[order.firstObject unsignedIntegerValue]];
    NSRegularExpression *resource=[NSRegularExpression regularExpressionWithPattern:@"(/Ty[0-9]+)\\s+(\\d+) 0 R" options:0 error:NULL];
    for (NSUInteger j=0;j<order.count;j++) {
        @autoreleasepool {
            NSNumber *number=numbers[order[j]];
            NSUInteger start=[order[j] unsignedIntegerValue];
            NSUInteger end=j+1<order.count?[order[j+1] unsignedIntegerValue]:offset;
            NSString *address=[NSString stringWithFormat:@"%010lu",(unsigned long)out.length];
            if (address.length!=10) return;
            [xref replaceBytesInRange:NSMakeRange(base-offset+number.longValue*20,10) withBytes:address.UTF8String];
            NSData *replacement=changes[number];
            NSNumber *res=locations[pages[number] ?: @0];
            if (res && mapped.count) {
                NSUInteger r=res.unsignedIntegerValue;
                NSString *dict=[[[NSString alloc] initWithBytes:bytes+r length:MIN(8192,offset-r) encoding:NSISOLatin1StringEncoding] autorelease];
                NSRange stop=[dict rangeOfString:@"endobj"];
                if (stop.location!=NSNotFound) {
                    NSMutableSet *names=[NSMutableSet set];
                    for (NSTextCheckingResult *m in [resource matchesInString:dict options:0 range:NSMakeRange(0,stop.location)]) {
                        if ([mapped containsObject:@([[dict substringWithRange:[m rangeAtIndex:2]] integerValue])])
                            [names addObject:[dict substringWithRange:[m rangeAtIndex:1]]];
                    }
                    replacement=vmdPageStream([data subdataWithRange:NSMakeRange(start,end-start)],number.longValue,names);
                }
            }
            if (replacement) [out appendData:replacement];
            else [out appendBytes:bytes+start length:end-start];
        }
    }
    NSString *end=[NSString stringWithFormat:@"%lu\n%%%%EOF\n",(unsigned long)out.length];
    [out appendData:xref];
    [out appendData:[end dataUsingEncoding:NSASCIIStringEncoding]];
    [data setData:out];
}
