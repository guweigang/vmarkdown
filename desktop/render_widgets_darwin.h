#pragma once
#import <AppKit/AppKit.h>

static NSColor *mdx_rgb(unsigned hex) {
    return [NSColor colorWithSRGBRed:((hex>>16)&255)/255. green:((hex>>8)&255)/255. blue:(hex&255)/255. alpha:1];
}
static NSColor *mdx_accent(BOOL paper) {return mdx_rgb(paper?0x10665e:0x73e4c9);}
static NSColor *mdx_ink(BOOL paper) {return mdx_rgb(paper?0x162b36:0xf1f6fc);}
static NSColor *mdx_muted(BOOL paper) {return mdx_rgb(paper?0x52677a:0xb9c8dc);}

static void mdx_round(NSRect r, CGFloat radius, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}

static void mdx_label(NSString *s, NSRect r, CGFloat size, CGFloat weight, NSColor *color, NSTextAlignment align) {
    NSMutableParagraphStyle *p=[[[NSMutableParagraphStyle alloc] init] autorelease];
    p.lineBreakMode=NSLineBreakByTruncatingTail;p.alignment=align;
    [s drawInRect:r withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:p}];
}

static NSArray *mdx_series(NSArray *rows) {
    if(rows.count<2 || rows.count>9 || [rows[0] count]<2) return nil;
    NSRegularExpression *decimal=[NSRegularExpression regularExpressionWithPattern:@"^[0-9]{1,12}(\\.[0-9]{1,4})?$" options:0 error:nil];
    for(NSUInteger i=1;i<rows.count;i++){
        NSArray *row=rows[i];
        if(row.count<2 || ![row[0] length] || [row[0] length]>48 ||
           ![decimal firstMatchInString:row[1] options:0 range:NSMakeRange(0,[row[1] length])]) return nil;
    }
    return [rows subarrayWithRange:NSMakeRange(1,rows.count-1)];
}

static NSImage *mdx_widget(NSString *kind, NSArray *rows, CGFloat w, CGFloat font, BOOL paper) {
    NSArray *series=mdx_series(rows);
    if(!series || w<240) return nil;
    BOOL bars=[kind isEqual:@"bars"];
    NSUInteger n=bars?series.count:MIN(series.count,3);
    CGFloat f=MIN(font,MAX(13,w/45)), gap=f*.72, line=1.85*f;
    CGFloat h=ceil(bars?(n+1)*line+gap:5.6*f);
    double maxValue=0;
    for(NSArray *row in series) maxValue=MAX(maxValue,[row[1] doubleValue]);
    NSColor *panel=mdx_rgb(paper?0xe8efef:0x1b3041);
    return [NSImage imageWithSize:NSMakeSize(w,h) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        if(bars) mdx_label(rows[0][1],NSMakeRect(0,0,w,line),f*.87,NSFontWeightSemibold,mdx_muted(paper),NSTextAlignmentLeft);
        for(NSUInteger i=0;i<n;i++){
            NSString *name=series[i][0], *value=series[i][1];
            if (bars) {
                CGFloat y=line*(i+1),track=w*.57;
                mdx_label(name,NSMakeRect(0,y,w*.21,line),f*.9,NSFontWeightMedium,mdx_ink(paper),NSTextAlignmentLeft);
                NSRect bar=NSMakeRect(w*.22,y+f*.27,track,f*.62);
                mdx_round(bar,bar.size.height/2,panel);
                bar.size.width= maxValue>0 ? track*value.doubleValue/maxValue:0;
                if(bar.size.width>0) mdx_round(bar,MIN(bar.size.height,bar.size.width)/2,mdx_accent(paper));
                mdx_label(value,NSMakeRect(w*.8,y,w*.2,line),f*.95,NSFontWeightSemibold,mdx_ink(paper),NSTextAlignmentRight);
            } else {
                CGFloat cw=(w-(n-1)*gap)/n,x=i*(cw+gap);
                mdx_round(NSMakeRect(x,0,cw,h-gap),f*.65,panel);
                mdx_label(name,NSMakeRect(x+gap,gap,cw-2*gap,line),f*.9,NSFontWeightMedium,mdx_muted(paper),NSTextAlignmentLeft);
                CGFloat number=MIN(f*1.65,(cw-2*gap)/MAX(1,value.length*.66));
                mdx_label(value,NSMakeRect(x+gap,2*f,cw-2*gap,2.5*f),number,NSFontWeightBold,mdx_accent(paper),NSTextAlignmentLeft);
            }
        }
        return YES;
    }];
}

static void mdx_attach(NSMutableAttributedString *s, NSImage *im) {
    if(!im) return;
    NSTextAttachment *a=[[[NSTextAttachment alloc] init] autorelease];
    a.image=im;a.bounds=NSMakeRect(0,0,im.size.width,im.size.height);
    [s appendAttributedString:[NSAttributedString attributedStringWithAttachment:a]];
    [s appendAttributedString:[[[NSAttributedString alloc] initWithString:@"\n" attributes:@{NSFontAttributeName:[NSFont systemFontOfSize:2]}] autorelease]];
}

static NSImage *mdx_cover_art(CGFloat width, CGFloat height, BOOL paper) {
    return [NSImage imageWithSize:NSMakeSize(width,height) flipped:YES drawingHandler:^BOOL(NSRect r) {
        CGFloat side=MIN(width,height);
        for(int i=0;i<6;i++){
            CGFloat d=side*(.95-i*.132);
            NSRect ring=NSMakeRect((width-d)*.5,(height-d)*.5,d,d);
            NSBezierPath *p=[NSBezierPath bezierPathWithOvalInRect:ring];
            [[mdx_accent(paper) colorWithAlphaComponent:.1+.09*i] setStroke];
            p.lineWidth=MAX(1,side*.008);[p stroke];
        }
        mdx_round(NSMakeRect(.5*width-side*.06,.5*height-side*.06,side*.12,side*.12),side*.06,mdx_accent(paper));
        return YES;
    }];
}
