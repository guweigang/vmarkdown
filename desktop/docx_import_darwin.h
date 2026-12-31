#pragma once
#import "office_xml_darwin.h"

static NSXMLElement *mdx_child(NSXMLElement *node, NSString *name) {
    for (NSXMLNode *child in node.children)
        if (child.kind == NSXMLElementKind && [child.localName isEqual:name])
            return (NSXMLElement *)child;
    return nil;
}

static NSString *mdx_val(NSXMLElement *node) {
    for (NSXMLNode *attr in node.attributes)
        if ([attr.localName isEqual:@"val"]) return attr.stringValue;
    return nil;
}

static BOOL mdx_enabled(NSXMLElement *props, NSString *key) {
    NSXMLElement *item = mdx_child(props,key);
    return item && ![@[@"0",@"false",@"off"] containsObject:mdx_val(item) ?: @""];
}

#import "docx_parts_darwin.h"

// Emit range boundaries in document order. The V adapter maps them to UTF-8.

static void mdx_runs(NSXMLElement *parent, NSMutableArray *runs, NSUInteger depth) {
    if (depth > 32) return;
    for (NSXMLElement *node in parent.children) {
        if (node.kind != NSXMLElementKind) continue;
        NSString *key = node.localName;
        if ([key isEqual:@"commentRangeStart"] || [key isEqual:@"commentRangeEnd"]) {
            [runs addObject:@{@"event":key,@"ref":mdx_attr(node,@"id")}];
            continue;
        }
        if ([key isEqual:@"ins"] || [key isEqual:@"del"] || [key isEqual:@"moveFrom"] || [key isEqual:@"moveTo"]) {
            [runs addObject:@{@"event":([key isEqual:@"ins"] || [key isEqual:@"moveTo"]) ? @"insert" : @"delete",
                              @"author":mdx_attr(node,@"author")}];
            mdx_runs(node,runs,depth+1);
            [runs addObject:@{@"event":@"end"}];
            continue;
        }
        if ([@[@"hyperlink",@"smartTag",@"fldSimple",@"sdt",@"sdtContent",@"customXml"] containsObject:key]) {
            mdx_runs(node,runs,depth+1);
            continue;
        }
        if (![key isEqual:@"r"]) continue;
        NSXMLElement *props = mdx_child(node,@"rPr");
        if (mdx_enabled(props,@"vanish")) continue;
        int style = (mdx_enabled(props,@"b") ? 1 : 0) | (mdx_enabled(props,@"i") ? 2 : 0)
            | (mdx_enabled(props,@"strike") ? 4 : 0)
            | (mdx_enabled(props,@"u") && ![mdx_val(mdx_child(props,@"u")) isEqual:@"none"] && ![parent.localName isEqual:@"hyperlink"] ? 8 : 0);
        for (NSXMLElement *part in node.children) {
            if (part.kind != NSXMLElementKind) continue;
            NSString *tag = part.localName;
            NSString *text = nil;
            BOOL image = [tag isEqual:@"drawing"] || [tag isEqual:@"pict"];
            if ([tag isEqual:@"commentReference"]) {
                [runs addObject:@{@"event":tag,@"ref":mdx_attr(part,@"id")}];
                continue;
            }
            if (image) {
                NSXMLElement *frame = mdx_child(part,@"inline") ?: mdx_child(part,@"anchor");
                text = [mdx_child(frame,@"docPr") attributeForName:@"descr"].stringValue ?: @"";
                NSXMLElement *blip = [[frame nodesForXPath:@".//*[local-name()='blip']" error:NULL] firstObject];
                NSXMLElement *extent = mdx_child(frame,@"extent");
                NSString *align = mdx_child(mdx_child(frame,@"positionH"),@"align").stringValue;
                NSXMLElement *layout = mdx_child(mdx_child(parent,@"pPr"),@"framePr");
                if (!align.length) align = mdx_attr(layout,@"xAlign");
                if (!align.length && [mdx_attr(layout,@"wrap") isEqual:@"around"] &&
                    !mdx_attr(layout,@"x").length) align = @"left";
                [runs addObject:@{@"image":@YES,@"text":text,@"ref":mdx_attr(blip,@"embed"),
                    @"width":@(lround(mdx_attr(extent,@"cx").doubleValue/12700)),
                    @"height":@(lround(mdx_attr(extent,@"cy").doubleValue/12700)),@"wrap":align ?: @""}];
                continue;
            } else if ([tag isEqual:@"t"] || [tag isEqual:@"delText"]) {
                text = part.stringValue;
                // Foundation stores whitespace-only nodes outside stringValue.
                if (!text.length && part.childCount == 0) {
                    NSString *xml = [part XMLStringWithOptions:NSXMLNodePreserveWhitespace];
                    NSRange start = [xml rangeOfString:@">"];
                    NSRange end = [xml rangeOfString:@"</" options:NSBackwardsSearch];
                    if (end.location != NSNotFound && start.location < end.location) {
                        NSString *ws = [xml substringWithRange:NSMakeRange(NSMaxRange(start),end.location-NSMaxRange(start))];
                        if (![ws stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)
                            text = ws;
                    }
                }
            }
            else if ([tag isEqual:@"tab"]) text = @"    ";
            else if ([tag isEqual:@"br"] || [tag isEqual:@"cr"]) text = @"\n";
            if (!text) continue;
            NSDictionary *last = runs.lastObject;
            if (!image && ![last[@"image"] boolValue] && [last[@"style"] isEqual:@(style)]) {
                [(NSMutableString *)last[@"text"] appendString:text];
            } else {
                [runs addObject:@{@"text":[NSMutableString stringWithString:text],
                                  @"style":@(style),@"image":@(image)}];
            }
        }
    }
}

// Word localizes and renumbers style IDs on save. Resolve them through styles.xml.
static NSInteger mdx_level(NSXMLElement *props, NSString *name) {
    NSString *outline = mdx_val(mdx_child(props,@"outlineLvl"));
    if (outline) return outline.integerValue+1;
    NSString *key = [[name lowercaseString] stringByReplacingOccurrencesOfString:@" " withString:@""];
    for (int i=1; i<=6; i++)
        if ([key isEqual:[NSString stringWithFormat:@"heading%d",i]] ||
            [key isEqual:[NSString stringWithFormat:@"标题%d",i]]) return i;
    return 0;
}

// Keep the field instruction separate from its potentially stale display value.
// Only linear fields are eligible for remapping. Ignore nested TOC results.
static NSDictionary *mdx_object_fields(NSXMLElement *p) {
    NSMutableArray *codes = [NSMutableArray array];
    NSMutableString *pattern = [NSMutableString string];
    NSMutableString *code = nil;
    NSString *bookmark = @"";
    for (NSXMLElement *child in p.children) {
        if (child.kind != NSXMLElementKind) continue;
        if ([child.localName isEqual:@"bookmarkStart"]) {
            NSString *name = mdx_attr(child,@"name");
            if ([name hasPrefix:@"MDX"]) {
                if (bookmark.length) return @{};
                bookmark = name;
            }
        }
        if (![child.localName isEqual:@"r"]) continue;
        for (NSXMLElement *part in child.children) {
            if (part.kind != NSXMLElementKind) continue;
            if ([part.localName isEqual:@"fldChar"]) {
                NSString *type = mdx_attr(part,@"fldCharType");
                if ([type isEqual:@"begin"]) {
                    if (code) return @{};
                    code = [NSMutableString string];
                } else if ([type isEqual:@"end"]) {
                    if (!code) return @{};
                    [codes addObject:code];
                    [pattern appendString:@"\uFFFC"];
                    code = nil;
                }
            } else if ([part.localName isEqual:@"instrText"] && code) {
                [code appendString:part.stringValue];
            } else if (!code && [part.localName isEqual:@"t"]) {
                [pattern appendString:part.stringValue];
            }
        }
    }
    if (code || (!bookmark.length && !codes.count)) return @{};
    return @{@"bookmark":bookmark,@"codes":codes,@"pattern":pattern};
}

static NSDictionary *mdx_paragraph(NSXMLElement *p, NSDictionary *levels) {
    NSMutableArray *runs = [NSMutableArray array];
    mdx_runs(p,runs,0);
    NSXMLElement *props = mdx_child(p,@"pPr");
    NSString *style = mdx_val(mdx_child(props,@"pStyle")) ?: @"";
    NSInteger level = mdx_level(props,style);
    if (!level) level = [levels[style] integerValue];
    NSString *num = mdx_val(mdx_child(mdx_child(props,@"numPr"),@"numId"));
    NSString *ilvl = mdx_val(mdx_child(mdx_child(props,@"numPr"),@"ilvl")) ?: @"0";
    // Resolve a named paragraph style, then overlay direct properties.
    NSXMLElement *definition=levels[[@"style:" stringByAppendingString:style]];
    NSXMLElement *base=mdx_child(definition,@"pPr");
    NSMutableDictionary *layout=[NSMutableDictionary dictionary];
    NSString *name=mdx_val(mdx_child(definition,@"name"));
    if (name.length && ![name.lowercaseString isEqual:@"normal"] && ![name isEqual:@"正文"])
        layout[@"name"]=name;
    for (NSXMLElement *pr in @[base ?: props ?: p,props ?: p]) {
        NSXMLElement *ind=mdx_child(pr,@"ind"),*spacing=mdx_child(pr,@"spacing");
        for (NSString *key in @[@"left",@"right",@"firstLine",@"hanging"]) {
            NSString *value=mdx_attr(ind,key);
            if (value.length) layout[([key isEqual:@"left"] || [key isEqual:@"right"]) ? key : @"first"]=@(([key isEqual:@"hanging"]?-1:1)*value.doubleValue/20);
        }
        for (NSString *key in @[@"before",@"after"]) {
            NSString *value=mdx_attr(spacing,key);
            if (value.length) layout[key]=@(value.doubleValue/20);
        }
        NSString *line=mdx_attr(spacing,@"line"),*rule=mdx_attr(spacing,@"lineRule");
        if (line.length && (!rule.length || [rule isEqual:@"auto"])) layout[@"leading"]=@(line.doubleValue/240);
    }
    // Default Normal formatting belongs to Word, not a local override.
    if (!layout[@"name"] && base) {
        if (!mdx_child(props,@"ind")) [layout removeObjectsForKeys:@[@"left",@"right",@"first"]];
        if (!mdx_child(props,@"spacing")) [layout removeObjectsForKeys:@[@"before",@"after",@"leading"]];
    }
    NSInteger size=-1;
    for (NSXMLElement *r in p.children) {
        if (r.kind!=NSXMLElementKind || ![r.localName isEqual:@"r"] || !mdx_child(r,@"t")) continue;
        NSInteger value=mdx_val(mdx_child(mdx_child(r,@"rPr"),@"sz")).integerValue;
        if (size>=0 && size!=value) { size=0; break; }
        size=value;
    }
    if (size>0) layout[@"size"]=@(size/2.0);
    return @{@"design":layout,@"objects":mdx_object_fields(p),@"runs":runs,@"level":@(level),@"num":num ?: @"",@"depth":@(ilvl.integerValue)};
}

static BOOL mdx_blocks(NSXMLElement *body, NSMutableArray *blocks, NSDictionary *levels, NSUInteger depth) {
    if (depth > 24) return NO;
    for (NSXMLElement *node in body.children) {
        if (node.kind != NSXMLElementKind) continue;
        if ([node.localName isEqual:@"p"]) {
            [blocks addObject:mdx_paragraph(node,levels)];
        } else if ([node.localName isEqual:@"sdt"] || [node.localName isEqual:@"sdtContent"]) {
            if (!mdx_blocks(node,blocks,levels,depth+1)) return NO;
        } else if ([node.localName isEqual:@"tbl"]) {
            NSMutableArray *rows = [NSMutableArray array], *merges = [NSMutableArray array];
            BOOL repeat = NO;
            for (NSXMLElement *tr in node.children) {
                if (tr.kind != NSXMLElementKind || ![tr.localName isEqual:@"tr"]) continue;
                NSMutableArray *row = [NSMutableArray array];
                if (!rows.count) repeat = mdx_enabled(mdx_child(tr,@"trPr"),@"tblHeader");
                for (NSXMLElement *cell in tr.children) {
                    if (cell.kind != NSXMLElementKind || ![cell.localName isEqual:@"tc"]) continue;
                    NSString *span = mdx_val(mdx_child(mdx_child(cell,@"tcPr"),@"gridSpan"));
                    NSInteger width = span ? span.integerValue : 1;
                    if (width < 1 || width > 256 || row.count + width > 256) return NO;
                    NSMutableArray *runs = [NSMutableArray array];
                    for (NSXMLElement *p in cell.children) {
                        if (p.kind != NSXMLElementKind) continue;
                        if ([p.localName isEqual:@"tbl"]) return NO;
                        if (![p.localName isEqual:@"p"]) continue;
                        if (runs.count) [runs addObject:@{@"text":@" "}];
                        mdx_runs(p,runs,0);
                    }
                    NSXMLElement *vertical = mdx_child(mdx_child(cell,@"tcPr"),@"vMerge");
                    if (width>1 || vertical)
                        [merges addObject:@{@"r":@(rows.count),@"c":@(row.count),@"across":@(width),
                            @"vertical":vertical ? (mdx_val(vertical) ?: @"continue") : @""}];
                    [row addObject:runs];
                    while (--width > 0) [row addObject:@[]];
                }
                if (!row.count || rows.count >= 10000) return NO;
                [rows addObject:row];
            }
            if (rows.count) [blocks addObject:@{@"rows":rows,@"merges":merges,@"repeat_head":@(repeat)}];
        }
        if (blocks.count > 30000) return NO;
    }
    return YES;
}

static const char *mdx_docx_body(const char *file) {
    NSXMLDocument *xml = vmd_office_xml(@(file),@"word/document.xml");
    if (![xml.rootElement.localName isEqual:@"document"]) return NULL;
    NSXMLElement *body = mdx_child(xml.rootElement,@"body");
    NSMutableArray *blocks = [NSMutableArray array];
    NSMutableDictionary *levels = [NSMutableDictionary dictionary];
    NSXMLDocument *styles = vmd_office_xml(@(file),@"word/styles.xml");
    for (NSXMLElement *style in styles.rootElement.children) {
        if (style.kind != NSXMLElementKind || ![style.localName isEqual:@"style"]) continue;
        NSInteger level = mdx_level(mdx_child(style,@"pPr"),mdx_val(mdx_child(style,@"name")));
        NSString *key = [style attributeForName:@"w:styleId"].stringValue;
        if (key && level) levels[key] = @(level);
        if (key) levels[[@"style:" stringByAppendingString:key]]=style;
    }
    if (!body || !mdx_blocks(body,blocks,levels,0)) return NULL;
    NSXMLDocument *props = vmd_office_xml(@(file),@"docProps/custom.xml");
    NSString *token = @"";
    for (NSXMLElement *prop in props.rootElement.children) {
        if (prop.kind==NSXMLElementKind && [mdx_attr(prop,@"name") isEqual:@"MarkDocXReturn"])
            token = mdx_child(prop,@"lpwstr").stringValue ?: @"";
    }
    NSArray *complexNodes = [body nodesForXPath:@".//*[local-name()='object' or local-name()='altChunk' or local-name()='txbxContent' or local-name()='chart' or local-name()='footnoteReference' or local-name()='endnoteReference']" error:NULL];
    NSArray *margins = [body nodesForXPath:@".//*[local-name()='headerReference' or local-name()='footerReference']" error:NULL];
    NSDictionary *bodyData = @{@"complex_count":@(complexNodes.count),@"margin_count":@(margins.count),@"return_id":token,@"blocks":blocks,@"media":mdx_media(@(file)),
        @"comments":mdx_comments(@(file)),@"numbers":mdx_numbering(@(file))};
    NSData *data = [NSJSONSerialization dataWithJSONObject:bodyData options:0 error:NULL];
    if (data.length > 16*1024*1024) return NULL;
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease].UTF8String;
}

static bool mdx_word_preview(const char *name,const char *summary,const char *source,bool zh,bool project) {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = @(name);
    alert.informativeText = @(summary);
    NSScrollView *box = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,520,310)] autorelease];
    box.hasVerticalScroller = YES;
    box.borderType = NSBezelBorder;
    NSTextView *view = [[[NSTextView alloc] initWithFrame:box.contentView.bounds] autorelease];
    view.editable = NO;
    view.richText = NO;
    view.font = [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
    view.textContainerInset = NSMakeSize(10,10);
    view.autoresizingMask = NSViewWidthSizable;
    view.verticallyResizable = YES;
    view.textContainer.widthTracksTextView = YES;
    view.string = @(source);
    box.documentView = view;
    alert.accessoryView = box;
    [alert addButtonWithTitle:project ? (zh ? @"选择存放位置…" : @"Choose Location…") :
                                       (zh ? @"新建 Markdown 草稿" : @"Create Markdown Draft")];
    [alert addButtonWithTitle:zh ? @"取消" : @"Cancel"].keyEquivalent = @"\033";
    return [alert runModal] == NSAlertFirstButtonReturn;
}

static const char *mdx_import_location(bool zh) {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseDirectories = YES;
    p.canChooseFiles = NO;
    p.canCreateDirectories = YES;
    p.message = zh ? @"在此位置新建文件夹，保存 Markdown、图片和审阅记录。" :
                     @"Create a folder here for Markdown, images and review records.";
    return [p runModal]==NSModalResponseOK ? p.URL.path.UTF8String : NULL;
}
