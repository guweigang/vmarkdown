#pragma once
#import "../print_pipeline_darwin.h"
static bool mdx_block_test_pdf(void *session, void *layout, const char *path) {
    @autoreleasepool {
        VMDPaperWriter *writer = [[VMDPaperWriter alloc] init];
        writer->width = 595;
        writer->height = 842;
        writer->left = writer->right = writer->top = writer->bottom = 70;
        writer->filename = [@"采购评估报告" copy];
        NSData *data = vmdPaperData(writer, session, (VMDPaperLayout)layout);
        [writer release];
        if (!data) return false;
        if (path[0] && ![data writeToFile:@(path) atomically:YES]) return false;
        PDFDocument *pdf = [[[PDFDocument alloc] initWithData:data] autorelease];
        return pdf.pageCount == 2 && [[pdf pageAtIndex:0].string containsString:@"采购风险"]
            && [[pdf pageAtIndex:0].string containsString:@"1250"]
            && [[pdf pageAtIndex:1].string containsString:@"交期提醒"]
            && ![pdf.string containsString:@"level:"];
    }
}
#import "../presentation_darwin.h"
static bool mdx_test_slide(const char *raw) {
    @autoreleasepool {
        NSArray *deck=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (deck.count != 3) return false;
        NSString *quote=mdx_slide_body(deck[1], 28, YES, @{}, NSMakeSize(800,400)).string;
        NSString *delivery=mdx_slide_body(deck[2], 28, YES, @{}, NSMakeSize(800,400)).string;
        return [quote containsString:@"采购风险"] && [quote containsString:@"包装纸箱"]
            && [quote containsString:@"1250"] && ![quote containsString:@"交期提醒"]
            && [delivery containsString:@"交期提醒"] && [delivery containsString:@"验收后"];
    }
}

static bool mdx_test_slide_images(const char *raw, const char *images) {
    @autoreleasepool {
        NSArray *deck=[NSJSONSerialization JSONObjectWithData:[@(raw) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        NSDictionary *assets=[NSJSONSerialization JSONObjectWithData:[@(images) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (assets.count!=1 || deck.count!=2) return false;
        if (![mdx_slide_label(deck[1],1,2) containsString:@"2 / 2   供应商报价"]) return false;
        for (NSArray *page in deck) {
            NSAttributedString *body=mdx_slide_body(page,28,YES,assets,NSMakeSize(96,64));
            NSRange range=[body.string rangeOfString:@"\uFFFC"];
            if (range.location==NSNotFound) return false;
            NSTextAttachment *item=[body attribute:NSAttachmentAttributeName atIndex:range.location effectiveRange:NULL];
            if(!item.image || item.bounds.size.height!=64 || item.bounds.size.width!=64) return false;
        }
        NSAttributedString *bad=mdx_slide_body(deck[0],28,NO,@{},NSMakeSize(96,64));
        return [bad.string containsString:@"Image unavailable"] && !mdx_slide_image(@"bad",NSMakeSize(96,64));
    }
}

static bool mdx_component_pdf(void *session,void *layout,const char *file,const char *first) {
    @autoreleasepool {
        VMDPaperWriter *writer=[[VMDPaperWriter alloc] init];
        writer->width=595;writer->height=842;
        writer->left=writer->right=writer->top=writer->bottom=70;
        writer->filename=[@"采购报告" copy];
        NSData *data=vmdPaperData(writer,session,(VMDPaperLayout)layout);
        [writer release];
        if(!data || (file[0] && ![data writeToFile:@(file) atomically:YES]))return false;
        PDFDocument *pdf=[[[PDFDocument alloc] initWithData:data] autorelease];
        if(pdf.pageCount!=2)return false;
        for(int i=0;i<2;i++){
            PDFPage *page=[pdf pageAtIndex:i];
            NSString *s=page.string;
            if(![s containsString:@"远山纸业"] || ![s containsString:@"海川包装"] || [s containsString:@"vmd-var:"] || [s containsString:@"vmd-table:"] || ![s containsString:i?@"1490":@(first)] || [s containsString:i?@(first):@"1490"]
               || (strstr(file,"/series-") ? ![s containsString:i?@"材料费 · 加工费":@"报价 · 交期"] : (![s containsString:@"交付周期"] || ![s containsString:@"最低报价"])))return false;
            if(file[0]){
                NSImage *preview=[page thumbnailOfSize:NSMakeSize(893,1263) forBox:kPDFDisplayBoxMediaBox];
                NSBitmapImageRep *bitmap=[NSBitmapImageRep imageRepWithData:preview.TIFFRepresentation];
                if(![[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
                     writeToFile:[NSString stringWithFormat:@"%@-%d.png",@(file),i+1] atomically:YES])return false;
            }
        }
        return true;
    }
}

static bool mdx_dense_chart_pdf(void *session, void *layout, const char *file, int pages) {
    @autoreleasepool {
        VMDPaperWriter *writer = [[VMDPaperWriter alloc] init];
        writer->width = 595; writer->height = 842;
        writer->left = writer->right = writer->top = writer->bottom = 70;
        writer->filename = [@"采购评估报告" copy];
        NSData *data = vmdPaperData(writer, session, (VMDPaperLayout)layout);
        [writer release];
        if (!data || ![data writeToFile:@(file) atomically:YES]) return false;
        PDFDocument *pdf = [[[PDFDocument alloc] initWithData:data] autorelease];
        if (pdf.pageCount != pages || [pdf.string containsString:@"mdx-chart"]) return false;
        for (NSInteger i = 0; i < pdf.pageCount; i++) {
            PDFPage *page = [pdf pageAtIndex:i];
            if (![page.string containsString:@"报价 · 交期"]) continue;
            if ([page.string containsString:@"星河材料"] && [page.string containsString:@"1610"]
                && [page.string containsString:@"南桥实业"]) return true;
        }
        return false;
    }
}
