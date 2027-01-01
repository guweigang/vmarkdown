#pragma once
#import <AppKit/AppKit.h>

// The share service only receives pixels. Do not load URLs or evaluate plugin output.
static char *mdx_component_png(const char *json, double width, double height) {
    @autoreleasepool {
        if (!(width>0 && height>0 && width<=1600 && height<=1600)) return NULL;
        NSArray *marks=[NSJSONSerialization JSONObjectWithData:[@(json) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if(!marks.count) return NULL;
        NSBitmapImageRep *rep=[[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:ceil(width*2) pixelsHigh:ceil(height*2) bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0] autorelease];
        NSGraphicsContext *context=[NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        if(!context)return NULL;
        [NSGraphicsContext saveGraphicsState];
        CGContextRef ctx=context.CGContext;
        CGContextTranslateCTM(ctx,0,rep.pixelsHigh);
        CGContextScaleCTM(ctx,2,-2);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES]];
        [NSColor.whiteColor setFill];NSRectFill(NSMakeRect(0,0,width,ceil(height)));
        for(NSDictionary *m in marks) {
            unsigned col=[m[@"color"] unsignedIntValue];
            NSColor *ink=[NSColor colorWithSRGBRed:((col>>16)&255)/255. green:((col>>8)&255)/255. blue:(col&255)/255. alpha:1];
            NSRect r=NSMakeRect([m[@"x"] doubleValue],[m[@"y"] doubleValue],[m[@"w"] doubleValue],[m[@"h"] doubleValue]);
            NSString *s=m[@"text"];
            if([m[@"size"] doubleValue]<0) {
                [[NSImage imageNamed:s] drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
                continue;
            }
            if(!s.length) { [ink setFill];NSRectFill(r);continue; }
            NSFont *font=[NSFont systemFontOfSize:[m[@"size"] doubleValue] weight:[m[@"bold"] boolValue]?NSFontWeightBold:NSFontWeightRegular];
            NSDictionary *attrs=@{NSForegroundColorAttributeName:ink,NSFontAttributeName:font};
            [s drawAtPoint:NSMakePoint(r.origin.x,NSMidY(r)-[s sizeWithAttributes:attrs].height/2) withAttributes:attrs];
        }
        [NSGraphicsContext restoreGraphicsState];
        NSData *data=[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        return data?strdup([data base64EncodedStringWithOptions:0].UTF8String):NULL;
    }
}
