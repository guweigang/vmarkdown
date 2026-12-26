#pragma once
#import "../print_pipeline_darwin.h"

// Exercise the production pagination callback and Core Graphics PDF writer
// without presenting the print panel.
static bool vmd_test_wrapped_figure_export(void *snapshot, void *layout) {
    @autoreleasepool {
        VMDPaperWriter *writer = [[VMDPaperWriter alloc] init];
        CGFloat unit = 72.0 / 25.4;
        writer->width = 210 * unit;
        writer->height = 297 * unit;
        writer->left = writer->right = writer->top = writer->bottom = 25 * unit;
        writer->filename = [@"采购报告" copy];
        NSData *data = vmdPaperData(writer, snapshot, (VMDPaperLayout)layout);
        [writer release];
        if (!data) { fprintf(stderr, "PDF generation returned no data\n"); return false; }
        PDFDocument *pdf = [[[PDFDocument alloc] initWithData:data] autorelease];
        if (pdf.pageCount != 2) {
            fprintf(stderr, "Expected two pages, got %lu\n%s\n", (unsigned long)pdf.pageCount, pdf.string.UTF8String);
            return false;
        }
        PDFPage *first = [pdf pageAtIndex:0];
        PDFPage *second = [pdf pageAtIndex:1];
        if ([first.string containsString:@"定稿包装图"] || ![second.string containsString:@"定稿包装图"]
            || ![second.string containsString:@"续页验收说明"]) {
            fprintf(stderr, "Unexpected figure page text\n%s\n---\n%s\n",
                    first.string.UTF8String, second.string.UTF8String);
            return false;
        }
        NSRange captionRange = [second.string rangeOfString:@"定稿包装图"];
        PDFSelection *caption = [second selectionForRange:captionRange];
        NSRect label = [caption boundsForPage:second];
        // The destination is the caption line's top edge. The archive
        // figure is on this page too and must not satisfy this assertion.
        if (NSIsEmptyRect(label)) return false;
        for (PDFAnnotation *item in first.annotations) {
            PDFDestination *target = item.destination;
            if ([item.action isKindOfClass:PDFActionGoTo.class]) {
                target = [(PDFActionGoTo *)item.action destination];
            }
            if (target && [pdf indexForPage:target.page] == 1
                    && fabs(target.point.y - NSMaxY(label)) < 16) return true;
        }
        fprintf(stderr, "Missing link to the moved caption among %lu annotations\n",
                (unsigned long)first.annotations.count);
        return false;
    }
}
