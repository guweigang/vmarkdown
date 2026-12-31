#pragma once
#import <ImageIO/ImageIO.h>

static NSString *mdx_attr(NSXMLElement *node, NSString *key) {
    for (NSXMLNode *attr in node.attributes)
        if ([attr.localName isEqual:key]) return attr.stringValue;
    return @"";
}

static NSDictionary *mdx_media(NSString *file) {
    NSMutableDictionary *parts = [NSMutableDictionary dictionary];
    NSXMLDocument *rels = vmd_office_xml(file,@"word/_rels/document.xml.rels");
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"] invertedSet];
    for (NSXMLElement *rel in rels.rootElement.children) {
        if (rel.kind != NSXMLElementKind || ![rel.localName isEqual:@"Relationship"] ||
            ![mdx_attr(rel,@"Type") hasSuffix:@"/image"] ||
            [mdx_attr(rel,@"TargetMode").lowercaseString isEqual:@"external"]) continue;
        NSString *target = mdx_attr(rel,@"Target");
        if ([target hasPrefix:@"/word/"]) target = [target substringFromIndex:6];
        if (![target hasPrefix:@"media/"]) continue;
        NSString *name = [target substringFromIndex:6];
        if (name.length > 180 || [name containsString:@".."] || [name rangeOfCharacterFromSet:bad].location != NSNotFound ||
            ![@[@"png",@"jpg",@"jpeg"] containsObject:name.pathExtension.lowercaseString]) continue;
        parts[mdx_attr(rel,@"Id")] = [@"word/" stringByAppendingString:target];
    }
    return parts;
}

// Only called for validated, literal ZIP members. Check dimensions before decoding pixels.
static const unsigned char *mdx_media_bytes(const char *path,const char *part,int *size) {
    NSData *data = vmd_office_part(@(path),@(part));
    if (!data.length) return NULL;
    CGImageSourceRef src = CGImageSourceCreateWithData((CFDataRef)data,NULL);
    if (!src) return NULL;
    NSDictionary *info = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src,0,NULL) autorelease];
    CFRelease(src);
    long long w = [info[(id)kCGImagePropertyPixelWidth] longLongValue];
    long long h = [info[(id)kCGImagePropertyPixelHeight] longLongValue];
    if (w<1 || h<1 || w>20000 || h>20000 || w*h>40000000) return NULL;
    *size = (int)data.length;
    return data.bytes;
}

static NSDictionary *mdx_comments(NSString *file) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSMutableDictionary *parents = [NSMutableDictionary dictionary], *done = [NSMutableDictionary dictionary];
    NSMutableDictionary *ids = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    NSXMLDocument *extra = vmd_office_xml(file,@"word/commentsExtended.xml");
    for (NSXMLElement *e in extra.rootElement.children) {
        if (e.kind!=NSXMLElementKind || ![e.localName isEqual:@"commentEx"]) continue;
        NSString *pid = mdx_attr(e,@"paraId");
        if (!pid.length) continue;
        parents[pid]=mdx_attr(e,@"paraIdParent");
        done[pid]=@(mdx_attr(e,@"done").boolValue);
    }
    NSXMLDocument *comments = vmd_office_xml(file,@"word/comments.xml");
    for (NSXMLElement *c in comments.rootElement.children) {
        if (c.kind != NSXMLElementKind || ![c.localName isEqual:@"comment"]) continue;
        NSString *pid = @"";
        NSMutableArray *lines = [NSMutableArray array];
        for (NSXMLElement *p in c.children) {
            if (p.kind!=NSXMLElementKind || ![p.localName isEqual:@"p"]) continue;
            pid = mdx_attr(p,@"paraId");
            NSMutableString *line = [NSMutableString string];
            for (NSXMLNode *n in [p nodesForXPath:@".//*[local-name()='t']" error:NULL])
                [line appendString:n.stringValue ?: @""];
            [lines addObject:line];
        }
        NSString *cid = mdx_attr(c,@"id");
        if (pid.length) ids[pid] = cid;
        [order addObject:cid];
        out[cid] = [@{@"author":mdx_attr(c,@"author"),@"text":[lines componentsJoinedByString:@"\n"],
                      @"resolved":done[pid] ?: @NO,@"pid":pid,@"replies":[NSMutableArray array]} mutableCopy];
        [out[cid] autorelease];
    }
    NSMutableSet *nested = [NSMutableSet set];
    for (NSString *cid in order) {
        NSString *pid = out[cid][@"pid"];
        if (![parents[pid] length]) continue;
        NSUInteger depth = 0;
        while ([parents[pid] length] && depth++ < 64) pid = parents[pid];
        NSString *root = ids[pid];
        if (!root || [parents[pid] length]) continue;
        [out[root][@"replies"] addObject:@{@"author":out[cid][@"author"],@"text":out[cid][@"text"]}];
        [nested addObject:cid];
    }
    [out removeObjectsForKeys:nested.allObjects];
    return out;
}

static NSDictionary *mdx_numbering(NSString *file) {
    NSXMLDocument *xml = vmd_office_xml(file,@"word/numbering.xml");
    NSMutableDictionary *defs = [NSMutableDictionary dictionary], *out = [NSMutableDictionary dictionary];
    for (NSXMLElement *a in xml.rootElement.children) {
        if (a.kind!=NSXMLElementKind || ![a.localName isEqual:@"abstractNum"]) continue;
        NSMutableDictionary *levels = [NSMutableDictionary dictionary];
        for (NSXMLElement *l in a.children) {
            if (l.kind!=NSXMLElementKind || ![l.localName isEqual:@"lvl"]) continue;
            NSString *key = mdx_attr(l,@"ilvl");
            if (key.integerValue>8 || key.length!=1) continue;
            NSString *fmt = mdx_val(mdx_child(l,@"numFmt")) ?: @"decimal";
            NSString *start = mdx_val(mdx_child(l,@"start")) ?: @"1";
            // Our exported single-level lists express depth by indentation.
            NSXMLElement *ind = mdx_child(mdx_child(l,@"pPr"),@"ind");
            NSInteger depth = key.integerValue;
            if ([mdx_val(mdx_child(a,@"multiLevelType")) isEqual:@"singleLevel"] &&
                [mdx_attr(ind,@"hanging") isEqual:@"320"])
                depth = MAX(0,mdx_attr(ind,@"left").integerValue / 420 - 1);
            levels[key] = @{@"fmt":fmt,@"start":@(start.integerValue),@"depth":@(depth)};
        }
        defs[mdx_attr(a,@"abstractNumId")] = levels;
    }
    for (NSXMLElement *num in xml.rootElement.children) {
        if (num.kind!=NSXMLElementKind || ![num.localName isEqual:@"num"]) continue;
        NSString *nid = mdx_attr(num,@"numId");
        NSDictionary *levels = defs[mdx_val(mdx_child(num,@"abstractNumId")) ?: @""];
        for (NSString *key in levels) {
            NSMutableDictionary *spec = [NSMutableDictionary dictionaryWithDictionary:levels[key]];
            for (NSXMLElement *o in num.children) {
                if (o.kind!=NSXMLElementKind || ![o.localName isEqual:@"lvlOverride"] ||
                    ![mdx_attr(o,@"ilvl") isEqual:key]) continue;
                NSXMLElement *lvl = mdx_child(o,@"lvl");
                NSString *start = mdx_val(mdx_child(o,@"startOverride")) ?: mdx_val(mdx_child(lvl,@"start"));
                if (start) spec[@"start"] = @(start.integerValue);
                NSString *fmt = mdx_val(mdx_child(lvl,@"numFmt"));
                if (fmt) spec[@"fmt"] = fmt;
            }
            out[[NSString stringWithFormat:@"%@:%@",nid,key]] = spec;
        }
    }
    return out;
}
