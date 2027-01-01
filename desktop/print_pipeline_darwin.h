#pragma once
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <PDFKit/PDFKit.h>
#import "pdf_unicode_darwin.h"

typedef int (*VMDPageChange)(void *,int,int,const char *,int);
typedef struct {
    NSUInteger page, start, end;
    NSRect rect;
    CGFloat size;
    int flags;
} VMDPageRun;

@interface VMDPageMap : NSObject {
@public
    NSMutableData *runs, *breaks;
    NSString *text, *pad;
    NSUInteger initial;
    CGFloat top, bottom, left, right, width, height;
}
@end
@implementation VMDPageMap
- (void)dealloc {
    [runs release]; [breaks release]; [text release]; [pad release];
    [super dealloc];
}
@end

typedef bool (*VMDPaperLayout)(void *,void *,double,double);

@interface VMDPaperWriter : NSObject {
@public
    VMDPageMap *map;
    CGContextRef pdf;
    CGFloat width, height, left, right, top, bottom;
    NSInteger startNumber, numbering;
    BOOL skipFirst, chinese;
    NSString *heading, *footer, *filename, *pageLabel;
    NSMutableArray *bookmarks, *links;
    NSMutableDictionary *pictures, *glyphs;
}
- (void)begin:(int)index total:(int)total clip:(double)clip;
@end

static void vmd_page_model(void *ptr,const char *text,int caret,const char *pad) {
    VMDPaperWriter *writer = ptr;
    VMDPageMap *m = writer->map = [[VMDPageMap alloc] init];
    m->text = [(text ? @(text) : @"") copy];
    m->pad = [(pad ? @(pad) : @"") copy];
    m->initial = MIN(caret,m->text.length);
    m->runs = [[NSMutableData alloc] init];
    m->breaks = [[NSMutableData alloc] init];
    m->left = writer->left; m->right = writer->right;
    m->top = writer->top; m->bottom = writer->bottom;
    m->width = writer->width; m->height = writer->height;
}
static void vmd_page_run(void *ptr,int page,int start,int end,double x,double y,double w,double h,double size,int flags) {
    VMDPageMap *m = ((VMDPaperWriter *)ptr)->map;
    if (start<0 || end<=start || end>m->text.length) return;
    VMDPageRun run = {page,start,end,NSMakeRect(m->left+x,m->height-m->top-y-h,MAX(1,w),h),size,flags};
    [m->runs appendBytes:&run length:sizeof run];
}
static void vmd_page_boundary(void *ptr,int page,int start,double y) {
    VMDPageMap *m = ((VMDPaperWriter *)ptr)->map;
    VMDPageRun run = {page,start,start+1,NSMakeRect(m->left,MAX(m->bottom-12,m->height-m->top-y-12),m->width-m->left-m->right,12),10,0};
    [m->breaks appendBytes:&run length:sizeof run];
}

static NSArray *vmdFamilies(void) {
    static NSArray *names;
    if (!names) names = [[NSFontManager.sharedFontManager.availableFontFamilies sortedArrayUsingSelector:@selector(localizedStandardCompare:)] copy];
    return names;
}
static const char *vmd_families(void) {
    return [[vmdFamilies() componentsJoinedByString:@"\n"] UTF8String];
}
static int vmd_family_index(const char *name) {
    if (!name || !*name) return 0;
    NSUInteger i = [vmdFamilies() indexOfObject:@(name)];
    return i == NSNotFound ? 0 : (int)i+1;
}
static NSFont *vmdPaperFont(CGFloat size,int flags) {
    CGFloat weight = (flags&1) ? NSFontWeightBold : NSFontWeightRegular;
    NSFont *font = (flags&2) ? [NSFont monospacedSystemFontOfSize:size weight:weight] :
        [NSFont systemFontOfSize:size weight:weight];
    NSArray *families = vmdFamilies();
    NSUInteger index = flags >> 8;
    if (index && index <= families.count && !(flags&2)) {
        font = [NSFontManager.sharedFontManager fontWithFamily:families[index-1] traits:(flags&1)?NSBoldFontMask:0 weight:(flags&1)?9:5 size:size] ?: font;
    }
    if (flags&4) font = [NSFontManager.sharedFontManager convertFont:font toHaveTrait:NSItalicFontMask] ?: font;
    return font;
}

static NSColor *vmdPaperInk(int color) {
    return [NSColor colorWithSRGBRed:((color>>16)&255)/255.0 green:((color>>8)&255)/255.0 blue:(color&255)/255.0 alpha:1];
}

// All coordinates arrive in points from the top left. Keep text as PDF
// glyphs with a Unicode map rather than rasterising the editor window.
static void vmdPaperText(CGContextRef pdf, NSMutableDictionary *glyphs, NSString *value, CGFloat x, CGFloat baseline,
                         CGFloat available, CGFloat size, int flags, int color, int alignment) {
    if (!value.length || available<=0 || size<=0) return;
    NSFont *font = vmdPaperFont(size,flags);
    NSDictionary *attrs = @{NSFontAttributeName:font, NSForegroundColorAttributeName:vmdPaperInk(color)};
    NSAttributedString *s = [[NSAttributedString alloc] initWithString:value attributes:attrs];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef)s);
    CGFloat natural = CTLineGetTypographicBounds(line,NULL,NULL,NULL);
    CGFloat used = MIN(available,natural);
    if (alignment==1) x += (available-used)/2;
    if (alignment==2) x += available-used;
    CGContextSaveGState(pdf);
    CGContextTranslateCTM(pdf,x,baseline);
    if (natural>available) CGContextScaleCTM(pdf,available/natural,1);
    CGContextSetTextMatrix(pdf,CGAffineTransformIdentity);
    CGContextSetTextPosition(pdf,0,0);
    vmdRecordGlyphs(glyphs,line,value);
    CTLineDraw(line,pdf);
    CGContextSetFillColorWithColor(pdf,vmdPaperInk(color).CGColor);
    if (flags&8) CGContextFillRect(pdf,CGRectMake(0,-size*0.14,natural,0.65));
    if (flags&16) CGContextFillRect(pdf,CGRectMake(0,size*0.3,natural,0.75));
    CGContextRestoreGState(pdf);
    CFRelease(line);
    [s release];
}

@implementation VMDPaperWriter
- (NSString *)expand:(NSString *)text number:(int)index total:(int)total {
    NSString *s = [text stringByReplacingOccurrencesOfString:@"{page}" withString:(pageLabel ?: @(index+startNumber).stringValue)];
    s = [s stringByReplacingOccurrencesOfString:@"{pages}" withString:@(total).stringValue];
    return [s stringByReplacingOccurrencesOfString:@"{title}" withString:filename];
}
- (void)begin:(int)index total:(int)total clip:(double)clip {
    CGPDFContextBeginPage(pdf,NULL);
    CGContextSaveGState(pdf);
    CGFloat bodyWidth = width-left-right;
    if (!skipFirst || index>0) {
        CGFloat footY = (bottom-9)/2+2;
        vmdPaperText(pdf,glyphs,[self expand:heading number:index total:total],left,height-top/2-3,bodyWidth,9,0,0x485469,0);
        NSInteger pageNumbers = [footer containsString:@"{page}"] ? 0 : numbering;
        CGFloat span = pageNumbers==1 ? (bodyWidth-60)/2 : pageNumbers==2 ? bodyWidth-55 : bodyWidth;
        vmdPaperText(pdf,glyphs,[self expand:footer number:index total:total],left,footY,span,9,0,0x485469,0);
        if (pageNumbers) vmdPaperText(pdf,glyphs,(pageLabel ?: @(index+startNumber).stringValue),left,footY,bodyWidth,9,0,0x303b50,(int)numbering);
    }
    CGContextClipToRect(pdf,CGRectMake(left,height-top-clip,bodyWidth,clip));
    CGContextTranslateCTM(pdf,left,height-top);
}
- (void)dealloc {
    [map release];
    [pictures release]; [glyphs release];
    [bookmarks release]; [links release];
    [super dealloc];
}
@end

static const char *vmd_writer_option(void *ptr,int key) {
    VMDPaperWriter *w=ptr;
    return (key==0?w->heading:key==1?w->footer:@(w->startNumber).stringValue).UTF8String ?: "";
}
static void vmd_print_fields(void *ptr,const char *header,const char *footer,const char *label) {
    VMDPaperWriter *w=ptr;
    w->heading=@(header); w->footer=@(footer); w->pageLabel=@(label);
}

static void vmd_bookmark(void *ptr,const char *title,int level,int page,double x,double y) {
    VMDPaperWriter *w=ptr;
    [w->bookmarks addObject:@[@(title),@(level),@(page),@(x),@(y)]];
}
static void vmd_internal_link(void *ptr,const char *name,double x,double y,double width,double height) {
    VMDPaperWriter *w=ptr;
    if (width>0 && height>0) [w->links addObject:@[@(name),@(x),@(y),@(width),@(height)]];
}
static void vmd_pdf_target(void *ptr,const char *name,double x,double y) {
    VMDPaperWriter *w=ptr;
    [w->links addObject:@[@(name),@(x),@(y)]];
}

static void vmd_finish_outline(VMDPaperWriter *w) {
    if (!w->bookmarks.count) return;
    NSMutableDictionary *root=[NSMutableDictionary dictionary];
    NSMutableDictionary *stack[7]={root};
    for (NSArray *entry in w->bookmarks) {
        int depth=MAX(1,MIN(6,[entry[1] intValue]));
        int parent=depth-1;
        while (parent>0 && !stack[parent]) parent--;
        NSMutableDictionary *child=[NSMutableDictionary dictionary];
        child[(NSString *)kCGPDFOutlineTitle]=entry[0];
        child[(NSString *)kCGPDFOutlineDestination]=@([entry[2] intValue]+1);
        CGRect area=CGRectMake(w->left,w->height-w->top-[entry[4] doubleValue]-16,w->width-w->right-w->left,16);
        CFDictionaryRef box=CGRectCreateDictionaryRepresentation(area);
        child[(NSString *)kCGPDFOutlineDestinationRect]=(NSDictionary *)box;
        CFRelease(box);
        NSString *key=(NSString *)kCGPDFOutlineChildren;
        if (!stack[parent][key]) stack[parent][key]=[NSMutableArray array];
        [stack[parent][key] addObject:child];
        stack[depth]=child;
        for (int j=depth+1;j<7;j++) stack[j]=nil;
    }
    CGPDFContextSetOutline(w->pdf,(CFDictionaryRef)root);
}
static void vmd_paper_begin(void *ptr,int index,int count,double clip) {
    [(VMDPaperWriter *)ptr begin:index total:count clip:clip];
}
static void vmd_paper_end(void *ptr) {
    CGContextRef pdf = ((VMDPaperWriter *)ptr)->pdf;
    CGContextRestoreGState(pdf);
    VMDPaperWriter *w=ptr;
    // PDF destinations use untransformed page coordinates.
    for (NSArray *entry in w->links) {
        CGFloat x=w->left+[entry[1] doubleValue], y=w->height-w->top-[entry[2] doubleValue];
        CFStringRef name=(CFStringRef)entry[0];
        if (entry.count==3) CGPDFContextAddDestinationAtPoint(pdf,name,CGPointMake(x,y));
        else CGPDFContextSetDestinationForRect(pdf,name,CGRectMake(x,y-[entry[4] doubleValue],[entry[3] doubleValue],[entry[4] doubleValue]));
    }
    [w->links removeAllObjects];
    CGPDFContextEndPage(pdf);
}
static void *mdx_plot_context(void *ptr) { return ((VMDPaperWriter *)ptr)->pdf; }
static void vmd_paper_draw(void *ptr,int kind,int color,const char *text,double x,double y,
                           double w,double h,double size,int flags) {
    @autoreleasepool {
        VMDPaperWriter *writer = ptr;
        CGContextRef pdf = writer->pdf;
        CGRect frame = CGRectMake(x,-y-h,w,h);
        if (kind==0) {
            vmdPaperText(pdf,writer->glyphs,@(text),x,-y,w,size,flags,color,0);
        } else if (kind==1) {
            CGContextSetFillColorWithColor(pdf,vmdPaperInk(color).CGColor);
            CGContextFillRect(pdf,frame);
        } else if (kind==2) {
            NSString *path = @(text);
            NSImage *image = writer->pictures[path];
            if (!image && path.length) {
                image = [[[NSImage alloc] initWithContentsOfFile:path] autorelease];
                if (image) writer->pictures[path] = image;
            }
            CGImageRef cg = [image CGImageForProposedRect:NULL context:nil hints:nil];
            if (cg) CGContextDrawImage(pdf,frame,cg);
            else {
                CGContextSetFillColorWithColor(pdf,vmdPaperInk(0xf1f3f7).CGColor);
                CGContextFillRect(pdf,frame);
                vmdPaperText(pdf,writer->glyphs,writer->chinese ? @"图片未加载" : @"Image unavailable",x,-y-h/2,w,10,0,0x5b6677,1);
            }
        } else if (kind==3) {
            CGContextSetStrokeColorWithColor(pdf,vmdPaperInk(0x516074).CGColor);
            CGContextStrokeRectWithWidth(pdf,CGRectInset(frame,0.5,0.5),1);
            if (flags) {
                CGContextMoveToPoint(pdf,x+w*0.18,-y-h*0.48);
                CGContextAddLineToPoint(pdf,x+w*0.42,-y-h*0.75);
                CGContextAddLineToPoint(pdf,x+w*0.84,-y-h*0.22);
                CGContextStrokePath(pdf);
            }
        }
    }
}
static NSData *vmdPaperData(VMDPaperWriter *writer,void *snapshot,VMDPaperLayout layout) {
    CGRect box = CGRectMake(0,0,writer->width,writer->height);
    NSMutableData *result = [NSMutableData data];
    CGDataConsumerRef sink = CGDataConsumerCreateWithCFData((CFMutableDataRef)result);
    if (!sink) return nil;
    writer->pdf = CGPDFContextCreate(sink,&box,(CFDictionaryRef)@{(NSString *)kCGPDFContextTitle:writer->filename});
    CGDataConsumerRelease(sink);
    if (!writer->pdf) return nil;
    writer->pictures = [[NSMutableDictionary alloc] init];
    writer->glyphs = [NSMutableDictionary new];
    writer->bookmarks=[[NSMutableArray alloc] init]; writer->links=[[NSMutableArray alloc] init];
    BOOL success = layout(snapshot,writer,box.size.width-writer->left-writer->right,box.size.height-writer->top-writer->bottom);
    if (success) vmd_finish_outline(writer);
    CGPDFContextClose(writer->pdf);
    CGContextRelease(writer->pdf);
    writer->pdf = NULL;
    if (success) vmdUpdateUnicode(result,writer->glyphs);
    return success ? result : nil;
}

static bool vmd_insert_break(void *view,const char *content) {
    NSTextView *text = view;
    if (!text.editable || text.hasMarkedText || text.selectedRange.length) return false;
    [text insertText:@(content) replacementRange:text.selectedRange];
    return true;
}

// A projection owns a unique generation. Only the visible spread and nearby
// pages need a bitmap. Keep the paper in memory, never in a document cache.
static uint64_t vmd_mini_next(void) { static uint64_t generation; return ++generation; }
static bool vmd_mini_ready(const char *key) { return [NSImage imageNamed:@(key)] != nil; }
static void *vmd_mini_open(double w,double h) {
    CGFloat z=480/MAX(w,h);
    CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(NULL,ceil(w*z),ceil(h*z),8,0,rgb,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (!ctx) return NULL;
    CGContextScaleCTM(ctx,z,z);
    // The navigator supplies the same paper color as the editor.
    CGContextClearRect(ctx,CGRectMake(0,0,w+1,h+1));
    CGContextTranslateCTM(ctx,0,h);
    VMDPaperWriter *writer=[VMDPaperWriter new];
    writer->pdf=ctx;
    writer->pictures=[NSMutableDictionary new];
    return writer;
}
static void vmd_mini_clip(void *ptr,double y,double w,double h) {
    CGContextClipToRect(((VMDPaperWriter *)ptr)->pdf,CGRectMake(0,-y-h,w,h));
}
static void vmd_mini_finish(void *ptr,const char *key) {
    VMDPaperWriter *writer=ptr;
    CGImageRef cg=CGBitmapContextCreateImage(writer->pdf);
    CGContextRelease(writer->pdf);
    [writer release];
    if (!cg) return;
    NSImage *img=[[NSImage alloc] initWithCGImage:cg size:NSZeroSize];
    CGImageRelease(cg);
    static NSMutableArray *cache;
    if (!cache) cache=[NSMutableArray new];
    if (cache.count>=32) {
        [[cache firstObject] setName:nil];
        [cache removeObjectAtIndex:0];
    }
    [img setName:@(key)];
    [cache addObject:img];
    [img release];
}
